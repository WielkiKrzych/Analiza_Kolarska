//! Kody błędów FFI dla biblioteki ak_core.
//!
//! Każda funkcja `extern "C"` zwraca `ak_status_t`. W przypadku błędu
//! communikat trafia do wewnętrznego bufora w Rust, odczytalnego przez
//! `ak_last_error`.

use std::ffi::CStr;
use std::ffi::CString;
use std::ptr;

/// Kod statusu zwracany przez wszystkie funkcje FFI.
#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AkStatus {
    Ok = 0,
    InvalidArg = 1,
    Alloc = 2,
    Io = 3,
    Process = 4,
    Import = 5,
}

impl AkStatus {
    pub fn as_c_int(self) -> std::os::raw::c_int {
        self as std::os::raw::c_int
    }
}

impl From<std::io::Error> for AkStatus {
    fn from(_: std::io::Error) -> Self {
        AkStatus::Io
    }
}

/// Wątkowe bezpieczne (przez FFI jednowątkowe) przechowywanie ostatniego błędu.
static mut LAST_ERROR: Option<CString> = None;

/// Ustawia ostatni komunikat błędu (wywoływane tylko z FFI).
pub(crate) fn set_last_error(msg: &str) {
    unsafe {
        LAST_ERROR = CString::new(msg).ok();
    }
}

/// Zwraca wskaźnik do ostatniego komunikatu błędu (lub pusty string jeśli brak błędu).
#[no_mangle]
pub extern "C" fn ak_last_error() -> *const std::os::raw::c_char {
    unsafe {
        match &LAST_ERROR {
            Some(s) => s.as_ptr(),
            None => ptr::null(),
        }
    }
}

/// Czyszczenie ostatniego błędu.
#[no_mangle]
pub extern "C" fn ak_clear_error() {
    unsafe {
        LAST_ERROR = None;
    }
}

#[allow(dead_code)]
fn _assert_send_sync() {
    fn _requires_send_sync<T: Send + Sync>() {}
    _requires_send_sync::<AkStatus>();
}
