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
pub struct Diagnostic {
    code: Text,
    severity: u32,
    location: usize,
    length: usize,
}
#[repr(C)]
pub struct Conversion {
    text: Text,
    diagnostics: *const Diagnostic,
    count: usize,
}

impl From<super::Conversion> for Conversion {
    fn from(result: super::Conversion) -> Self {
        let bytes = result.text.into_bytes().into_boxed_slice();
        let diagnostics: Box<[_]> = result
            .diagnostics
            .into_iter()
            .map(|d| Diagnostic {
                code: d.code.name().into(),
                severity: d.code.severity() as u32,
                location: d.location,
                length: d.length,
            })
            .collect();
        let len = bytes.len();
        let count = diagnostics.len();
        Self {
            text: Text {
                ptr: Box::into_raw(bytes).cast(),
                len,
            },
            diagnostics: Box::into_raw(diagnostics).cast(),
            count,
        }
    }
}

fn invalid() -> Conversion {
    super::Conversion::failure(super::Code::Invalid).into()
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
    tw_convert_with_spacing(e, p, n, true)
}
#[no_mangle]
pub unsafe extern "C" fn tw_convert_with_spacing(
    e: Option<&Engine>,
    p: *const u8,
    n: usize,
    auto_spacing: bool,
) -> Conversion {
    let (Some(e), Some(input)) = (e, utf8(p, n)) else {
        return invalid();
    };
    catch_unwind(|| e.convert_with_spacing(input, auto_spacing).into())
        .unwrap_or_else(|_| invalid())
}
#[no_mangle]
pub unsafe extern "C" fn tw_release(result: Conversion) {
    if !result.diagnostics.is_null() {
        drop(Box::from_raw(ptr::slice_from_raw_parts_mut(
            result.diagnostics.cast_mut(),
            result.count,
        )))
    }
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
        let compact = tw_convert_with_spacing(handle.as_ref(), b"x=1".as_ptr(), 3, false);
        assert_eq!(utf8(compact.text.ptr, compact.text.len), Some("𝑥=1"));
        assert_eq!(compact.count, 0);
        tw_release(compact);
        let default = tw_convert(handle.as_ref(), b"x=1".as_ptr(), 3);
        assert_eq!(utf8(default.text.ptr, default.text.len), Some("𝑥 = 1"));
        tw_release(default);
        for _ in 0..500 {
            let bad = tw_convert(handle.as_ref(), [0xffu8].as_ptr(), 1);
            assert_eq!(bad.count, 1);
            assert_eq!((*bad.diagnostics).severity, 2);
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
