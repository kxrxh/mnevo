use super::Store;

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
        let id = store.commit().unwrap();
        store.rename(id, "Saved snippet").unwrap();
        id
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
        let entries = store.list("orchard", 0).unwrap();
        assert_eq!(entries[0].id, id);
        assert!(entries[0].pinned);
        assert_eq!(entries[0].custom_title.as_deref(), Some("Saved snippet"));
        assert_eq!(store.list("snippet", 0).unwrap()[0].id, id);

        store.begin("Partial", "Text").unwrap();
        store.add(0, "public.utf8-plain-text", b"discard").unwrap();
        store.abort().unwrap();
        assert_eq!(store.list("", 0).unwrap().len(), 1);
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn existing_history_upgrades_file_search_once_without_replacing_clips() {
    let path = std::env::temp_dir().join(format!(
        "mnevo-upgrade-{}-{}.sqlite",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    let file = b"file:///tmp/second%20orchard.jpg";
    {
        let store = Store::open(&path).unwrap();
        store
            .db
            .execute_batch(
                "DROP TABLE search_docs;
            CREATE TRIGGER delete_search BEFORE DELETE ON reps BEGIN
                DELETE FROM search WHERE rowid=old.id;
            END;
            PRAGMA user_version=0;
            INSERT INTO clips(id,title,kind,pinned) VALUES(5,'note','Files',1);
            INSERT INTO reps VALUES(9,5,0,'public.utf8-plain-text',0,3,x'746561');
            INSERT INTO search(rowid,title,body) VALUES(9,'note','tea'),(10,'note','');",
            )
            .unwrap();
        store
            .db
            .execute(
                "INSERT INTO reps VALUES(10,5,1,'public.file-url',0,length(?1),?1)",
                [file.as_slice()],
            )
            .unwrap();
    }
    for _ in 0..2 {
        let store = Store::open(&path).unwrap();
        for word in ["tea", "orchard", "tea orchard"] {
            let hits = store.list(word, 0).unwrap();
            assert_eq!(hits.len(), 1);
            assert_eq!(hits[0].id, 5);
            assert!(hits[0].pinned);
        }
        assert_eq!(store.read(5, 1, "public.file-url").unwrap(), file);
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn version_one_history_gets_a_full_age_window_and_counts_existing_assets_once() {
    use crate::store::{sql, Limits};
    let path = std::env::temp_dir().join(format!(
        "mnevo-retention-{}-{}.sqlite",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    {
        let db = rusqlite::Connection::open(&path).unwrap();
        sql::SCHEMA.run(&db).unwrap();
        db.execute_batch(
            "PRAGMA user_version=1;
             INSERT INTO clips(id,title,kind,pinned,stored_bytes) VALUES
                (1,'Legacy','Text',0,4),(2,'Pinned','Text',1,30);
             INSERT INTO thumbnails(clip_id,data) VALUES(1,x'1122');
             INSERT INTO previews(clip_id,kind,detail,data) VALUES(1,'image','',x'112233');",
        )
        .unwrap();
    }
    let age = Limits {
        days: 1,
        ..Default::default()
    };
    {
        let mut store = Store::open(&path).unwrap();
        assert_eq!(store.apply_limits(age).unwrap(), 0);
        assert_eq!(store.stats().unwrap()["unpinned_bytes"], 9);
        store
            .db
            .execute("UPDATE clips SET captured_at = unixepoch() - 172800", [])
            .unwrap();
    }
    {
        let mut store = Store::open(&path).unwrap();
        assert_eq!(store.apply_limits(age).unwrap(), 1);
        assert_eq!(store.list("", 0).unwrap()[0].title, "Pinned");
        assert_eq!(store.stats().unwrap()["unpinned_bytes"], 0);
    }
    std::fs::remove_file(path).unwrap();
}
