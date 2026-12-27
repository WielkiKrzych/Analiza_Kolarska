import Foundation

/// Numeric helpers matching the pandas/numpy behaviour used by the Python
/// pipeline (skip-NaN means, centred and trailing rolling means, limited
/// linear interpolation, forward/backward fills).
///
/// All computation is delegated to the Rust core via C ABI FFI (see
/// `AKCoreFFI.swift`). This keeps every call site in the codebase unchanged
/// while the heavy lifting runs in Rust.
enum CoreNumericSeries {
    static func mean(_ values: [Double]) -> Double {
        akStatsMean(values)
    }

    /// pandas `rolling(window, min_periods:).mean()` (trailing window, skips NaN).
    static func rollingMean(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
        akSeriesRollingMean(values, window: window, minPeriods: minPeriods, center: false)
    }

    /// pandas `rolling(window, center=True).mean().bfill().ffill()` with the
    /// default `min_periods == window`. Every NaN is filled by the next/previous
    /// valid value, so an all-NaN input stays all-NaN.
    static func centeredRollingMean(_ values: [Double], window: Int) -> [Double] {
        akSeriesCenteredRollingMean(values, window: window)
    }

    /// pandas `Series.interpolate(method: "linear", limit: limit)` (default
    /// forward limit direction). Leading NaNs stay NaN; interior gaps fill the
    /// first `limit` points linearly between the surrounding valid points;
    /// trailing gaps fill the first `limit` points with the last valid value.
    static func linearInterpolateForwardLimited(_ values: [Double], limit: Int) -> [Double] {
        akSeriesInterpolateForwardLimited(values, limit: limit)
    }

    static func linearInterpolateUnlimited(_ values: [Double]) -> [Double] {
        // Use a large but Int32-safe limit so the FFI conversion does not collapse to 0.
        akSeriesInterpolateForwardLimited(values, limit: Int(Int32.max))
    }

    static func ffillAll(_ values: [Double]) -> [Double] {
        akSeriesFfillAll(values)
    }

    static func bfillAll(_ values: [Double]) -> [Double] {
        akSeriesBfillAll(values)
    }

    /// pandas `ffill(limit:)`: fill at most `limit` consecutive NaNs after a
    /// valid observation.
    static func ffillLimited(_ values: [Double], limit: Int) -> [Double] {
        akSeriesFfillLimited(values, limit: limit)
    }

    /// pandas `bfill(limit:)`: fill at most `limit` consecutive NaNs before a
    /// valid observation.
    static func bfillLimited(_ values: [Double], limit: Int) -> [Double] {
        akSeriesBfillLimited(values, limit: limit)
    }

    /// Python `round(value, digits)` for the positive scores used in this module.
    static func round(_ value: Double, digits: Int) -> Double {
        akStatsPyRound(value, digits: digits)
    }
}
