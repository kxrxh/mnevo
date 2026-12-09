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
