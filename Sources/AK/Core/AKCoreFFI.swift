//! Swift wrapper nad C ABI biblioteki `ak_core` (Rust) przez dlopen/dlsym.
//! Zarządza nieprzezroczystymi uchwytami (AkRide, AkSettings) i konwertuje
//! na natywne typy Swift: `Ride`, `Settings`, `[Double]`, `String`.

import Foundation

// MARK: - FFI function wrappers (delegują do RustBridge.shared przez dlopen/dlsym)

/// Tworzy nowy Ride o podanej nazwie.
func ak_ride_create(_ name: UnsafePointer<CChar>, _ name_len: Int32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    return RustBridge.shared.ak_ride_create(name, name_len, out)
}

/// Dodaje kolumnę do Ride (kopiuje dane).
func ak_ride_add_column(_ ride: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ values: UnsafePointer<Double>, _ len: Int32) -> Int32 {
    return RustBridge.shared.ak_ride_add_column(ride, key, key_len, values, len)
}

/// Pobiera wskaźnik do kolumny (ważny dopóki Ride nie zostanie zwolniony).
func ak_ride_get_column(_ ride: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ out: UnsafeMutablePointer<UnsafePointer<Double>?>, _ out_len: UnsafeMutablePointer<Int32>) -> Int32 {
    return RustBridge.shared.ak_ride_get_column(ride, key, key_len, out, out_len)
}

/// Liczba wierszy w Ride.
func ak_ride_row_count(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Int32>) -> Int32 {
    return RustBridge.shared.ak_ride_row_count(ride, out)
}

/// Zwolnienie Ride.
func ak_ride_free(_ ride: UnsafeMutableRawPointer) {
    RustBridge.shared.ak_ride_free(ride)
}

/// Nazwa Ride (bajty UTF-8 bez NUL, długość przez out_len).
func ak_ride_name(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<UnsafePointer<CChar>?>, _ out_len: UnsafeMutablePointer<Int32>) -> Int32 {
    return RustBridge.shared.ak_ride_name(ride, out, out_len)
}

/// Liczba kolumn w Ride.
func ak_ride_column_count(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Int32>) -> Int32 {
    return RustBridge.shared.ak_ride_column_count(ride, out)
}

/// Pobiera kolumnę po indeksie (klucz jako C string + wartości f64).
func ak_ride_column_at(
    _ ride: UnsafeMutableRawPointer,
    _ index: Int32,
    _ out_key: UnsafeMutablePointer<UnsafePointer<CChar>?>,
    _ out_key_len: UnsafeMutablePointer<Int32>,
    _ out_values: UnsafeMutablePointer<UnsafePointer<Double>?>,
    _ out_values_len: UnsafeMutablePointer<Int32>
) -> Int32 {
    return RustBridge.shared.ak_ride_column_at(ride, index, out_key, out_key_len, out_values, out_values_len)
}

/// Tworzy Settings z wartościami domyślnymi.
func ak_settings_create_default(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    return RustBridge.shared.ak_settings_create_default(out)
}

/// Ustawia wartość w Settings.extra (lub główne pole jeśli klucz pasuje).
func ak_settings_set(_ settings: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ value: Double) -> Int32 {
    return RustBridge.shared.ak_settings_set(settings, key, key_len, value)
}

/// Pobiera wartość z Settings.
func ak_settings_get(_ settings: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_settings_get(settings, key, key_len, out)
}

/// Zwolnienie Settings.
func ak_settings_free(_ settings: UnsafeMutableRawPointer) {
    RustBridge.shared.ak_settings_free(settings)
}

/// Preprocessuje Ride (tworzy nowy Ride z przetworzonymi danymi).
func ak_preprocess(_ input: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    return RustBridge.shared.ak_preprocess(input, out)
}

/// Importuje plik CSV/TXT do nowego Ride.
func ak_import_csv(_ path: UnsafePointer<CChar>, _ path_len: Int32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    return RustBridge.shared.ak_import_csv(path, path_len, out)
}

/// Stats: średnia (NaN-aware).
func ak_stats_mean(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_mean(values, len, out)
}

/// Stats: kwantyl.
func ak_stats_quantile(_ values: UnsafePointer<Double>, _ len: Int32, _ q: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_quantile(values, len, q, out)
}

/// Stats: korelacja Pearson.
func ak_stats_correlation(_ x: UnsafePointer<Double>, _ x_len: Int32, _ y: UnsafePointer<Double>, _ y_len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_correlation(x, x_len, y, y_len, out)
}

/// Stats: NaN min.
func ak_stats_nan_min(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_nan_min(values, len, out)
}

/// Stats: NaN max.
func ak_stats_nan_max(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_nan_max(values, len, out)
}

/// Stats: NaN sum.
func ak_stats_nan_sum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_nan_sum(values, len, out)
}

/// Stats: NaN variance.
func ak_stats_nan_variance(_ values: UnsafePointer<Double>, _ len: Int32, _ ddof: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_nan_variance(values, len, ddof, out)
}

