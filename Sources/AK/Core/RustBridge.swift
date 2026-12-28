//! RustBridge — singleton ładujący bibliotekę `libak_core.dylib` przez dlopen/dlsym.
//! Wszystkie symbole C ABI są ładowane w czasie uruchomienia (nie linkowane statycznie).

import Foundation

/// Błąd związany z ładowaniem lub wywoływaniem biblioteki Rust.
enum RustBridgeError: Error, CustomStringConvertible {
    case libraryNotFound(path: String)
    case dlopenFailed(String)
    case symbolMissing(String)
    case callFailed(Int32, context: String)

    var description: String {
        switch self {
        case .libraryNotFound(let path):
            return "Nie znaleziono biblioteki Rust: \(path)"
        case .dlopenFailed(let msg):
            return "Błąd dlopen: \(msg)"
        case .symbolMissing(let name):
            return "Brak symbolu w bibliotece Rust: \(name)"
        case .callFailed(let code, let context):
            return "Błąd wywołania FFI (kod \(code)): \(context)"
        }
    }
}

/// Singleton mostu do biblioteki `ak_core` (Rust cdylib).
public final class RustBridge: @unchecked Sendable {

    public static let shared = RustBridge()

    private let handle: UnsafeMutableRawPointer?

    private init() {
        // Szukaj dylib w Resources aplikacji (po spakowaniu) oraz w katalogu rust/target/release (dewelopersko).
        var dylibPath: String?

        if let bundleURL = Bundle.main.resourceURL {
            let candidate = bundleURL.appendingPathComponent("libak_core.dylib")
            if FileManager.default.fileExists(atPath: candidate.path) {
                dylibPath = candidate.path
            }
        }

        if dylibPath == nil {
            // Fallback deweloperski: rust/target/release relative to the project root.
            let candidates = [
                "/Users/wielkikrzychmbp/Analiza_Kolarska/rust/target/release/libak_core.dylib",
                FileManager.default.currentDirectoryPath + "/rust/target/release/libak_core.dylib",
            ]
            for c in candidates {
                if FileManager.default.fileExists(atPath: c) {
                    dylibPath = c
                    break
                }
            }
        }

        guard let path = dylibPath else {
            fatalError("Nie znaleziono biblioteki Rust: libak_core.dylib")
        }

        self.handle = path.withCString { dlopen($0, RTLD_NOW) }
        if self.handle == nil {
            let errPtr = ak_dlerror(); let msg = errPtr.map { String(cString: $0) } ?? "unknown error"
            fatalError("Błąd dlopen: " + msg)
        }

        loadAllSymbols()
    }

    deinit {
        if let h = handle {
            dlclose(h)
        }
    }

    // MARK: - Private symbol loading

    private typealias DLSymFunc = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> UnsafeMutableRawPointer?

    private func loadSymbol(_ name: String) -> UnsafeMutableRawPointer {
        let sym = dlsym(handle, name)
        guard sym != nil else {
            let errPtr = ak_dlerror(); let msg = errPtr.map { String(cString: $0) } ?? "unknown error"
            fatalError("Brak symbolu: " + name + " (" + msg + ")")
        }
        return sym!
    }

    private func loadAllSymbols() {
        // Wszystkie symbole są ładowane leniwie przy pierwszym użyciu przez getter'y poniżej.
        // Tu tylko wstępna walidacja, że biblioteka jest dostępna.
    }

    // MARK: - Symbol lazy getters

