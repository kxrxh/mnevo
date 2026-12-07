use super::*;
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr, CString};
thread_local! { static ERROR: RefCell<CString> = RefCell::new(CString::default()); }
fn failure(e: impl std::fmt::Display) {
    ERROR.with(|v| {
        *v.borrow_mut() = CString::new(e.to_string().replace('\0', " ")).unwrap_or_default()
    });
}
unsafe fn text<'a>(p: *const c_char) -> Result<&'a str> {
    if p.is_null() {
        return Err("null string".into());
    }
    Ok(CStr::from_ptr(p).to_str()?)
}
unsafe fn store<'a>(p: *mut c_void) -> Result<&'a mut Store> {
    (p as *mut Store)
        .as_mut()
        .ok_or_else(|| "null store".into())
}
fn status(r: Result<()>) -> i32 {
    match r {
        Ok(()) => 1,
        Err(e) => {
            failure(e);
            0
        }
    }
}
#[no_mangle]
extern "C" fn ck_error() -> *const c_char {
    ERROR.with(|v| v.borrow().as_ptr())
}
#[no_mangle]
unsafe extern "C" fn ck_open(path: *const c_char) -> *mut c_void {
    match text(path).and_then(|s| Store::open(Path::new(s))) {
        Ok(s) => Box::into_raw(Box::new(s)).cast(),
        Err(e) => {
            failure(e);
            std::ptr::null_mut()
        }
    }
}
#[no_mangle]
unsafe extern "C" fn ck_close(p: *mut c_void) {
    if !p.is_null() {
        drop(Box::from_raw(p as *mut Store));
    }
}
#[no_mangle]
unsafe extern "C" fn ck_begin(p: *mut c_void, title: *const c_char, kind: *const c_char) -> i32 {
    status((|| store(p)?.begin(text(title)?, text(kind)?))())
}
#[no_mangle]
unsafe extern "C" fn ck_add(
    p: *mut c_void,
    item: u32,
    kind: *const c_char,
    data: *const u8,
    len: usize,
) -> i32 {
    status((|| {
        if len > MAX_REPRESENTATION || (len > 0 && data.is_null()) {
            return Err("invalid clipboard data length".into());
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(p)?.add(item, text(kind)?, bytes)
    })())
}
#[no_mangle]
unsafe extern "C" fn ck_commit(p: *mut c_void) -> i64 {
    match store(p).and_then(Store::commit) {
        Ok(id) => id,
        Err(e) => {
            failure(e);
            0
        }
    }
}
#[no_mangle]
unsafe extern "C" fn ck_abort(p: *mut c_void) -> i32 {
    status(store(p).and_then(Store::abort))
}
#[no_mangle]
unsafe extern "C" fn ck_json(
    p: *mut c_void,
    op: *const c_char,
    id: i64,
    query: *const c_char,
) -> *mut c_char {
    let r: Result<String> = (|| {
        let s = store(p)?;
        let v = match text(op)? {
            "list" => serde_json::to_value(s.list(text(query)?, id)?)?,
            "preview-info" => s.preview_info(id)?,
            "representations" => serde_json::to_value(s.representations(id)?)?,
            "delete" => {
                s.delete(id)?;
                serde_json::json!({})
            }
            "clear" => {
                s.clear()?;
                serde_json::json!({})
            }
            "stats" => s.stats()?,
            "checkpoint" => {
                s.checkpoint()?;
                serde_json::json!({})
            }
            _ => return Err("unknown operation".into()),
        };
        Ok(serde_json::to_string(&v)?)
    })();
    match r.and_then(|s| Ok(CString::new(s)?)) {
        Ok(s) => s.into_raw(),
        Err(e) => {
            failure(e);
            std::ptr::null_mut()
        }
    }
}
#[no_mangle]
unsafe extern "C" fn ck_string_free(p: *mut c_char) {
    if !p.is_null() {
        drop(CString::from_raw(p));
    }
}
#[no_mangle]
unsafe extern "C" fn ck_read(
    p: *mut c_void,
    id: i64,
    item: u32,
    kind: *const c_char,
    len: *mut usize,
) -> *mut u8 {
    if len.is_null() {
        failure("null output length");
        return std::ptr::null_mut();
    }
    match (|| store(p)?.read(id, item, text(kind)?))() {
        Ok(data) => {
            let bytes = data.into_boxed_slice();
            *len = bytes.len();
            Box::into_raw(bytes).cast()
        }
        Err(e) => {
            *len = 0;
            failure(e);
            std::ptr::null_mut()
        }
    }
}
#[no_mangle]
unsafe extern "C" fn ck_bytes_free(p: *mut u8, len: usize) {
    if !p.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, len)));
    }
}

#[no_mangle]
unsafe extern "C" fn ck_set_thumbnail(p: *mut c_void, data: *const u8, len: usize) -> i32 {
    status((|| {
        if len > 128 * 1024 || (len > 0 && data.is_null()) {
            return Err("invalid thumbnail length".into());
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(p)?.set_thumbnail(bytes)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_set_preview(
    p: *mut c_void,
    kind: *const c_char,
    detail: *const c_char,
    data: *const u8,
    len: usize,
) -> i32 {
    status((|| {
        if len > 4 * 1024 * 1024 || (len > 0 && data.is_null()) {
            return Err("invalid preview length".into());
        }
        let bytes = if len == 0 {
            &[]
        } else {
            std::slice::from_raw_parts(data, len)
        };
        store(p)?.set_preview(text(kind)?, text(detail)?, bytes)
    })())
}

#[no_mangle]
unsafe extern "C" fn ck_plain_html(data: *const u8, len: usize) -> *mut c_char {
    let result: Result<CString> = (|| {
        if len > 256 * 1024 || (len > 0 && data.is_null()) {
            return Err("HTML extraction limit exceeded".into());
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
        Err(e) => {
            failure(e);
            std::ptr::null_mut()
        }
    }
}
