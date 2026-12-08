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

        let search_expression = literal_prefix_query(query);
        if search_expression.is_empty() {
            return Ok(Vec::new());
        }
        sql::SEARCH.all(
            &self.db,
            params![before_pinned, before_id, search_expression, limit as i64],
            entry_from_row,
        )
    }

    /// Pins protect history from routine clearing and retention limits.
    pub fn set_pinned(&mut self, id: i64, pinned: bool) -> Result<()> {
        self.require_finished_capture()?;
        if sql::SET_PINNED.execute(&self.db, params![id, pinned])? == 0 {
            return Err(Error::InvalidInput("history item no longer exists"));
        }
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

    fn require_finished_capture(&self) -> Result<()> {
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

fn literal_prefix_query(query: &str) -> String {
    query
        .split(|character: char| !character.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(|word| format!("\"{word}\"*"))
        .collect::<Vec<_>>()
        .join(" AND ")
}