    private lazy var sym_ak_ride_create: UnsafeMutableRawPointer = loadSymbol("ak_ride_create")
    private lazy var sym_ak_ride_add_column: UnsafeMutableRawPointer = loadSymbol("ak_ride_add_column")
    private lazy var sym_ak_ride_get_column: UnsafeMutableRawPointer = loadSymbol("ak_ride_get_column")
    private lazy var sym_ak_ride_row_count: UnsafeMutableRawPointer = loadSymbol("ak_ride_row_count")
    private lazy var sym_ak_ride_free: UnsafeMutableRawPointer = loadSymbol("ak_ride_free")
    private lazy var sym_ak_ride_name: UnsafeMutableRawPointer = loadSymbol("ak_ride_name")
    private lazy var sym_ak_ride_column_count: UnsafeMutableRawPointer = loadSymbol("ak_ride_column_count")
    private lazy var sym_ak_ride_column_at: UnsafeMutableRawPointer = loadSymbol("ak_ride_column_at")

    private lazy var sym_ak_settings_create_default: UnsafeMutableRawPointer = loadSymbol("ak_settings_create_default")
    private lazy var sym_ak_settings_set: UnsafeMutableRawPointer = loadSymbol("ak_settings_set")
    private lazy var sym_ak_settings_get: UnsafeMutableRawPointer = loadSymbol("ak_settings_get")
    private lazy var sym_ak_settings_free: UnsafeMutableRawPointer = loadSymbol("ak_settings_free")

    private lazy var sym_ak_preprocess: UnsafeMutableRawPointer = loadSymbol("ak_preprocess")
    private lazy var sym_ak_import_csv: UnsafeMutableRawPointer = loadSymbol("ak_import_csv")

    private lazy var sym_ak_stats_mean: UnsafeMutableRawPointer = loadSymbol("ak_stats_mean")
    private lazy var sym_ak_stats_quantile: UnsafeMutableRawPointer = loadSymbol("ak_stats_quantile")
    private lazy var sym_ak_stats_correlation: UnsafeMutableRawPointer = loadSymbol("ak_stats_correlation")
    private lazy var sym_ak_stats_nan_min: UnsafeMutableRawPointer = loadSymbol("ak_stats_nan_min")
    private lazy var sym_ak_stats_nan_max: UnsafeMutableRawPointer = loadSymbol("ak_stats_nan_max")
    private lazy var sym_ak_stats_nan_sum: UnsafeMutableRawPointer = loadSymbol("ak_stats_nan_sum")
    private lazy var sym_ak_stats_nan_variance: UnsafeMutableRawPointer = loadSymbol("ak_stats_nan_variance")
    private lazy var sym_ak_stats_nan_std: UnsafeMutableRawPointer = loadSymbol("ak_stats_nan_std")
    private lazy var sym_ak_stats_py_round: UnsafeMutableRawPointer = loadSymbol("ak_stats_py_round")

    private lazy var sym_ak_perf_tte: UnsafeMutableRawPointer = loadSymbol("ak_perf_tte")
    private lazy var sym_ak_perf_linear_regression: UnsafeMutableRawPointer = loadSymbol("ak_perf_linear_regression")
    private lazy var sym_ak_perf_interp: UnsafeMutableRawPointer = loadSymbol("ak_perf_interp")

