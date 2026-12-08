use super::*;

fn entry(store: &mut Store, title: &str, body: &[u8]) -> i64 {
    store.begin(title, "Text").unwrap();
    store.add(0, "public.utf8-plain-text", body).unwrap();
    store.commit().unwrap()
}

fn json_call(
    store: &mut Store,
    operation: &str,
    id: i64,
    query: &str,
) -> std::result::Result<serde_json::Value, String> {
    let operation = CString::new(operation).unwrap();
    let query = CString::new(query).unwrap();
    let pointer = unsafe {
        ck_json(
            (store as *mut Store).cast(),
            operation.as_ptr(),
            id,
            query.as_ptr(),
        )
    };
    if pointer.is_null() {
        return Err(unsafe { CStr::from_ptr(ck_error()) }
            .to_string_lossy()
            .into_owned());
    }
    let value = serde_json::from_slice(unsafe { CStr::from_ptr(pointer) }.to_bytes()).unwrap();
    unsafe { ck_string_free(pointer) };
    Ok(value)
}

#[test]
fn pinning_and_naming_keep_original_formats_and_searchable_names() {
    let mut store = Store::open(Path::new(":memory:")).unwrap();
    let id = entry(&mut store, "Original title", b"original orchard body");
    entry(&mut store, "Newest", b"newest");

    json_call(&mut store, "rename", id, "  Release Checklist  ").unwrap();
    let rows = json_call(&mut store, "list", 0, "").unwrap();
    assert_eq!(rows[0]["id"], id);
    assert_eq!(rows[0]["title"], "Release Checklist");
    assert_eq!(rows[0]["custom_title"], "Release Checklist");
    assert_eq!(rows[0]["pinned"], true);
    assert_eq!(
        store.read(id, 0, "public.utf8-plain-text").unwrap(),
        b"original orchard body"
    );
    assert_eq!(store.list("check rel", 0).unwrap()[0].id, id);
    assert_eq!(store.list("orchard", 0).unwrap()[0].id, id);

    json_call(&mut store, "rename", id, "\t  ").unwrap();
    assert!(store.list("checklist", 0).unwrap().is_empty());
    let rows = json_call(&mut store, "list", 0, "").unwrap();
    assert_eq!(rows[0]["title"], "Original title");
    assert_eq!(rows[0]["custom_title"], serde_json::Value::Null);
    assert_eq!(rows[0]["pinned"], true);
    json_call(&mut store, "unpin", id, "").unwrap();
    assert_ne!(store.list("", 0).unwrap()[0].id, id);
}

