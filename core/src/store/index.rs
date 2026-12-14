//! Bound the number of distinct terms SQLite accumulates in any one FTS insert.
use super::{sql, Store};
use crate::Result;
use rusqlite::{params, Connection};
use std::borrow::Cow;

const CHUNK: usize = 256 * 1024;

pub(super) fn index_text(
    db: &Connection,
    clip: i64,
    title: &str,
    kind: &str,
    data: &[u8],
) -> Result<()> {
    let body = match kind {
        "public.utf8-plain-text" => Cow::Borrowed(std::str::from_utf8(data).unwrap_or("")),
        "public.file-url" => file_text(data),
        _ => Cow::Borrowed(""),
    };
    let mut remaining = body.as_ref();
    loop {
        // Avoid splitting a word across documents. Queries are at most 1024
        // bytes, so a word larger than a chunk needs only its first chunk.
        let (end, next) = if remaining.len() <= CHUNK {
            (remaining.len(), remaining.len())
        } else {
            let at = remaining.floor_char_boundary(CHUNK);
            let separator = |c: char| !c.is_alphanumeric();
            match remaining[..at].rfind(separator) {
                Some(i) if i > 0 => (i, i),
                _ => (
                    at,
                    remaining[at..]
                        .find(separator)
                        .map_or(remaining.len(), |i| at + i),
                ),
            }
        };
        sql::INSERT_DOC.execute(db, [clip])?;
        sql::INDEX_REP.execute(
            db,
            params![db.last_insert_rowid(), title, &remaining[..end]],
        )?;
        remaining = &remaining[next..];
        if remaining.is_empty() {
            break;
        }
    }
    Ok(())
}

fn file_text(data: &[u8]) -> Cow<'_, str> {
    let url = String::from_utf8_lossy(data);
    if !url.contains('%') {
        return url;
    }
    let mut bytes = url.as_bytes();
    let mut decoded = Vec::with_capacity(bytes.len());
    while let Some((&first, rest)) = bytes.split_first() {
        if first == b'%' && rest.len() >= 2 {
            if let (Some(a), Some(b)) = (
                (rest[0] as char).to_digit(16),
                (rest[1] as char).to_digit(16),
            ) {
                decoded.push((a * 16 + b) as u8);
                bytes = &rest[2..];
                continue;
            }
        }
        decoded.push(first);
        bytes = rest;
    }
    Cow::Owned(
        String::from_utf8(decoded)
            .unwrap_or_else(|e| String::from_utf8_lossy(e.as_bytes()).into_owned()),
    )
}

impl Store {
    pub(super) fn upgrade_search(&self) -> Result<()> {
        if self
            .db
            .pragma_query_value(None, "user_version", |r| r.get::<_, i64>(0))?
            != 0
        {
            return Ok(());
        }
        let tx = self.db.unchecked_transaction()?;
        sql::UPGRADE_DOCUMENTS.run(&tx)?;
        {
            let mut statement = sql::UPGRADE_FILES.prepare(&tx)?;
            let mut rows = statement.query([])?;
            while let Some(row) = rows.next()? {
                let id: i64 = row.get(0)?;
                let clip: i64 = row.get(1)?;
                let data = self.read(clip, row.get(2)?, "public.file-url")?;
                let title: String = row.get(3)?;
                sql::DELETE_FILE_INDEX.execute(&tx, [id])?;
                sql::INDEX_REP.execute(&tx, params![id, title, file_text(&data)])?;
            }
        }
        tx.pragma_update(None, "user_version", 1)?;
        tx.commit()?;
        Ok(())
    }
}
