//! C ABI. The Swift @MainActor owner keeps the handle alive throughout calls.
//! Input buffers are valid for one call only; no previous formula is retained.
use super::Engine;
use std::{
    panic::{catch_unwind, AssertUnwindSafe},
    ptr, slice, str,
};

impl Default for Text {
    fn default() -> Self {
        Self {
            ptr: ptr::null(),
            len: 0,
        }
    }
}
#[repr(C)]
pub struct Text {
    ptr: *const u8,
    len: usize,
}
impl From<&str> for Text {
    fn from(s: &str) -> Self {
        Self {
            ptr: s.as_ptr(),
            len: s.len(),
        }
    }
}
#[repr(C)]
#[derive(Default)]
pub struct Hint {
    name: Text,
    insert: Text,
    glyph: Text,
    detail: Text,
    rank: usize,
}
impl Default for Indices {
    fn default() -> Self {
        Self {
            ptr: ptr::null(),
            len: 0,
        }
    }
}
#[repr(C)]
pub struct Indices {
    ptr: *const u32,
    len: usize,
}
#[repr(C)]
pub struct Conversion {
    text: Text,
    warning: Text,
}

impl Conversion {
    fn new(s: String, warning: &'static str) -> Self {
        let bytes = s.into_bytes().into_boxed_slice();
        let len = bytes.len();
        let ptr = Box::into_raw(bytes) as *const u8;
        Self {
            text: Text { ptr, len },
            warning: warning.into(),
        }
    }
    fn error() -> Self {
        Self {
            text: Text::default(),
            warning: "수식 구문을 확인하세요".into(),
        }
    }
}

// Safety: the caller supplies length readable bytes in a single allocation.
unsafe fn utf8<'a>(p: *const u8, n: usize) -> Option<&'a str> {
    if n == 0 {
        return Some("");
    }
    if p.is_null() || n > isize::MAX as usize {
        return None;
    }
    str::from_utf8(slice::from_raw_parts(p, n)).ok()
}

#[no_mangle]
pub extern "C" fn tw_create(italic: bool) -> *mut Engine {
    catch_unwind(|| {
        Engine::new(italic)
            .map(|e| Box::into_raw(Box::new(e)))
            .unwrap_or(ptr::null_mut())
    })
    .unwrap_or(ptr::null_mut())
}
#[no_mangle]
pub unsafe extern "C" fn tw_destroy(p: *mut Engine) {
    if !p.is_null() {
        drop(Box::from_raw(p))
    }
}
#[no_mangle]
pub extern "C" fn tw_count(e: Option<&Engine>) -> usize {
    e.map_or(0, Engine::count)
}
#[no_mangle]
pub extern "C" fn tw_hint(e: Option<&Engine>, i: usize) -> Hint {
    let Some(h) = e.and_then(|e| e.dict.hints.get(i)) else {
        return Hint::default();
    };
    Hint {
        name: h.name.as_str().into(),
        insert: h.insert.as_str().into(),
        glyph: h.glyph.as_str().into(),
        detail: h.detail.as_str().into(),
        rank: h.rank,
    }
}
#[no_mangle]
pub unsafe extern "C" fn tw_matching(e: Option<&mut Engine>, p: *const u8, n: usize) -> Indices {
    let (Some(e), Some(query)) = (e, utf8(p, n)) else {
        return Indices::default();
    };
    catch_unwind(AssertUnwindSafe(|| {
        e.ids = e.matching(query);
        Indices {
            ptr: e.ids.as_ptr(),
            len: e.ids.len(),
        }
    }))
    .unwrap_or_default()
}
#[no_mangle]
pub unsafe extern "C" fn tw_convert(e: Option<&Engine>, p: *const u8, n: usize) -> Conversion {
    let (Some(e), Some(input)) = (e, utf8(p, n)) else {
        return Conversion::error();
    };
    catch_unwind(|| {
        let (out, warning) = e.convert(input);
        Conversion::new(out, warning)
    })
    .unwrap_or_else(|_| Conversion::error())
}
#[no_mangle]
pub unsafe extern "C" fn tw_release(result: Conversion) {
    let text = result.text;
    if !text.ptr.is_null() {
        drop(Box::from_raw(ptr::slice_from_raw_parts_mut(
            text.ptr as *mut u8,
            text.len,
        )))
    }
}

#[cfg(test)]
#[test]
fn bridge_checks_bad_input_and_frees_every_result() {
    unsafe {
        let handle = tw_create(true);
        assert!(!handle.is_null());
        assert_eq!(tw_count(handle.as_ref()), 899);
        assert!(tw_hint(handle.as_ref(), usize::MAX).name.ptr.is_null());
        for _ in 0..500 {
            let bad = tw_convert(handle.as_ref(), [0xffu8].as_ptr(), 1);
            assert!(bad.warning.len > 0);
            tw_release(bad);
            let empty = tw_convert(handle.as_ref(), ptr::null(), 0);
            assert_eq!(empty.text.len, 0);
            tw_release(empty);
            let v = tw_convert(handle.as_ref(), b"\\alpha".as_ptr(), 6);
            assert_eq!(
                std::slice::from_raw_parts(v.text.ptr, v.text.len),
                "𝛼".as_bytes()
            );
            tw_release(v);
        }
        tw_destroy(handle);
    }
}
