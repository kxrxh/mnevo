use super::Store;
use crate::{Result, MAX_REPRESENTATION};
use rusqlite::{params, Connection};
use std::path::Path;

impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        let mut db = Connection::open(path)?;
        db.busy_timeout(std::time::Duration::from_secs(2))?;
        db.execute_batch(include_str!("schema.sql"))?;
        let columns = {
            let mut statement = db.prepare("PRAGMA table_info(previews)")?;
            let names = statement
                .query_map([], |row| row.get::<_, String>(1))?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            names
        };
        if !columns.iter().any(|name| name == "codec") {
            db.execute(
                "ALTER TABLE previews ADD COLUMN codec INTEGER NOT NULL DEFAULT 0",
                [],
            )?;
        }
        let schema: String = db.query_row(
            "SELECT sql FROM sqlite_master WHERE name='search'",
            [],
            |row| row.get(0),
        )?;
        if !schema.to_lowercase().contains("detail=none") {
            Self::compact_search_index(&mut db)?;
        }
        Ok(Self { db, pending: None })
    }

    fn compact_search_index(db: &mut Connection) -> Result<()> {
        let transaction = db.transaction()?;
        transaction.execute_batch("DROP TRIGGER IF EXISTS delete_search; DROP TABLE search;
            CREATE VIRTUAL TABLE search USING fts5(title,body,content='',contentless_delete=1,detail=none);
            CREATE TRIGGER delete_search BEFORE DELETE ON reps BEGIN DELETE FROM search WHERE rowid=old.id; END;")?;
        {
            let mut statement = transaction.prepare(
                "SELECT r.id,c.title,r.kind,r.codec,r.raw_size,
                        CASE WHEN r.kind='public.utf8-plain-text' THEN r.data ELSE X'' END
                 FROM reps r JOIN clips c ON c.id=r.clip_id",
            )?;
            let mut rows = statement.query([])?;
            while let Some(row) = rows.next()? {
                let id: i64 = row.get(0)?;
                let title: String = row.get(1)?;
                let kind: String = row.get(2)?;
                let codec: i32 = row.get(3)?;
                let size: i64 = row.get(4)?;
                let mut bytes: Vec<u8> = row.get(5)?;
                if kind == "public.utf8-plain-text" {
                    if size < 0 || size > MAX_REPRESENTATION as i64 {
                        return Err("stored text exceeds reindex limit".into());
                    }
                    if codec == 1 {
                        bytes = zstd::bulk::decompress(&bytes, size as usize)?;
                    }
                }
                let text = std::str::from_utf8(&bytes).unwrap_or("");
                transaction.execute(
                    "INSERT INTO search(rowid,title,body) VALUES(?1,?2,?3)",
                    params![id, title, text],
                )?;
            }
        }
        transaction.commit()?;
        Ok(())
    }
}
