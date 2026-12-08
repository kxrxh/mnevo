use super::store;

#[test]
fn text_preview_compresses_without_losing_display_content() {
    let mut s = store();
    let text = "repeated preview text ".repeat(2000);
    s.begin("Text", "Text").unwrap();
    s.add(0, "public.utf8-plain-text", text.as_bytes()).unwrap();
    s.set_preview("text", "", text.as_bytes()).unwrap();
    let id = s.commit().unwrap();
    let stored: i64 =
        s.db.query_row(
            "SELECT length(data) FROM previews WHERE clip_id=?1",
            [id],
            |r| r.get(0),
        )
        .unwrap();
    assert!(stored < text.len() as i64 / 10);
    assert_eq!(s.preview(id).unwrap(), text.as_bytes());
}

#[test]
fn preview_is_separate_from_original_and_removed_with_entry() {
    let mut s = store();
    s.begin("Image", "Image").unwrap();
    s.add(0, "public.png", b"original").unwrap();
    s.set_preview("image", "1024 × 768", b"display sized preview")
        .unwrap();
    let id = s.commit().unwrap();
    assert_eq!(s.preview(id).unwrap(), b"display sized preview");
    assert_eq!(s.read(id, 0, "public.png").unwrap(), b"original");
    s.delete(id).unwrap();
    assert!(s.preview(id).is_err());
}

#[test]
fn thumbnail_is_loaded_without_original_payload() {
    let mut s = store();
    s.begin("Image", "Image").unwrap();
    s.add(0, "public.png", b"original payload").unwrap();
    s.set_thumbnail(b"small thumbnail").unwrap();
    let id = s.commit().unwrap();
    assert_eq!(s.thumbnail(id).unwrap(), b"small thumbnail");
}
