//! Initializes the current schema when opening history.

use super::{sql, Store};
use crate::{Error, Result};
use rusqlite::Connection;
use std::path::Path;

impl Store {
    /// Opens local history and initializes the current schema.
    pub fn open(path: &Path) -> Result<Self> {
        let db = Connection::open(path)
            .map_err(|source| Error::database("open clipboard database", source))?;
        db.busy_timeout(std::time::Duration::from_secs(2))?;
        db.set_prepared_statement_cache_capacity(16);
        sql::SCHEMA.run(&db)?;

        let store = Self { db, pending: None };
        store.upgrade_search()?;
        Ok(store)
    }
}
