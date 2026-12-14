//! History queries return small metadata pages; payloads are loaded separately when needed.

use super::{sql, Store};
use crate::{Entry, Error, HistoryCursor, Page, Representation, Result};
use rusqlite::{params, OptionalExtension, Row};

const PAGE_SIZE: usize = 50;

impl Store {
    /// Returns one metadata page; prefer `page_after` for stable composite cursors.
    pub fn list(&self, query: &str, before: i64) -> Result<Vec<Entry>> {
        self.list_limited(query, self.legacy_cursor(before)?, PAGE_SIZE)
    }

    /// Compatibility entry point for callers that only retain the previous entry ID.
    pub fn list_page(&self, query: &str, before: i64) -> Result<Page> {
        self.page_after(query, self.legacy_cursor(before)?)
    }

    /// Pinned entries come first; the returned cursor remains valid after its row is deleted.
    pub fn page_after(&self, query: &str, before: Option<HistoryCursor>) -> Result<Page> {
        let mut entries = self.list_limited(query, before, PAGE_SIZE + 1)?;
        let has_more = entries.len() > PAGE_SIZE;
        entries.truncate(PAGE_SIZE);
        let next_cursor = if has_more {
            entries.last().map(|entry| HistoryCursor {
                pinned: entry.pinned,
                id: entry.id,
            })
        } else {
            None
        };
        Ok(Page {
            entries,
            has_more,
            next_cursor,
        })
    }

    fn legacy_cursor(&self, before: i64) -> Result<Option<HistoryCursor>> {
        if before <= 0 {
            return Ok(None);
        }
        let mut statement = sql::HISTORY_CURSOR.prepare(&self.db)?;
        let pinned = statement
            .query_row([before], |row| row.get("pinned"))
            .optional()
            .map_err(|error| sql::HISTORY_CURSOR.error(error))?
            .unwrap_or(false);
        Ok(Some(HistoryCursor { pinned, id: before }))
    }

    fn list_limited(
        &self,
        query: &str,
        before: Option<HistoryCursor>,
        limit: usize,
    ) -> Result<Vec<Entry>> {
        let (before_pinned, before_id) = match before {
            Some(cursor) if cursor.id <= 0 => {
                return Err(Error::InvalidInput(
                    "history cursor must have a positive id",
                ))
            }
            Some(cursor) => (i64::from(cursor.pinned), cursor.id),
            None => (2, i64::MAX),
        };
        let query = query.trim();
        if query.len() > 1024 {
            return Err(Error::LimitExceeded("search is limited to 1024 bytes"));
        }

        if query.is_empty() {
            return sql::LIST.all(
                &self.db,
                params![before_pinned, before_id, limit as i64],
                entry_from_row,
            );
        }

        // Bounds, matching IDs and the returned metadata must see one snapshot.
        let snapshot = self
            .db
            .is_autocommit()
            .then(|| self.db.unchecked_transaction())
            .transpose()?;
        let results = self.search(query, before_pinned, before_id, limit)?;
        if let Some(snapshot) = snapshot {
            snapshot.commit()?;
        }
        Ok(results)
    }

