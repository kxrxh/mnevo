use rusqlite::{blob::ZeroBlob, params, Connection, ToSql, MAIN_DB};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    error::Error,
    io::{Read, Write},
    path::Path,
};

pub type Result<T> = std::result::Result<T, Box<dyn Error>>;
pub const MAX_REPRESENTATION: usize = 64 * 1024 * 1024;
const MAX_CAPTURE: usize = 128 * 1024 * 1024;
const INCREMENTAL_BLOB_THRESHOLD: usize = 1024 * 1024;
const PAGE_SIZE: usize = 50;
#[derive(Debug, Serialize)]
pub struct Entry {
    pub id: i64,
    pub title: String,
    pub kind: String,
    pub raw_bytes: i64,
    pub stored_bytes: i64,
    pub has_thumbnail: bool,
}
#[derive(Debug, Serialize)]
pub struct Page {
    pub entries: Vec<Entry>,
    pub has_more: bool,
}
#[derive(Serialize)]
pub struct Representation {
    pub item: u32,
    pub kind: String,
}
struct Pending {
    id: i64,
    hash: Sha256,
    bytes: usize,
    count: usize,
    title: String,
}
pub fn html_plain(bytes: &[u8]) -> Result<String> {
    if bytes.len() > 256 * 1024 {
        return Err("HTML text extraction is limited to 256 KiB".into());
    }
    let text = html2text::config::plain_no_decorate().string_from_read(bytes, 1000)?;
    let mut end = text.len().min(64 * 1024);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    Ok(text[..end].to_owned())
}
pub struct Store {
    db: Connection,
    pending: Option<Pending>,
}
impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        let mut db = Connection::open(path)?;
        db.busy_timeout(std::time::Duration::from_secs(2))?;
        db.execute_batch("PRAGMA foreign_keys=ON; PRAGMA journal_mode=WAL;
            PRAGMA cache_size=-2048; PRAGMA mmap_size=0; PRAGMA temp_store=FILE;
            CREATE TABLE IF NOT EXISTS clips (
                id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL,
                kind TEXT NOT NULL, digest BLOB UNIQUE, raw_bytes INTEGER NOT NULL DEFAULT 0,
                stored_bytes INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE IF NOT EXISTS reps (
                id INTEGER PRIMARY KEY, clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE,
                item INTEGER NOT NULL, kind TEXT NOT NULL, codec INTEGER NOT NULL,
                raw_size INTEGER NOT NULL, data BLOB NOT NULL, UNIQUE(clip_id,item,kind));
            CREATE TABLE IF NOT EXISTS thumbnails (
                clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE, data BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS previews (
                clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
                kind TEXT NOT NULL, detail TEXT NOT NULL, data BLOB NOT NULL, codec INTEGER NOT NULL DEFAULT 0);
            CREATE VIRTUAL TABLE IF NOT EXISTS search USING fts5(title,body,content='',contentless_delete=1,detail=none);
            CREATE TRIGGER IF NOT EXISTS delete_search BEFORE DELETE ON reps BEGIN
                DELETE FROM search WHERE rowid=old.id;
            END;")?;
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
            let mut statement=transaction.prepare("SELECT r.id,c.title,r.kind,r.codec,r.raw_size,CASE WHEN r.kind='public.utf8-plain-text' THEN r.data ELSE X'' END FROM reps r JOIN clips c ON c.id=r.clip_id")?;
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
    pub fn begin(&mut self, title: &str, kind: &str) -> Result<()> {
        if self.pending.is_some() {
            return Err("capture already in progress".into());
        }
        let title: String = title.chars().take(160).collect();
        self.db.execute_batch("SAVEPOINT capture")?;
        if let Err(e) = self.db.execute(
            "INSERT INTO clips(title,kind) VALUES(?1,?2)",
            params![title, kind],
        ) {
            self.db
                .execute_batch("ROLLBACK TO capture; RELEASE capture")?;
            return Err(e.into());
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
        let p = self.pending.as_mut().ok_or("no capture in progress")?;
        if item >= 256
            || kind.len() > 256
            || data.len() > MAX_REPRESENTATION
            || p.bytes + data.len() > MAX_CAPTURE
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
            params![p.id, item, kind, codec, data.len() as i64, payload],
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
            params![rep_id, p.title, body],
        )?;
        self.db.execute(
            "UPDATE clips SET raw_bytes=raw_bytes+?1, stored_bytes=stored_bytes+?2 WHERE id=?3",
            params![data.len() as i64, stored_size, p.id],
        )?;
        p.hash.update(item.to_le_bytes());
        p.hash.update((kind.len() as u64).to_le_bytes());
        p.hash.update(kind.as_bytes());
        p.hash.update((data.len() as u64).to_le_bytes());
        p.hash.update(data);
        p.bytes += data.len();
        p.count += 1;
        Ok(())
    }
    pub fn commit(&mut self) -> Result<i64> {
        let p = self.pending.as_ref().ok_or("no capture in progress")?;
        if p.count == 0 {
            return Err("no supported clipboard formats".into());
        }
        let id = p.id;
        let digest = p.hash.clone().finalize();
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
    pub fn list(&self, query: &str, before: i64) -> Result<Vec<Entry>> {
        self.list_limited(query, before, PAGE_SIZE)
    }
    pub fn list_page(&self, query: &str, before: i64) -> Result<Page> {
        let mut entries = self.list_limited(query, before, PAGE_SIZE + 1)?;
        let has_more = entries.len() > PAGE_SIZE;
        entries.truncate(PAGE_SIZE);
        Ok(Page { entries, has_more })
    }
    fn list_limited(&self, query: &str, before: i64, limit: usize) -> Result<Vec<Entry>> {
        let before = if before <= 0 { i64::MAX } else { before };
        let query = query.trim();
        if query.len() > 1024 {
            return Err("search is limited to 1024 bytes".into());
        }
        let base = "SELECT id,title,kind,raw_bytes,stored_bytes,EXISTS(SELECT 1 FROM thumbnails WHERE clip_id=clips.id) FROM clips WHERE id < ?1";
        let sql = if query.is_empty() {
            format!("{base} ORDER BY id DESC LIMIT {limit}")
        } else {
            format!("{base} AND id IN (SELECT clip_id FROM reps WHERE id IN (SELECT rowid FROM search WHERE search MATCH ?2)) ORDER BY id DESC LIMIT {limit}")
        };
        let mut stmt = self.db.prepare(&sql)?;
        let map = |r: &rusqlite::Row<'_>| {
            Ok(Entry {
                id: r.get(0)?,
                title: r.get(1)?,
                kind: r.get(2)?,
                raw_bytes: r.get(3)?,
                stored_bytes: r.get(4)?,
                has_thumbnail: r.get(5)?,
            })
        };
        if query.is_empty() {
            Ok(stmt
                .query_map([before], map)?
                .collect::<rusqlite::Result<_>>()?)
        } else {
            let literal = query
                .split(|c: char| !c.is_alphanumeric())
                .filter(|word| !word.is_empty())
                .map(|word| format!("\"{word}\"*"))
                .collect::<Vec<_>>()
                .join(" AND ");
            if literal.is_empty() {
                return Ok(Vec::new());
            }
            Ok(stmt
                .query_map(params![before, literal], map)?
                .collect::<rusqlite::Result<_>>()?)
        }
    }
    pub fn representations(&self, id: i64) -> Result<Vec<Representation>> {
        let mut stmt = self
            .db
            .prepare("SELECT item,kind FROM reps WHERE clip_id=?1 ORDER BY item,kind")?;
        let rows = stmt
            .query_map([id], |r| {
                Ok(Representation {
                    item: r.get(0)?,
                    kind: r.get(1)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(rows)
    }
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
    pub fn delete(&mut self, id: i64) -> Result<()> {
        self.db.execute("DELETE FROM clips WHERE id=?1", [id])?;
        Ok(())
    }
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
        Ok(self
            .db
            .query_row("SELECT data FROM thumbnails WHERE clip_id=?1", [id], |r| {
                r.get(0)
            })?)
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
            |r| Ok((r.get(0)?, r.get(1)?)),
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
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        Ok(serde_json::json!({"kind":kind,"detail":detail}))
    }
    pub fn stats(&self) -> Result<serde_json::Value> {
        let (count, raw, stored): (i64, i64, i64) = self.db.query_row(
            "SELECT COUNT(*),COALESCE(SUM(raw_bytes),0),COALESCE(SUM(stored_bytes),0) FROM clips",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )?;
        Ok(serde_json::json!({"count":count,"raw_bytes":raw,"stored_bytes":stored}))
    }
    pub fn checkpoint(&self) -> Result<()> {
        let busy: i32 = self
            .db
            .query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |r| r.get(0))?;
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
            .query_row("SELECT COUNT(*) FROM clips", [], |r| r.get(0))?;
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

mod ffi;

#[cfg(test)]
mod tests {
    use super::*;
    fn store() -> Store {
        Store::open(Path::new(":memory:")).unwrap()
    }
    fn insert(s: &mut Store, title: &str, bytes: &[u8]) -> i64 {
        s.begin(title, "Text").unwrap();
        s.add(0, "public.utf8-plain-text", bytes).unwrap();
        s.commit().unwrap()
    }
    #[test]
    fn search_matches_words_in_any_order_and_handles_url_punctuation() {
        let mut s = store();
        insert(&mut s, "Notes", b"orchard tea https://github.com/project");
        assert_eq!(s.list("tea orchard", 0).unwrap().len(), 1);
        assert_eq!(s.list("github.com/proj", 0).unwrap().len(), 1);
    }
    #[test]
    fn upgrades_legacy_search_index_without_losing_originals() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!(
            "clipkeep-upgrade-{}-{nonce}.sqlite",
            std::process::id()
        ));
        let text = "orchard ".repeat(10000);
        let id = {
            let mut s = Store::open(&path).unwrap();
            insert(&mut s, "Notes", text.as_bytes())
        };
        {
            let db = Connection::open(&path).unwrap();
            db.execute_batch("DROP TRIGGER delete_search; DROP TABLE search; CREATE VIRTUAL TABLE search USING fts5(title,body,content='',contentless_delete=1);
                CREATE TRIGGER delete_search BEFORE DELETE ON reps BEGIN DELETE FROM search WHERE rowid=old.id; END;").unwrap();
            db.execute(
                "INSERT INTO search(rowid,title,body) SELECT id,'Notes',?1 FROM reps",
                [&text],
            )
            .unwrap();
        }
        {
            let s = Store::open(&path).unwrap();
            assert_eq!(s.list("orchard", 0).unwrap().len(), 1);
            assert_eq!(
                s.read(id, 0, "public.utf8-plain-text").unwrap(),
                text.as_bytes()
            );
            let bytes: i64 =
                s.db.query_row("SELECT SUM(length(block)) FROM search_data", [], |r| {
                    r.get(0)
                })
                .unwrap();
            assert!(bytes < 8192, "legacy search index was not compacted");
        }
        std::fs::remove_file(path).unwrap();
    }
    #[test]
    fn repeated_words_do_not_bloat_the_search_index() {
        let mut s = store();
        insert(&mut s, "Notes", "orchard ".repeat(10000).as_bytes());
        let bytes: i64 =
            s.db.query_row("SELECT SUM(length(block)) FROM search_data", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert!(
            bytes < 8192,
            "one repeated search term used {bytes} index bytes"
        );
    }
    #[test]
    fn html_plain_reads_content_entities_and_ignores_scripts() {
        let text = html_plain(
            b"<style>hidden</style><p><b>Orchard</b> &amp; tea &#x2615;</p><script>evil()</script>",
        )
        .unwrap();
        assert!(text.contains("Orchard & tea ☕"));
        assert!(!text.contains("evil") && !text.contains("hidden"));
    }
    #[test]
    fn text_preview_compresses_without_losing_display_content() {
        let mut s = store();
        let text = "repeated preview text ".repeat(2000);
        s.begin("Text", "Text").unwrap();
        s.add(0, "public.utf8-plain-text", text.as_bytes()).unwrap();
        s.set_preview("text", "", text.as_bytes()).unwrap();
        let id = s.commit().unwrap();
        let stored: i64 =
            s.db.query_row(
                "SELECT length(data) FROM previews WHERE clip_id=?1",
                [id],
                |r| r.get(0),
            )
            .unwrap();
        assert!(stored < text.len() as i64 / 10);
        assert_eq!(s.preview(id).unwrap(), text.as_bytes());
    }
    #[test]
    fn preview_is_separate_from_original_and_removed_with_entry() {
        let mut s = store();
        s.begin("Image", "Image").unwrap();
        s.add(0, "public.png", b"original").unwrap();
        s.set_preview("image", "1024 × 768", b"display sized preview")
            .unwrap();
        let id = s.commit().unwrap();
        assert_eq!(s.preview(id).unwrap(), b"display sized preview");
        assert_eq!(s.read(id, 0, "public.png").unwrap(), b"original");
        s.delete(id).unwrap();
        assert!(s.preview(id).is_err());
    }
    #[test]
    fn thumbnail_is_loaded_without_original_payload() {
        let mut s = store();
        s.begin("Image", "Image").unwrap();
        s.add(0, "public.png", b"original payload").unwrap();
        s.set_thumbnail(b"small thumbnail").unwrap();
        let id = s.commit().unwrap();
        assert_eq!(s.thumbnail(id).unwrap(), b"small thumbnail");
    }
    #[test]
    fn clear_removes_payloads_search_and_thumbnails() {
        let mut s = store();
        let id = insert(&mut s, "Clear me", b"orchard");
        s.clear().unwrap();
        assert!(s.list("", 0).unwrap().is_empty());
        assert!(s.read(id, 0, "public.utf8-plain-text").is_err());
    }
    #[test]
    fn restores_all_formats_and_separate_file_items_byte_for_byte() {
        let mut s = store();
        s.begin("Mixed", "Files").unwrap();
        let reps: &[(u32, &str, &[u8])] = &[
            (0, "public.rtf", b"{\\rtf1 bold}"),
            (0, "public.png", b"\x89PNG\0\xff"),
            (1, "public.file-url", b"file:///tmp/a%20b"),
        ];
        for (i, k, b) in reps {
            s.add(*i, k, b).unwrap();
        }
        let id = s.commit().unwrap();
        for (i, k, b) in reps {
            assert_eq!(s.read(id, *i, k).unwrap(), *b);
        }
    }
    #[test]
    fn compresses_repetitive_text_without_changing_it() {
        let mut s = store();
        let text = "large repeated clipboard contents\n".repeat(10000);
        let id = insert(&mut s, "Large", text.as_bytes());
        let rows = s.list("", 0).unwrap();
        assert!(rows[0].stored_bytes < rows[0].raw_bytes / 10);
        assert_eq!(
            s.read(id, 0, "public.utf8-plain-text").unwrap(),
            text.as_bytes()
        );
    }
    #[test]
    fn finds_body_text_without_loading_payloads() {
        let mut s = store();
        insert(&mut s, "Generic title", b"a secret orchard phrase");
        assert_eq!(s.list("orchard", 0).unwrap().len(), 1);
    }
    #[test]
    fn treats_search_syntax_as_literal_user_input() {
        let mut s = store();
        insert(&mut s, "Test", b"hello orchard");
        assert_eq!(s.list("orchard\" OR nonexistent*", 0).unwrap().len(), 0);
    }
    #[test]
    fn bounds_results_and_pages_without_skipping_entries() {
        let mut s = store();
        for i in 0..125 {
            insert(&mut s, &format!("Item {i}"), format!("body {i}").as_bytes());
        }
        let first = s.list("", 0).unwrap();
        assert_eq!(first.len(), 50);
        let next = s.list("", first.last().unwrap().id).unwrap();
        assert_eq!(next.len(), 50);
        assert!(!next.iter().any(|e| first.iter().any(|f| f.id == e.id)));
    }
    #[test]
    fn paging_reports_exact_boundaries_without_skipping_or_repeating_entries() {
        for count in [0, 49, 50, 51, 100, 101] {
            let mut s = store();
            let mut expected = (0..count)
                .map(|index| {
                    insert(
                        &mut s,
                        &format!("Item {index}"),
                        format!("body {index}").as_bytes(),
                    )
                })
                .collect::<Vec<_>>();
            expected.reverse();
            let mut before = 0;
            let mut seen = Vec::new();
            loop {
                let remaining = count - seen.len();
                let page = s.list_page("", before).unwrap();
                let ids = page
                    .entries
                    .iter()
                    .map(|entry| entry.id)
                    .collect::<Vec<_>>();
                assert_eq!(ids.len(), remaining.min(50), "history count {count}");
                assert_eq!(page.has_more, remaining > 50, "history count {count}");
                assert_eq!(
                    s.list("", before)
                        .unwrap()
                        .iter()
                        .map(|entry| entry.id)
                        .collect::<Vec<_>>(),
                    ids,
                    "legacy list changed for history count {count}"
                );
                seen.extend(ids);
                if !page.has_more {
                    if let Some(last) = page.entries.last() {
                        let end = s.list_page("", last.id).unwrap();
                        assert!(end.entries.is_empty() && !end.has_more);
                    }
                    break;
                }
                before = page.entries.last().unwrap().id;
            }
            assert_eq!(seen, expected, "history count {count}");
        }
    }
    #[test]
    fn paging_lookahead_counts_filtered_matches_instead_of_interleaved_rows() {
        let mut s = store();
        let mut expected = Vec::new();
        for index in 0..153 {
            let matches = index % 3 == 0;
            let text = if matches {
                format!("orchard marker {index}")
            } else {
                format!("other content {index}")
            };
            let id = insert(&mut s, &format!("Item {index}"), text.as_bytes());
            if matches {
                expected.push(id);
            }
        }
        expected.reverse();
        let first = s.list_page("marker orchard", 0).unwrap();
        assert_eq!(first.entries.len(), 50);
        assert!(first.has_more);
        let last = s
            .list_page("marker orchard", first.entries.last().unwrap().id)
            .unwrap();
        assert_eq!(last.entries.len(), 1);
        assert!(!last.has_more);
        let seen = first
            .entries
            .iter()
            .chain(&last.entries)
            .map(|entry| entry.id)
            .collect::<Vec<_>>();
        assert_eq!(seen, expected);
        for query in ["missing", "---"] {
            let empty = s.list_page(query, 0).unwrap();
            assert!(empty.entries.is_empty() && !empty.has_more);
        }
    }
    #[test]
    fn duplicate_capture_moves_existing_content_to_front() {
        let mut s = store();
        let first = insert(&mut s, "A", b"same");
        insert(&mut s, "B", b"other");
        let again = insert(&mut s, "A", b"same");
        assert_eq!(s.list("", 0).unwrap().len(), 2);
        assert_eq!(s.list("", 0).unwrap()[0].id, again);
        assert_ne!(first, again);
    }
    #[test]
    fn abort_keeps_previous_history_and_discards_partial_capture() {
        let mut s = store();
        insert(&mut s, "Good", b"keep");
        s.begin("Partial", "Text").unwrap();
        s.add(0, "public.rtf", b"partial").unwrap();
        s.abort().unwrap();
        assert_eq!(s.list("", 0).unwrap()[0].title, "Good");
        assert_eq!(s.list("", 0).unwrap().len(), 1);
    }
    #[test]
    fn deletion_removes_search_and_payloads() {
        let mut s = store();
        let id = insert(&mut s, "Delete", b"orchard");
        s.delete(id).unwrap();
        assert!(s.list("orchard", 0).unwrap().is_empty());
        assert!(s.read(id, 0, "public.utf8-plain-text").is_err());
    }
    #[test]
    fn rejects_empty_captures_and_invalid_item_indexes() {
        let mut s = store();
        s.begin("Empty", "Text").unwrap();
        assert!(s.commit().is_err());
        s.abort().unwrap();
        s.begin("Bad", "Text").unwrap();
        assert!(s.add(10000, "public.png", b"x").is_err());
    }
    #[test]
    fn memory_large_raw_formats_keep_item_boundaries() {
        let mut s = store();
        let image = vec![0x5a; 2 * 1024 * 1024];
        let other = vec![0x7d; 1024 * 1024 + 7];
        s.begin("Mixed", "Files").unwrap();
        s.add(0, "public.png", &image).unwrap();
        s.add(0, "public.rtf", b"{\\rtf1 exact}").unwrap();
        s.add(1, "public.png", &other).unwrap();
        s.add(2, "public.file-url", b"").unwrap();
        let id = s.commit().unwrap();
        assert_eq!(s.read(id, 0, "public.png").unwrap(), image);
        assert_eq!(s.read(id, 1, "public.png").unwrap(), other);
        assert_eq!(s.read(id, 0, "public.rtf").unwrap(), b"{\\rtf1 exact}");
        assert!(s.read(id, 2, "public.file-url").unwrap().is_empty());
        assert_eq!(s.representations(id).unwrap().len(), 4);
    }
    #[test]
    fn memory_large_compressed_payload_preserves_pdf_compression() {
        let mut s = store();
        let mut bytes = vec![0; 4 * 1024 * 1024];
        let mut state = 0x4d6e_6576_6f20_2026_u64;
        for chunk in bytes[..2 * 1024 * 1024].chunks_mut(8) {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            chunk.copy_from_slice(&state.to_le_bytes());
        }
        s.begin("Compressible PDF", "Files").unwrap();
        s.add(0, "com.adobe.pdf", &bytes).unwrap();
        let id = s.commit().unwrap();
        let (codec, stored): (i32, i64) =
            s.db.query_row("SELECT codec,length(data) FROM reps", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert_eq!(codec, 1);
        assert!(stored > 1024 * 1024 && stored < 3 * 1024 * 1024);
        assert_eq!(s.read(id, 0, "com.adobe.pdf").unwrap(), bytes);
    }
    #[test]
    fn memory_large_blob_abort_preserves_previous_history() {
        let mut s = store();
        let previous = insert(&mut s, "Previous", b"keep");
        s.begin("Pending", "Image").unwrap();
        let pending = s.pending.as_ref().unwrap().id;
        s.add(0, "public.png", &vec![0x5a; 2 * 1024 * 1024])
            .unwrap();
        s.abort().unwrap();
        assert_eq!(s.list("", 0).unwrap().len(), 1);
        assert_eq!(
            s.read(previous, 0, "public.utf8-plain-text").unwrap(),
            b"keep"
        );
        assert!(s.read(pending, 0, "public.png").is_err());
        insert(&mut s, "Next", b"next");
        assert_eq!(s.list("", 0).unwrap().len(), 2);
    }
    #[test]
    fn memory_validates_raw_size_before_fetching_payload() {
        let mut s = store();
        let id = insert(&mut s, "Corrupt", b"x");
        s.db.execute(
            "UPDATE reps SET raw_size=?1, data='not a blob'",
            [(MAX_REPRESENTATION + 1) as i64],
        )
        .unwrap();
        let error = s.read(id, 0, "public.utf8-plain-text").unwrap_err();
        assert!(error.to_string().contains("stored item exceeds size limit"));
    }
    #[test]
    fn memory_rejects_oversized_stored_blob_before_fetching_it() {
        let mut s = store();
        let id = insert(&mut s, "Corrupt", b"x");
        s.db.execute(
            "UPDATE reps SET data=zeroblob(?1)",
            [(MAX_REPRESENTATION + 1) as i64],
        )
        .unwrap();
        let error = s.read(id, 0, "public.utf8-plain-text").unwrap_err();
        assert!(error
            .to_string()
            .contains("stored payload exceeds size limit"));
    }
    #[test]
    fn memory_rejects_corrupt_large_compressed_payloads() {
        let mut s = store();
        let bytes = vec![0x5a; 2 * 1024 * 1024];
        s.begin("Compressed", "Rich text").unwrap();
        s.add(0, "public.rtf", &bytes).unwrap();
        let id = s.commit().unwrap();
        let encoded: Vec<u8> =
            s.db.query_row("SELECT data FROM reps", [], |r| r.get(0))
                .unwrap();
        assert_eq!(s.read(id, 0, "public.rtf").unwrap(), bytes);
        for size in [0, bytes.len() - 1, bytes.len() + 1] {
            s.db.execute("UPDATE reps SET raw_size=?1", [size as i64])
                .unwrap();
            assert!(s.read(id, 0, "public.rtf").is_err());
        }
        for data in [
            encoded[..encoded.len() - 1].to_vec(),
            [
                encoded.as_slice(),
                zstd::bulk::compress(b"extra", 1).unwrap().as_slice(),
            ]
            .concat(),
            [encoded.as_slice(), b"invalid trailing bytes"].concat(),
        ] {
            s.db.execute(
                "UPDATE reps SET raw_size=?1,data=?2",
                params![bytes.len() as i64, data],
            )
            .unwrap();
            assert!(s.read(id, 0, "public.rtf").is_err());
        }
    }
    #[test]
    fn memory_small_and_empty_payloads_roundtrip_and_bad_metadata_fails() {
        let mut s = store();
        for size in [0, 1, 255, 256, 1024 * 1024 - 1, 1024 * 1024] {
            let bytes = vec![0x5a; size];
            s.begin("Raw", "Image").unwrap();
            s.add(0, "public.png", &bytes).unwrap();
            let id = s.commit().unwrap();
            assert_eq!(s.read(id, 0, "public.png").unwrap(), bytes);
        }
        let id = s.list("", 0).unwrap()[0].id;
        s.db.execute("UPDATE reps SET codec=17 WHERE clip_id=?1", [id])
            .unwrap();
        assert!(s
            .read(id, 0, "public.png")
            .unwrap_err()
            .to_string()
            .contains("unknown compression format"));
        s.db.execute(
            "UPDATE reps SET codec=0,raw_size=raw_size-1 WHERE clip_id=?1",
            [id],
        )
        .unwrap();
        assert!(s.read(id, 0, "public.png").is_err());
    }
    #[test]
    fn prune_plan_counts_excess_without_changing_history() {
        let mut s = store();
        insert(&mut s, "One", b"one");
        insert(&mut s, "Two", b"two");
        insert(&mut s, "Three", b"three");
        assert_eq!(s.prune_plan(0).unwrap(), 0);
        assert_eq!(s.prune_plan(1).unwrap(), 2);
        assert_eq!(s.prune_plan(3).unwrap(), 0);
        assert_eq!(s.prune_plan(10).unwrap(), 0);
        assert_eq!(s.list("", 0).unwrap().len(), 3);
    }
    #[test]
    fn unlimited_prune_preserves_all_entries_and_negative_limits_fail() {
        let mut s = store();
        insert(&mut s, "One", b"one");
        insert(&mut s, "Two", b"two");
        assert_eq!(s.prune(0).unwrap(), 0);
        assert!(s.prune_plan(-1).is_err());
        assert!(s.prune(-1).is_err());
        assert_eq!(s.list("", 0).unwrap().len(), 2);
    }
    #[test]
    fn prune_keeps_newest_entries_and_removes_related_content() {
        let mut s = store();
        s.begin("Old", "Image").unwrap();
        s.add(0, "public.utf8-plain-text", b"old orchard").unwrap();
        s.add(0, "public.png", b"old original image").unwrap();
        s.set_thumbnail(b"old thumbnail").unwrap();
        s.set_preview("image", "", b"old preview").unwrap();
        let old = s.commit().unwrap();
        insert(&mut s, "Middle", b"middle");
        let newest = insert(&mut s, "Newest", b"newest");
        assert_eq!(s.prune(1).unwrap(), 2);
        let retained = s.list("", 0).unwrap();
        assert_eq!(retained.len(), 1);
        assert_eq!(retained[0].id, newest);
        assert!(s.read(old, 0, "public.png").is_err());
        assert!(s.thumbnail(old).is_err());
        assert!(s.preview(old).is_err());
        assert!(s.list("orchard", 0).unwrap().is_empty());
        assert_eq!(s.prune(1).unwrap(), 0);
    }
    #[test]
    fn pruning_uses_duplicate_capture_recency() {
        let mut s = store();
        insert(&mut s, "First", b"same");
        let other = insert(&mut s, "Other", b"other");
        let repeated = insert(&mut s, "Repeated", b"same");
        assert_eq!(s.prune(1).unwrap(), 1);
        assert_eq!(s.list("", 0).unwrap()[0].id, repeated);
        assert!(s.read(other, 0, "public.utf8-plain-text").is_err());
    }
    #[test]
    fn maintenance_refuses_a_pending_capture_even_with_unlimited_retention() {
        let mut s = store();
        let previous = insert(&mut s, "Previous", b"keep");
        s.begin("Pending", "Text").unwrap();
        s.add(0, "public.utf8-plain-text", b"pending").unwrap();
        assert!(s.prune_plan(0).is_err());
        assert!(s.prune(0).is_err());
        assert!(s.prune(1).is_err());
        assert!(s.compact().is_err());
        s.abort().unwrap();
        assert_eq!(s.list("", 0).unwrap()[0].id, previous);
    }
    #[test]
    fn compact_reclaims_deleted_disk_space_and_preserves_remaining_history() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!(
            "mnevo-compact-{}-{nonce}.sqlite",
            std::process::id()
        ));
        let kept;
        {
            let mut s = Store::open(&path).unwrap();
            s.begin("Large", "Image").unwrap();
            s.add(0, "public.png", &vec![0x5a; 512 * 1024]).unwrap();
            let large = s.commit().unwrap();
            kept = insert(&mut s, "Keep", b"keep exact original bytes");
            s.checkpoint().unwrap();
            let before = std::fs::metadata(&path).unwrap().len();
            let reader = Connection::open(&path).unwrap();
            reader.execute_batch("BEGIN").unwrap();
            let _: i64 = reader
                .query_row("SELECT COUNT(*) FROM clips", [], |r| r.get(0))
                .unwrap();
            s.db.busy_timeout(std::time::Duration::from_millis(20))
                .unwrap();
            s.delete(large).unwrap();
            assert!(s.compact().is_err(), "compaction must not report reclaimed space while another reader blocks checkpointing");
            reader.execute_batch("ROLLBACK").unwrap();
            s.compact().unwrap();
            assert!(std::fs::metadata(&path).unwrap().len() < before);
            assert_eq!(
                s.read(kept, 0, "public.utf8-plain-text").unwrap(),
                b"keep exact original bytes"
            );
            assert_eq!(s.list("keep", 0).unwrap()[0].id, kept);
        }
        {
            let s = Store::open(&path).unwrap();
            assert_eq!(
                s.read(kept, 0, "public.utf8-plain-text").unwrap(),
                b"keep exact original bytes"
            );
        }
        std::fs::remove_file(path).unwrap();
    }
}
