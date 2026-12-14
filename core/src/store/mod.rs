//! One storage-queue-owned connection, with capture transactions kept separate from history reads.

use rusqlite::Connection;
use sha2::Sha256;

mod capture;
mod history;
mod index;
mod maintenance;
pub(crate) use maintenance::Limits;
mod payload;
mod previews;
mod schema;
mod sql;

const INCREMENTAL_BLOB_THRESHOLD: usize = 1024 * 1024;

struct PendingCapture {
    id: i64,
    digest: Sha256,
    raw_bytes: usize,
    representation_count: usize,
    title: String,
}

/// A SQLite connection and its optional in-progress capture.
/// Keep all access to an instance on the same storage queue.
pub struct Store {
    db: Connection,
    pending: Option<PendingCapture>,
}

#[cfg(test)]
mod tests;
