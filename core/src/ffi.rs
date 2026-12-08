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
            "list-page" => serde_json::to_value(s.list_page(text(query)?, id)?)?,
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
            "prune-plan" => serde_json::json!({"delete_count":s.prune_plan(id)?}),
            "prune" => serde_json::json!({"deleted_count":s.prune(id)?}),
            "compact" => {
                s.compact()?;
                serde_json::json!({"ok":true})
            }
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

#[cfg(test)]
mod tests {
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
        let op = CString::new("prune").unwrap();
        assert!(unsafe { ck_json(handle, op.as_ptr(), -1, query.as_ptr()) }.is_null());
        assert!(unsafe { CStr::from_ptr(ck_error()) }
            .to_string_lossy()
            .contains("negative"));
    }
}
