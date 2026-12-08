use super::Store;
use crate::Result;

impl Store {
    pub fn delete(&mut self, id: i64) -> Result<()> {
        self.db.execute("DELETE FROM clips WHERE id=?1", [id])?;
        Ok(())
    }

    pub fn clear(&mut self) -> Result<()> {
        if self.pending.is_some() {
            return Err("capture in progress".into());
        }
        let transaction = self.db.transaction()?;
        transaction.execute("DELETE FROM clips", [])?;
        transaction.commit()?;
        Ok(())
    }

    pub fn stats(&self) -> Result<serde_json::Value> {
        let (count, raw, stored): (i64, i64, i64) = self.db.query_row(
            "SELECT COUNT(*),COALESCE(SUM(raw_bytes),0),COALESCE(SUM(stored_bytes),0) FROM clips",
            [],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
        )?;
        Ok(serde_json::json!({"count":count,"raw_bytes":raw,"stored_bytes":stored}))
    }

    pub fn checkpoint(&self) -> Result<()> {
        let busy: i32 = self
            .db
            .query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |row| row.get(0))?;
        if busy != 0 {
            return Err("database is in use; try again after other readers close".into());
        }
        Ok(())
    }

    /// Counts older entries beyond the limit; zero means unlimited.
    pub fn prune_plan(&self, max_items: i64) -> Result<i64> {
        if self.pending.is_some() {
            return Err("capture in progress".into());
        }
        if max_items < 0 {
            return Err("history limit must not be negative".into());
        }
        if max_items == 0 {
            return Ok(0);
        }
        let count: i64 = self
            .db
            .query_row("SELECT COUNT(*) FROM clips", [], |row| row.get(0))?;
        Ok((count - max_items).max(0))
    }

    /// Removes entries beyond the newest `max_items`; zero means unlimited.
    pub fn prune(&mut self, max_items: i64) -> Result<usize> {
        if self.pending.is_some() {
            return Err("capture in progress".into());
        }
        if max_items < 0 {
            return Err("history limit must not be negative".into());
        }
        if max_items == 0 {
            return Ok(0);
        }
        Ok(self.db.execute(
            "DELETE FROM clips WHERE id < (SELECT id FROM clips ORDER BY id DESC LIMIT 1 OFFSET ?1)",
            [max_items - 1],
        )?)
    }

    /// Reclaims unused database and journal space without changing history.
    pub fn compact(&mut self) -> Result<()> {
        if self.pending.is_some() {
            return Err("capture in progress".into());
        }
        self.checkpoint()?;
        self.db.execute_batch("VACUUM")?;
        self.checkpoint()
    }
}