/// Stats: NaN std.
func ak_stats_nan_std(_ values: UnsafePointer<Double>, _ len: Int32, _ ddof: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_nan_std(values, len, ddof, out)
}

/// Stats: Python-style round.
func ak_stats_py_round(_ value: Double, _ digits: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_stats_py_round(value, digits, out)
}

/// Performance: Time To Exhaustion.
func ak_perf_tte(_ power: Double, _ cp: Double, _ w_prime: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_perf_tte(power, cp, w_prime, out)
}

/// Performance: linear regression.
func ak_perf_linear_regression(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out_slope: UnsafeMutablePointer<Double>,
    _ out_intercept: UnsafeMutablePointer<Double>,
    _ out_r: UnsafeMutablePointer<Double>,
    _ out_p: UnsafeMutablePointer<Double>,
    _ out_stderr: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_perf_linear_regression(
        x, x_len, y, y_len,
        out_slope, out_intercept, out_r, out_p, out_stderr
    )
}

/// Performance: interpolacja.
func ak_perf_interp(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ xp: UnsafePointer<Double>, _ xp_len: Int32,
    _ fp: UnsafePointer<Double>, _ fp_len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_perf_interp(x, x_len, xp, xp_len, fp, fp_len, out)
}

/// Physiology: Butterworth 2nd order lowpass coefficients.
func ak_physio_butter2_lowpass(
    _ wn: Double,
    _ out_b0: UnsafeMutablePointer<Double>,
    _ out_b1: UnsafeMutablePointer<Double>,
    _ out_b2: UnsafeMutablePointer<Double>,
    _ out_a1: UnsafeMutablePointer<Double>,
    _ out_a2: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_butter2_lowpass(wn, out_b0, out_b1, out_b2, out_a1, out_a2)
}

/// Physiology: filtfilt (zero-phase filter).
func ak_physio_filtfilt(
    _ b: UnsafePointer<Double>, _ b_len: Int32,
    _ a: UnsafePointer<Double>, _ a_len: Int32,
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ padlen: Int32,
    _ out: UnsafeMutablePointer<Double>,
    _ out_len: UnsafeMutablePointer<Int32>
) -> Int32 {
    return RustBridge.shared.ak_physio_filtfilt(b, b_len, a, a_len, x, x_len, padlen, out, out_len)
}

/// Physiology: Savitzky-Golay filter.
func ak_physio_savgol_filter(
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ window_length: Int32, _ polyorder: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_savgol_filter(y, y_len, window_length, polyorder, out)
}

/// Physiology: find peaks.
func ak_physio_find_peaks(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ distance: Int32,
    _ out: UnsafeMutablePointer<Int>,
    _ out_len: UnsafeMutablePointer<Int32>
) -> Int32 {
    return RustBridge.shared.ak_physio_find_peaks(x, x_len, distance, out, out_len)
}

/// Physiology: linear regression.
func ak_physio_linregress(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out_slope: UnsafeMutablePointer<Double>,
    _ out_intercept: UnsafeMutablePointer<Double>,
    _ out_r: UnsafeMutablePointer<Double>,
    _ out_p: UnsafeMutablePointer<Double>,
    _ out_stderr: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_linregress(
        x, x_len, y, y_len,
        out_slope, out_intercept, out_r, out_p, out_stderr
    )
}

/// Physiology: curve fit exponential.
func ak_physio_curve_fit_exp(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out_a: UnsafeMutablePointer<Double>,
    _ out_b: UnsafeMutablePointer<Double>,
    _ out_c: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_curve_fit_exp(x, x_len, y, y_len, out_a, out_b, out_c)
}

/// Physiology: curve fit mono exponential.
func ak_physio_curve_fit_mono_exponential(
    _ t: UnsafePointer<Double>, _ t_len: Int32,
    _ y_delta: UnsafePointer<Double>, _ y_len: Int32,
    _ amplitude_guess: Double,
    _ out_a: UnsafeMutablePointer<Double>,
    _ out_tau: UnsafeMutablePointer<Double>,
    _ out_td: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_curve_fit_mono_exponential(t, t_len, y_delta, y_len, amplitude_guess, out_a, out_tau, out_td)
}

/// Physiology: find peaks with prominence.
func ak_physio_find_peaks_prominence(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ distance: Int32, _ prominence: Double,
    _ out: UnsafeMutablePointer<Int>,
    _ out_len: UnsafeMutablePointer<Int32>
) -> Int32 {
    return RustBridge.shared.ak_physio_find_peaks_prominence(x, x_len, distance, prominence, out, out_len)
}

/// Physiology: uniform 1D filter.
func ak_physio_uniform_filter_1d(
    _ input: UnsafePointer<Double>, _ len: Int32, _ size: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_uniform_filter_1d(input, len, size, out)
}

/// Physiology: fast gradient (SmO2 vs power).
func ak_physio_fast_gradient(
    _ smo2: UnsafePointer<Double>, _ power: UnsafePointer<Double>, _ len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_fast_gradient(smo2, power, len, out)
}

