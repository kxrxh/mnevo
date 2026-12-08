use super::{insert, store};

#[test]
fn restores_all_formats_and_separate_file_items_byte_for_byte() {
    let mut store = store();

    let representations: &[(u32, &str, &[u8])] = &[
        (0, "public.rtf", b"{\\rtf1 bold}"),
        (0, "public.png", b"\x89PNG\0\xff"),
        (1, "public.file-url", b"file:///tmp/a%20b"),
    ];
    store.begin("Mixed", "Files").unwrap();
    for (item, kind, bytes) in representations {
        store.add(*item, kind, bytes).unwrap();
    }
    let id = store.commit().unwrap();

    for (item, kind, bytes) in representations {
        assert_eq!(store.read(id, *item, kind).unwrap(), *bytes);
    }
}

#[test]
fn compresses_repetitive_text_without_changing_it() {
    let mut store = store();
    let text = "large repeated clipboard contents\n".repeat(10000);

    let id = insert(&mut store, "Large", text.as_bytes());
    let rows = store.list("", 0).unwrap();
    assert!(rows[0].stored_bytes < rows[0].raw_bytes / 10);
    assert_eq!(
        store.read(id, 0, "public.utf8-plain-text").unwrap(),
        text.as_bytes()
    );
}

#[test]
fn duplicate_capture_moves_existing_content_to_front() {
    let mut store = store();
    let first = insert(&mut store, "A", b"same");
    insert(&mut store, "B", b"other");
    let repeated = insert(&mut store, "A", b"same");
    assert_eq!(store.list("", 0).unwrap().len(), 2);
    assert_eq!(store.list("", 0).unwrap()[0].id, repeated);
    assert_ne!(first, repeated);
}

#[test]
fn abort_keeps_previous_history_and_discards_partial_capture() {
    let mut store = store();

    insert(&mut store, "Good", b"keep");

    store.begin("Partial", "Text").unwrap();
    store.add(0, "public.rtf", b"partial").unwrap();
    store.abort().unwrap();

    assert_eq!(store.list("", 0).unwrap()[0].title, "Good");
    assert_eq!(store.list("", 0).unwrap().len(), 1);
}

#[test]
fn rejects_empty_captures_and_invalid_item_indexes() {
    let mut store = store();

    store.begin("Empty", "Text").unwrap();
    assert!(store.commit().is_err());
    store.abort().unwrap();

    store.begin("Bad", "Text").unwrap();
    assert!(store.add(10000, "public.png", b"x").is_err());
}

#[test]
fn failed_retention_rolls_back_duplicate_and_snippet_changes() {
    let mut store = store();
    let pinned = insert(&mut store, "Original", b"same");
    store.rename(pinned, "Saved snippet").unwrap();
    let oldest = insert(&mut store, "Oldest", b"oldest");
    let previous = insert(&mut store, "Previous", b"previous");
    let before = store.list("", 0).unwrap();
    store
        .db
        .execute_batch(
            "CREATE TRIGGER fail_retention BEFORE DELETE ON clips WHEN OLD.pinned = 0 BEGIN SELECT RAISE(FAIL, 'retention fixture failure'); END;",
        )
        .unwrap();

    store.begin("Repeated", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"same").unwrap();
    let error = store.commit_with_limit(1).unwrap_err();
    assert!(error.to_string().contains("maintenance/prune.sql"));
    store.abort().unwrap();

    let after = store.list("", 0).unwrap();
    assert_eq!(
        after.iter().map(|entry| entry.id).collect::<Vec<_>>(),
        before.iter().map(|entry| entry.id).collect::<Vec<_>>()
    );
    assert!(after[0].pinned);
    assert_eq!(after[0].custom_title.as_deref(), Some("Saved snippet"));
    assert_eq!(store.list("Saved", 0).unwrap()[0].id, pinned);
    assert_eq!(
        store.read(oldest, 0, "public.utf8-plain-text").unwrap(),
        b"oldest"
    );

    store
        .db
        .execute_batch("DROP TRIGGER fail_retention")
        .unwrap();
    store.begin("Repeated", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"same").unwrap();
    let repeated = store.commit_with_limit(1).unwrap();
    let retained = store.list("", 0).unwrap();
    assert_eq!(
        retained.iter().map(|entry| entry.id).collect::<Vec<_>>(),
        vec![repeated, previous]
    );
    assert_eq!(retained[0].custom_title.as_deref(), Some("Saved snippet"));
    assert!(store.read(oldest, 0, "public.utf8-plain-text").is_err());
}

#[test]
fn atomic_retention_preserves_pins_and_zero_means_unlimited() {
    let mut store = store();
    let pinned = insert(&mut store, "Pin", b"pin");
    store.set_pinned(pinned, true).unwrap();
    insert(&mut store, "Old", b"old");
    insert(&mut store, "Middle", b"middle");

    store.begin("Newest", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"newest").unwrap();
    let newest = store.commit_with_limit(1).unwrap();
    assert_eq!(
        store
            .list("", 0)
            .unwrap()
            .iter()
            .map(|entry| entry.id)
            .collect::<Vec<_>>(),
        vec![pinned, newest]
    );

    store.begin("Unlimited", "Text").unwrap();
    store
        .add(0, "public.utf8-plain-text", b"unlimited")
        .unwrap();
    store.commit_with_limit(0).unwrap();
    assert_eq!(store.list("", 0).unwrap().len(), 3);
}

#[test]
fn negative_commit_limit_leaves_capture_abortable() {
    let mut store = store();
    let previous = insert(&mut store, "Previous", b"keep");
    store.begin("Invalid", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"invalid").unwrap();
    assert!(store.commit_with_limit(-1).is_err());
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, previous);
}

#[test]
fn aborted_retention_recovers_when_sqlite_already_rolled_back() {
    let mut store = store();
    let previous = insert(&mut store, "Previous", b"keep");
    store
        .db
        .execute_batch(
            "CREATE TRIGGER fail_retention BEFORE DELETE ON clips BEGIN SELECT RAISE(ROLLBACK, 'retention fixture rollback'); END;",
        )
        .unwrap();
    store.begin("Pending", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"pending").unwrap();
    assert!(store.commit_with_limit(1).is_err());
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, previous);

    store
        .db
        .execute_batch("DROP TRIGGER fail_retention")
        .unwrap();
    store.begin("Retry", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"retry").unwrap();
    let retry = store.commit_with_limit(1).unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, retry);
}
