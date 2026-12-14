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

#[test]
fn clear_and_compact_discard_deleted_terms_while_preserving_pins() {
    let mut store = store();
    let kept = insert(&mut store, "keep", b"orchard");
    store.rename(kept, "favourite").unwrap();
    for i in 0..10 {
        let id = insert(&mut store, "remove", format!("removedword{i}").as_bytes());
        store.rename(id, &format!("removedname{i}")).unwrap();
        store.set_pinned(id, false).unwrap();
    }
    store.clear().unwrap();
    for compact in [false, true] {
        if compact {
            let id = insert(&mut store, "remove", b"removedword");
            store.rename(id, "removedname").unwrap();
            store.delete(id).unwrap();
            store.compact().unwrap();
        }
        for table in ["search_data", "snippet_names_data"] {
            let sql = format!(
                "SELECT count(*) FROM {table} WHERE instr(block,cast('removed' as blob)) > 0"
            );
            let hits: i64 = store.db.query_row(&sql, [], |r| r.get(0)).unwrap();
            assert_eq!(hits, 0, "{table}, compact={compact}");
        }
        assert_eq!(store.list("orchard", 0).unwrap()[0].id, kept);
        assert_eq!(store.list("favourite", 0).unwrap()[0].id, kept);
    }
}

#[test]
fn pending_delete_and_missing_digest_target_cannot_destroy_pin() {
    let mut store = store();
    let id = insert(&mut store, "keep", b"same");
    store.rename(id, "pinned").unwrap();
    store.begin("duplicate", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"same").unwrap();
    let pending = store.pending.as_ref().unwrap().id;
    assert!(store.delete(pending).is_err());
    assert!(store.delete(id).is_err());
    store
        .db
        .execute("DELETE FROM clips WHERE id=?1", [pending])
        .unwrap();
    assert!(store.commit().is_err());
    store.abort().unwrap();
    assert_eq!(store.list("pinned", 0).unwrap()[0].id, id);
}

#[test]
fn unpin_applies_retention_atomically() {
    let mut store = store();
    let old = insert(&mut store, "old", b"old");
    store.set_pinned(old, true).unwrap();
    let new = insert(&mut store, "new", b"new");
    store
        .db
        .execute_batch(
            "CREATE TRIGGER block BEFORE DELETE ON clips BEGIN SELECT RAISE(FAIL,'blocked'); END;",
        )
        .unwrap();
    assert!(store.set_pinned_with_limit(old, false, 1).is_err());
    assert!(store.list("", 0).unwrap()[0].pinned);
    store.db.execute_batch("DROP TRIGGER block").unwrap();
    store.set_pinned_with_limit(old, false, 1).unwrap();
    let rows = store.list("", 0).unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].id, new);
}

#[test]
fn cleanup_removes_terms_even_when_the_index_has_one_segment() {
    let mut store = store();
    let keep = insert(&mut store, "keep", b"keep");
    store.set_pinned(keep, true).unwrap();
    insert(&mut store, "remove", b"removedword");
    store.compact().unwrap();
    store.clear().unwrap();
    let hits: i64 = store
        .db
        .query_row(
            "SELECT count(*) FROM search_data WHERE instr(block,cast('removedword' as blob)) > 0",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(hits, 0);
}

#[test]
fn combined_limits_plan_matches_cleanup_and_unpin() {
    use crate::store::Limits;
    let mut store = store();
    let pin = insert(&mut store, "Pin", b"saved");
    store.set_pinned(pin, true).unwrap();
    let expired = insert(&mut store, "Expired", b"expired");
    let old = insert(&mut store, "Old", b"12345");
    insert(&mut store, "Larger than budget", b"123456789012345");
    let middle = insert(&mut store, "Middle", b"1234");
    let new = insert(&mut store, "New", b"123");
    store
        .db
        .execute(
            "UPDATE clips SET captured_at = unixepoch() - 172800 WHERE id IN (?1,?2)",
            [pin, expired],
        )
        .unwrap();
    let limits = Limits {
        items: 3,
        bytes: 8,
        days: 1,
    };
    assert_eq!(store.plan_limits(limits).unwrap(), 3);
    assert_eq!(store.list("", 0).unwrap().len(), 6);
    assert_eq!(store.apply_limits(limits).unwrap(), 3);
    assert_eq!(
        store
            .list("", 0)
            .unwrap()
            .iter()
            .map(|e| e.id)
            .collect::<Vec<_>>(),
        [pin, new, middle]
    );
    assert!(store.read(old, 0, "public.utf8-plain-text").is_err());
    store.set_pinned_with_limits(pin, false, limits).unwrap();
    assert_eq!(store.list("", 0).unwrap().len(), 2);
    assert_eq!(store.plan_limits(limits).unwrap(), 0);
}

#[test]
fn byte_limit_counts_display_assets_and_rejects_an_oversized_capture_without_evicting_history() {
    use crate::store::Limits;
    let mut store = store();
    let old = insert(&mut store, "Previous", b"1234");
    let limits = Limits {
        bytes: 10,
        ..Default::default()
    };
    store.begin("Image", "Image").unwrap();
    store.add(0, "public.png", b"123").unwrap();
    store.set_thumbnail(b"123").unwrap();
    store.set_preview("image", "", b"12345").unwrap();
    assert!(store.commit_with_limits(limits).is_err());
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, old);
    store.begin("Image", "Image").unwrap();
    store.add(0, "public.png", b"123").unwrap();
    store.set_thumbnail(b"123").unwrap();
    store.set_preview("image", "", b"1234").unwrap();
    let image = store.commit_with_limits(limits).unwrap();
    let rows = store.list("", 0).unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].id, image);
    store.rename(image, "Keep").unwrap();
    let recent = insert(&mut store, "Text", b"1234567890");
    assert_eq!(store.apply_limits(limits).unwrap(), 0);
    store.set_pinned_with_limits(image, false, limits).unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, recent);
    assert_eq!(store.list("", 0).unwrap().len(), 1);
}

#[test]
fn age_cleanup_is_independent_and_a_repeat_resets_the_clock() {
    use crate::store::Limits;
    let mut store = store();
    insert(&mut store, "Expired", b"expired");
    insert(&mut store, "Original", b"same");
    store
        .db
        .execute("UPDATE clips SET captured_at = unixepoch() - 86401", [])
        .unwrap();
    let repeated = insert(&mut store, "Recent", b"same");
    let age = Limits {
        days: 1,
        ..Default::default()
    };
    assert_eq!(store.plan_limits(age).unwrap(), 1);
    assert_eq!(store.apply_limits(age).unwrap(), 1);
    assert_eq!(store.list("", 0).unwrap()[0].id, repeated);
}
