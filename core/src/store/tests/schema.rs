use super::{insert, Store};
use rusqlite::Connection;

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
        let s = Store::open(&path).unwrap();
        assert_eq!(s.preview(1).unwrap(), b"saved preview");
        assert_eq!(s.list("", 0).unwrap()[0].title, "Legacy");
        assert_eq!(s.preview_info(1).unwrap()["detail"], "Legacy preview");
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
