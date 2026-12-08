use rusqlite::Connection;
use sha2::Sha256;

mod capture;
mod history;
mod maintenance;
mod payload;
mod previews;
mod schema;
mod sql;

const INCREMENTAL_BLOB_THRESHOLD: usize = 1024 * 1024;

struct Pending {
    id: i64,
    hash: Sha256,
    bytes: usize,
    count: usize,
    title: String,
}

/// A SQLite connection and its optional in-progress capture.
/// Keep all access to an instance on the same storage queue.
pub struct Store {
    db: Connection,
    pending: Option<Pending>,
}

#[cfg(test)]
mod tests;