/// Physiology: fast curvature (SmO2 vs power).
func ak_physio_fast_curvature(
    _ smo2: UnsafePointer<Double>, _ power: UnsafePointer<Double>, _ len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_fast_curvature(smo2, power, len, out)
}

/// Physiology: gradient.
func ak_physio_gradient(
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_gradient(y, y_len, x, x_len, out)
}

/// Physiology: unit gradient.
func ak_physio_gradient_unit(
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_gradient_unit(y, y_len, out)
}

/// Physiology: fill NaN from backup array.
func ak_physio_fill_nan(
    _ a: UnsafePointer<Double>, _ a_len: Int32,
    _ b: UnsafePointer<Double>, _ b_len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_fill_nan(a, a_len, b, b_len, out)
}

/// Physiology: forward fill.
func ak_physio_ffill(
    _ values: UnsafePointer<Double>, _ len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_ffill(values, len, out)
}

/// Physiology: backward fill.
func ak_physio_bfill(
    _ values: UnsafePointer<Double>, _ len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_bfill(values, len, out)
}

/// Physiology: Pearson correlation.
func ak_physio_pearson(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_pearson(x, x_len, y, y_len, out)
}

/// Physiology: polynomial fit degree 1.
func ak_physio_polyfit1(
    _ x: UnsafePointer<Double>, _ x_len: Int32,
    _ y: UnsafePointer<Double>, _ y_len: Int32,
    _ out_slope: UnsafeMutablePointer<Double>,
    _ out_intercept: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_polyfit1(x, x_len, y, y_len, out_slope, out_intercept)
}

/// Physiology: two-sided t-test p-value.
func ak_physio_two_sided_t_pvalue(_ t: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_two_sided_t_pvalue(t, df, out)
}

/// Physiology: t CDF.
func ak_physio_t_cdf(_ t: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_t_cdf(t, df, out)
}

/// Physiology: t quantile.
func ak_physio_t_quantile(_ p: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_t_quantile(p, df, out)
}

/// Physiology: NaN-aware mean.
func ak_physio_np_mean(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_np_mean(values, len, out)
}

/// Physiology: clamp.
func ak_physio_clamp(_ x: Double, _ lo: Double, _ hi: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_clamp(x, lo, hi, out)
}

/// Physiology: sum.
func ak_physio_sum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_sum(values, len, out)
}

/// Physiology: arg max.
func ak_physio_arg_max(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Int>) -> Int32 {
    return RustBridge.shared.ak_physio_arg_max(values, len, out)
}

/// Physiology: arg min.
func ak_physio_arg_min(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Int>) -> Int32 {
    return RustBridge.shared.ak_physio_arg_min(values, len, out)
}

/// Physiology: cumulative sum.
func ak_physio_cumsum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_cumsum(values, len, out)
}

/// Physiology: difference.
func ak_physio_diff(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    return RustBridge.shared.ak_physio_diff(values, len, out)
}

/// Physiology: rolling median.
func ak_physio_rolling_median(
    _ values: UnsafePointer<Double>, _ len: Int32,
    _ window: Int32, _ min_periods: Int32, _ center: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_rolling_median(values, len, window, min_periods, center, out)
}

/// Physiology: rolling std (sample).
func ak_physio_rolling_std_sample(
    _ values: UnsafePointer<Double>, _ len: Int32,
    _ window: Int32, _ min_periods: Int32,
    _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_physio_rolling_std_sample(values, len, window, min_periods, out)
}

/// Series: rolling mean.
func ak_series_rolling_mean(
    _ values: UnsafePointer<Double>, _ len: Int32, _ window: Int32, _ min_periods: Int32, _ center: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_rolling_mean(values, len, window, min_periods, center, out)
}

/// Series: centered rolling mean.
func ak_series_centered_rolling_mean(
    _ values: UnsafePointer<Double>, _ len: Int32, _ window: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_centered_rolling_mean(values, len, window, out)
}

/// Series: interpolate forward (limited).
func ak_series_interpolate_forward_limited(
    _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_interpolate_forward_limited(values, len, limit, out)
}

/// Series: ffill all.
func ak_series_ffill_all(
    _ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_ffill_all(values, len, out)
}

/// Series: bfill all.
func ak_series_bfill_all(
    _ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_bfill_all(values, len, out)
}

/// Series: ffill limited.
func ak_series_ffill_limited(
    _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_ffill_limited(values, len, limit, out)
}

/// Series: bfill limited.
func ak_series_bfill_limited(
    _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
) -> Int32 {
    return RustBridge.shared.ak_series_bfill_limited(values, len, limit, out)
}

/// Ostatni błąd z biblioteki Rust.
func ak_last_error() -> UnsafePointer<CChar>? {
    return RustBridge.shared.ak_last_error()
}

/// Wyczyść ostatni błąd z biblioteki Rust.
func ak_clear_error() {
    RustBridge.shared.ak_clear_error()
}

// MARK: - Status

