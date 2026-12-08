use super::{insert, store};
use crate::Error;

#[test]
fn failed_capture_keeps_sqlite_code_and_can_be_aborted() {
    let mut s = store();
    let previous = insert(&mut s, "Previous", b"keep");
    s.begin("Pending", "Text").unwrap();
    s.add(0, "public.utf8-plain-text", b"first").unwrap();
    let error = s.add(0, "public.utf8-plain-text", b"second").unwrap_err();
    let Error::Database { operation, source } = error else {
        panic!("expected a database error");
    };
    assert_eq!(operation, "capture/insert_rep.sql");
    assert_eq!(
        source.sqlite_error_code(),
        Some(rusqlite::ErrorCode::ConstraintViolation)
    );
    s.abort().unwrap();
    assert_eq!(s.list("", 0).unwrap()[0].id, previous);
    insert(&mut s, "Next", b"next");
    assert_eq!(s.list("", 0).unwrap().len(), 2);
}

#[test]
fn row_conversion_failures_identify_the_query_without_payload_contents() {
    let mut s = store();
    insert(&mut s, "Test", b"private fixture contents");
    s.db.execute("UPDATE clips SET title = X'00'", []).unwrap();
    let error = s.list("", 0).unwrap_err();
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
    let mut s = store();
    let id = insert(&mut s, "Test", b"private fixture contents");
    s.read(id, 0, "public.utf8-plain-text").unwrap();
    let mut statement = super::super::sql::READ_PAYLOAD.prepare(&s.db).unwrap();
    assert!(statement.raw_query().next().unwrap().is_none());
}
