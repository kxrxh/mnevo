//! C bridge used by Swift: one handle stays on one storage queue.
//! Returned strings and byte buffers belong to Rust until their matching `ck_*_free` call.

use crate::store::Limits;
use crate::{html_plain, Error, HistoryCursor, Result, Store, MAX_REPRESENTATION};
use serde::Deserialize;
use std::cell::{Cell, RefCell};
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::Path;

// Errors are borrowed by Swift on the same thread that made the failing call.
thread_local! {
    static RETRYABLE: Cell<bool> = const { Cell::new(false) };
    static LAST_ERROR: RefCell<CString> = RefCell::new(CString::default());
}

fn record_error(error: Error) {
    let transient = match &error {
        Error::Database { source, .. } => matches!(
            source.sqlite_error_code(),
            Some(
                rusqlite::ErrorCode::DatabaseBusy
                    | rusqlite::ErrorCode::DatabaseLocked
                    | rusqlite::ErrorCode::SystemIoFailure
            )
        ),
        Error::DatabaseBusy => true,
        Error::Io(source) => matches!(
            source.kind(),
            std::io::ErrorKind::Interrupted
                | std::io::ErrorKind::WouldBlock
                | std::io::ErrorKind::TimedOut
        ),
        _ => false,
    };
    RETRYABLE.set(transient);
    LAST_ERROR.with(|slot| {
        *slot.borrow_mut() = CString::new(error.to_string().replace('\0', " ")).unwrap_or_default()
    });
}

// The caller keeps the NUL-terminated input alive for the returned borrow.
unsafe fn borrow_text<'a>(handle: *const c_char) -> Result<&'a str> {
    if handle.is_null() {
        return Err(Error::InvalidInput("null string"));
    }
    Ok(CStr::from_ptr(handle).to_str()?)
}

// The caller keeps the handle alive and grants exclusive access on its storage queue.
unsafe fn borrow_store<'a>(handle: *mut c_void) -> Result<&'a mut Store> {
    (handle as *mut Store)
        .as_mut()
        .ok_or(Error::InvalidInput("null store"))
}

fn status_code(result: Result<()>) -> i32 {
    match result {
        Ok(()) => 1,
        Err(error) => {
            record_error(error);
            0
        }
    }
}

// Store lifetime and the last error

#[no_mangle]
extern "C" fn ck_error_retryable() -> i32 {
    i32::from(RETRYABLE.get())
}

#[no_mangle]
extern "C" fn ck_error() -> *const c_char {
    LAST_ERROR.with(|slot| slot.borrow().as_ptr())
}

