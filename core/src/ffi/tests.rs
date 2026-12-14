use super::*;

#[test]
fn paging_json_reports_more_without_changing_legacy_list_shape() {
    let mut s = Store::open(Path::new(":memory:")).unwrap();
    for index in 0..51 {
        s.begin("Paging", "Text").unwrap();
        s.add(0, "public.utf8-plain-text", index.to_string().as_bytes())
            .unwrap();
        s.commit().unwrap();
    }
    let handle = (&mut s as *mut Store).cast();
    let query = CString::new("").unwrap();
    let call = |op: &str, before| {
        let op = CString::new(op).unwrap();
        let pointer = unsafe { ck_json(handle, op.as_ptr(), before, query.as_ptr()) };
        assert!(
            !pointer.is_null(),
            "{}",
            unsafe { CStr::from_ptr(ck_error()) }.to_string_lossy()
        );
        let value: serde_json::Value =
            serde_json::from_slice(unsafe { CStr::from_ptr(pointer) }.to_bytes()).unwrap();
        unsafe { ck_string_free(pointer) };
        value
    };

    let first = call("list-page", 0);
    let entries = first["entries"].as_array().unwrap();
    assert_eq!(entries.len(), 50);
    assert_eq!(first["has_more"], true);
    let before = entries.last().unwrap()["id"].as_i64().unwrap();
    let last = call("list-page", before);
    assert_eq!(last["entries"].as_array().unwrap().len(), 1);
    assert_eq!(last["has_more"], false);
    assert_eq!(call("list", 0).as_array().unwrap().len(), 50);
}

#[test]
fn maintenance_json_dispatch_returns_counts_and_rejects_negative_limits() {
    let mut s = Store::open(Path::new(":memory:")).unwrap();
    for text in [b"one", b"two"] {
        s.begin("Entry", "Text").unwrap();
        s.add(0, "public.utf8-plain-text", text).unwrap();
        s.commit().unwrap();
    }
    let handle = (&mut s as *mut Store).cast();
    let query = CString::new("").unwrap();
    let call = |op: &str, limit| {
        let op = CString::new(op).unwrap();
        let pointer = unsafe { ck_json(handle, op.as_ptr(), limit, query.as_ptr()) };
        assert!(
            !pointer.is_null(),
            "{}",
            unsafe { CStr::from_ptr(ck_error()) }.to_string_lossy()
        );
        let value: serde_json::Value =
            serde_json::from_slice(unsafe { CStr::from_ptr(pointer) }.to_bytes()).unwrap();
        unsafe { ck_string_free(pointer) };
        value
    };

    assert_eq!(call("prune-plan", 1), serde_json::json!({"delete_count":1}));
    assert_eq!(s.list("", 0).unwrap().len(), 2);
    assert_eq!(call("prune", 1), serde_json::json!({"deleted_count":1}));
    assert_eq!(s.list("", 0).unwrap().len(), 1);
    assert_eq!(call("compact", 0), serde_json::json!({"ok":true}));

    let operation = CString::new("prune").unwrap();
    assert!(unsafe { ck_json(handle, operation.as_ptr(), -1, query.as_ptr()) }.is_null());
    assert!(unsafe { CStr::from_ptr(ck_error()) }
        .to_string_lossy()
        .contains("negative"));
}

mod snippets;

#[test]
fn retry_classification_tracks_the_last_failure() {
    record_error(Error::DatabaseBusy);
    assert_eq!(ck_error_retryable(), 1);
    record_error(Error::LimitExceeded("permanent"));
    assert_eq!(ck_error_retryable(), 0);
}
