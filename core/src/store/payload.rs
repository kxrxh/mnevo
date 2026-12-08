use super::{sql, Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Error, Result, MAX_REPRESENTATION};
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
        let metadata = &sql::PAYLOAD_METADATA;
        let read_error = |source| metadata.error(source);
        let mut statement = metadata.prepare(&self.db)?;
        let mut rows = statement
            .query(params![id, item, kind])
            .map_err(read_error)?;
        let row = rows
            .next()
            .map_err(read_error)?
            .ok_or_else(|| metadata.error(rusqlite::Error::QueryReturnedNoRows))?;
        let rep_id: i64 = row.get("id").map_err(read_error)?;
        let codec: i32 = row.get("codec").map_err(read_error)?;
        let size: i64 = row.get("raw_size").map_err(read_error)?;
        let stored_size: i64 = row.get("stored_size").map_err(read_error)?;
        if size < 0 || size > MAX_REPRESENTATION as i64 {
            return Err(Error::InvalidData("stored item exceeds size limit"));
        }
        if stored_size < 0 {
            return Err(Error::InvalidData("stored payload is not binary"));
        }
        if stored_size > MAX_REPRESENTATION as i64 {
            return Err(Error::InvalidData("stored payload exceeds size limit"));
        }
        if codec != 0 && codec != 1 {
            return Err(Error::InvalidData("unknown compression format"));
        }
        if codec == 0 && size != stored_size {
            return Err(Error::InvalidData("stored payload size mismatch"));
        }
        if size as usize >= INCREMENTAL_BLOB_THRESHOLD
            || stored_size as usize >= INCREMENTAL_BLOB_THRESHOLD
        {
            // Opening the blob before releasing the metadata statement keeps one SQLite snapshot.
            let mut blob = self
                .db
                .blob_open(MAIN_DB, "reps", "data", rep_id, true)
                .map_err(|source| Error::database("read clipboard payload", source))?;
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
                        return Err(Error::InvalidData("stored payload size mismatch"));
                    }
                }
                Ok(())
            })();
            let closed = blob.close();
            decoded?;
            closed.map_err(|source| Error::database("read clipboard payload", source))?;
            return Ok(bytes);
        }
        let bytes: Vec<u8> = sql::READ_PAYLOAD.one(&self.db, [rep_id], |row| row.get(0))?;
        let bytes = if codec == 1 {
            zstd::bulk::decompress(&bytes, size as usize)?
        } else {
            bytes
        };
        if bytes.len() as i64 != size {
            return Err(Error::InvalidData("stored payload size mismatch"));
        }
        Ok(bytes)
    }
}
