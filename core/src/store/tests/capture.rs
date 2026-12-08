use super::{insert, store};

#[test]
fn restores_all_formats_and_separate_file_items_byte_for_byte() {
    let mut s = store();
    s.begin("Mixed", "Files").unwrap();
    let reps: &[(u32, &str, &[u8])] = &[
        (0, "public.rtf", b"{\\rtf1 bold}"),
        (0, "public.png", b"\x89PNG\0\xff"),
        (1, "public.file-url", b"file:///tmp/a%20b"),
    ];
    for (i, k, b) in reps {
        s.add(*i, k, b).unwrap();
    }
    let id = s.commit().unwrap();
    for (i, k, b) in reps {
        assert_eq!(s.read(id, *i, k).unwrap(), *b);
    }
}

#[test]
fn compresses_repetitive_text_without_changing_it() {
    let mut s = store();
    let text = "large repeated clipboard contents\n".repeat(10000);
    let id = insert(&mut s, "Large", text.as_bytes());
    let rows = s.list("", 0).unwrap();
    assert!(rows[0].stored_bytes < rows[0].raw_bytes / 10);
    assert_eq!(
        s.read(id, 0, "public.utf8-plain-text").unwrap(),
        text.as_bytes()
    );
}

#[test]
fn duplicate_capture_moves_existing_content_to_front() {
    let mut s = store();
    let first = insert(&mut s, "A", b"same");
    insert(&mut s, "B", b"other");
    let again = insert(&mut s, "A", b"same");
    assert_eq!(s.list("", 0).unwrap().len(), 2);
    assert_eq!(s.list("", 0).unwrap()[0].id, again);
    assert_ne!(first, again);
}

#[test]
fn abort_keeps_previous_history_and_discards_partial_capture() {
    let mut s = store();
    insert(&mut s, "Good", b"keep");
    s.begin("Partial", "Text").unwrap();
    s.add(0, "public.rtf", b"partial").unwrap();
    s.abort().unwrap();
    assert_eq!(s.list("", 0).unwrap()[0].title, "Good");
    assert_eq!(s.list("", 0).unwrap().len(), 1);
}

#[test]
fn rejects_empty_captures_and_invalid_item_indexes() {
    let mut s = store();
    s.begin("Empty", "Text").unwrap();
    assert!(s.commit().is_err());
    s.abort().unwrap();
    s.begin("Bad", "Text").unwrap();
    assert!(s.add(10000, "public.png", b"x").is_err());
}
