use super::{Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Result, MAX_REPRESENTATION};
use rusqlite::{params, MAIN_DB};
use std::io::Read;

impl Store {
    pub fn read(&self, id: i64, item: u32, kind: &str) -> Result<Vec<u8>> {
        if kind == "local.clipkeep.preview" {
            return self.preview(id);
        }
        if kind == "local.clipkeep.thumbnail" {
            return self.thumbnail(id);
        }
        let mut statement = self.db.prepare(
            "SELECT id,codec,raw_size,CASE WHEN typeof(data)='blob' THEN length(data) ELSE -1 END FROM reps WHERE clip_id=?1 AND item=?2 AND kind=?3",
        )?;
        let mut rows = statement.query(params![id, item, kind])?;
        let row = rows.next()?.ok_or(rusqlite::Error::QueryReturnedNoRows)?;
        let rep_id: i64 = row.get(0)?;
        let codec: i32 = row.get(1)?;
        let size: i64 = row.get(2)?;
        let stored_size: i64 = row.get(3)?;
        if size < 0 || size > MAX_REPRESENTATION as i64 {
            return Err("stored item exceeds size limit".into());
        }
        if stored_size < 0 {
            return Err("stored payload is not binary".into());
        }
        if stored_size > MAX_REPRESENTATION as i64 {
            return Err("stored payload exceeds size limit".into());
        }
        if codec != 0 && codec != 1 {
            return Err("unknown compression format".into());
        }
        if codec == 0 && size != stored_size {
            return Err("stored payload size mismatch".into());
        }
        if size as usize >= INCREMENTAL_BLOB_THRESHOLD
            || stored_size as usize >= INCREMENTAL_BLOB_THRESHOLD
        {
            // Opening the blob before releasing the metadata statement keeps one SQLite snapshot.
            let mut blob = self.db.blob_open(MAIN_DB, "reps", "data", rep_id, true)?;
            drop(rows);
            drop(statement);
            let mut bytes = vec![0; size as usize];
            let decoded: Result<()> = (|| {
                if codec == 0 {
                    blob.read_exact(&mut bytes)?;
                } else {
                    let mut decoder = zstd::stream::read::Decoder::new(&mut blob)?;
                    decoder.window_log_max(MAX_REPRESENTATION.ilog2())?;
                    decoder.read_exact(&mut bytes)?;
                    if decoder.read(&mut [0; 1])? != 0 {
                        return Err("stored payload size mismatch".into());
                    }
                }
                Ok(())
            })();
            let closed = blob.close();
            decoded?;
            closed?;
            return Ok(bytes);
        }
        let bytes: Vec<u8> =
            self.db
                .query_row("SELECT data FROM reps WHERE id=?1", [rep_id], |row| {
                    row.get(0)
                })?;
        let bytes = if codec == 1 {
            zstd::bulk::decompress(&bytes, size as usize)?
        } else {
            bytes
        };
        if bytes.len() as i64 != size {
            return Err("stored payload size mismatch".into());
        }
        Ok(bytes)
    }
}