    fn search(
        &self,
        query: &str,
        before_pinned: i64,
        before_id: i64,
        limit: usize,
    ) -> Result<Vec<Entry>> {
        let mut terms = literal_prefix_query(query);
        if terms.is_empty() {
            return Ok(Vec::new());
        }
        terms.sort_unstable_by(|a, b| b.len().cmp(&a.len()).then(a.cmp(b)));
        terms.dedup();
        let mut ids = Vec::with_capacity(limit);
        for pinned in [1, 0] {
            if pinned > before_pinned || ids.len() == limit {
                continue;
            }
            let upper = if pinned == before_pinned {
                before_id
            } else {
                i64::MAX
            };
            let bounds: (Option<i64>, Option<i64>) =
                sql::SEARCH_BOUNDS.one(&self.db, params![pinned, upper], |r| {
                    Ok((r.get(0)?, r.get(1)?))
                })?;
            let (Some(lo), Some(hi)) = bounds else {
                continue;
            };
            let mut statements = terms
                .iter()
                .map(|_| sql::SEARCH.prepare(&self.db))
                .collect::<Result<Vec<_>>>()?;
            let mut streams = statements
                .iter_mut()
                .zip(&terms)
                .map(|(stmt, term)| {
                    stmt.query(params![term, lo, hi, pinned, upper])
                        .map_err(|error| sql::SEARCH.error(error))
                })
                .collect::<Result<Vec<_>>>()?;
            // Intersect ordered postings at clip granularity. Each stream only
            // advances, and we stop as soon as the page and lookahead are full.
            let mut heads = vec![upper; streams.len()];
            let mut target = upper - 1;
            'matches: while ids.len() < limit && target > 0 {
                for (head, stream) in heads.iter_mut().zip(&mut streams) {
                    while *head > target {
                        let Some(row) = stream.next().map_err(|error| sql::SEARCH.error(error))?
                        else {
                            break 'matches;
                        };
                        *head = row.get(1).map_err(|error| sql::SEARCH.error(error))?;
                    }
                    if *head < target {
                        target = *head;
                        continue 'matches;
                    }
                }
                ids.push(target);
                target -= 1;
            }
        }
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        sql::SEARCH_PAGE.all(&self.db, [serde_json::to_string(&ids)?], entry_from_row)
    }

    /// Pins protect history from routine clearing and retention limits.
    pub fn set_pinned(&mut self, id: i64, pinned: bool) -> Result<()> {
        self.set_pinned_with_limit(id, pinned, 0)
    }

    pub fn set_pinned_with_limit(&mut self, id: i64, pinned: bool, limit: i64) -> Result<()> {
        self.set_pinned_with_limits(
            id,
            pinned,
            super::Limits {
                items: limit,
                ..Default::default()
            },
        )
    }

    pub(crate) fn set_pinned_with_limits(
        &mut self,
        id: i64,
        pinned: bool,
        limits: super::Limits,
    ) -> Result<()> {
        self.require_finished_capture()?;
        limits.validate()?;
        let transaction = self.db.transaction()?;
        if sql::SET_PINNED.execute(&transaction, params![id, pinned])? == 0 {
            return Err(Error::InvalidInput("history item no longer exists"));
        }
        if !pinned {
            limits.enforce(&transaction)?;
        }
        transaction.commit()?;
        Ok(())
    }

    /// A nonempty name also pins the entry; an empty name restores the captured title.
    pub fn rename(&mut self, id: i64, name: &str) -> Result<()> {
        self.require_finished_capture()?;
        let name = name.trim();
        if name.chars().take(161).count() > 160 {
            return Err(Error::LimitExceeded(
                "snippet names are limited to 160 characters",
            ));
        }
        if name.chars().any(char::is_control) {
            return Err(Error::InvalidInput(
                "snippet names must be a single line without control characters",
            ));
        }
        let custom_title = if name.is_empty() { None } else { Some(name) };
        let transaction = self.db.transaction()?;
        if sql::RENAME.execute(&transaction, params![id, custom_title])? == 0 {
            return Err(Error::InvalidInput("history item no longer exists"));
        }
        sql::DELETE_NAME.execute(&transaction, [id])?;
        sql::INDEX_NAME.execute(&transaction, [id])?;
        transaction.commit()?;
        Ok(())
    }

    pub(super) fn require_finished_capture(&self) -> Result<()> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture in progress"));
        }
        Ok(())
    }

    /// Lists each pasteboard item and format identifier without loading its bytes.
    pub fn representations(&self, id: i64) -> Result<Vec<Representation>> {
        sql::REPRESENTATIONS.all(&self.db, [id], |row| {
            Ok(Representation {
                item: row.get("item")?,
                kind: row.get("kind")?,
            })
        })
    }
}

fn entry_from_row(row: &Row<'_>) -> rusqlite::Result<Entry> {
    Ok(Entry {
        id: row.get("id")?,
        title: row.get("title")?,
        kind: row.get("kind")?,
        raw_bytes: row.get("raw_bytes")?,
        stored_bytes: row.get("stored_bytes")?,
        has_thumbnail: row.get("has_thumbnail")?,
        pinned: row.get("pinned")?,
        custom_title: row.get("custom_title")?,
    })
}

fn literal_prefix_query(query: &str) -> Vec<String> {
    query
        .split(|character: char| !character.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(|word| format!("\"{word}\"*"))
        .collect()
}
