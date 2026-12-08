use super::{insert, store};
use crate::Error;

#[test]
fn failed_capture_keeps_sqlite_code_and_can_be_aborted() {
    let mut store = store();

    let previous = insert(&mut store, "Previous", b"keep");

    store.begin("Pending", "Text").unwrap();
    store.add(0, "public.utf8-plain-text", b"first").unwrap();
    let error = store
        .add(0, "public.utf8-plain-text", b"second")
        .unwrap_err();
    let Error::Database { operation, source } = error else {
        panic!("expected a database error");
    };
    assert_eq!(operation, "capture/insert_rep.sql");
    assert_eq!(
        source.sqlite_error_code(),
        Some(rusqlite::ErrorCode::ConstraintViolation)
    );
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap()[0].id, previous);
    insert(&mut store, "Next", b"next");
    assert_eq!(store.list("", 0).unwrap().len(), 2);
}

#[test]
fn row_conversion_failures_identify_the_query_without_payload_contents() {
    let mut store = store();

    insert(&mut store, "Test", b"private fixture contents");
    store
        .db
        .execute("UPDATE clips SET title = X'00'", [])
        .unwrap();
    let error = store.list("", 0).unwrap_err();
    assert!(matches!(
        error,
        Error::Database {
            operation: "history/list.sql",
            source: rusqlite::Error::InvalidColumnType(..)
        }
    ));
    assert!(!error.to_string().contains("private fixture contents"));
}

#[test]
fn cached_queries_release_bound_clipboard_values() {
    let mut store = store();

    let id = insert(&mut store, "Test", b"private fixture contents");
    store.read(id, 0, "public.utf8-plain-text").unwrap();
    let mut statement = super::super::sql::READ_PAYLOAD.prepare(&store.db).unwrap();
    assert!(statement.raw_query().next().unwrap().is_none());
}
