//! Captures use a savepoint: begin, add original formats and display assets, then commit or abort.

use super::{index::index_text, sql, PendingCapture, Store, INCREMENTAL_BLOB_THRESHOLD};
use crate::{Error, Result, MAX_REPRESENTATION};
use rusqlite::{blob::ZeroBlob, params, Connection, ToSql, MAIN_DB};
use sha2::{Digest, Sha256};
use std::io::{self, Read, Write};

const MAX_CAPTURE: usize = 128 * 1024 * 1024;

impl Store {
    /// Starts a capture that remains invisible to other connections until committed.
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

        self.pending = Some(PendingCapture {
            id: self.db.last_insert_rowid(),
            digest: Sha256::new(),
            raw_bytes: 0,
            representation_count: 0,
            title,
        });
        Ok(())
    }

    /// Stores one original pasteboard format without changing its bytes.
    pub fn add(&mut self, item: u32, kind: &str, data: &[u8]) -> Result<()> {
        let pending = self
            .pending
            .as_mut()
            .ok_or(Error::InvalidState("no capture in progress"))?;
        if item >= 256
            || kind.len() > 256
            || data.len() > MAX_REPRESENTATION
            || pending.raw_bytes + data.len() > MAX_CAPTURE
        {
            return Err(Error::LimitExceeded("clipboard item exceeds capture limit (64 MiB per format, 128 MiB total, 256 items)"));
        }

        let compressed = compress_if_useful(kind, data)?;
        let (codec, stored_bytes) = match compressed.as_deref() {
            Some(bytes) => (1, bytes),
            None => (0, data),
        };
        let stored_size = stored_bytes.len() as i64;

        // Reserve large payloads in SQLite, then stream into them without another bound-data copy.
        let use_blob = stored_bytes.len() >= INCREMENTAL_BLOB_THRESHOLD;
        let empty_blob = ZeroBlob(stored_bytes.len() as u64);
        let payload: &dyn ToSql = if use_blob { &empty_blob } else { &stored_bytes };
        sql::INSERT_REP.execute(
            &self.db,
            params![pending.id, item, kind, codec, data.len() as i64, payload],
        )?;
        let representation_id = self.db.last_insert_rowid();
        if use_blob {
            write_blob(&self.db, representation_id, stored_bytes)?;
        }
        drop(compressed);

        if pending.representation_count == 0
            || matches!(kind, "public.utf8-plain-text" | "public.file-url")
        {
            index_text(&self.db, pending.id, &pending.title, kind, data)?;
        }
        sql::UPDATE_CLIP_SIZE.execute(
            &self.db,
            params![data.len() as i64, stored_size, pending.id],
        )?;

        pending.record_representation(item, kind, data);
        Ok(())
    }

    /// Publishes the capture, replacing any older capture with identical original formats.
    pub fn commit(&mut self) -> Result<i64> {
        self.commit_with_limit(0)
    }

    /// Commits the capture and retention together; zero keeps all unpinned history.
    pub fn commit_with_limit(&mut self, max_items: i64) -> Result<i64> {
        self.commit_with_limits(super::Limits {
            items: max_items,
            ..Default::default()
        })
    }

    pub(crate) fn commit_with_limits(&mut self, limits: super::Limits) -> Result<i64> {
        limits.validate()?;
        let pending = self
            .pending
            .as_ref()
            .ok_or(Error::InvalidState("no capture in progress"))?;
        if pending.representation_count == 0 {
            return Err(Error::InvalidState("no supported clipboard formats"));
        }

        let id = pending.id;
        let digest = pending.digest.clone().finalize();
        sql::COPY_SNIPPET.execute(&self.db, params![digest.as_slice(), id])?;
        sql::INDEX_NAME.execute(&self.db, [id])?;
        sql::DELETE_DUPLICATE.execute(&self.db, [digest.as_slice()])?;
        if sql::SET_DIGEST.execute(&self.db, params![digest.as_slice(), id])? != 1 {
            return Err(Error::InvalidState("pending capture disappeared"));
        }
        if limits.bytes > 0
            && sql::OVER_BUDGET.one(&self.db, [id, limits.bytes], |row| row.get::<_, bool>(0))?
        {
            return Err(Error::LimitExceeded("item exceeds the history size limit"));
        }
        limits.enforce(&self.db)?;
        sql::COMMIT_CAPTURE.run(&self.db)?;

        self.pending = None;
        Ok(id)
    }

    /// Discards an unfinished capture without affecting earlier history.
    pub fn abort(&mut self) -> Result<()> {
        if self.pending.is_some() {
            // SQLite can already have rolled back after an I/O or transaction error.
            if !self.db.is_autocommit() {
                sql::ABORT_CAPTURE.run(&self.db)?;
            }
            self.pending = None;
        }
        Ok(())
    }
}

impl PendingCapture {
    fn record_representation(&mut self, item: u32, kind: &str, data: &[u8]) {
        // Include item and format boundaries as well as the original payload bytes.
        self.digest.update(item.to_le_bytes());
        self.digest.update((kind.len() as u64).to_le_bytes());
        self.digest.update(kind.as_bytes());
        self.digest.update((data.len() as u64).to_le_bytes());
        self.digest.update(data);

        self.raw_bytes += data.len();
        self.representation_count += 1;
    }
}

fn compress_if_useful(kind: &str, data: &[u8]) -> Result<Option<Vec<u8>>> {
    if matches!(
        kind,
        "public.png" | "public.jpeg" | "public.heic" | "com.compuserve.gif"
    ) || data.len() < 256
    {
        return Ok(None);
    }

    // Keep speculative output bounded; large useful output is encoded again at its known size.
    let mut encoder = zstd::stream::read::Encoder::new(data, 1)?;
    let mut compressed = Vec::new();
    encoder
        .by_ref()
        .take(1024 * 1024)
        .read_to_end(&mut compressed)?;
    let remaining = io::copy(&mut encoder, &mut io::sink())? as usize;
    drop(encoder);
    let size = compressed.len() + remaining;
    if size + 32 >= data.len() {
        return Ok(None);
    }
    if remaining > 0 {
        compressed.clear();
        compressed.reserve_exact(size);
        io::copy(
            &mut zstd::stream::read::Encoder::new(data, 1)?,
            &mut compressed,
        )?;
    }
    Ok(Some(compressed))
}

fn write_blob(connection: &Connection, representation_id: i64, bytes: &[u8]) -> Result<()> {
    let mut blob = connection
        .blob_open(MAIN_DB, "reps", "data", representation_id, false)
        .map_err(|error| Error::database("write clipboard payload", error))?;
    let written = blob.write_all(bytes);
    let closed = blob.close();

    written?;
    closed.map_err(|error| Error::database("write clipboard payload", error))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::compress_if_useful;

    #[test]
    fn small_compressed_output_does_not_retain_an_input_sized_allocation() {
        let bytes = vec![b'a'; 8 * 1024 * 1024];
        let compressed = compress_if_useful("public.rtf", &bytes).unwrap().unwrap();

        assert!(compressed.capacity() <= 1024 * 1024);
        assert_eq!(
            zstd::bulk::decompress(&compressed, bytes.len()).unwrap(),
            bytes
        );
    }
}
