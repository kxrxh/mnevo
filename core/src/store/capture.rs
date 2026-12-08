use super::{Pending, Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Result, MAX_REPRESENTATION};
use rusqlite::{blob::ZeroBlob, params, ToSql, MAIN_DB};
use sha2::{Digest, Sha256};
use std::io::Write;

const MAX_CAPTURE: usize = 128 * 1024 * 1024;

impl Store {
    pub fn begin(&mut self, title: &str, kind: &str) -> Result<()> {
        if self.pending.is_some() {
            return Err("capture already in progress".into());
        }
        let title: String = title.chars().take(160).collect();
        self.db.execute_batch("SAVEPOINT capture")?;
        if let Err(error) = self.db.execute(
            "INSERT INTO clips(title,kind) VALUES(?1,?2)",
            params![title, kind],
        ) {
            self.db
                .execute_batch("ROLLBACK TO capture; RELEASE capture")?;
            return Err(error.into());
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
        let pending = self.pending.as_mut().ok_or("no capture in progress")?;
        if item >= 256
            || kind.len() > 256
            || data.len() > MAX_REPRESENTATION
            || pending.bytes + data.len() > MAX_CAPTURE
        {
            return Err("clipboard item exceeds capture limit (64 MiB per format, 128 MiB total, 256 items)".into());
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
        self.db.execute(
            "INSERT INTO reps(clip_id,item,kind,codec,raw_size,data) VALUES(?1,?2,?3,?4,?5,?6)",
            params![pending.id, item, kind, codec, data.len() as i64, payload],
        )?;
        let rep_id = self.db.last_insert_rowid();
        if incremental {
            let mut blob = self.db.blob_open(MAIN_DB, "reps", "data", rep_id, false)?;
            let written = blob.write_all(stored);
            let closed = blob.close();
            written?;
            closed?;
        }
        drop(compressed);
        let body = if kind == "public.utf8-plain-text" {
            std::str::from_utf8(data).unwrap_or("")
        } else {
            ""
        };
        self.db.execute(
            "INSERT INTO search(rowid,title,body) VALUES(?1,?2,?3)",
            params![rep_id, pending.title, body],
        )?;
        self.db.execute(
            "UPDATE clips SET raw_bytes=raw_bytes+?1, stored_bytes=stored_bytes+?2 WHERE id=?3",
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
        let pending = self.pending.as_ref().ok_or("no capture in progress")?;
        if pending.count == 0 {
            return Err("no supported clipboard formats".into());
        }
        let id = pending.id;
        let digest = pending.hash.clone().finalize();
        self.db
            .execute("DELETE FROM clips WHERE digest=?1", [digest.as_slice()])?;
        self.db.execute(
            "UPDATE clips SET digest=?1 WHERE id=?2",
            params![digest.as_slice(), id],
        )?;
        self.db.execute_batch("RELEASE capture")?;
        self.pending = None;
        Ok(id)
    }

    pub fn abort(&mut self) -> Result<()> {
        if self.pending.is_some() {
            self.db
                .execute_batch("ROLLBACK TO capture; RELEASE capture")?;
            self.pending = None;
        }
        Ok(())
    }
}
