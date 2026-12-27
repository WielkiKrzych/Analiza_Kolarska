//! ak_core — biblioteka analityczna Analiza Kolarska (port z Swift na Rust).
//! Udostępniana Swift przez C ABI (FFI). Moduł `ffi` zawiera wszystkie funkcje
//! `extern "C"` wywoływane z warstwy Swift.

pub mod error;
pub mod types;
pub mod stats;
pub mod series;
pub mod preprocess;
pub mod import;
pub mod performance;
pub mod physiology;

use std::collections::HashMap;
use std::os::raw::{c_char, c_double, c_int};
use std::ptr;

use crate::error::{set_last_error, AkStatus};
use crate::types::{Ride, Settings};

// Re-export of public types used by FFI.
pub use crate::types::Ride as AkRide;
pub use crate::types::Settings as AkSettings;

// ---------------------------------------------------------------------------
// Opaque handle types for FFI (C sees them as empty structs / pointers).

#[repr(C)]
pub struct AkRideHandle {
    _private: [u8; 0],
}

#[repr(C)]
pub struct AkSettingsHandle {
    _private: [u8; 0],
}

// ---------------------------------------------------------------------------
// Ride lifecycle

/// Tworzy nowy Ride o podanej nazwie.
#[no_mangle]
pub extern "C" fn ak_ride_create(
    name: *const c_char,
    name_len: c_int,
    out: *mut *mut AkRideHandle,
) -> c_int {
    if out.is_null() {
        set_last_error("ak_ride_create: out pointer is null");
        return AkStatus::InvalidArg.as_c_int();
    }
    let name_str = if name.is_null() {
        String::new()
    } else {
        unsafe {
            let bytes = std::slice::from_raw_parts(name as *const u8, name_len.max(0) as usize);
            String::from_utf8_lossy(bytes).into_owned()
        }
    };
    let ride = Box::new(Ride::new(name_str));
    let ptr = Box::into_raw(ride);
    unsafe {
        *out = ptr as *mut AkRideHandle;
    }
    AkStatus::Ok.as_c_int()
}

