use super::Store;
use crate::{Entry, Page, Representation, Result};
use rusqlite::params;

const PAGE_SIZE: usize = 50;

impl Store {
    pub fn list(&self, query: &str, before: i64) -> Result<Vec<Entry>> {
        self.list_limited(query, before, PAGE_SIZE)
    }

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
            return Err("search is limited to 1024 bytes".into());
        }
        let base = "SELECT id,title,kind,raw_bytes,stored_bytes,EXISTS(SELECT 1 FROM thumbnails WHERE clip_id=clips.id) FROM clips WHERE id < ?1";
        let sql = if query.is_empty() {
            format!("{base} ORDER BY id DESC LIMIT {limit}")
        } else {
            format!("{base} AND id IN (SELECT clip_id FROM reps WHERE id IN (SELECT rowid FROM search WHERE search MATCH ?2)) ORDER BY id DESC LIMIT {limit}")
        };
        let mut statement = self.db.prepare(&sql)?;
        let map = |row: &rusqlite::Row<'_>| {
            Ok(Entry {
                id: row.get(0)?,
                title: row.get(1)?,
                kind: row.get(2)?,
                raw_bytes: row.get(3)?,
                stored_bytes: row.get(4)?,
                has_thumbnail: row.get(5)?,
            })
        };
        if query.is_empty() {
            Ok(statement
                .query_map([before], map)?
                .collect::<rusqlite::Result<_>>()?)
        } else {
            let literal = query
                .split(|c: char| !c.is_alphanumeric())
                .filter(|word| !word.is_empty())
                .map(|word| format!("\"{word}\"*"))
                .collect::<Vec<_>>()
                .join(" AND ");
            if literal.is_empty() {
                return Ok(Vec::new());
            }
            Ok(statement
                .query_map(params![before, literal], map)?
                .collect::<rusqlite::Result<_>>()?)
        }
    }

    pub fn representations(&self, id: i64) -> Result<Vec<Representation>> {
        let mut statement = self
            .db
            .prepare("SELECT item,kind FROM reps WHERE clip_id=?1 ORDER BY item,kind")?;
        let rows = statement
            .query_map([id], |row| {
                Ok(Representation {
                    item: row.get(0)?,
                    kind: row.get(1)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(rows)
    }
}
