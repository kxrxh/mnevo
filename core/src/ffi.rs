//! C ABI ownership: handles stay on one queue; returned buffers are released with ck_*_free.

use crate::{html_plain, Error, Result, Store, MAX_REPRESENTATION};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::Path;

thread_local! { static ERROR: RefCell<CString> = RefCell::new(CString::default()); }

fn failure(error: impl std::fmt::Display) {
    ERROR.with(|slot| {
        *slot.borrow_mut() = CString::new(error.to_string().replace('\0', " ")).unwrap_or_default()
    });
}

unsafe fn text<'a>(handle: *const c_char) -> Result<&'a str> {
    if handle.is_null() {
        return Err(Error::InvalidInput("null string"));
    }
    Ok(CStr::from_ptr(handle).to_str()?)
}

unsafe fn store<'a>(handle: *mut c_void) -> Result<&'a mut Store> {
    (handle as *mut Store)
        .as_mut()
        .ok_or(Error::InvalidInput("null store"))
}

fn status(result: Result<()>) -> i32 {
    match result {
        Ok(()) => 1,
        Err(error) => {
            failure(error);
            0
        }
    }
}

#[no_mangle]
extern "C" fn ck_error() -> *const c_char {
    ERROR.with(|slot| slot.borrow().as_ptr())
}

#[no_mangle]
unsafe extern "C" fn ck_open(path: *const c_char) -> *mut c_void {
    match text(path).and_then(|path| Store::open(Path::new(path))) {
        Ok(store) => Box::into_raw(Box::new(store)).cast(),
        Err(error) => {
            failure(error);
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

#[no_mangle]
unsafe extern "C" fn ck_begin(
    handle: *mut c_void,
    title: *const c_char,
    kind: *const c_char,
) -> i32 {
    status((|| store(handle)?.begin(text(title)?, text(kind)?))())
}

#[no_mangle]
unsafe extern "C" fn ck_add(
    handle: *mut c_void,
    item: u32,
    kind: *const c_char,
    data: *const u8,
    len: usize,
) -> i32 {
    status((|| {
        if len > MAX_REPRESENTATION || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid clipboard data length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(handle)?.add(item, text(kind)?, bytes)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_commit(handle: *mut c_void) -> i64 {
    match store(handle).and_then(Store::commit) {
        Ok(id) => id,
        Err(error) => {
            failure(error);
            0
        }
    }
}

#[no_mangle]
unsafe extern "C" fn ck_abort(handle: *mut c_void) -> i32 {
    status(store(handle).and_then(Store::abort))
}

#[no_mangle]
unsafe extern "C" fn ck_json(
    handle: *mut c_void,
    op: *const c_char,
    id: i64,
    query: *const c_char,
) -> *mut c_char {
    let result: Result<String> = (|| {
        let store = store(handle)?;
        let value = match text(op)? {
            "list" => serde_json::to_value(store.list(text(query)?, id)?)?,
            "list-page" => serde_json::to_value(store.list_page(text(query)?, id)?)?,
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
            "prune-plan" => serde_json::json!({"delete_count":store.prune_plan(id)?}),
            "prune" => serde_json::json!({"deleted_count":store.prune(id)?}),
            "compact" => {
                store.compact()?;
                serde_json::json!({"ok":true})
            }
            "checkpoint" => {
                store.checkpoint()?;
                serde_json::json!({})
            }
            _ => return Err(Error::InvalidInput("unknown operation")),
        };
        Ok(serde_json::to_string(&value)?)
    })();
    match result.and_then(|json| Ok(CString::new(json)?)) {
        Ok(value) => value.into_raw(),
        Err(error) => {
            failure(error);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
unsafe extern "C" fn ck_string_free(handle: *mut c_char) {
    if !handle.is_null() {
        drop(CString::from_raw(handle));
    }
}

#[no_mangle]
unsafe extern "C" fn ck_read(
    handle: *mut c_void,
    id: i64,
    item: u32,
    kind: *const c_char,
    len: *mut usize,
) -> *mut u8 {
    if len.is_null() {
        failure("null output length");
        return std::ptr::null_mut();
    }
    match (|| store(handle)?.read(id, item, text(kind)?))() {
        Ok(data) => {
            let bytes = data.into_boxed_slice();
            *len = bytes.len();
            Box::into_raw(bytes).cast()
        }
        Err(error) => {
            *len = 0;
            failure(error);
            std::ptr::null_mut()
        }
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

#[no_mangle]
unsafe extern "C" fn ck_set_thumbnail(handle: *mut c_void, data: *const u8, len: usize) -> i32 {
    status((|| {
        if len > 128 * 1024 || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid thumbnail length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(handle)?.set_thumbnail(bytes)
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
    status((|| {
        if len > 4 * 1024 * 1024 || (len > 0 && data.is_null()) {
            return Err(Error::InvalidInput("invalid preview length"));
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(handle)?.set_preview(text(kind)?, text(detail)?, bytes)
    })())
}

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
            failure(error);
            std::ptr::null_mut()
        }
    }
}

#[cfg(test)]
mod tests;