/// Dodaje kolumnę do Ride (kopiuje dane).
#[no_mangle]
pub extern "C" fn ak_ride_add_column(
    ride: *mut AkRideHandle,
    key: *const c_char,
    key_len: c_int,
    values: *const c_double,
    len: c_int,
) -> c_int {
    if ride.is_null() || key.is_null() || values.is_null() {
        set_last_error("ak_ride_add_column: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let key_str = unsafe {
        let bytes = std::slice::from_raw_parts(key as *const u8, key_len.max(0) as usize);
        String::from_utf8_lossy(bytes).into_owned()
    };
    let vals: Vec<f64> = unsafe {
        std::slice::from_raw_parts(values, len.max(0) as usize).to_vec()
    };
    let ride = unsafe { &mut *(ride as *mut Ride) };
    ride.add_column(key_str, vals);
    AkStatus::Ok.as_c_int()
}

/// Pobiera wskaźnik do kolumny (ważny dopóki Ride nie zostanie zwolniony).
#[no_mangle]
pub extern "C" fn ak_ride_get_column(
    ride: *const AkRideHandle,
    key: *const c_char,
    key_len: c_int,
    out: *mut *const c_double,
    out_len: *mut c_int,
) -> c_int {
    if ride.is_null() || key.is_null() || out.is_null() || out_len.is_null() {
        set_last_error("ak_ride_get_column: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let key_str = unsafe {
        let bytes = std::slice::from_raw_parts(key as *const u8, key_len.max(0) as usize);
        String::from_utf8_lossy(bytes).into_owned()
    };
    let ride = unsafe { &*(ride as *const Ride) };
    match ride.column(&key_str) {
        Some(col) => {
            unsafe {
                *out = col.as_ptr();
                *out_len = col.len() as c_int;
            }
            AkStatus::Ok.as_c_int()
        }
        None => {
            set_last_error(&format!("ak_ride_get_column: column '{}' not found", key_str));
            AkStatus::InvalidArg.as_c_int()
        }
    }
}

/// Liczba wierszy w Ride.
#[no_mangle]
pub extern "C" fn ak_ride_row_count(ride: *const AkRideHandle, out: *mut c_int) -> c_int {
    if ride.is_null() || out.is_null() {
        set_last_error("ak_ride_row_count: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let ride = unsafe { &*(ride as *const Ride) };
    unsafe {
        *out = ride.row_count() as c_int;
    }
    AkStatus::Ok.as_c_int()
}

/// Zwolnienie Ride.
#[no_mangle]
pub extern "C" fn ak_ride_free(ride: *mut AkRideHandle) {
    if !ride.is_null() {
        unsafe {
            drop(Box::from_raw(ride as *mut Ride));
        }
    }
}

/// Nazwa Ride (bajty UTF-8 bez NUL, długość przez out_len).
#[no_mangle]
pub extern "C" fn ak_ride_name(
    ride: *const AkRideHandle,
    out: *mut *const c_char,
    out_len: *mut c_int,
) -> c_int {
    if ride.is_null() || out.is_null() || out_len.is_null() {
        set_last_error("ak_ride_name: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let ride = unsafe { &*(ride as *const Ride) };
    unsafe {
        *out = ride.name.as_ptr() as *const c_char;
        *out_len = ride.name.len() as c_int;
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Settings lifecycle

/// Tworzy Settings z wartościami domyślnymi.
#[no_mangle]
pub extern "C" fn ak_settings_create_default(out: *mut *mut AkSettingsHandle) -> c_int {
    if out.is_null() {
        set_last_error("ak_settings_create_default: out pointer is null");
        return AkStatus::InvalidArg.as_c_int();
    }
    let settings = Box::new(Settings::default());
    let ptr = Box::into_raw(settings);
    unsafe {
        *out = ptr as *mut AkSettingsHandle;
    }
    AkStatus::Ok.as_c_int()
}

/// Ustawia wartość w Settings.extra (lub główne pole jeśli klucz pasuje).
#[no_mangle]
pub extern "C" fn ak_settings_set(
    settings: *mut AkSettingsHandle,
    key: *const c_char,
    key_len: c_int,
    value: c_double,
) -> c_int {
    if settings.is_null() || key.is_null() {
        set_last_error("ak_settings_set: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let key_str = unsafe {
        let bytes = std::slice::from_raw_parts(key as *const u8, key_len.max(0) as usize);
        String::from_utf8_lossy(bytes).into_owned()
    };
    let s = unsafe { &mut *(settings as *mut Settings) };
    match key_str.as_str() {
        "ftp" => s.ftp = value,
        "weight" => s.weight = value,
        "cp" => s.cp = value,
        "w_prime" => s.w_prime = value,
        "max_hr" => s.max_hr = value,
        _ => {
            s.extra.insert(key_str, value);
        }
    }
    AkStatus::Ok.as_c_int()
}

/// Pobiera wartość z Settings.
#[no_mangle]
pub extern "C" fn ak_settings_get(
    settings: *const AkSettingsHandle,
    key: *const c_char,
    key_len: c_int,
    out: *mut c_double,
) -> c_int {
    if settings.is_null() || key.is_null() || out.is_null() {
        set_last_error("ak_settings_get: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let key_str = unsafe {
        let bytes = std::slice::from_raw_parts(key as *const u8, key_len.max(0) as usize);
        String::from_utf8_lossy(bytes).into_owned()
    };
    let s = unsafe { &*(settings as *const Settings) };
    let val = match key_str.as_str() {
        "ftp" => s.ftp,
        "weight" => s.weight,
        "cp" => s.cp,
        "w_prime" => s.w_prime,
        "max_hr" => s.max_hr,
        k => s.extra.get(k).copied().unwrap_or(f64::NAN),
    };
    unsafe {
        *out = val;
    }
    AkStatus::Ok.as_c_int()
}

/// Zwolnienie Settings.
#[no_mangle]
pub extern "C" fn ak_settings_free(settings: *mut AkSettingsHandle) {
    if !settings.is_null() {
        unsafe {
            drop(Box::from_raw(settings as *mut Settings));
        }
    }
}

// ---------------------------------------------------------------------------
// Preprocessing

/// Preprocessuje Ride (tworzy nowy Ride z przetworzonymi danymi).
#[no_mangle]
pub extern "C" fn ak_preprocess(
    input: *const AkRideHandle,
    out: *mut *mut AkRideHandle,
) -> c_int {
    if input.is_null() || out.is_null() {
        set_last_error("ak_preprocess: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let input_ride = unsafe { &*(input as *const Ride) };
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        crate::preprocess::process(input_ride)
    })) {
        Ok(processed) => {
            let ptr = Box::into_raw(Box::new(processed));
            unsafe {
                *out = ptr as *mut AkRideHandle;
            }
            AkStatus::Ok.as_c_int()
        }
        Err(_) => {
            set_last_error("ak_preprocess: panic during processing");
            AkStatus::Process.as_c_int()
        }
    }
}

// ---------------------------------------------------------------------------
// Import CSV

/// Importuje plik CSV/TXT do nowego Ride.
#[no_mangle]
pub extern "C" fn ak_import_csv(
    path: *const c_char,
    path_len: c_int,
    out: *mut *mut AkRideHandle,
) -> c_int {
    if path.is_null() || out.is_null() {
        set_last_error("ak_import_csv: null pointer");
        return AkStatus::InvalidArg.as_c_int();
    }
    let path_str = unsafe {
        let bytes = std::slice::from_raw_parts(path as *const u8, path_len.max(0) as usize);
        String::from_utf8_lossy(bytes).into_owned()
    };
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        crate::import::load_csv(&path_str)
    }));
    match result {
        Ok(Ok(ride)) => {
            let ptr = Box::into_raw(Box::new(ride));
            unsafe {
                *out = ptr as *mut AkRideHandle;
            }
            AkStatus::Ok.as_c_int()
        }
        Ok(Err(e)) => {
            set_last_error(&format!("ak_import_csv: {}", e));
            AkStatus::Import.as_c_int()
        }
        Err(err) => {
            let msg = if let Some(s) = err.downcast_ref::<&str>() {
                format!("ak_import_csv: panic: {}", s)
            } else if let Some(s) = err.downcast_ref::<String>() {
                format!("ak_import_csv: panic: {}", s)
            } else {
                "ak_import_csv: panic during import".to_string()
            };
            set_last_error(&msg);
            AkStatus::Import.as_c_int()
        }
    }
}

// ---------------------------------------------------------------------------
// Stats FFI

#[no_mangle]
pub extern "C" fn ak_stats_mean(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_mean(v);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_quantile(
    values: *const c_double,
    len: c_int,
    q: c_double,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::quantile(v, q);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_correlation(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    unsafe {
        *out = crate::stats::correlation(vx, vy);
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Performance FFI

#[no_mangle]
pub extern "C" fn ak_perf_tte(
    power: c_double,
    cp: c_double,
    w_prime: c_double,
    out: *mut c_double,
) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe {
        *out = crate::performance::tte(power, cp, w_prime);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_perf_linear_regression(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out_slope: *mut c_double,
    out_intercept: *mut c_double,
    out_r: *mut c_double,
    out_p: *mut c_double,
    out_stderr: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out_slope.is_null() || out_intercept.is_null()
        || out_r.is_null() || out_p.is_null() || out_stderr.is_null()
    {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    let r = crate::stats::linear_regression(vx, vy);
    unsafe {
        *out_slope = r.slope;
        *out_intercept = r.intercept;
        *out_r = r.r;
        *out_p = r.p_value;
        *out_stderr = r.std_err;
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Physiology FFI

#[no_mangle]
pub extern "C" fn ak_physio_butter2_lowpass(
    wn: c_double,
    out_b0: *mut c_double,
    out_b1: *mut c_double,
    out_b2: *mut c_double,
    out_a1: *mut c_double,
    out_a2: *mut c_double,
) -> c_int {
    if out_b0.is_null() || out_b1.is_null() || out_b2.is_null()
        || out_a1.is_null() || out_a2.is_null()
    {
        return AkStatus::InvalidArg.as_c_int();
    }
    let (b, a) = crate::physiology::butter2_lowpass(wn);
    unsafe {
        *out_b0 = b[0];
        *out_b1 = b[1];
        *out_b2 = b[2];
        *out_a1 = a[1];
        *out_a2 = a[2];
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_filtfilt(
    b: *const c_double,
    b_len: c_int,
    a: *const c_double,
    a_len: c_int,
    x: *const c_double,
    x_len: c_int,
    padlen: c_int,
    out: *mut c_double,
    out_len: *mut c_int,
) -> c_int {
    if b.is_null() || a.is_null() || x.is_null() || out.is_null() || out_len.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vb = unsafe { std::slice::from_raw_parts(b, b_len.max(0) as usize) };
    let va = unsafe { std::slice::from_raw_parts(a, a_len.max(0) as usize) };
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let result = crate::physiology::filtfilt(vb, va, vx, padlen.max(0) as usize);
    unsafe {
        for (i, &v) in result.iter().enumerate() {
            *out.add(i) = v;
        }
        *out_len = result.len() as c_int;
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_savgol_filter(
    y: *const c_double,
    y_len: c_int,
    window_length: c_int,
    polyorder: c_int,
    out: *mut c_double,
) -> c_int {
    if y.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    let result = crate::physiology::savgol_filter(vy, window_length.max(0) as usize, polyorder.max(0) as usize);
    unsafe {
        for (i, &v) in result.iter().enumerate() {
            *out.add(i) = v;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_find_peaks(
    x: *const c_double,
    x_len: c_int,
    distance: c_int,
    out: *mut usize,
    out_len: *mut c_int,
) -> c_int {
    if x.is_null() || out.is_null() || out_len.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let peaks = crate::physiology::find_peaks(vx, distance.max(0) as usize, None);
    unsafe {
        *out_len = peaks.len() as c_int;
        for (i, &p) in peaks.iter().enumerate() {
            *out.add(i) = p;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_linregress(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out_slope: *mut c_double,
    out_intercept: *mut c_double,
    out_r: *mut c_double,
    out_p: *mut c_double,
    out_stderr: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out_slope.is_null() || out_intercept.is_null()
        || out_r.is_null() || out_p.is_null() || out_stderr.is_null()
    {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    match crate::physiology::linregress(vx, vy) {
        Ok(r) => {
            unsafe {
                *out_slope = r.slope;
                *out_intercept = r.intercept;
                *out_r = r.r;
                *out_p = r.p;
                *out_stderr = r.stderr;
            }
            AkStatus::Ok.as_c_int()
        }
        Err(_) => {
            set_last_error("ak_physio_linregress: identical X");
            AkStatus::InvalidArg.as_c_int()
        }
    }
}

// ---------------------------------------------------------------------------
// Series FFI (rolling, interpolate, ffill/bfill)

#[no_mangle]
pub extern "C" fn ak_series_rolling_mean(
    values: *const c_double,
    len: c_int,
    window: c_int,
    min_periods: c_int,
    center: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let w = window.max(0) as usize;
    let mp = min_periods.max(0) as usize;
    let result = if center != 0 {
        crate::series::centered_rolling_mean_min_periods(v, w, mp)
    } else {
        crate::series::rolling_mean(v, w, mp)
    };
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_centered_rolling_mean(
    values: *const c_double,
    len: c_int,
    window: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::centered_rolling_mean(v, window.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_interpolate_forward_limited(
    values: *const c_double,
    len: c_int,
    limit: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::linear_interpolate_forward_limited(v, limit.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_ffill_all(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::ffill_all(v);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_bfill_all(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::bfill_all(v);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_ffill_limited(
    values: *const c_double,
    len: c_int,
    limit: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::ffill_limited(v, limit.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_series_bfill_limited(
    values: *const c_double,
    len: c_int,
    limit: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::series::bfill_limited(v, limit.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Stats FFI (additional)

#[no_mangle]
pub extern "C" fn ak_stats_nan_min(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_min(v);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_nan_max(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_max(v);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_nan_sum(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_sum(v);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_nan_variance(
    values: *const c_double,
    len: c_int,
    ddof: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_variance(v, ddof.max(0) as usize);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_nan_std(
    values: *const c_double,
    len: c_int,
    ddof: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe {
        *out = crate::stats::nan_std(v, ddof.max(0) as usize);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_stats_py_round(
    value: c_double,
    digits: c_int,
    out: *mut c_double,
) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe {
        *out = crate::stats::py_round(value, digits);
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Performance FFI (additional)

#[no_mangle]
pub extern "C" fn ak_perf_interp(
    x: *const c_double,
    x_len: c_int,
    xp: *const c_double,
    xp_len: c_int,
    fp: *const c_double,
    fp_len: c_int,
    out: *mut c_double,
) -> c_int {
    if x.is_null() || xp.is_null() || fp.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vxp = unsafe { std::slice::from_raw_parts(xp, xp_len.max(0) as usize) };
    let vfp = unsafe { std::slice::from_raw_parts(fp, fp_len.max(0) as usize) };
    let result = crate::performance::interp(vx, vxp, vfp);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Ride column enumeration FFI (for reading back processed columns)

/// Liczba kolumn w Ride.
#[no_mangle]
pub extern "C" fn ak_ride_column_count(ride: *const AkRideHandle, out: *mut c_int) -> c_int {
    if ride.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let ride = unsafe { &*(ride as *const Ride) };
    unsafe {
        *out = ride.columns.len() as c_int;
    }
    AkStatus::Ok.as_c_int()
}

/// Pobiera kolumnę po indeksie (klucz jako C string + wartości f64).
/// Caller musi zwolnić out_key? Nie — klucz żyje dopóki Ride żyje.
#[no_mangle]
pub extern "C" fn ak_ride_column_at(
    ride: *const AkRideHandle,
    index: c_int,
    out_key: *mut *const c_char,
    out_key_len: *mut c_int,
    out_values: *mut *const c_double,
    out_values_len: *mut c_int,
) -> c_int {
    if ride.is_null() || out_key.is_null() || out_key_len.is_null()
        || out_values.is_null() || out_values_len.is_null()
    {
        return AkStatus::InvalidArg.as_c_int();
    }
    let ride = unsafe { &*(ride as *const Ride) };
    let keys: Vec<&String> = ride.columns.keys().collect();
    if index < 0 || index as usize >= keys.len() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let key = keys[index as usize];
    let values = &ride.columns[key];
    unsafe {
        *out_key = key.as_ptr() as *const c_char;
        *out_key_len = key.len() as c_int;
        *out_values = values.as_ptr();
        *out_values_len = values.len() as c_int;
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Physiology FFI (curve fitting, peaks, filters)

#[no_mangle]
pub extern "C" fn ak_physio_curve_fit_exp(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out_a: *mut c_double,
    out_b: *mut c_double,
    out_c: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out_a.is_null() || out_b.is_null() || out_c.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    match crate::physiology::curve_fit_exp(vx, vy) {
        Some((a, b, c)) => {
            unsafe {
                *out_a = a;
                *out_b = b;
                *out_c = c;
            }
            AkStatus::Ok.as_c_int()
        }
        None => {
            set_last_error("ak_physio_curve_fit_exp: fit failed");
            AkStatus::Process.as_c_int()
        }
    }
}

#[no_mangle]
pub extern "C" fn ak_physio_curve_fit_mono_exponential(
    t: *const c_double,
    t_len: c_int,
    y_delta: *const c_double,
    y_len: c_int,
    amplitude_guess: c_double,
    out_a: *mut c_double,
    out_tau: *mut c_double,
    out_td: *mut c_double,
) -> c_int {
    if t.is_null() || y_delta.is_null() || out_a.is_null() || out_tau.is_null() || out_td.is_null()
    {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vt = unsafe { std::slice::from_raw_parts(t, t_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y_delta, y_len.max(0) as usize) };
    match crate::physiology::curve_fit_mono_exponential(vt, vy, amplitude_guess) {
        Some((a, tau, td)) => {
            unsafe {
                *out_a = a;
                *out_tau = tau;
                *out_td = td;
            }
            AkStatus::Ok.as_c_int()
        }
        None => {
            set_last_error("ak_physio_curve_fit_mono_exponential: fit failed");
            AkStatus::Process.as_c_int()
        }
    }
}

#[no_mangle]
pub extern "C" fn ak_physio_find_peaks_prominence(
    x: *const c_double,
    x_len: c_int,
    distance: c_int,
    prominence: c_double,
    out: *mut usize,
    out_len: *mut c_int,
) -> c_int {
    if x.is_null() || out.is_null() || out_len.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let peaks = crate::physiology::find_peaks(vx, distance.max(0) as usize, Some(prominence));
    unsafe {
        *out_len = peaks.len() as c_int;
        for (i, &p) in peaks.iter().enumerate() {
            *out.add(i) = p;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_uniform_filter_1d(
    input: *const c_double,
    len: c_int,
    size: c_int,
    out: *mut c_double,
) -> c_int {
    if input.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(input, len.max(0) as usize) };
    let result = crate::physiology::uniform_filter_1d(&v, size.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_fast_gradient(
    smo2: *const c_double,
    power: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if smo2.is_null() || power.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vsmo2 = unsafe { std::slice::from_raw_parts(smo2, len.max(0) as usize) };
    let vpower = unsafe { std::slice::from_raw_parts(power, len.max(0) as usize) };
    let result = crate::physiology::fast_gradient(&vsmo2, &vpower);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_fast_curvature(
    smo2: *const c_double,
    power: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if smo2.is_null() || power.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vsmo2 = unsafe { std::slice::from_raw_parts(smo2, len.max(0) as usize) };
    let vpower = unsafe { std::slice::from_raw_parts(power, len.max(0) as usize) };
    let result = crate::physiology::fast_curvature(&vsmo2, &vpower);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Physiology FFI (gradient, fill, pearson, polyfit, t-distribution)

#[no_mangle]
pub extern "C" fn ak_physio_gradient(
    y: *const c_double,
    y_len: c_int,
    x: *const c_double,
    x_len: c_int,
    out: *mut c_double,
) -> c_int {
    if y.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    let result = if x.is_null() {
        crate::physiology::gradient_unit(vy)
    } else {
        let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
        crate::physiology::gradient(vy, vx)
    };
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_gradient_unit(
    y: *const c_double,
    y_len: c_int,
    out: *mut c_double,
) -> c_int {
    if y.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    let result = crate::physiology::gradient_unit(vy);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_fill_nan(
    a: *const c_double,
    a_len: c_int,
    b: *const c_double,
    b_len: c_int,
    out: *mut c_double,
) -> c_int {
    if a.is_null() || b.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let va = unsafe { std::slice::from_raw_parts(a, a_len.max(0) as usize) };
    let vb = unsafe { std::slice::from_raw_parts(b, b_len.max(0) as usize) };
    let result = crate::physiology::fill_nan(&va, &vb);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_ffill(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::physiology::ffill(&v);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_bfill(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::physiology::bfill(&v);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_pearson(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    unsafe {
        *out = crate::physiology::pearson(vx, vy);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_polyfit1(
    x: *const c_double,
    x_len: c_int,
    y: *const c_double,
    y_len: c_int,
    out_slope: *mut c_double,
    out_intercept: *mut c_double,
) -> c_int {
    if x.is_null() || y.is_null() || out_slope.is_null() || out_intercept.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let vx = unsafe { std::slice::from_raw_parts(x, x_len.max(0) as usize) };
    let vy = unsafe { std::slice::from_raw_parts(y, y_len.max(0) as usize) };
    let [slope, intercept] = crate::physiology::polyfit1(vx, vy);
    unsafe {
        *out_slope = slope;
        *out_intercept = intercept;
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_two_sided_t_pvalue(t: c_double, df: c_double, out: *mut c_double) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe {
        *out = crate::physiology::two_sided_t_pvalue(t, df);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_t_cdf(t: c_double, df: c_double, out: *mut c_double) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe {
        *out = crate::physiology::t_cdf(t, df);
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_t_quantile(p: c_double, df: c_double, out: *mut c_double) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe {
        *out = crate::physiology::t_quantile(p, df);
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Physiology FFI (remaining helpers)

#[no_mangle]
pub extern "C" fn ak_physio_np_mean(
    values: *const c_double,
    len: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    // np.mean propaguje NaN (nie pomija)
    if v.is_empty() {
        unsafe { *out = f64::NAN };
        return AkStatus::Ok.as_c_int();
    }
    let sum: f64 = v.iter().sum();
    unsafe { *out = sum / v.len() as f64 };
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_clamp(x: c_double, lo: c_double, hi: c_double, out: *mut c_double) -> c_int {
    if out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    unsafe { *out = x.clamp(lo, hi) };
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_sum(values: *const c_double, len: c_int, out: *mut c_double) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    unsafe { *out = v.iter().sum::<f64>() };
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_arg_max(values: *const c_double, len: c_int, out: *mut c_int) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    if v.is_empty() {
        unsafe { *out = 0 };
        return AkStatus::Ok.as_c_int();
    }
    let mut best = 0usize;
    for i in 1..v.len() {
        if v[i] > v[best] {
            best = i;
        }
    }
    unsafe { *out = best as c_int };
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_arg_min(values: *const c_double, len: c_int, out: *mut c_int) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    if v.is_empty() {
        unsafe { *out = 0 };
        return AkStatus::Ok.as_c_int();
    }
    let mut best = 0usize;
    for i in 1..v.len() {
        if v[i] < v[best] {
            best = i;
        }
    }
    unsafe { *out = best as c_int };
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_cumsum(values: *const c_double, len: c_int, out: *mut c_double) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let mut run = 0.0;
    unsafe {
        for (i, &val) in v.iter().enumerate() {
            run += val;
            *out.add(i) = run;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_diff(values: *const c_double, len: c_int, out: *mut c_double) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    if v.len() < 2 {
        return AkStatus::Ok.as_c_int();
    }
    unsafe {
        for i in 1..v.len() {
            *out.add(i - 1) = v[i] - v[i - 1];
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_rolling_median(
    values: *const c_double,
    len: c_int,
    window: c_int,
    min_periods: c_int,
    center: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::physiology::rolling_median(
        &v,
        window.max(0) as usize,
        Some(min_periods.max(0) as usize),
        center != 0,
    );
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

#[no_mangle]
pub extern "C" fn ak_physio_rolling_std_sample(
    values: *const c_double,
    len: c_int,
    window: c_int,
    min_periods: c_int,
    out: *mut c_double,
) -> c_int {
    if values.is_null() || out.is_null() {
        return AkStatus::InvalidArg.as_c_int();
    }
    let v = unsafe { std::slice::from_raw_parts(values, len.max(0) as usize) };
    let result = crate::physiology::rolling_std_sample(&v, window.max(0) as usize, min_periods.max(0) as usize);
    unsafe {
        for (i, &val) in result.iter().enumerate() {
            *out.add(i) = val;
        }
    }
    AkStatus::Ok.as_c_int()
}

// ---------------------------------------------------------------------------
// Error

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ak_ride_name_returns_bytes_and_len() {
        let name = "Jazda ę.csv";
        let mut ride: *mut AkRideHandle = ptr::null_mut();
        let code = ak_ride_create(
            name.as_ptr() as *const c_char,
            name.len() as c_int,
            &mut ride,
        );
        assert_eq!(code, AkStatus::Ok.as_c_int());
        let mut out: *const c_char = ptr::null();
        let mut out_len: c_int = 0;
        let code = ak_ride_name(ride, &mut out, &mut out_len);
        assert_eq!(code, AkStatus::Ok.as_c_int());
        assert!(!out.is_null());
        let bytes = unsafe { std::slice::from_raw_parts(out as *const u8, out_len as usize) };
        assert_eq!(std::str::from_utf8(bytes).unwrap(), name);
        ak_ride_free(ride);

        let mut empty_ride: *mut AkRideHandle = ptr::null_mut();
        let code = ak_ride_create(ptr::null(), 0, &mut empty_ride);
        assert_eq!(code, AkStatus::Ok.as_c_int());
        let mut empty_out: *const c_char = ptr::null();
        let mut empty_len: c_int = 42;
        let code = ak_ride_name(empty_ride, &mut empty_out, &mut empty_len);
        assert_eq!(code, AkStatus::Ok.as_c_int());
        assert_eq!(empty_len, 0);
        ak_ride_free(empty_ride);

        assert_eq!(
            ak_ride_name(ptr::null(), ptr::null_mut(), ptr::null_mut()),
            AkStatus::InvalidArg.as_c_int()
        );
    }

    #[test]
    fn ak_perf_linear_regression_exposes_p_value_and_stderr() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0];
        let y = [2.0, 4.0, 5.0, 4.0, 5.0];
        let mut slope = 0.0;
        let mut intercept = 0.0;
        let mut r = 0.0;
        let mut p = 0.0;
        let mut stderr = 0.0;
        let code = ak_perf_linear_regression(
            x.as_ptr(),
            x.len() as c_int,
            y.as_ptr(),
            y.len() as c_int,
            &mut slope,
            &mut intercept,
            &mut r,
            &mut p,
            &mut stderr,
        );
        assert_eq!(code, AkStatus::Ok.as_c_int());
        assert!((slope - 0.6).abs() < 1e-12);
        assert!((intercept - 2.2).abs() < 1e-12);
        assert!((r - 0.7745966692414835).abs() < 1e-12);
        assert!((p - 0.12402706265755445).abs() < 1e-9);
        assert!((stderr - 0.28284271247461895).abs() < 1e-12);

        assert_eq!(
            ak_perf_linear_regression(
                x.as_ptr(),
                x.len() as c_int,
                y.as_ptr(),
                y.len() as c_int,
                &mut slope,
                &mut intercept,
                &mut r,
                &mut p,
                ptr::null_mut(),
            ),
            AkStatus::InvalidArg.as_c_int()
        );
    }

    #[test]
    fn ak_series_rolling_mean_centered_honors_min_periods() {
        let values = [1.0, 2.0, f64::NAN, 4.0, 5.0];
        let mut out = [0.0; 5];
        let code = ak_series_rolling_mean(
            values.as_ptr(),
            values.len() as c_int,
            3,
            1,
            1,
            out.as_mut_ptr(),
        );
        assert_eq!(code, AkStatus::Ok.as_c_int());
        assert!((out[0] - 1.5).abs() < 1e-12);
        assert!((out[1] - 1.5).abs() < 1e-12);
        assert!((out[2] - 3.0).abs() < 1e-12);
        assert!((out[3] - 4.5).abs() < 1e-12);
        assert!((out[4] - 4.5).abs() < 1e-12);

        let mut out_strict = [0.0; 5];
        let code = ak_series_rolling_mean(
            values.as_ptr(),
            values.len() as c_int,
            3,
            3,
            1,
            out_strict.as_mut_ptr(),
        );
        assert_eq!(code, AkStatus::Ok.as_c_int());
        for v in out_strict {
            assert!(v.is_nan());
        }
    }
}
