use super::store;

#[test]
fn text_preview_compresses_without_losing_display_content() {
    let mut store = store();
    let text = "repeated preview text ".repeat(2000);

    store.begin("Text", "Text").unwrap();
    store
        .add(0, "public.utf8-plain-text", text.as_bytes())
        .unwrap();
    store.set_preview("text", "", text.as_bytes()).unwrap();
    let id = store.commit().unwrap();
    let stored: i64 = store
        .db
        .query_row(
            "SELECT length(data) FROM previews WHERE clip_id=?1",
            [id],
            |row| row.get(0),
        )
        .unwrap();
    assert!(stored < text.len() as i64 / 10);
    assert_eq!(store.preview(id).unwrap(), text.as_bytes());
}

#[test]
fn preview_is_separate_from_original_and_removed_with_entry() {
    let mut store = store();

    store.begin("Image", "Image").unwrap();
    store.add(0, "public.png", b"original").unwrap();
    store
        .set_preview("image", "1024 × 768", b"display sized preview")
        .unwrap();
    let id = store.commit().unwrap();

    assert_eq!(store.preview(id).unwrap(), b"display sized preview");
    assert_eq!(store.read(id, 0, "public.png").unwrap(), b"original");
    store.delete(id).unwrap();
    assert!(store.preview(id).is_err());
}

#[test]
fn thumbnail_is_loaded_without_original_payload() {
    let mut store = store();

    store.begin("Image", "Image").unwrap();
    store.add(0, "public.png", b"original payload").unwrap();
    store.set_thumbnail(b"small thumbnail").unwrap();
    let id = store.commit().unwrap();

    assert_eq!(store.thumbnail(id).unwrap(), b"small thumbnail");
}

#[test]
fn display_reads_reject_corrupt_or_oversized_assets() {
    let mut store = store();
    store.begin("test", "Image").unwrap();
    store.add(0, "public.png", b"test").unwrap();
    store.set_thumbnail(b"small").unwrap();
    store.set_preview("image", "", b"image").unwrap();
    let id = store.commit().unwrap();
    for value in ["zeroblob(131073)", "'text'"] {
        store
            .db
            .execute(&format!("UPDATE thumbnails SET data={value}"), [])
            .unwrap();
        assert!(store.thumbnail(id).is_err());
    }
    for change in [
        "data=zeroblob(4194305)",
        "data='wrong'",
        "kind='unknown',data=x'01'",
        "kind='image',codec=1",
        "kind='text',codec=0,data=zeroblob(65537)",
        "codec=1,data=zeroblob(131073)",
    ] {
        store
            .db
            .execute(&format!("UPDATE previews SET {change}"), [])
            .unwrap();
        assert!(store.preview(id).is_err(), "{change}");
    }
}
