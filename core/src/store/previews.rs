//! Small display assets are stored independently from the lossless originals.

use super::{sql, Store};
use crate::{Error, Result};
use rusqlite::params;

impl Store {
    // Thumbnails used in history rows

    pub fn set_thumbnail(&mut self, bytes: &[u8]) -> Result<()> {
        let id = self
            .pending
            .as_ref()
            .ok_or(Error::InvalidState("no capture in progress"))?
            .id;

        if bytes.len() > 128 * 1024 {
            return Err(Error::LimitExceeded("thumbnail exceeds 128 KiB"));
        }

        sql::SET_THUMBNAIL.execute(&self.db, params![id, bytes])?;
        Ok(())
    }

    pub fn thumbnail(&self, id: i64) -> Result<Vec<u8>> {
        sql::THUMBNAIL.one(&self.db, [id], |row| row.get(0))
    }

    // Larger hover/keyboard previews

    pub fn set_preview(&mut self, kind: &str, detail: &str, bytes: &[u8]) -> Result<()> {
        let id = self
            .pending
            .as_ref()
            .ok_or(Error::InvalidState("no capture in progress"))?
            .id;

        if bytes.len() > 4 * 1024 * 1024 || !matches!(kind, "image" | "text") || detail.len() > 1024
        {
            return Err(Error::InvalidInput(
                "invalid preview or preview exceeds 4 MiB",
            ));
        }
        if kind == "text" && bytes.len() > 64 * 1024 {
            return Err(Error::LimitExceeded("text preview exceeds 64 KiB"));
        }

        let compressed = if kind == "text" {
            Some(zstd::bulk::compress(bytes, 1)?)
        } else {
            None
        };
        sql::SET_PREVIEW.execute(
            &self.db,
            params![
                id,
                kind,
                detail,
                compressed.as_deref().unwrap_or(bytes),
                i32::from(compressed.is_some())
            ],
        )?;
        Ok(())
    }

    pub fn preview(&self, id: i64) -> Result<Vec<u8>> {
        let (bytes, codec): (Vec<u8>, i32) =
            sql::PREVIEW.one(&self.db, [id], |row| Ok((row.get(0)?, row.get(1)?)))?;

        match codec {
            0 => Ok(bytes),
            1 => Ok(zstd::bulk::decompress(&bytes, 64 * 1024)?),
            _ => Err(Error::InvalidData("unknown preview compression format")),
        }
    }

    pub fn preview_info(&self, id: i64) -> Result<serde_json::Value> {
        let (kind, detail): (String, String) =
            sql::PREVIEW_INFO.one(&self.db, [id], |row| Ok((row.get(0)?, row.get(1)?)))?;
        Ok(serde_json::json!({"kind": kind, "detail": detail}))
    }
}
