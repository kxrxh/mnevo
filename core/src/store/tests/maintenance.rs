use super::{insert, store, Store};
use rusqlite::Connection;

#[test]
fn clear_removes_payloads_search_and_thumbnails() {
    let mut store = store();

    let id = insert(&mut store, "Clear me", b"orchard");
    store.clear().unwrap();
    assert!(store.list("", 0).unwrap().is_empty());
    assert!(store.read(id, 0, "public.utf8-plain-text").is_err());
}

#[test]
fn deletion_removes_search_and_payloads() {
    let mut store = store();

    let id = insert(&mut store, "Delete", b"orchard");
    store.delete(id).unwrap();
    assert!(store.list("orchard", 0).unwrap().is_empty());
    assert!(store.read(id, 0, "public.utf8-plain-text").is_err());
}

#[test]
fn prune_plan_counts_excess_without_changing_history() {
    let mut store = store();

    insert(&mut store, "One", b"one");
    insert(&mut store, "Two", b"two");
    insert(&mut store, "Three", b"three");
    assert_eq!(store.prune_plan(0).unwrap(), 0);
    assert_eq!(store.prune_plan(1).unwrap(), 2);
    assert_eq!(store.prune_plan(3).unwrap(), 0);
    assert_eq!(store.prune_plan(10).unwrap(), 0);
    assert_eq!(store.list("", 0).unwrap().len(), 3);
}

#[test]
fn unlimited_prune_preserves_all_entries_and_negative_limits_fail() {
    let mut store = store();

    insert(&mut store, "One", b"one");
    insert(&mut store, "Two", b"two");
    assert_eq!(store.prune(0).unwrap(), 0);
    assert!(store.prune_plan(-1).is_err());
    assert!(store.prune(-1).is_err());
    assert_eq!(store.list("", 0).unwrap().len(), 2);
}

#[test]
fn prune_keeps_newest_entries_and_removes_related_content() {
    let mut store = store();

    store.begin("Old", "Image").unwrap();
    store
        .add(0, "public.utf8-plain-text", b"old orchard")
        .unwrap();
    store.add(0, "public.png", b"old original image").unwrap();
    store.set_thumbnail(b"old thumbnail").unwrap();
    store.set_preview("image", "", b"old preview").unwrap();
    let old = store.commit().unwrap();
    insert(&mut store, "Middle", b"middle");
    let newest = insert(&mut store, "Newest", b"newest");
    assert_eq!(store.prune(1).unwrap(), 2);
    let retained = store.list("", 0).unwrap();
    assert_eq!(retained.len(), 1);
    assert_eq!(retained[0].id, newest);
    assert!(store.read(old, 0, "public.png").is_err());
    assert!(store.thumbnail(old).is_err());
    assert!(store.preview(old).is_err());
    assert!(store.list("orchard", 0).unwrap().is_empty());
    assert_eq!(store.prune(1).unwrap(), 0);
}

#[test]
fn pruning_uses_duplicate_capture_recency() {
    let mut store = store();

    insert(&mut store, "First", b"same");
    let other = insert(&mut store, "Other", b"other");
    let repeated = insert(&mut store, "Repeated", b"same");
    assert_eq!(store.prune(1).unwrap(), 1);
    assert_eq!(store.list("", 0).unwrap()[0].id, repeated);
    assert!(store.read(other, 0, "public.utf8-plain-text").is_err());
}

#[test]
fn maintenance_refuses_a_pending_capture_even_with_unlimited_retention() {
    let mut store = store();

    let previous = insert(&mut store, "Previous", b"keep");

    store.begin("Pending", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"pending").unwrap();
    assert!(store.prune_plan(0).is_err());
    assert!(store.prune(0).is_err());
    assert!(store.prune(1).is_err());
    assert!(store.compact().is_err());
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, previous);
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
        let mut store = Store::open(&path).unwrap();
        store.begin("Large", "Image").unwrap();
        store.add(0, "public.png", &vec![0x5a; 512 * 1024]).unwrap();
        let large = store.commit().unwrap();
        kept = insert(&mut store, "Keep", b"keep exact original bytes");
        store.checkpoint().unwrap();
        let before = std::fs::metadata(&path).unwrap().len();
        store.delete(large).unwrap();
        let reader = Connection::open(&path).unwrap();
        reader.execute_batch("BEGIN").unwrap();
        let _: i64 = reader
            .query_row("SELECT COUNT(*) FROM clips", [], |row| row.get(0))
            .unwrap();
        store
            .db
            .busy_timeout(std::time::Duration::from_millis(20))
            .unwrap();
        assert!(
            store.compact().is_err(),
            "compaction must not report reclaimed space while another reader blocks it"
        );
        reader.execute_batch("ROLLBACK").unwrap();
        store.compact().unwrap();
        assert!(std::fs::metadata(&path).unwrap().len() < before);
        assert_eq!(
            store.read(kept, 0, "public.utf8-plain-text").unwrap(),
            b"keep exact original bytes"
        );
        assert_eq!(store.list("keep", 0).unwrap()[0].id, kept);
    }
    {
        let store = Store::open(&path).unwrap();
        assert_eq!(
            store.read(kept, 0, "public.utf8-plain-text").unwrap(),
            b"keep exact original bytes"
        );
    }
    std::fs::remove_file(path).unwrap();
}
