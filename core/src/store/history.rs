//! History queries return small metadata pages; payloads are loaded separately when needed.

use super::{sql, Store};
use crate::{Entry, Error, Page, Representation, Result};
use rusqlite::{params, Row};

const PAGE_SIZE: usize = 50;

impl Store {
    /// Returns up to one page, newest first; nonpositive `before` starts at the newest entry.
    pub fn list(&self, query: &str, before: i64) -> Result<Vec<Entry>> {
        self.list_limited(query, before, PAGE_SIZE)
    }

    /// Uses one lookahead row to report whether the next page exists.
    pub fn list_page(&self, query: &str, before: i64) -> Result<Page> {
        let mut entries = self.list_limited(query, before, PAGE_SIZE + 1)?;
        let has_more = entries.len() > PAGE_SIZE;
        entries.truncate(PAGE_SIZE);
        Ok(Page { entries, has_more })
    }

    fn list_limited(&self, query: &str, before: i64, limit: usize) -> Result<Vec<Entry>> {
        let before = if before <= 0 { i64::MAX } else { before };
        let query = query.trim();
        if query.len() > 1024 {
            return Err(Error::LimitExceeded("search is limited to 1024 bytes"));
        }

        if query.is_empty() {
            return sql::LIST.all(&self.db, params![before, limit as i64], entry_from_row);
        }

        let search_expression = literal_prefix_query(query);
        if search_expression.is_empty() {
            return Ok(Vec::new());
        }
        sql::SEARCH.all(
            &self.db,
            params![before, search_expression, limit as i64],
            entry_from_row,
        )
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
