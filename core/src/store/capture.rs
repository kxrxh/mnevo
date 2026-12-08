use super::{sql, Pending, Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Error, Result, MAX_REPRESENTATION};
use rusqlite::{blob::ZeroBlob, params, ToSql, MAIN_DB};
use sha2::{Digest, Sha256};
use std::io::Write;

const MAX_CAPTURE: usize = 128 * 1024 * 1024;

impl Store {
    pub fn begin(&mut self, title: &str, kind: &str) -> Result<()> {
        if self.pending.is_some() {
            return Err(Error::InvalidState("capture already in progress"));
        }
        let title: String = title.chars().take(160).collect();
        sql::BEGIN_CAPTURE.run(&self.db)?;
        if let Err(error) = sql::INSERT_CLIP.execute(&self.db, params![title, kind]) {
            sql::ABORT_CAPTURE.run(&self.db)?;
            return Err(error);
        }
        self.pending = Some(Pending {
            id: self.db.last_insert_rowid(),
            hash: Sha256::new(),
            bytes: 0,
            count: 0,
            title,
        });
        Ok(())
    }

    pub fn add(&mut self, item: u32, kind: &str, data: &[u8]) -> Result<()> {
        let pending = self
            .pending
            .as_mut()
            .ok_or(Error::InvalidState("no capture in progress"))?;
        if item >= 256
            || kind.len() > 256
            || data.len() > MAX_REPRESENTATION
            || pending.bytes + data.len() > MAX_CAPTURE
        {
            return Err(Error::LimitExceeded("clipboard item exceeds capture limit (64 MiB per format, 128 MiB total, 256 items)"));
        }
        let compressed = if matches!(
            kind,
            "public.png" | "public.jpeg" | "public.heic" | "com.compuserve.gif"
        ) || data.len() < 256
        {
            None
        } else {
            // Release rejected output before SQLite needs buffers for the raw payload.
            Some(zstd::bulk::compress(data, 1)?).filter(|bytes| bytes.len() + 32 < data.len())
        };
        let (codec, stored) = match compressed.as_deref() {
            Some(bytes) => (1, bytes),
            None => (0, data),
        };
        let stored_size = stored.len() as i64;
        let incremental = stored.len() >= INCREMENTAL_BLOB_THRESHOLD;
        let zero = ZeroBlob(stored.len() as u64);
        let payload: &dyn ToSql = if incremental { &zero } else { &stored };
        sql::INSERT_REP.execute(
            &self.db,
            params![pending.id, item, kind, codec, data.len() as i64, payload],
        )?;
        let rep_id = self.db.last_insert_rowid();
        if incremental {
            let mut blob = self
                .db
                .blob_open(MAIN_DB, "reps", "data", rep_id, false)
                .map_err(|error| Error::database("write clipboard payload", error))?;
            let written = blob.write_all(stored);
            let closed = blob.close();
            written?;
            closed.map_err(|error| Error::database("write clipboard payload", error))?;
        }
        drop(compressed);
        let body = if kind == "public.utf8-plain-text" {
            std::str::from_utf8(data).unwrap_or("")
        } else {
            ""
        };
        sql::INDEX_REP.execute(&self.db, params![rep_id, pending.title, body])?;
        sql::UPDATE_CLIP_SIZE.execute(
            &self.db,
            params![data.len() as i64, stored_size, pending.id],
        )?;
        pending.hash.update(item.to_le_bytes());
        pending.hash.update((kind.len() as u64).to_le_bytes());
        pending.hash.update(kind.as_bytes());
        pending.hash.update((data.len() as u64).to_le_bytes());
        pending.hash.update(data);
        pending.bytes += data.len();
        pending.count += 1;
        Ok(())
    }

    pub fn commit(&mut self) -> Result<i64> {
        let pending = self
            .pending
            .as_ref()
            .ok_or(Error::InvalidState("no capture in progress"))?;
        if pending.count == 0 {
            return Err(Error::InvalidState("no supported clipboard formats"));
        }
        let id = pending.id;
        let digest = pending.hash.clone().finalize();
        sql::DELETE_DUPLICATE.execute(&self.db, [digest.as_slice()])?;
        sql::SET_DIGEST.execute(&self.db, params![digest.as_slice(), id])?;
        sql::COMMIT_CAPTURE.run(&self.db)?;
        self.pending = None;
        Ok(id)
    }

    pub fn abort(&mut self) -> Result<()> {
        if self.pending.is_some() {
            sql::ABORT_CAPTURE.run(&self.db)?;
            self.pending = None;
        }
        Ok(())
    }
}
