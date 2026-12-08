//! Original formats are validated before allocation; large formats use SQLite's incremental BLOB API.

use super::{sql, Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Error, Result, MAX_REPRESENTATION};
use rusqlite::{blob::Blob, params, MAIN_DB};
use std::io::Read;

impl Store {
    /// Reads one original format, or a separately stored thumbnail/preview identifier.
    pub fn read(&self, id: i64, item: u32, kind: &str) -> Result<Vec<u8>> {
        if kind == "local.clipkeep.preview" {
            return self.preview(id);
        }
        if kind == "local.clipkeep.thumbnail" {
            return self.thumbnail(id);
        }

        let metadata_query = &sql::PAYLOAD_METADATA;
        let read_error = |source| metadata_query.error(source);
        let mut statement = metadata_query.prepare(&self.db)?;
        let mut rows = statement
            .query(params![id, item, kind])
            .map_err(read_error)?;
        let row = rows
            .next()
            .map_err(read_error)?
            .ok_or_else(|| metadata_query.error(rusqlite::Error::QueryReturnedNoRows))?;
        let representation_id: i64 = row.get("id").map_err(read_error)?;
        let codec: i32 = row.get("codec").map_err(read_error)?;
        let raw_size: i64 = row.get("raw_size").map_err(read_error)?;
        let stored_size: i64 = row.get("stored_size").map_err(read_error)?;
        validate_payload_metadata(codec, raw_size, stored_size)?;

        if raw_size as usize >= INCREMENTAL_BLOB_THRESHOLD
            || stored_size as usize >= INCREMENTAL_BLOB_THRESHOLD
        {
            // Opening the blob before releasing the metadata statement keeps one SQLite snapshot.
            let mut blob = self
                .db
                .blob_open(MAIN_DB, "reps", "data", representation_id, true)
                .map_err(|source| Error::database("read clipboard payload", source))?;
            drop(rows);
            drop(statement);

            let mut bytes = vec![0; raw_size as usize];
            let decoded = read_blob_into(&mut blob, codec, &mut bytes);
            let closed = blob.close();
            decoded?;
            closed.map_err(|source| Error::database("read clipboard payload", source))?;
            return Ok(bytes);
        }

        let stored_bytes: Vec<u8> =
            sql::READ_PAYLOAD.one(&self.db, [representation_id], |row| row.get(0))?;
        let decoded_bytes = if codec == 1 {
            zstd::bulk::decompress(&stored_bytes, raw_size as usize)?
        } else {
            stored_bytes
        };
        if decoded_bytes.len() as i64 != raw_size {
            return Err(Error::InvalidData("stored payload size mismatch"));
        }
        Ok(decoded_bytes)
    }
}

fn validate_payload_metadata(codec: i32, raw_size: i64, stored_size: i64) -> Result<()> {
    if raw_size < 0 || raw_size > MAX_REPRESENTATION as i64 {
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
    if codec == 0 && raw_size != stored_size {
        return Err(Error::InvalidData("stored payload size mismatch"));
    }
    Ok(())
}

fn read_blob_into(blob: &mut Blob<'_>, codec: i32, bytes: &mut [u8]) -> Result<()> {
    if codec == 0 {
        blob.read_exact(bytes)?;
    } else {
        let mut decoder = zstd::stream::read::Decoder::new(blob)?;
        decoder.window_log_max(MAX_REPRESENTATION.ilog2())?;
        decoder.read_exact(bytes)?;
        if decoder.read(&mut [0; 1])? != 0 {
            return Err(Error::InvalidData("stored payload size mismatch"));
        }
    }
    Ok(())
}