private func toInt32(_ v: Int) -> Int32? {
    guard v >= Int(Int32.min) && v <= Int(Int32.max) else { return nil }
    return Int32(v)
}

private func callWithPointers<T>(_ values: [Double], _ body: (UnsafePointer<Double>, Int32) -> T) -> T {
    guard !values.isEmpty else { return body(UnsafePointer<Double>(bitPattern: 0)!, 0) }
    return values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return body(UnsafePointer<Double>(bitPattern: 0)!, 0) }
        let len = toInt32(buf.count) ?? 0
        return body(base, len)
    }
}

/// Dekoduje nazwę Ride z dokładnie `len` bajtów UTF-8 (bez terminatora NUL).
private func decodeRideName(_ ptr: UnsafePointer<CChar>?, _ len: Int32) -> String {
    guard let ptr = ptr, len > 0 else { return "" }
    return ptr.withMemoryRebound(to: UInt8.self, capacity: Int(len)) {
        String(decoding: UnsafeBufferPointer(start: $0, count: Int(len)), as: UTF8.self)
    }
}

enum AKFFIError: Error {
    case invalidArgument(String)
    case processing(String)
    case csvImport(String)
    case unknown(Int32)
}

private func checkStatus(_ code: Int32, context: String) throws {
    guard code == 0 else {
        let msg: String
        if let cstr = ak_last_error() {
            msg = String(cString: cstr)
        } else {
            msg = context
        }
        ak_clear_error()
        switch code {
        case 1: throw AKFFIError.invalidArgument(msg)
        case 4: throw AKFFIError.processing(msg)
        case 5: throw AKFFIError.csvImport(msg)
        default: throw AKFFIError.unknown(code)
        }
    }
}

// MARK: - Ride wrapper

final class AKRideRef {
    let ptr: UnsafeMutableRawPointer
    init(ptr: UnsafeMutableRawPointer) { self.ptr = ptr }
    deinit { ak_ride_free(ptr) }
}

/// Odpowiednik Swift `Ride` z backendem w Rust.
public struct AKRide {
    public var name: String
    public internal(set) var isProcessed: Bool = false
    private var ref: AKRideRef?
    private var columnsCache: [String: [Double]] = [:]

    public init(name: String) throws {
        self.name = name
        self.isProcessed = false
        var raw: UnsafeMutableRawPointer?
        let cName = name.utf8CString
        try cName.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            var code: Int32 = -1
            code = ak_ride_create(base, Int32(buf.count - 1), &raw)
            try checkStatus(code, context: "ak_ride_create")
        }
        guard let r = raw else {
            throw AKFFIError.unknown(-1)
        }
        self.ref = AKRideRef(ptr: r)
    }

    /// Wewnętrzny: otacza istniejący wskaźnik Rust (np. z ak_import_csv / ak_preprocess).
    internal init(rawPtr: UnsafeMutableRawPointer, name: String) {
        self.ref = AKRideRef(ptr: rawPtr)
        self.name = name
        self.isProcessed = true
    }

    public var rowCount: Int {
        guard let ref = ref else { return 0 }
        var count: Int32 = 0
        let code = ak_ride_row_count(ref.ptr, &count)
        precondition(code == 0, "ak_ride_row_count failed")
        return Int(count)
    }

    public func hasColumn(_ key: String) -> Bool {
        return columnsCache[key] != nil
    }

    public subscript(key: String) -> [Double] {
        if let cached = columnsCache[key] {
            return cached
        }
        guard let ref = ref else { return [] }
        var ptr: UnsafePointer<Double>?
        var len: Int32 = 0
        let cKey = key.utf8CString
        let code = cKey.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return Int32(-1) }
            return ak_ride_get_column(ref.ptr, base, Int32(buf.count - 1), &ptr, &len)
        }
        guard code == 0, let p = ptr else { return [] }
        return Array(UnsafeBufferPointer(start: p, count: Int(len)))
    }

    public mutating func addColumn(key: String, values: [Double]) throws {
        guard let ref = ref else { throw AKFFIError.invalidArgument("ride not initialized") }
        try values.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            let cKey = key.utf8CString
            let code = cKey.withUnsafeBufferPointer { kbuf in
                guard let kbase = kbuf.baseAddress else { return Int32(-1) }
                return ak_ride_add_column(ref.ptr, kbase, Int32(kbuf.count - 1), base, toInt32(buf.count) ?? 0)
            }
            try checkStatus(code, context: "ak_ride_add_column")
        }
        columnsCache[key] = values
    }

    /// Przetworzony Ride (preprocessing w Rust).
    public mutating func preprocess() throws {
        guard let ref = ref else { throw AKFFIError.invalidArgument("ride not initialized") }
        var outRaw: UnsafeMutableRawPointer?
        let code = ak_preprocess(ref.ptr, &outRaw)
        try checkStatus(code, context: "ak_preprocess")
        // Zastąp wewnętrzny wskaźnik przetworzonym Ride.
        self.ref = AKRideRef(ptr: outRaw!)
        self.isProcessed = true
        self.columnsCache.removeAll()
        // Odczytaj nową nazwę.
        var namePtr: UnsafePointer<CChar>?
        var nameLen: Int32 = 0
        _ = ak_ride_name(outRaw!, &namePtr, &nameLen)
        self.name = decodeRideName(namePtr, nameLen)
    }
}