#[test]
fn composite_pages_cross_pin_boundary_without_repeats_even_after_cursor_deletion() {
    let mut store = Store::open(Path::new(":memory:")).unwrap();
    let mut pinned = Vec::new();
    let mut unpinned = Vec::new();
    for index in 0..150 {
        let id = entry(
            &mut store,
            "Paging",
            format!("orchard marker {index}").as_bytes(),
        );
        if index % 2 == 0 {
            json_call(&mut store, "pin", id, "").unwrap();
            pinned.push(id);
        } else {
            unpinned.push(id);
        }
    }
    pinned.reverse();
    unpinned.reverse();
    let expected = pinned.into_iter().chain(unpinned).collect::<Vec<_>>();
    for query in ["", "marker orchard"] {
        let mut cursor = serde_json::Value::Null;
        let mut seen = Vec::new();
        loop {
            let request = serde_json::json!({"query":query,"before":cursor}).to_string();
            let page = json_call(&mut store, "page", 0, &request).unwrap();
            let entries = page["entries"].as_array().unwrap();
            seen.extend(entries.iter().map(|entry| entry["id"].as_i64().unwrap()));
            if !page["has_more"].as_bool().unwrap() {
                break;
            }
            cursor = page["next_cursor"].clone();
            assert!(!cursor.is_null());
        }
        assert_eq!(seen, expected);
    }
    let first = json_call(&mut store, "page", 0, r#"{"query":"","before":null}"#).unwrap();
    let cursor = first["next_cursor"].clone();
    store.delete(cursor["id"].as_i64().unwrap()).unwrap();
    let request = serde_json::json!({"query":"","before":cursor}).to_string();
    let next = json_call(&mut store, "page", 0, &request).unwrap();
    assert_eq!(next["entries"][0]["id"], expected[50]);
}

#[test]
fn clear_and_retention_protect_pins_while_explicit_deletion_removes_their_names() {
    let mut store = Store::open(Path::new(":memory:")).unwrap();
    let kept = entry(&mut store, "Pinned original", b"kept payload");
    json_call(&mut store, "rename", kept, "Permanent Snippet").unwrap();
    entry(&mut store, "Old", b"old");
    let newest = entry(&mut store, "New", b"new");
    assert_eq!(store.prune_plan(1).unwrap(), 1);
    assert_eq!(store.prune(1).unwrap(), 1);
    assert_eq!(
        store
            .list("", 0)
            .unwrap()
            .iter()
            .map(|entry| entry.id)
            .collect::<Vec<_>>(),
        vec![kept, newest]
    );
    store.clear().unwrap();
    assert_eq!(store.list("permanent", 0).unwrap()[0].id, kept);
    assert_eq!(
        store.read(kept, 0, "public.utf8-plain-text").unwrap(),
        b"kept payload"
    );
    store.delete(kept).unwrap();
    assert!(store.list("permanent", 0).unwrap().is_empty());
    assert!(store.list("", 0).unwrap().is_empty());
}

#[test]
fn duplicate_captures_preserve_pin_and_name_after_reopening() {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let path =
        std::env::temp_dir().join(format!("mnevo-pins-{}-{nonce}.sqlite", std::process::id()));
    let repeated = {
        let mut store = Store::open(&path).unwrap();
        let id = entry(&mut store, "First title", b"same exact bytes");
        json_call(&mut store, "rename", id, "Daily Note").unwrap();
        let repeated = entry(&mut store, "Recopied title", b"same exact bytes");
        assert_ne!(id, repeated);
        assert!(store.read(id, 0, "public.utf8-plain-text").is_err());
        repeated
    };
    {
        let mut store = Store::open(&path).unwrap();
        let rows = json_call(&mut store, "list", 0, "daily note").unwrap();
        assert_eq!(rows.as_array().unwrap().len(), 1);
        assert_eq!(rows[0]["id"], repeated);
        assert_eq!(rows[0]["pinned"], true);
        assert_eq!(rows[0]["title"], "Daily Note");
        assert_eq!(
            store.read(repeated, 0, "public.utf8-plain-text").unwrap(),
            b"same exact bytes"
        );
        store.compact().unwrap();
        assert_eq!(store.list("daily", 0).unwrap().len(), 1);
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn snippet_mutations_validate_names_and_refuse_unfinished_captures() {
    let mut store = Store::open(Path::new(":memory:")).unwrap();
    let id = entry(&mut store, "Original", b"original");
    for name in [
        "two\nlines".to_owned(),
        "bad\u{7}name".to_owned(),
        "é".repeat(161),
    ] {
        assert!(json_call(&mut store, "rename", id, &name).is_err());
    }
    json_call(&mut store, "rename", id, &"é".repeat(160)).unwrap();
    assert!(json_call(&mut store, "rename", id + 1, "Missing").is_err());
    assert!(json_call(&mut store, "pin", id + 1, "").is_err());
    store.begin("Pending", "Text").unwrap();
    assert!(json_call(&mut store, "rename", id, "Changed").is_err());
    assert!(json_call(&mut store, "pin", id, "").is_err());
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].title, "é".repeat(160));
}

#[test]
fn page_dispatch_rejects_malformed_requests_and_null_query_strings() {
    let mut store = Store::open(Path::new(":memory:")).unwrap();
    for request in [
        "not json",
        r#"{"query":"","before":{"pinned":true,"id":0}}"#,
        r#"{"query":"","before":{"pinned":false,"id":-1}}"#,
    ] {
        assert!(json_call(&mut store, "page", 0, request).is_err());
    }
    let handle = (&mut store as *mut Store).cast();
    for operation in ["page", "rename"] {
        let operation = CString::new(operation).unwrap();
        assert!(unsafe { ck_json(handle, operation.as_ptr(), 1, std::ptr::null()) }.is_null());
    }
    let id = entry(&mut store, "Original", b"original");
    let pin = CString::new("pin").unwrap();
    let result = unsafe { ck_json(handle, pin.as_ptr(), id, std::ptr::null()) };
    assert!(!result.is_null());
    unsafe { ck_string_free(result) };
}