    private lazy var sym_ak_physio_butter2_lowpass: UnsafeMutableRawPointer = loadSymbol("ak_physio_butter2_lowpass")
    private lazy var sym_ak_physio_filtfilt: UnsafeMutableRawPointer = loadSymbol("ak_physio_filtfilt")
    private lazy var sym_ak_physio_savgol_filter: UnsafeMutableRawPointer = loadSymbol("ak_physio_savgol_filter")
    private lazy var sym_ak_physio_find_peaks: UnsafeMutableRawPointer = loadSymbol("ak_physio_find_peaks")
    private lazy var sym_ak_physio_linregress: UnsafeMutableRawPointer = loadSymbol("ak_physio_linregress")
    private lazy var sym_ak_physio_curve_fit_exp: UnsafeMutableRawPointer = loadSymbol("ak_physio_curve_fit_exp")
    private lazy var sym_ak_physio_curve_fit_mono_exponential: UnsafeMutableRawPointer = loadSymbol("ak_physio_curve_fit_mono_exponential")
    private lazy var sym_ak_physio_find_peaks_prominence: UnsafeMutableRawPointer = loadSymbol("ak_physio_find_peaks_prominence")
    private lazy var sym_ak_physio_uniform_filter_1d: UnsafeMutableRawPointer = loadSymbol("ak_physio_uniform_filter_1d")
    private lazy var sym_ak_physio_fast_gradient: UnsafeMutableRawPointer = loadSymbol("ak_physio_fast_gradient")
    private lazy var sym_ak_physio_fast_curvature: UnsafeMutableRawPointer = loadSymbol("ak_physio_fast_curvature")
    private lazy var sym_ak_physio_gradient: UnsafeMutableRawPointer = loadSymbol("ak_physio_gradient")
    private lazy var sym_ak_physio_gradient_unit: UnsafeMutableRawPointer = loadSymbol("ak_physio_gradient_unit")
    private lazy var sym_ak_physio_fill_nan: UnsafeMutableRawPointer = loadSymbol("ak_physio_fill_nan")
    private lazy var sym_ak_physio_ffill: UnsafeMutableRawPointer = loadSymbol("ak_physio_ffill")
    private lazy var sym_ak_physio_bfill: UnsafeMutableRawPointer = loadSymbol("ak_physio_bfill")
    private lazy var sym_ak_physio_pearson: UnsafeMutableRawPointer = loadSymbol("ak_physio_pearson")
    private lazy var sym_ak_physio_polyfit1: UnsafeMutableRawPointer = loadSymbol("ak_physio_polyfit1")
    private lazy var sym_ak_physio_two_sided_t_pvalue: UnsafeMutableRawPointer = loadSymbol("ak_physio_two_sided_t_pvalue")
    private lazy var sym_ak_physio_t_cdf: UnsafeMutableRawPointer = loadSymbol("ak_physio_t_cdf")
    private lazy var sym_ak_physio_t_quantile: UnsafeMutableRawPointer = loadSymbol("ak_physio_t_quantile")
    private lazy var sym_ak_physio_np_mean: UnsafeMutableRawPointer = loadSymbol("ak_physio_np_mean")
    private lazy var sym_ak_physio_clamp: UnsafeMutableRawPointer = loadSymbol("ak_physio_clamp")
    private lazy var sym_ak_physio_sum: UnsafeMutableRawPointer = loadSymbol("ak_physio_sum")
    private lazy var sym_ak_physio_arg_max: UnsafeMutableRawPointer = loadSymbol("ak_physio_arg_max")
    private lazy var sym_ak_physio_arg_min: UnsafeMutableRawPointer = loadSymbol("ak_physio_arg_min")
    private lazy var sym_ak_physio_cumsum: UnsafeMutableRawPointer = loadSymbol("ak_physio_cumsum")
    private lazy var sym_ak_physio_diff: UnsafeMutableRawPointer = loadSymbol("ak_physio_diff")
    private lazy var sym_ak_physio_rolling_median: UnsafeMutableRawPointer = loadSymbol("ak_physio_rolling_median")
    private lazy var sym_ak_physio_rolling_std_sample: UnsafeMutableRawPointer = loadSymbol("ak_physio_rolling_std_sample")

    private lazy var sym_ak_series_rolling_mean: UnsafeMutableRawPointer = loadSymbol("ak_series_rolling_mean")
    private lazy var sym_ak_series_centered_rolling_mean: UnsafeMutableRawPointer = loadSymbol("ak_series_centered_rolling_mean")
    private lazy var sym_ak_series_interpolate_forward_limited: UnsafeMutableRawPointer = loadSymbol("ak_series_interpolate_forward_limited")
    private lazy var sym_ak_series_ffill_all: UnsafeMutableRawPointer = loadSymbol("ak_series_ffill_all")
    private lazy var sym_ak_series_bfill_all: UnsafeMutableRawPointer = loadSymbol("ak_series_bfill_all")
    private lazy var sym_ak_series_ffill_limited: UnsafeMutableRawPointer = loadSymbol("ak_series_ffill_limited")
    private lazy var sym_ak_series_bfill_limited: UnsafeMutableRawPointer = loadSymbol("ak_series_bfill_limited")