// MARK: - Settings wrapper

final class AKSettingsRef {
    let ptr: UnsafeMutableRawPointer
    init(ptr: UnsafeMutableRawPointer) { self.ptr = ptr }
    deinit { ak_settings_free(ptr) }
}

/// Odpowiednik Swift `Settings` z backendem w Rust.
public struct AKSettings {
    public var ftp: Double = 275.0
    public var weight: Double = 97.0
    public var cp: Double = 380.0
    public var wPrime: Double = 15600.0
    public var maxHR: Double = 185.0
    public var extra: [String: Double] = [:]
    private var ref: AKSettingsRef?

    public init() throws {
        var raw: UnsafeMutableRawPointer?
        let code = ak_settings_create_default(&raw)
        try checkStatus(code, context: "ak_settings_create_default")
        self.ref = AKSettingsRef(ptr: raw!)
        // Odczytaj domyślne wartości z Rust.
        self.ftp = try getDouble(key: "ftp")
        self.weight = try getDouble(key: "weight")
        self.cp = try getDouble(key: "cp")
        self.wPrime = try getDouble(key: "w_prime")
        self.maxHR = try getDouble(key: "max_hr")
        for k in ["rider_height", "rider_age", "is_male", "vt1_watts", "vt2_watts", "vt1_vent", "vt2_vent", "crank_length"] {
            self.extra[k] = try getDouble(key: k)
        }
    }

    private mutating func getDouble(key: String) throws -> Double {
        guard let ref = ref else { throw AKFFIError.invalidArgument("settings not initialized") }
        var value: Double = 0
        let cKey = key.utf8CString
        let code = cKey.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return Int32(-1) }
            return ak_settings_get(ref.ptr, base, Int32(buf.count - 1), &value)
        }
        try checkStatus(code, context: "ak_settings_get")
        return value
    }

    public mutating func set(_ key: String, _ value: Double) throws {
        guard let ref = ref else { throw AKFFIError.invalidArgument("settings not initialized") }
        let cKey = key.utf8CString
        let code = cKey.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return Int32(-1) }
            return ak_settings_set(ref.ptr, base, Int32(buf.count - 1), value)
        }
        try checkStatus(code, context: "ak_settings_set")
        switch key {
        case "ftp": ftp = value
        case "weight": weight = value
        case "cp": cp = value
        case "w_prime": wPrime = value
        case "max_hr": maxHR = value
        default: extra[key] = value
        }
    }
}

// MARK: - CSV import

/// Importuje plik CSV/TXT do `AKRide` przez Rust.
public func akImportCSV(path: String) throws -> AKRide {
    var raw: UnsafeMutableRawPointer?
    let cPath = path.utf8CString
    let code = cPath.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return Int32(-1) }
        return ak_import_csv(base, Int32(buf.count - 1), &raw)
    }
    try checkStatus(code, context: "ak_import_csv")
    var ride = AKRide(rawPtr: raw!, name: "")
    // Odczytaj nazwę z Ride (nazwa pliku).
    var namePtr: UnsafePointer<CChar>?
    var nameLen: Int32 = 0
    _ = ak_ride_name(raw!, &namePtr, &nameLen)
    ride.name = decodeRideName(namePtr, nameLen)
    return ride
}

// MARK: - Stats

public func akStatsMean(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_mean(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akStatsQuantile(_ values: [Double], _ q: Double) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_quantile(base, toInt32(buf.count) ?? 0, q, &result)
    }
    return result
}

public func akStatsCorrelation(_ x: [Double], _ y: [Double]) -> Double {
    let n = min(x.count, y.count)
    guard n >= 2 else { return Double.nan }
    var result: Double = 0
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            _ = ak_stats_correlation(xb, toInt32(n) ?? 0, yb, toInt32(n) ?? 0, &result)
        }
    }
    return result
}

// MARK: - Performance

public func akPerfTTE(power: Double, cp: Double, wPrime: Double) -> Double {
    var result: Double = 0
    _ = ak_perf_tte(power, cp, wPrime, &result)
    return result
}

public func akPerfLinearRegression(_ x: [Double], _ y: [Double]) -> (slope: Double, intercept: Double, r: Double, pValue: Double, stdErr: Double)? {
    let n = min(x.count, y.count)
    guard n >= 2 else { return nil }
    var slope: Double = 0, intercept: Double = 0, r: Double = 0
    var pValue: Double = 0, stdErr: Double = 0
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            let code = ak_perf_linear_regression(
                xb, toInt32(n) ?? 0, yb, toInt32(n) ?? 0,
                &slope, &intercept, &r, &pValue, &stdErr
            )
            precondition(code == 0, "ak_perf_linear_regression failed")
        }
    }
    return (slope, intercept, r, pValue, stdErr)
}

