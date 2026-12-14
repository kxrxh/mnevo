//! Deletion, retention and disk-space reclamation run on the same queue as captures.

use super::{sql, Store};
use crate::{Error, Result};

#[derive(Clone, Copy, Default, serde::Deserialize)]
pub(crate) struct Limits {
    pub items: i64,
    pub bytes: i64,
    pub days: i64,
}

impl Limits {
    pub fn validate(self) -> Result<()> {
        if self.items < 0 || self.bytes < 0 || !(0..=1_000_000).contains(&self.days) {
            return Err(Error::InvalidInput("invalid history limits"));
        }
        Ok(())
    }

    /// The caller owns the transaction, including capture and unpin changes.
    pub fn enforce(self, db: &rusqlite::Connection) -> Result<usize> {
        self.validate()?;
        let mut removed = 0;
        if self.days > 0 {
            removed += sql::EXPIRED.execute(db, [self.days])?;
        }
        if self.bytes > 0 {
            removed += sql::OVERSIZED.execute(db, [self.bytes])?;
        }
        if self.items > 0 {
            removed += sql::PRUNE.execute(db, [self.items - 1])?;
        }
        if self.bytes > 0 {
            let used: i64 = sql::USAGE.one(db, [], |row| row.get(0))?;
            if used > self.bytes {
                removed += sql::PRUNE_BYTES.execute(db, [used - self.bytes])?;
            }
        }
        Ok(removed)
    }
}

impl Store {
    pub(crate) fn plan_limits(&self, limits: Limits) -> Result<i64> {
        self.require_finished_capture()?;
        limits.validate()?;
        if limits.bytes == 0 && limits.days == 0 {
            return self.prune_plan(limits.items);
        }
        sql::PLAN_LIMITS.one(&self.db, [limits.items, limits.bytes, limits.days], |row| {
            row.get(0)
        })
    }

    pub(crate) fn apply_limits(&mut self, limits: Limits) -> Result<usize> {
        self.require_finished_capture()?;
        let tx = self.db.transaction()?;
        let count = limits.enforce(&tx)?;
        tx.commit()?;
        Ok(count)
    }

    // Entry removal

    pub fn delete(&mut self, id: i64) -> Result<()> {
        self.require_finished_capture()?;
        sql::DELETE_CLIP.execute(&self.db, [id])?;
        Ok(())
    }

    pub fn clear(&mut self) -> Result<()> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture in progress"));
        }

        let transaction = self.db.transaction()?;
        sql::CLEAR.execute(&transaction, [])?;
        sql::OPTIMIZE.run(&transaction)?;
        transaction.commit()?;
        Ok(())
    }

    // Storage reporting and flushing

    pub fn stats(&self) -> Result<serde_json::Value> {
        let (entry_count, raw_bytes, stored_bytes): (i64, i64, i64) =
            sql::STATS.one(&self.db, [], |row| {
                Ok((row.get(0)?, row.get(1)?, row.get(2)?))
            })?;
        Ok(serde_json::json!({
            "count": entry_count,
            "raw_bytes": raw_bytes,
            "stored_bytes": stored_bytes,
            "unpinned_bytes": sql::USAGE.one(&self.db, [], |row| row.get::<_, i64>(0))?,
        }))
    }

    /// Flushes WAL content if another client has enabled it; rollback journals need no checkpoint.
    pub fn checkpoint(&self) -> Result<()> {
        let busy: i32 = sql::CHECKPOINT.one(&self.db, [], |row| row.get(0))?;
        if busy != 0 {
            return Err(Error::DatabaseBusy);
        }
        Ok(())
    }

    // Retention limits

    /// Counts unpinned entries beyond the limit; zero means unlimited.
    pub fn prune_plan(&self, max_items: i64) -> Result<i64> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture in progress"));
        }
        if max_items < 0 {
            return Err(Error::InvalidInput("history limit must not be negative"));
        }
        if max_items == 0 {
            return Ok(0);
        }

        let count: i64 = sql::COUNT.one(&self.db, [], |row| row.get(0))?;
        Ok((count - max_items).max(0))
    }

    /// Keeps pins plus the newest `max_items` unpinned entries; zero means unlimited.
    pub fn prune(&mut self, max_items: i64) -> Result<usize> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture in progress"));
        }
        if max_items < 0 {
            return Err(Error::InvalidInput("history limit must not be negative"));
        }
        if max_items == 0 {
            return Ok(0);
        }
        sql::PRUNE.execute(&self.db, [max_items - 1])
    }

    // Physical disk-space reclamation

    /// Reclaims unused database and journal space without changing history.
    pub fn compact(&mut self) -> Result<()> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture in progress"));
        }

        self.checkpoint()?;
        sql::OPTIMIZE.run(&self.db)?;
        sql::COMPACT.run(&self.db)?;
        self.checkpoint()
    }
}
