use super::Store;
use crate::Result;
use rusqlite::params;

impl Store {
    pub fn set_thumbnail(&mut self, bytes: &[u8]) -> Result<()> {
        let id = self.pending.as_ref().ok_or("no capture in progress")?.id;
        if bytes.len() > 128 * 1024 {
            return Err("thumbnail exceeds 128 KiB".into());
        }
        self.db.execute(
            "INSERT OR REPLACE INTO thumbnails(clip_id,data) VALUES(?1,?2)",
            params![id, bytes],
        )?;
        Ok(())
    }

    pub fn thumbnail(&self, id: i64) -> Result<Vec<u8>> {
        Ok(self.db.query_row(
            "SELECT data FROM thumbnails WHERE clip_id=?1",
            [id],
            |row| row.get(0),
        )?)
    }

    pub fn set_preview(&mut self, kind: &str, detail: &str, bytes: &[u8]) -> Result<()> {
        let id = self.pending.as_ref().ok_or("no capture in progress")?.id;
        if bytes.len() > 4 * 1024 * 1024 || !matches!(kind, "image" | "text") || detail.len() > 1024
        {
            return Err("invalid preview or preview exceeds 4 MiB".into());
        }
        if kind == "text" && bytes.len() > 64 * 1024 {
            return Err("text preview exceeds 64 KiB".into());
        }
        let compressed = if kind == "text" {
            Some(zstd::bulk::compress(bytes, 1)?)
        } else {
            None
        };
        self.db.execute(
            "INSERT OR REPLACE INTO previews(clip_id,kind,detail,data,codec) VALUES(?1,?2,?3,?4,?5)",
            params![id, kind, detail, compressed.as_deref().unwrap_or(bytes), i32::from(compressed.is_some())],
        )?;
        Ok(())
    }

    pub fn preview(&self, id: i64) -> Result<Vec<u8>> {
        let (bytes, codec): (Vec<u8>, i32) = self.db.query_row(
            "SELECT data,codec FROM previews WHERE clip_id=?1",
            [id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        match codec {
            0 => Ok(bytes),
            1 => Ok(zstd::bulk::decompress(&bytes, 64 * 1024)?),
            _ => Err("unknown preview compression format".into()),
        }
    }

    pub fn preview_info(&self, id: i64) -> Result<serde_json::Value> {
        let (kind, detail): (String, String) = self.db.query_row(
            "SELECT kind,detail FROM previews WHERE clip_id=?1",
            [id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        Ok(serde_json::json!({"kind":kind,"detail":detail}))
    }
}