// MARK: - Physiology

public func akPhysioFiltfilt(b: [Double], a: [Double], x: [Double], padlen: Int) -> [Double] {
    var out = [Double](repeating: 0, count: x.count)
    var outLen: Int32 = 0
    b.withUnsafeBufferPointer { bb in
        guard let bb = bb.baseAddress else { return }
        a.withUnsafeBufferPointer { aa in
            guard let aa = aa.baseAddress else { return }
            x.withUnsafeBufferPointer { xx in
                guard let xx = xx.baseAddress else { return }
                _ = ak_physio_filtfilt(bb, toInt32(b.count) ?? 0, aa, toInt32(a.count) ?? 0, xx, toInt32(x.count) ?? 0, toInt32(padlen) ?? 0, &out, &outLen)
            }
        }
    }
    return Array(out.prefix(Int(outLen)))
}

public func akPhysioButter2Lowpass(wn: Double) -> (b: [Double], a: [Double]) {
    var b0: Double = 0, b1: Double = 0, b2: Double = 0
    var a1: Double = 0, a2: Double = 0
    _ = ak_physio_butter2_lowpass(wn, &b0, &b1, &b2, &a1, &a2)
    return ([b0, b1, b2], [1.0, a1, a2])
}

public func akPhysioSavgolFilter(y: [Double], windowLength: Int, polyorder: Int) -> [Double] {
    var out = [Double](repeating: 0, count: y.count)
    y.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_savgol_filter(base, toInt32(buf.count) ?? 0, toInt32(windowLength) ?? 0, toInt32(polyorder) ?? 0, &out)
    }
    return out
}

public func akPhysioFindPeaks(_ x: [Double], distance: Int = 1) -> [Int] {
    var out = [Int](repeating: 0, count: x.count)
    var outLen: Int32 = 0
    x.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_find_peaks(base, toInt32(buf.count) ?? 0, toInt32(distance) ?? 0, &out, &outLen)
    }
    return Array(out.prefix(Int(outLen)))
}

public func akPhysioLinRegress(_ x: [Double], _ y: [Double]) -> (slope: Double, intercept: Double, r: Double, p: Double, stderr: Double)? {
    let n = min(x.count, y.count)
    guard n >= 2 else { return nil }
    var slope: Double = 0, intercept: Double = 0, r: Double = 0, p: Double = 0, stderr: Double = 0
    var ok = false
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            let code = ak_physio_linregress(xb, toInt32(n) ?? 0, yb, toInt32(n) ?? 0, &slope, &intercept, &r, &p, &stderr)
            ok = code == 0
        }
    }
    guard ok else { return nil }
    return (slope, intercept, r, p, stderr)
}

// MARK: - Physiology Swift helpers

public func akPhysioCurveFitExp(_ x: [Double], _ y: [Double]) -> (a: Double, b: Double, c: Double)? {
    guard !x.isEmpty, x.count == y.count else { return nil }
    var a: Double = 0, b: Double = 0, c: Double = 0
    var status: Int32 = -1
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            status = ak_physio_curve_fit_exp(xb, toInt32(x.count) ?? 0, yb, toInt32(y.count) ?? 0, &a, &b, &c)
        }
    }
    guard status == 0 else { return nil }
    return (a, b, c)
}

public func akPhysioCurveFitMonoExponential(_ t: [Double], _ yDelta: [Double], amplitudeGuess: Double) -> (a: Double, tau: Double, td: Double)? {
    guard !t.isEmpty, t.count == yDelta.count else { return nil }
    var a: Double = 0, tau: Double = 0, td: Double = 0
    var status: Int32 = -1
    t.withUnsafeBufferPointer { tb in
        guard let tb = tb.baseAddress else { return }
        yDelta.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            status = ak_physio_curve_fit_mono_exponential(tb, toInt32(t.count) ?? 0, yb, toInt32(yDelta.count) ?? 0, amplitudeGuess, &a, &tau, &td)
        }
    }
    guard status == 0 else { return nil }
    return (a, tau, td)
}

public func akPhysioFindPeaksProminence(_ x: [Double], distance: Int = 1, prominence: Double = 0.0) -> [Int] {
    var out = [Int](repeating: 0, count: x.count)
    var outLen: Int32 = 0
    x.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_find_peaks_prominence(base, toInt32(buf.count) ?? 0, toInt32(distance) ?? 0, prominence, &out, &outLen)
    }
    return Array(out.prefix(Int(outLen)))
}

public func akPhysioUniformFilter1D(_ input: [Double], size: Int) -> [Double] {
    guard !input.isEmpty, size > 1 else { return input }
    var out = [Double](repeating: 0, count: input.count)
    input.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_uniform_filter_1d(base, toInt32(buf.count) ?? 0, toInt32(size) ?? 0, &out)
    }
    return out
}

