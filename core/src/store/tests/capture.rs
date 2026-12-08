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
