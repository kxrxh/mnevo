//! Applies the base schema and upgrades older preview/search formats when opening history.

use super::{sql, Store};
use crate::{Error, Result, MAX_REPRESENTATION};
use rusqlite::{params, Connection};
use std::path::Path;

impl Store {
    /// Opens local history and applies compatibility migrations before exposing the store.
    pub fn open(path: &Path) -> Result<Self> {
        let mut db = Connection::open(path)
            .map_err(|source| Error::database("open clipboard database", source))?;
        db.busy_timeout(std::time::Duration::from_secs(2))?;
        db.set_prepared_statement_cache_capacity(16);
        sql::SCHEMA.run(&db)?;
        Self::upgrade_snippets(&mut db)?;

        let preview_columns =
            sql::PREVIEW_COLUMNS.all(&db, [], |row| row.get::<_, String>("name"))?;
        if !preview_columns.iter().any(|name| name == "codec") {
            sql::PREVIEW_CODEC.run(&db)?;
        }

        let search_schema: String = sql::SEARCH_SCHEMA.one(&db, [], |row| row.get(0))?;
        if !search_schema.to_lowercase().contains("detail=none") {
            Self::compact_search_index(&mut db)?;
        }

        Ok(Self { db, pending: None })
    }

    fn upgrade_snippets(db: &mut Connection) -> Result<()> {
        let transaction = db.transaction()?;
        let columns =
            sql::CLIP_COLUMNS.all(&transaction, [], |row| row.get::<_, String>("name"))?;
        if !columns.iter().any(|name| name == "pinned") {
            sql::PIN_COLUMN.run(&transaction)?;
        }
        if !columns.iter().any(|name| name == "custom_title") {
            sql::CUSTOM_TITLE_COLUMN.run(&transaction)?;
        }
        sql::PIN_ORDER.run(&transaction)?;
        transaction.commit()?;
        Ok(())
    }

    fn compact_search_index(db: &mut Connection) -> Result<()> {
        let transaction = db.transaction()?;
        sql::COMPACT_SEARCH.run(&transaction)?;
        {
            let query = &sql::REINDEX_SOURCE;
            let read_error = |source| query.error(source);
            let mut statement = query.prepare(&transaction)?;
            let mut rows = statement.query([]).map_err(read_error)?;
            while let Some(row) = rows.next().map_err(read_error)? {
                let id: i64 = row.get("id").map_err(read_error)?;
                let title: String = row.get("title").map_err(read_error)?;
                let kind: String = row.get("kind").map_err(read_error)?;
                let codec: i32 = row.get("codec").map_err(read_error)?;
                let raw_size: i64 = row.get("raw_size").map_err(read_error)?;
                let mut text_bytes: Vec<u8> = row.get("data").map_err(read_error)?;

                if kind == "public.utf8-plain-text" {
                    if raw_size < 0 || raw_size > MAX_REPRESENTATION as i64 {
                        return Err(Error::InvalidData("stored text exceeds reindex limit"));
                    }
                    if codec == 1 {
                        text_bytes = zstd::bulk::decompress(&text_bytes, raw_size as usize)?;
                    }
                }

                let text = std::str::from_utf8(&text_bytes).unwrap_or("");
                sql::INDEX_REP.execute(&transaction, params![id, title, text])?;
            }
        }

        transaction.commit()?;
        Ok(())
    }
}
