//! Minimal stand-ins for the shared runtime types the two port modules
//! import. Written from their call sites, not copied.
use std::ffi::{CStr, c_char};

pub type HRESULT = i32;
pub const S_OK: HRESULT = 0;

#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Guid {
    pub data1: u32,
    pub data2: u16,
    pub data3: u16,
    pub data4: [u8; 8],
}

impl Guid {
    pub const fn new(data1: u32, data2: u16, data3: u16, data4: [u8; 8]) -> Guid {
        Guid { data1, data2, data3, data4 }
    }
}

/// An object as the title sees it: its method table first.
#[repr(C)]
pub struct Object {
    pub vtable: *const *const (),
    pub area: &'static str,
}

// SAFETY: a static table of function addresses.
unsafe impl Sync for Object {}

impl Object {
    pub const fn new<const N: usize>(area: &'static str, methods: &'static Methods<N>) -> Object {
        Object { vtable: methods.0.as_ptr(), area }
    }

    /// The function in `slot` (byte offset / 8), as the title calls it.
    pub fn slot(&self, slot: usize) -> *const () {
        // SAFETY: callers index the tables the modules define.
        unsafe { *self.vtable.add(slot) }
    }
}

pub struct Methods<const N: usize>(pub [*const (); N]);

// SAFETY: function addresses only.
unsafe impl<const N: usize> Sync for Methods<N> {}

pub type Interface = (Guid, Guid, &'static Object);

pub extern "system" fn add_ref(_: *const Object) -> u32 {
    1
}

pub extern "system" fn missing<const SLOT: usize>(_: *const Object) -> HRESULT {
    super::xasync::E_NOTIMPL
}

pub fn put<T>(out: *mut T, value: T) -> HRESULT {
    if out.is_null() {
        return super::xasync::E_INVALIDARG;
    }
    // SAFETY: checked non-null; callers pass room for a `T`.
    unsafe { out.write(value) };
    S_OK
}

pub fn text(s: *const c_char) -> Option<String> {
    // SAFETY: callers pass a NUL-terminated string or null.
    (!s.is_null()).then(|| unsafe { CStr::from_ptr(s) }.to_string_lossy().into_owned())
}
