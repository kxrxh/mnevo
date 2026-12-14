//! Embedded SQL files share prepared statements and retain their filenames in database errors.

use crate::{Error, Result};
use rusqlite::{CachedStatement, Connection, Params, Row};

/// A single parameterized statement, cached by the connection.
pub(super) struct Query {
    name: &'static str,
    sql: &'static str,
}

impl Query {
    pub fn error(&self, source: rusqlite::Error) -> Error {
        Error::database(self.name, source)
    }

    pub fn prepare<'db>(&self, db: &'db Connection) -> Result<CachedStatement<'db>> {
        db.prepare_cached(self.sql)
            .map_err(|error| self.error(error))
    }

    pub fn execute(&self, db: &Connection, params: impl Params) -> Result<usize> {
        self.prepare(db)?
            .execute(params)
            .map_err(|error| self.error(error))
    }

    pub fn one<T>(
        &self,
        db: &Connection,
        params: impl Params,
        map: impl FnOnce(&Row<'_>) -> rusqlite::Result<T>,
    ) -> Result<T> {
        self.prepare(db)?
            .query_row(params, map)
            .map_err(|error| self.error(error))
    }

    pub fn all<T>(
        &self,
        db: &Connection,
        params: impl Params,
        map: impl FnMut(&Row<'_>) -> rusqlite::Result<T>,
    ) -> Result<Vec<T>> {
        let mut statement = self.prepare(db)?;
        let rows = statement
            .query_map(params, map)
            .map_err(|error| self.error(error))?;
        rows.collect::<rusqlite::Result<_>>()
            .map_err(|error| self.error(error))
    }
}

/// A schema or transaction script that may contain multiple statements.
pub(super) struct Script {
    name: &'static str,
    sql: &'static str,
}

impl Script {
    pub fn run(&self, db: &Connection) -> Result<()> {
        db.execute_batch(self.sql)
            .map_err(|source| Error::database(self.name, source))
    }
}

macro_rules! query {
    ($name:ident, $path:literal) => {
        pub(super) const $name: Query = Query {
            name: concat!($path, ".sql"),
            sql: include_str!(concat!("../../sql/queries/", $path, ".sql")),
        };
    };
}

macro_rules! script {
    ($name:ident, $path:literal) => {
        pub(super) const $name: Script = Script {
            name: $path,
            sql: include_str!(concat!("../../sql/", $path)),
        };
    };
}

// Backfill the document map and file titles for pre-chunking history.
script!(UPGRADE_DOCUMENTS, "scripts/upgrade/documents.sql");
query!(UPGRADE_FILES, "upgrade/files");
query!(DELETE_FILE_INDEX, "upgrade/delete_file_index");

// History metadata

query!(LIST, "history/list");
query!(SEARCH_PAGE, "history/search_page");
query!(SEARCH_BOUNDS, "history/search_bounds");
query!(SEARCH, "history/search");
query!(REPRESENTATIONS, "history/representations");
query!(HISTORY_CURSOR, "history/cursor");
query!(SET_PINNED, "history/set_pinned");
query!(RENAME, "history/rename");
query!(DELETE_NAME, "history/delete_name");
query!(INDEX_NAME, "history/index_name");

// Original payloads

query!(PAYLOAD_METADATA, "payload/metadata");
query!(READ_PAYLOAD, "payload/read");

// Capture writes

query!(INSERT_CLIP, "capture/insert_clip");
query!(INSERT_REP, "capture/insert_rep");
query!(INSERT_DOC, "capture/insert_doc");
query!(INDEX_REP, "capture/index_rep");
query!(UPDATE_CLIP_SIZE, "capture/update_clip_size");
query!(DELETE_DUPLICATE, "capture/delete_duplicate");
query!(COPY_SNIPPET, "capture/copy_snippet");
query!(SET_DIGEST, "capture/set_digest");

// Display assets

query!(SET_THUMBNAIL, "previews/set_thumbnail");
query!(THUMBNAIL, "previews/thumbnail");
query!(SET_PREVIEW, "previews/set_preview");
query!(PREVIEW, "previews/preview");
query!(PREVIEW_INFO, "previews/preview_info");

// History maintenance

query!(DELETE_CLIP, "maintenance/delete_clip");
query!(CLEAR, "maintenance/clear");
query!(STATS, "maintenance/stats");
query!(CHECKPOINT, "maintenance/checkpoint");
query!(COUNT, "maintenance/count");
query!(PRUNE, "maintenance/prune");
query!(PLAN_LIMITS, "maintenance/plan_limits");
query!(EXPIRED, "maintenance/expired");
query!(OVERSIZED, "maintenance/oversized");
query!(USAGE, "maintenance/usage");
query!(PRUNE_BYTES, "maintenance/prune_bytes");
query!(OVER_BUDGET, "maintenance/over_budget");
script!(UPGRADE_RETENTION, "scripts/upgrade/retention.sql");

// Schema and transaction scripts

script!(SCHEMA, "schema.sql");
script!(BEGIN_CAPTURE, "scripts/capture/begin.sql");
script!(ABORT_CAPTURE, "scripts/capture/abort.sql");
script!(COMMIT_CAPTURE, "scripts/capture/commit.sql");
script!(OPTIMIZE, "scripts/maintenance/optimize.sql");
script!(COMPACT, "scripts/maintenance/vacuum.sql");
