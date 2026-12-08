use super::{insert, Store};
use rusqlite::Connection;

#[test]
fn opens_wal_history_with_durable_rollback_without_losing_formats() {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let path = std::env::temp_dir().join(format!(
        "mnevo-journal-{}-{nonce}.sqlite",
        std::process::id()
    ));
    let image = vec![0x5a; 2 * 1024 * 1024];
    let id = {
        let mut store = Store::open(&path).unwrap();
        store.db.pragma_update(None, "journal_mode", "WAL").unwrap();
        store.begin("Saved formats", "Image").unwrap();
        store.add(0, "public.png", &image).unwrap();
        store
            .add(1, "public.utf8-plain-text", b"orchard notes")
            .unwrap();
        store.set_thumbnail(b"saved thumbnail").unwrap();
        store
            .set_preview("image", "Saved preview", b"saved preview")
            .unwrap();
        store.commit().unwrap()
    };
    {
        let mut store = Store::open(&path).unwrap();

        let mode: String = store
            .db
            .pragma_query_value(None, "journal_mode", |row| row.get(0))
            .unwrap();
        let sync: i64 = store
            .db
            .pragma_query_value(None, "synchronous", |row| row.get(0))
            .unwrap();

        assert_eq!(mode, "delete");
        assert_eq!(sync, 3);
        assert_eq!(store.read(id, 0, "public.png").unwrap(), image);
        assert_eq!(
            store.read(id, 1, "public.utf8-plain-text").unwrap(),
            b"orchard notes"
        );
        assert_eq!(store.thumbnail(id).unwrap(), b"saved thumbnail");
        assert_eq!(store.preview(id).unwrap(), b"saved preview");
        assert_eq!(store.preview_info(id).unwrap()["detail"], "Saved preview");
        assert_eq!(store.representations(id).unwrap().len(), 2);
        assert_eq!(store.list("orchard", 0).unwrap()[0].id, id);

        store.begin("Partial", "Text").unwrap();
        store.add(0, "public.utf8-plain-text", b"discard").unwrap();
        store.abort().unwrap();
        assert_eq!(store.list("", 0).unwrap().len(), 1);
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn upgrades_legacy_previews_without_changing_saved_bytes() {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let path = std::env::temp_dir().join(format!(
        "mnevo-preview-{}-{nonce}.sqlite",
        std::process::id()
    ));
    {
        let db = Connection::open(&path).unwrap();
        db.execute_batch(include_str!("../../../tests/fixtures/legacy_previews.sql"))
            .unwrap();
        db.execute_batch(include_str!("../../../sql/schema.sql"))
            .unwrap();
        db.execute("INSERT INTO clips(title,kind) VALUES('Legacy','Text')", [])
            .unwrap();
        db.execute(
            "INSERT INTO previews(clip_id,kind,detail,data) VALUES(1,'text','Legacy preview',?1)",
            [b"saved preview".as_slice()],
        )
        .unwrap();
    }
    {
        let store = Store::open(&path).unwrap();
        assert_eq!(store.preview(1).unwrap(), b"saved preview");
        assert_eq!(store.list("", 0).unwrap()[0].title, "Legacy");
        assert_eq!(store.preview_info(1).unwrap()["detail"], "Legacy preview");
    }
    std::fs::remove_file(path).unwrap();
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
        let mut store = Store::open(&path).unwrap();
        insert(&mut store, "Notes", text.as_bytes())
    };
    {
        let db = Connection::open(&path).unwrap();
        db.execute_batch(
            "DROP TRIGGER delete_search;
             DROP TABLE search;
             CREATE VIRTUAL TABLE search USING fts5(title,body,content='',contentless_delete=1);
             CREATE TRIGGER delete_search BEFORE DELETE ON reps BEGIN
                 DELETE FROM search WHERE rowid=old.id;
             END;",
        )
        .unwrap();
        db.execute(
            "INSERT INTO search(rowid,title,body) SELECT id,'Notes',?1 FROM reps",
            [&text],
        )
        .unwrap();
    }
    {
        let store = Store::open(&path).unwrap();
        assert_eq!(store.list("orchard", 0).unwrap().len(), 1);
        assert_eq!(
            store.read(id, 0, "public.utf8-plain-text").unwrap(),
            text.as_bytes()
        );
        let bytes: i64 = store
            .db
            .query_row("SELECT SUM(length(block)) FROM search_data", [], |row| {
                row.get(0)
            })
            .unwrap();
        assert!(bytes < 8192, "legacy search index was not compacted");
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn upgrades_existing_history_with_pin_metadata_without_losing_originals() {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let path = std::env::temp_dir().join(format!(
        "mnevo-snippet-migration-{}-{nonce}.sqlite",
        std::process::id()
    ));
    {
        let db = Connection::open(&path).unwrap();
        db.execute_batch(include_str!("../../../tests/fixtures/legacy_history.sql"))
            .unwrap();
        db.execute(
            "INSERT INTO clips(id,title,kind) VALUES(1,'Legacy title','Text')",
            [],
        )
        .unwrap();
        db.execute("INSERT INTO reps(id,clip_id,item,kind,codec,raw_size,data) VALUES(1,1,0,'public.utf8-plain-text',0,7,?1)", [b"orchard".as_slice()]).unwrap();
        db.execute(
            "INSERT INTO search(rowid,title,body) VALUES(1,'Legacy title','orchard')",
            [],
        )
        .unwrap();
    }
    {
        let mut store = Store::open(&path).unwrap();
        let original = store.list("orchard", 0).unwrap();
        assert_eq!(original[0].id, 1);
        assert!(!original[0].pinned);
        assert!(original[0].custom_title.is_none());
        assert_eq!(
            store.read(1, 0, "public.utf8-plain-text").unwrap(),
            b"orchard"
        );
        store.rename(1, "Legacy Snippet").unwrap();
    }
    {
        let store = Store::open(&path).unwrap();
        let entry = store.list("snippet", 0).unwrap();
        assert!(entry[0].pinned);
        assert_eq!(entry[0].custom_title.as_deref(), Some("Legacy Snippet"));
        assert_eq!(
            store.read(1, 0, "public.utf8-plain-text").unwrap(),
            b"orchard"
        );
    }
    std::fs::remove_file(path).unwrap();
}