#[no_mangle]
unsafe extern "C" fn ck_open(path: *const c_char) -> *mut c_void {
    match borrow_text(path).and_then(|path| Store::open(Path::new(path))) {
        Ok(store) => Box::into_raw(Box::new(store)).cast(),
        Err(error) => {
            record_error(error);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
unsafe extern "C" fn ck_close(handle: *mut c_void) {
    if !handle.is_null() {
        drop(Box::from_raw(handle as *mut Store));
    }
}

// Capture transaction

#[no_mangle]
unsafe extern "C" fn ck_begin(
    handle: *mut c_void,
    title: *const c_char,
    kind: *const c_char,
) -> i32 {
    status_code((|| {
        borrow_store(handle)?.begin(borrow_text(title)?, borrow_text(kind)?)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_add(
    handle: *mut c_void,
    item: u32,
    kind: *const c_char,
    data: *const u8,
    len: usize,
) -> i32 {
    status_code((|| {
        if len > MAX_REPRESENTATION || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid clipboard data length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        borrow_store(handle)?.add(item, borrow_text(kind)?, bytes)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_commit(handle: *mut c_void) -> i64 {
    ck_commit_with_limit(handle, 0)
}

#[no_mangle]
unsafe extern "C" fn ck_commit_with_limit(handle: *mut c_void, max_items: i64) -> i64 {
    ck_commit_with_limits(handle, max_items, 0, 0)
}

#[no_mangle]
unsafe extern "C" fn ck_commit_with_limits(
    handle: *mut c_void,
    items: i64,
    bytes: i64,
    days: i64,
) -> i64 {
    match borrow_store(handle)
        .and_then(|store| store.commit_with_limits(Limits { items, bytes, days }))
    {
        Ok(id) => id,
        Err(error) => {
            record_error(error);
            0
        }
    }
}

#[no_mangle]
unsafe extern "C" fn ck_abort(handle: *mut c_void) -> i32 {
    status_code(borrow_store(handle).and_then(Store::abort))
}

// Metadata queries and maintenance operations

#[no_mangle]
unsafe extern "C" fn ck_json(
    handle: *mut c_void,
    operation: *const c_char,
    id: i64,
    query: *const c_char,
) -> *mut c_char {
    let result: Result<String> = (|| {
        let store = borrow_store(handle)?;
        let operation = borrow_text(operation)?;
        let value = dispatch_json_operation(store, operation, id, query)?;
        Ok(serde_json::to_string(&value)?)
    })();

    match result.and_then(|json| Ok(CString::new(json)?)) {
        Ok(value) => value.into_raw(),
        Err(error) => {
            record_error(error);
            std::ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PageRequest {
    query: String,
    before: Option<HistoryCursor>,
}

// Borrow the query pointer only for operations with a text argument.
unsafe fn dispatch_json_operation(
    store: &mut Store,
    operation: &str,
    id: i64,
    query: *const c_char,
) -> Result<serde_json::Value> {
    let value = match operation {
        "list" => serde_json::to_value(store.list(borrow_text(query)?, id)?)?,
        "list-page" => serde_json::to_value(store.list_page(borrow_text(query)?, id)?)?,
        "page" => {
            let request = borrow_text(query)?;
            if request.len() > 8192 {
                return Err(Error::LimitExceeded(
                    "history page request exceeds size limit",
                ));
            }
            let request: PageRequest = serde_json::from_str(request)?;
            serde_json::to_value(store.page_after(&request.query, request.before)?)?
        }
        "plan-limits" | "apply-limits" | "unpin-with-limits" => {
            let limits: Limits = serde_json::from_str(borrow_text(query)?)?;
            match operation {
                "plan-limits" => serde_json::json!({"delete_count": store.plan_limits(limits)?}),
                "apply-limits" => serde_json::json!({"deleted_count": store.apply_limits(limits)?}),
                _ => {
                    store.set_pinned_with_limits(id, false, limits)?;
                    serde_json::json!({})
                }
            }
        }
        "unpin-with-limit" => {
            let limit: i64 = serde_json::from_str(borrow_text(query)?)?;
            store.set_pinned_with_limit(id, false, limit)?;
            serde_json::json!({})
        }
        "pin" | "unpin" => {
            store.set_pinned(id, operation == "pin")?;
            serde_json::json!({})
        }
        "rename" => {
            store.rename(id, borrow_text(query)?)?;
            serde_json::json!({})
        }
        "preview-info" => store.preview_info(id)?,
        "representations" => serde_json::to_value(store.representations(id)?)?,
        "delete" => {
            store.delete(id)?;
            serde_json::json!({})
        }
        "clear" => {
            store.clear()?;
            serde_json::json!({})
        }
        "stats" => store.stats()?,
        "prune-plan" => serde_json::json!({"delete_count": store.prune_plan(id)?}),
        "prune" => serde_json::json!({"deleted_count": store.prune(id)?}),
        "compact" => {
            store.compact()?;
            serde_json::json!({"ok": true})
        }
        "checkpoint" => {
            store.checkpoint()?;
            serde_json::json!({})
        }
        _ => return Err(Error::InvalidInput("unknown operation")),
    };
    Ok(value)
}

// Original bytes and display assets

#[no_mangle]
unsafe extern "C" fn ck_read(
    handle: *mut c_void,
    id: i64,
    item: u32,
    kind: *const c_char,
    len: *mut usize,
) -> *mut u8 {
    if len.is_null() {
        record_error(Error::InvalidInput("null output length"));
        return std::ptr::null_mut();
    }
    match (|| borrow_store(handle)?.read(id, item, borrow_text(kind)?))() {
        Ok(data) => {
            let bytes = data.into_boxed_slice();
            *len = bytes.len();
            Box::into_raw(bytes).cast()
        }
        Err(error) => {
            *len = 0;
            record_error(error);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
unsafe extern "C" fn ck_set_thumbnail(handle: *mut c_void, data: *const u8, len: usize) -> i32 {
    status_code((|| {
        if len > 128 * 1024 || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid thumbnail length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        borrow_store(handle)?.set_thumbnail(bytes)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_set_preview(
    handle: *mut c_void,
    kind: *const c_char,
    detail: *const c_char,
    data: *const u8,
    len: usize,
) -> i32 {
    status_code((|| {
        if len > 4 * 1024 * 1024 || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid preview length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        borrow_store(handle)?.set_preview(borrow_text(kind)?, borrow_text(detail)?, bytes)
    })())
}

// Bounded HTML-to-text conversion

#[no_mangle]
unsafe extern "C" fn ck_plain_html(data: *const u8, len: usize) -> *mut c_char {
    let result: Result<CString> = (|| {
        if len > 256 * 1024 || (len > 0 && data.is_null()) {
            return Err(Error::LimitExceeded("HTML extraction limit exceeded"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        Ok(CString::new(html_plain(bytes)?.replace('\0', " "))?)
    })();
    match result {
        Ok(value) => value.into_raw(),
        Err(error) => {
            record_error(error);
            std::ptr::null_mut()
        }
    }
}

// Release only buffers returned by this bridge, using their original pointer and length.

#[no_mangle]
unsafe extern "C" fn ck_string_free(handle: *mut c_char) {
    if !handle.is_null() {
        drop(CString::from_raw(handle));
    }
}

#[no_mangle]
unsafe extern "C" fn ck_bytes_free(handle: *mut u8, len: usize) {
    if !handle.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(
            handle, len,
        )));
    }
}

#[cfg(test)]
mod tests;