public func akPhysioFastGradient(_ smo2: [Double], _ power: [Double]) -> [Double] {
    guard !smo2.isEmpty, smo2.count == power.count else { return [] }
    var out = [Double](repeating: 0, count: smo2.count)
    smo2.withUnsafeBufferPointer { sb in
        guard let sb = sb.baseAddress else { return }
        power.withUnsafeBufferPointer { pb in
            guard let pb = pb.baseAddress else { return }
            _ = ak_physio_fast_gradient(sb, pb, toInt32(smo2.count) ?? 0, &out)
        }
    }
    return out
}

public func akPhysioFastCurvature(_ smo2: [Double], _ power: [Double]) -> [Double] {
    guard !smo2.isEmpty, smo2.count == power.count else { return [] }
    var out = [Double](repeating: 0, count: smo2.count)
    smo2.withUnsafeBufferPointer { sb in
        guard let sb = sb.baseAddress else { return }
        power.withUnsafeBufferPointer { pb in
            guard let pb = pb.baseAddress else { return }
            _ = ak_physio_fast_curvature(sb, pb, toInt32(smo2.count) ?? 0, &out)
        }
    }
    return out
}

// MARK: - Physiology Swift helpers (additional)

public func akPhysioGradient(_ y: [Double], _ x: [Double]?) -> [Double] {
    guard !y.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: y.count)
    y.withUnsafeBufferPointer { yb in
        guard let yb = yb.baseAddress else { return }
        if let x = x, !x.isEmpty {
            x.withUnsafeBufferPointer { xb in
                guard let xb = xb.baseAddress else { return }
                _ = ak_physio_gradient(yb, toInt32(y.count) ?? 0, xb, toInt32(x.count) ?? 0, &out)
            }
        } else {
            _ = ak_physio_gradient_unit(yb, toInt32(y.count) ?? 0, &out)
        }
    }
    return out
}

public func akPhysioFillNaN(_ a: [Double], _ b: [Double]) -> [Double] {
    guard !a.isEmpty, a.count == b.count else { return a }
    var out = [Double](repeating: 0, count: a.count)
    a.withUnsafeBufferPointer { ab in
        guard let ab = ab.baseAddress else { return }
        b.withUnsafeBufferPointer { bb in
            guard let bb = bb.baseAddress else { return }
            _ = ak_physio_fill_nan(ab, toInt32(a.count) ?? 0, bb, toInt32(b.count) ?? 0, &out)
        }
    }
    return out
}

public func akPhysioFfill(_ values: [Double]) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_ffill(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akPhysioBfill(_ values: [Double]) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_bfill(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akPhysioPearson(_ x: [Double], _ y: [Double]) -> Double {
    let n = min(x.count, y.count)
    guard n >= 2 else { return Double.nan }
    var result: Double = 0
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            _ = ak_physio_pearson(xb, toInt32(n) ?? 0, yb, toInt32(n) ?? 0, &result)
        }
    }
    return result
}

public func akPhysioPolyfit1(_ x: [Double], _ y: [Double]) -> (slope: Double, intercept: Double)? {
    let n = min(x.count, y.count)
    guard n >= 2 else { return nil }
    var slope: Double = 0, intercept: Double = 0
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        y.withUnsafeBufferPointer { yb in
            guard let yb = yb.baseAddress else { return }
            let code = ak_physio_polyfit1(xb, toInt32(n) ?? 0, yb, toInt32(n) ?? 0, &slope, &intercept)
            guard code == 0 else { return }
        }
    }
    return (slope, intercept)
}

public func akPhysioTwoSidedTPValue(_ t: Double, _ df: Double) -> Double {
    var result: Double = 0
    _ = ak_physio_two_sided_t_pvalue(t, df, &result)
    return result
}

public func akPhysioTCDF(_ t: Double, _ df: Double) -> Double {
    var result: Double = 0
    _ = ak_physio_t_cdf(t, df, &result)
    return result
}

public func akPhysioTQuantile(_ p: Double, _ df: Double) -> Double {
    var result: Double = 0
    _ = ak_physio_t_quantile(p, df, &result)
    return result
}

// MARK: - Physiology Swift helpers (additional)

