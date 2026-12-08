use super::{insert, store, Store};
use rusqlite::Connection;

#[test]
fn clear_removes_payloads_search_and_thumbnails() {
    let mut s = store();
    let id = insert(&mut s, "Clear me", b"orchard");
    s.clear().unwrap();
    assert!(s.list("", 0).unwrap().is_empty());
    assert!(s.read(id, 0, "public.utf8-plain-text").is_err());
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
        assert!(
            s.compact().is_err(),
            "compaction must not report reclaimed space while another reader blocks checkpointing"
        );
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