    private lazy var sym_ak_last_error: UnsafeMutableRawPointer = loadSymbol("ak_last_error")
    private lazy var sym_ak_clear_error: UnsafeMutableRawPointer = loadSymbol("ak_clear_error")

    // MARK: - Public FFI call wrappers

    public func ak_ride_create(_ name: UnsafePointer<CChar>, _ name_len: Int32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<CChar>, Int32, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_create, to: Fn.self)
        return fn(name, name_len, out)
    }

    public func ak_ride_add_column(_ ride: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ values: UnsafePointer<Double>, _ len: Int32) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32, UnsafePointer<Double>, Int32) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_add_column, to: Fn.self)
        return fn(ride, key, key_len, values, len)
    }

    public func ak_ride_get_column(_ ride: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ out: UnsafeMutablePointer<UnsafePointer<Double>?>, _ out_len: UnsafeMutablePointer<Int32>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<UnsafePointer<Double>?>, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_get_column, to: Fn.self)
        return fn(ride, key, key_len, out, out_len)
    }

    public func ak_ride_row_count(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Int32>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_row_count, to: Fn.self)
        return fn(ride, out)
    }

    public func ak_ride_free(_ ride: UnsafeMutableRawPointer) {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer) -> Void
        let fn = unsafeBitCast(sym_ak_ride_free, to: Fn.self)
        fn(ride)
    }

    public func ak_ride_name(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<UnsafePointer<CChar>?>, _ out_len: UnsafeMutablePointer<Int32>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafePointer<CChar>?>, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_name, to: Fn.self)
        return fn(ride, out, out_len)
    }

    public func ak_ride_column_count(_ ride: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Int32>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_column_count, to: Fn.self)
        return fn(ride, out)
    }

    public func ak_ride_column_at(
        _ ride: UnsafeMutableRawPointer,
        _ index: Int32,
        _ out_key: UnsafeMutablePointer<UnsafePointer<CChar>?>,
        _ out_key_len: UnsafeMutablePointer<Int32>,
        _ out_values: UnsafeMutablePointer<UnsafePointer<Double>?>,
        _ out_values_len: UnsafeMutablePointer<Int32>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, Int32, UnsafeMutablePointer<UnsafePointer<CChar>?>, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<UnsafePointer<Double>?>, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_ride_column_at, to: Fn.self)
        return fn(ride, index, out_key, out_key_len, out_values, out_values_len)
    }

    public func ak_settings_create_default(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let fn = unsafeBitCast(sym_ak_settings_create_default, to: Fn.self)
        return fn(out)
    }

    public func ak_settings_set(_ settings: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ value: Double) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32, Double) -> Int32
        let fn = unsafeBitCast(sym_ak_settings_set, to: Fn.self)
        return fn(settings, key, key_len, value)
    }

    public func ak_settings_get(_ settings: UnsafeMutableRawPointer, _ key: UnsafePointer<CChar>, _ key_len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_settings_get, to: Fn.self)
        return fn(settings, key, key_len, out)
    }

    public func ak_settings_free(_ settings: UnsafeMutableRawPointer) {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer) -> Void
        let fn = unsafeBitCast(sym_ak_settings_free, to: Fn.self)
        fn(settings)
    }

    public func ak_preprocess(_ input: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
        typealias Fn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let fn = unsafeBitCast(sym_ak_preprocess, to: Fn.self)
        return fn(input, out)
    }

    public func ak_import_csv(_ path: UnsafePointer<CChar>, _ path_len: Int32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<CChar>, Int32, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let fn = unsafeBitCast(sym_ak_import_csv, to: Fn.self)
        return fn(path, path_len, out)
    }

    public func ak_stats_mean(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_mean, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_stats_quantile(_ values: UnsafePointer<Double>, _ len: Int32, _ q: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_quantile, to: Fn.self)
        return fn(values, len, q, out)
    }

    public func ak_stats_correlation(_ x: UnsafePointer<Double>, _ x_len: Int32, _ y: UnsafePointer<Double>, _ y_len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_correlation, to: Fn.self)
        return fn(x, x_len, y, y_len, out)
    }

    public func ak_stats_nan_min(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_nan_min, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_stats_nan_max(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_nan_max, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_stats_nan_sum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_nan_sum, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_stats_nan_variance(_ values: UnsafePointer<Double>, _ len: Int32, _ ddof: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_nan_variance, to: Fn.self)
        return fn(values, len, ddof, out)
    }

    public func ak_stats_nan_std(_ values: UnsafePointer<Double>, _ len: Int32, _ ddof: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_nan_std, to: Fn.self)
        return fn(values, len, ddof, out)
    }

    public func ak_stats_py_round(_ value: Double, _ digits: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_stats_py_round, to: Fn.self)
        return fn(value, digits, out)
    }

    public func ak_perf_tte(_ power: Double, _ cp: Double, _ w_prime: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Double, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_perf_tte, to: Fn.self)
        return fn(power, cp, w_prime, out)
    }

    public func ak_perf_linear_regression(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out_slope: UnsafeMutablePointer<Double>,
        _ out_intercept: UnsafeMutablePointer<Double>,
        _ out_r: UnsafeMutablePointer<Double>,
        _ out_p: UnsafeMutablePointer<Double>,
        _ out_stderr: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_perf_linear_regression, to: Fn.self)
        return fn(x, x_len, y, y_len, out_slope, out_intercept, out_r, out_p, out_stderr)
    }

    public func ak_perf_interp(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ xp: UnsafePointer<Double>, _ xp_len: Int32,
        _ fp: UnsafePointer<Double>, _ fp_len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_perf_interp, to: Fn.self)
        return fn(x, x_len, xp, xp_len, fp, fp_len, out)
    }

    public func ak_physio_butter2_lowpass(
        _ wn: Double,
        _ out_b0: UnsafeMutablePointer<Double>,
        _ out_b1: UnsafeMutablePointer<Double>,
        _ out_b2: UnsafeMutablePointer<Double>,
        _ out_a1: UnsafeMutablePointer<Double>,
        _ out_a2: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (Double, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_butter2_lowpass, to: Fn.self)
        return fn(wn, out_b0, out_b1, out_b2, out_a1, out_a2)
    }

    public func ak_physio_filtfilt(
        _ b: UnsafePointer<Double>, _ b_len: Int32,
        _ a: UnsafePointer<Double>, _ a_len: Int32,
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ padlen: Int32,
        _ out: UnsafeMutablePointer<Double>,
        _ out_len: UnsafeMutablePointer<Int32>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            Int32,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Int32>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_filtfilt, to: Fn.self)
        return fn(b, b_len, a, a_len, x, x_len, padlen, out, out_len)
    }

    public func ak_physio_savgol_filter(
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ window_length: Int32, _ polyorder: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_savgol_filter, to: Fn.self)
        return fn(y, y_len, window_length, polyorder, out)
    }

    public func ak_physio_find_peaks(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ distance: Int32,
        _ out: UnsafeMutablePointer<Int>,
        _ out_len: UnsafeMutablePointer<Int32>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_find_peaks, to: Fn.self)
        return fn(x, x_len, distance, out, out_len)
    }

    public func ak_physio_linregress(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out_slope: UnsafeMutablePointer<Double>,
        _ out_intercept: UnsafeMutablePointer<Double>,
        _ out_r: UnsafeMutablePointer<Double>,
        _ out_p: UnsafeMutablePointer<Double>,
        _ out_stderr: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_linregress, to: Fn.self)
        return fn(x, x_len, y, y_len, out_slope, out_intercept, out_r, out_p, out_stderr)
    }

    public func ak_physio_curve_fit_exp(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out_a: UnsafeMutablePointer<Double>,
        _ out_b: UnsafeMutablePointer<Double>,
        _ out_c: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_curve_fit_exp, to: Fn.self)
        return fn(x, x_len, y, y_len, out_a, out_b, out_c)
    }

    public func ak_physio_curve_fit_mono_exponential(
        _ t: UnsafePointer<Double>, _ t_len: Int32,
        _ y_delta: UnsafePointer<Double>, _ y_len: Int32,
        _ amplitude_guess: Double,
        _ out_a: UnsafeMutablePointer<Double>,
        _ out_tau: UnsafeMutablePointer<Double>,
        _ out_td: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            Double,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_curve_fit_mono_exponential, to: Fn.self)
        return fn(t, t_len, y_delta, y_len, amplitude_guess, out_a, out_tau, out_td)
    }

    public func ak_physio_find_peaks_prominence(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ distance: Int32, _ prominence: Double,
        _ out: UnsafeMutablePointer<Int>,
        _ out_len: UnsafeMutablePointer<Int32>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, Double, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int32>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_find_peaks_prominence, to: Fn.self)
        return fn(x, x_len, distance, prominence, out, out_len)
    }

    public func ak_physio_uniform_filter_1d(
        _ input: UnsafePointer<Double>, _ len: Int32, _ size: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_uniform_filter_1d, to: Fn.self)
        return fn(input, len, size, out)
    }

    public func ak_physio_fast_gradient(
        _ smo2: UnsafePointer<Double>, _ power: UnsafePointer<Double>, _ len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_fast_gradient, to: Fn.self)
        return fn(smo2, power, len, out)
    }

    public func ak_physio_fast_curvature(
        _ smo2: UnsafePointer<Double>, _ power: UnsafePointer<Double>, _ len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_fast_curvature, to: Fn.self)
        return fn(smo2, power, len, out)
    }

    public func ak_physio_gradient(
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_gradient, to: Fn.self)
        return fn(y, y_len, x, x_len, out)
    }

    public func ak_physio_gradient_unit(
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_gradient_unit, to: Fn.self)
        return fn(y, y_len, out)
    }

    public func ak_physio_fill_nan(
        _ a: UnsafePointer<Double>, _ a_len: Int32,
        _ b: UnsafePointer<Double>, _ b_len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_fill_nan, to: Fn.self)
        return fn(a, a_len, b, b_len, out)
    }

    public func ak_physio_ffill(
        _ values: UnsafePointer<Double>, _ len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_ffill, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_bfill(
        _ values: UnsafePointer<Double>, _ len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_bfill, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_pearson(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_pearson, to: Fn.self)
        return fn(x, x_len, y, y_len, out)
    }

    public func ak_physio_polyfit1(
        _ x: UnsafePointer<Double>, _ x_len: Int32,
        _ y: UnsafePointer<Double>, _ y_len: Int32,
        _ out_slope: UnsafeMutablePointer<Double>,
        _ out_intercept: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (
            UnsafePointer<Double>, Int32,
            UnsafePointer<Double>, Int32,
            UnsafeMutablePointer<Double>, UnsafeMutablePointer<Double>
        ) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_polyfit1, to: Fn.self)
        return fn(x, x_len, y, y_len, out_slope, out_intercept)
    }

    public func ak_physio_two_sided_t_pvalue(_ t: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_two_sided_t_pvalue, to: Fn.self)
        return fn(t, df, out)
    }

    public func ak_physio_t_cdf(_ t: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_t_cdf, to: Fn.self)
        return fn(t, df, out)
    }

    public func ak_physio_t_quantile(_ p: Double, _ df: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_t_quantile, to: Fn.self)
        return fn(p, df, out)
    }

    public func ak_physio_np_mean(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_np_mean, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_clamp(_ x: Double, _ lo: Double, _ hi: Double, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (Double, Double, Double, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_clamp, to: Fn.self)
        return fn(x, lo, hi, out)
    }

    public func ak_physio_sum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_sum, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_arg_max(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Int>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Int>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_arg_max, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_arg_min(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Int>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Int>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_arg_min, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_cumsum(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_cumsum, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_diff(_ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_diff, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_physio_rolling_median(
        _ values: UnsafePointer<Double>, _ len: Int32,
        _ window: Int32, _ min_periods: Int32, _ center: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_rolling_median, to: Fn.self)
        return fn(values, len, window, min_periods, center, out)
    }

    public func ak_physio_rolling_std_sample(
        _ values: UnsafePointer<Double>, _ len: Int32,
        _ window: Int32, _ min_periods: Int32,
        _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_physio_rolling_std_sample, to: Fn.self)
        return fn(values, len, window, min_periods, out)
    }

    public func ak_series_rolling_mean(
        _ values: UnsafePointer<Double>, _ len: Int32, _ window: Int32, _ min_periods: Int32, _ center: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_rolling_mean, to: Fn.self)
        return fn(values, len, window, min_periods, center, out)
    }

    public func ak_series_centered_rolling_mean(
        _ values: UnsafePointer<Double>, _ len: Int32, _ window: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_centered_rolling_mean, to: Fn.self)
        return fn(values, len, window, out)
    }

    public func ak_series_interpolate_forward_limited(
        _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_interpolate_forward_limited, to: Fn.self)
        return fn(values, len, limit, out)
    }

    public func ak_series_ffill_all(
        _ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_ffill_all, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_series_bfill_all(
        _ values: UnsafePointer<Double>, _ len: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_bfill_all, to: Fn.self)
        return fn(values, len, out)
    }

    public func ak_series_ffill_limited(
        _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_ffill_limited, to: Fn.self)
        return fn(values, len, limit, out)
    }

    public func ak_series_bfill_limited(
        _ values: UnsafePointer<Double>, _ len: Int32, _ limit: Int32, _ out: UnsafeMutablePointer<Double>
    ) -> Int32 {
        typealias Fn = @convention(c) (UnsafePointer<Double>, Int32, Int32, UnsafeMutablePointer<Double>) -> Int32
        let fn = unsafeBitCast(sym_ak_series_bfill_limited, to: Fn.self)
        return fn(values, len, limit, out)
    }

    public func ak_last_error() -> UnsafePointer<CChar>? {
        typealias Fn = @convention(c) () -> UnsafePointer<CChar>?
        let fn = unsafeBitCast(sym_ak_last_error, to: Fn.self)
        return fn()
    }

    public func ak_clear_error() {
        typealias Fn = @convention(c) () -> Void
        let fn = unsafeBitCast(sym_ak_clear_error, to: Fn.self)
        fn()
    }

    // MARK: - Helpers

    private func logAndFatal(_ error: RustBridgeError) -> Never {
        print("RustBridge: \(error)")
        fatalError(error.description)
    }
}

// MARK: - dlopen/dlsym/dlclose declarations

@_silgen_name("dlopen")
private func dlopen(_ path: UnsafePointer<CChar>, _ mode: Int32) -> UnsafeMutableRawPointer?

@_silgen_name("dlsym")
private func dlsym(_ handle: UnsafeMutableRawPointer?, _ name: UnsafePointer<CChar>) -> UnsafeMutableRawPointer?

@_silgen_name("dlclose")
private func dlclose(_ handle: UnsafeMutableRawPointer?) -> Int32

@_silgen_name("dlerror")
private func ak_dlerror() -> UnsafePointer<CChar>?

private let RTLD_NOW: Int32 = 2