public func akPhysioNpMean(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_np_mean(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akPhysioClamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
    var result: Double = 0
    _ = ak_physio_clamp(x, lo, hi, &result)
    return result
}

public func akPhysioSum(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_sum(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akPhysioArgMax(_ values: [Double]) -> Int {
    guard !values.isEmpty else { return 0 }
    var result: Int = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_arg_max(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akPhysioArgMin(_ values: [Double]) -> Int {
    guard !values.isEmpty else { return 0 }
    var result: Int = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_arg_min(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akPhysioCumsum(_ values: [Double]) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_cumsum(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akPhysioDiff(_ values: [Double]) -> [Double] {
    guard values.count >= 2 else { return [] }
    var out = [Double](repeating: 0, count: values.count - 1)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_diff(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akPhysioRollingMedian(_ values: [Double], window: Int, minPeriods: Int, center: Bool) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_rolling_median(
            base, toInt32(buf.count) ?? 0,
            toInt32(window) ?? 0, toInt32(minPeriods) ?? 0, center ? 1 : 0,
            &out
        )
    }
    return out
}

public func akPhysioRollingStdSample(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_physio_rolling_std_sample(
            base, toInt32(buf.count) ?? 0,
            toInt32(window) ?? 0, toInt32(minPeriods) ?? 0,
            &out
        )
    }
    return out
}

// MARK: - Series Swift helpers

public func akSeriesRollingMean(_ values: [Double], window: Int, minPeriods: Int, center: Bool = false) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_rolling_mean(base, toInt32(buf.count) ?? 0, toInt32(window) ?? 0, toInt32(minPeriods) ?? 0, center ? 1 : 0, &out)
    }
    return out
}

public func akSeriesCenteredRollingMean(_ values: [Double], window: Int) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_centered_rolling_mean(base, toInt32(buf.count) ?? 0, toInt32(window) ?? 0, &out)
    }
    return out
}

public func akSeriesInterpolateForwardLimited(_ values: [Double], limit: Int) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_interpolate_forward_limited(base, toInt32(buf.count) ?? 0, toInt32(limit) ?? 0, &out)
    }
    return out
}

public func akSeriesFfillAll(_ values: [Double]) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_ffill_all(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akSeriesBfillAll(_ values: [Double]) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_bfill_all(base, toInt32(buf.count) ?? 0, &out)
    }
    return out
}

public func akSeriesFfillLimited(_ values: [Double], limit: Int) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_ffill_limited(base, toInt32(buf.count) ?? 0, toInt32(limit) ?? 0, &out)
    }
    return out
}

public func akSeriesBfillLimited(_ values: [Double], limit: Int) -> [Double] {
    guard !values.isEmpty else { return [] }
    var out = [Double](repeating: 0, count: values.count)
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_series_bfill_limited(base, toInt32(buf.count) ?? 0, toInt32(limit) ?? 0, &out)
    }
    return out
}

// MARK: - Stats Swift helpers

public func akStatsNanMin(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_nan_min(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akStatsNanMax(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_nan_max(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akStatsNanSum(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_nan_sum(base, toInt32(buf.count) ?? 0, &result)
    }
    return result
}

public func akStatsNanVariance(_ values: [Double], ddof: Int) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_nan_variance(base, toInt32(buf.count) ?? 0, toInt32(ddof) ?? 0, &result)
    }
    return result
}

public func akStatsNanStd(_ values: [Double], ddof: Int) -> Double {
    guard !values.isEmpty else { return Double.nan }
    var result: Double = 0
    values.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        _ = ak_stats_nan_std(base, toInt32(buf.count) ?? 0, toInt32(ddof) ?? 0, &result)
    }
    return result
}

public func akStatsPyRound(_ value: Double, digits: Int) -> Double {
    var result: Double = 0
    _ = ak_stats_py_round(value, toInt32(digits) ?? 0, &result)
    return result
}

// MARK: - Performance Swift helpers

public func akPerfInterp(_ x: [Double], _ xp: [Double], _ fp: [Double]) -> [Double] {
    guard !x.isEmpty, !xp.isEmpty, xp.count == fp.count else { return [Double](repeating: 0, count: x.count) }
    var out = [Double](repeating: 0, count: x.count)
    x.withUnsafeBufferPointer { xb in
        guard let xb = xb.baseAddress else { return }
        xp.withUnsafeBufferPointer { xpb in
            guard let xpb = xpb.baseAddress else { return }
            fp.withUnsafeBufferPointer { fpb in
                guard let fpb = fpb.baseAddress else { return }
                _ = ak_perf_interp(xb, toInt32(x.count) ?? 0, xpb, toInt32(xp.count) ?? 0, fpb, toInt32(fp.count) ?? 0, &out)
            }
        }
    }
    return out
}

// MARK: - AKRide all-columns helper

extension AKRide {
    /// Zwraca wszystkie kolumny jako [String: [Double]].
    /// Używane po przetworzeniu w Rust (preprocess, import).
    public func allColumns() -> [String: [Double]] {
        guard let ref = ref else { return [:] }
        var count: Int32 = 0
        let code = ak_ride_column_count(ref.ptr, &count)
        guard code == 0 else { return [:] }
        var result: [String: [Double]] = [:]
        for i in 0..<Int(count) {
            var keyPtr: UnsafePointer<CChar>?
            var keyLen: Int32 = 0
            var valPtr: UnsafePointer<Double>?
            var valLen: Int32 = 0
            let code = ak_ride_column_at(ref.ptr, Int32(i), &keyPtr, &keyLen, &valPtr, &valLen)
            guard code == 0, let keyPtr = keyPtr, let valPtr = valPtr else { continue }
            let key = keyPtr.withMemoryRebound(to: UInt8.self, capacity: Int(keyLen)) {
                String(decoding: UnsafeBufferPointer(start: $0, count: Int(keyLen)), as: UTF8.self)
            }
            let vals = Array(UnsafeBufferPointer(start: valPtr, count: Int(valLen)))
            result[key] = vals
        }
        return result
    }
}
