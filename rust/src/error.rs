//! Kody błędów FFI dla biblioteki ak_core.
//!
//! Każda funkcja `extern "C"` zwraca `ak_status_t`. W przypadku błędu
//! komunikat trafia do bufora ostatniego błędu bieżącego wątku w Rust,
//! odczytalnego przez `ak_last_error`.

use std::cell::RefCell;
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

thread_local! {
    /// Ostatni błąd, osobno dla każdego wątku.
    static LAST_ERROR: RefCell<Option<CString>> = const { RefCell::new(None) };
}

/// Ustawia ostatni komunikat błędu bieżącego wątku.
pub(crate) fn set_last_error(msg: &str) {
    LAST_ERROR.with(|e| *e.borrow_mut() = CString::new(msg).ok());
}

/// Zwraca wskaźnik do ostatniego błędu bieżącego wątku (null, jeśli brak błędu).
/// Wskaźnik jest ważny do następnego błędu lub `ak_clear_error` w tym samym wątku,
/// najdłużej do końca tego wątku.
#[no_mangle]
pub extern "C" fn ak_last_error() -> *const std::os::raw::c_char {
    LAST_ERROR.with(|e| e.borrow().as_ref().map_or(ptr::null(), |s| s.as_ptr()))
}

/// Czyszczenie ostatniego błędu bieżącego wątku.
#[no_mangle]
pub extern "C" fn ak_clear_error() {
    LAST_ERROR.with(|e| *e.borrow_mut() = None);
}

#[allow(dead_code)]
fn _assert_send_sync() {
    fn _requires_send_sync<T: Send + Sync>() {}
    _requires_send_sync::<AkStatus>();
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CStr;
    use std::sync::{Arc, Barrier};
    use std::thread;

    fn error_string() -> Option<String> {
        let p = ak_last_error();
        if p.is_null() {
            None
        } else {
            Some(unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned())
        }
    }

    #[test]
    fn last_error_is_per_thread() {
        let b1 = Arc::new(Barrier::new(2));
        let b2 = Arc::new(Barrier::new(2));
        let b3 = Arc::new(Barrier::new(2));
        let b4 = Arc::new(Barrier::new(2));

        let a = {
            let (b1, b2, b3, b4) =
                (Arc::clone(&b1), Arc::clone(&b2), Arc::clone(&b3), Arc::clone(&b4));
            thread::spawn(move || {
                set_last_error("błąd A");
                b1.wait();
                b2.wait();
                let read_after_b = error_string();
                b3.wait();
                b4.wait();
                let read_after_clear = error_string();
                (read_after_b, read_after_clear)
            })
        };

        let b = thread::spawn(move || {
            b1.wait();
            set_last_error("błąd B");
            b2.wait();
            let read_b = error_string();
            b3.wait();
            ak_clear_error();
            b4.wait();
            let read_b_after_clear = error_string();
            (read_b, read_b_after_clear)
        });

        let (a_after_b, a_after_clear) = a.join().unwrap();
        let (b_read, b_after_clear) = b.join().unwrap();

        assert_eq!(a_after_b.as_deref(), Some("błąd A"));
        assert_eq!(b_read.as_deref(), Some("błąd B"));
        assert_eq!(b_after_clear, None);
        assert_eq!(a_after_clear.as_deref(), Some("błąd A"));
    }
}
