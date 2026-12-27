import Foundation
import SwiftUI

/// Numerical helpers shared by the Performance module.
/// Mirrors pandas/numpy/scipy semantics used by the Python reference implementation.
///
/// Computation-heavy functions delegate to the Rust core via C ABI FFI
/// (see `AKCoreFFI.swift`). All call sites in the codebase remain unchanged.
enum AKPerfMath {

    // MARK: - Python-style rounding / formatting

    static func pyRound(_ value: Double, _ digits: Int = 0) -> Double {
        if !value.isFinite { return value }
        return akStatsPyRound(value, digits: digits)
    }

    static func formatFixed(_ value: Double, _ digits: Int) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value > 0 ? "inf" : "-inf" }
        return String(format: "%.\(digits)f", value)
    }

    static func formatSignedFixed(_ value: Double, _ digits: Int) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value > 0 ? "+inf" : "-inf" }
        return (value >= 0 ? "+" : "") + formatFixed(value, digits)
    }

    static func formatIntWidth(_ value: Int, _ width: Int) -> String {
        return String(format: "%0\(width)d", value)
    }

    // MARK: - NaN-aware reductions (pandas semantics)

    static func finiteValues(_ values: [Double]) -> [Double] {
        return values.filter { $0.isFinite }
    }

    static func finiteCount(_ values: [Double]) -> Int {
        var count = 0
        for v in values where v.isFinite { count += 1 }
        return count
    }

    static func nanMean(_ values: [Double]) -> Double {
        akStatsMean(values)
    }

    static func nanSum(_ values: [Double]) -> Double {
        akStatsNanSum(values)
    }

    static func nanMin(_ values: [Double]) -> Double {
        akStatsNanMin(values)
    }

    static func nanMax(_ values: [Double]) -> Double {
        akStatsNanMax(values)
    }

    static func nanVariance(_ values: [Double], ddof: Int) -> Double {
        akStatsNanVariance(values, ddof: ddof)
    }

    static func nanStd(_ values: [Double], ddof: Int) -> Double {
        akStatsNanStd(values, ddof: ddof)
    }

    /// numpy/pandas linear-interpolated quantile (0...1), ignores NaN values.
    static func quantile(_ values: [Double], _ p: Double) -> Double {
        akStatsQuantile(values, p)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        return quantile(values, p / 100.0)
    }

    static func median(_ values: [Double]) -> Double {
        return quantile(values, 0.5)
    }

    // MARK: - Rolling windows (pandas semantics)

    /// Rolling mean. `center == false`: trailing window [i-window+1 ... i].
    /// `center == true`: pandas FixedWindowIndexer offset (window-1)/2, support
    /// [i-window+1+offset ... i+offset] clipped to array bounds. NaNs are skipped
    /// when counting towards `minPeriods` (the mean divides by the finite count).
    static func rollingMean(_ values: [Double], window: Int, minPeriods: Int, center: Bool = false) -> [Double] {
        akSeriesRollingMean(values, window: window, minPeriods: minPeriods, center: center)
    }

    static func trailingRollingMean(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
        return rollingMean(values, window: window, minPeriods: minPeriods, center: false)
    }

    /// Centered rolling mean: window [i-window+1+offset ... i+offset] with
    /// offset=(window-1)/2, clipped to array bounds. Skips NaN; NaN when fewer
    /// than `minPeriods` finite values fall in the window (no ffill/bfill).
    static func centeredRollingMean(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
        return rollingMean(values, window: window, minPeriods: minPeriods, center: true)
    }

    // MARK: - pandas interpolate / ffill / bfill

    /// `Series.interpolate(method="linear", limit=limit)` (limit_direction="forward"):
    /// internal gaps are linearly interpolated across equally spaced samples and only
    /// the first `limit` NaNs of each gap are filled; trailing NaNs are filled with the
    /// last valid value up to `limit`; leading NaNs stay NaN.
    static func interpolateLinearForwardLimit(_ values: [Double], limit: Int) -> [Double] {
        akSeriesInterpolateForwardLimited(values, limit: limit)
    }

    static func ffillLimit(_ values: [Double], limit: Int) -> [Double] {
        akSeriesFfillLimited(values, limit: limit)
    }

    static func bfillLimit(_ values: [Double], limit: Int) -> [Double] {
        akSeriesBfillLimited(values, limit: limit)
    }

    // MARK: - Correlation and linear regression (pandas / scipy.stats.linregress)

    static func correlation(_ x: [Double], _ y: [Double]) -> Double {
        akStatsCorrelation(x, y)
    }

    struct Regression {
        var slope: Double
        var intercept: Double
        var r: Double
        var pValue: Double
        var stdErr: Double
        var n: Int
    }

    /// Equivalent of scipy.stats.linregress for finite pairs.
    /// Delegates to Rust FFI; `n` is the number of pairs where both values are finite.
    static func linearRegression(_ x: [Double], _ y: [Double]) -> Regression {
        let n = min(x.count, y.count)
        var m = 0
        for i in 0..<n where x[i].isFinite && y[i].isFinite {
            m += 1
        }
        guard m >= 2 else {
            return Regression(slope: Double.nan, intercept: Double.nan, r: Double.nan,
                              pValue: Double.nan, stdErr: Double.nan, n: m)
        }
        guard let result = akPerfLinearRegression(x, y) else {
            return Regression(slope: Double.nan, intercept: Double.nan, r: Double.nan,
                              pValue: Double.nan, stdErr: Double.nan, n: m)
        }
        return Regression(slope: result.slope, intercept: result.intercept, r: result.r,
                          pValue: result.pValue, stdErr: result.stdErr, n: m)
    }

    // MARK: - Student t two-sided p-value (regularized incomplete beta)

    static func studentTTwoSidedP(t: Double, df: Double) -> Double {
        if t.isNaN || df <= 0 { return Double.nan }
        if t.isInfinite { return 0.0 }
        let x = df / (df + t * t)
        return regularizedIncompleteBeta(a: df / 2.0, b: 0.5, x: x)
    }

    private static func betaContinuedFraction(a: Double, b: Double, x: Double) -> Double {
        let maxIterations = 200
        let eps = 3.0e-14
        let fpMin = 1.0e-300
        let qab = a + b
        let qap = a + 1.0
        let qam = a - 1.0
        var c = 1.0
        var d = 1.0 - qab * x / qap
        if abs(d) < fpMin { d = fpMin }
        d = 1.0 / d
        var h = d
        for m in 1...maxIterations {
            let m2 = 2 * m
            var aa = Double(m) * (b - Double(m)) * x / ((qam + Double(m2)) * (a + Double(m2)))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            h *= d * c
            aa = -(a + Double(m)) * (qab + Double(m)) * x / ((a + Double(m2)) * (qap + Double(m2)))
            d = 1.0 + aa * d
            if abs(d) < fpMin { d = fpMin }
            c = 1.0 + aa / c
            if abs(c) < fpMin { c = fpMin }
            d = 1.0 / d
            let del = d * c
            h *= del
            if abs(del - 1.0) < eps { break }
        }
        return h
    }

    static func regularizedIncompleteBeta(a: Double, b: Double, x: Double) -> Double {
        if x <= 0 { return 0.0 }
        if x >= 1 { return 1.0 }
        let logTerm = lgamma(a + b) - lgamma(a) - lgamma(b)
            + a * log(x) + b * log(1.0 - x)
        let bt = exp(logTerm)
        if x < (a + 1.0) / (a + b + 2.0) {
            return bt * betaContinuedFraction(a: a, b: b, x: x) / a
        }
        return 1.0 - bt * betaContinuedFraction(a: b, b: a, x: 1.0 - x) / b
    }

    // MARK: - Time helpers

    static func parseTimeToSeconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        var values: [Int] = []
        for part in parts {
            guard let value = Int(part) else { return nil }
            values.append(value)
        }
        if values.count == 3 { return values[0] * 3600 + values[1] * 60 + values[2] }
        if values.count == 2 { return values[0] * 60 + values[1] }
        if values.count == 1 { return values[0] }
        return nil
    }

    static func formatHMS(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return "\(formatIntWidth(h, 2)):\(formatIntWidth(m, 2)):\(formatIntWidth(s, 2))"
    }

    static func formatMMSS(_ seconds: Int) -> String {
        if seconds <= 0 { return "00:00" }
        let m = seconds / 60
        let s = seconds % 60
        return "\(formatIntWidth(m, 2)):\(formatIntWidth(s, 2))"
    }

    static func formatDecimalMinutesToMMSS(_ decimalMinutes: Double) -> String {
        let totalSeconds = Int(decimalMinutes * 60.0)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return "\(formatIntWidth(minutes, 2)):\(formatIntWidth(seconds, 2))"
    }

    static func formatDurationShort(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 {
            let mins = seconds / 60
            let secs = seconds % 60
            return secs > 0 ? "\(mins):\(formatIntWidth(secs, 2))" : "\(mins)min"
        }
        let hours = seconds / 3600
        let mins = (seconds % 3600) / 60
        return mins > 0 ? "\(hours)h\(formatIntWidth(mins, 2))" : "\(hours)h"
    }

    static func formatTTEShort(_ seconds: Double) -> String {
        if seconds == Double.infinity { return "∞ (sustainable)" }
        if seconds < 60 { return "\(formatFixed(seconds, 0))s" }
        if seconds < 3600 {
            let mins = Int(seconds / 60)
            let secs = Int(seconds.truncatingRemainder(dividingBy: 60))
            return "\(mins):\(formatIntWidth(secs, 2))"
        }
        return ">1h"
    }

    // MARK: - np.interp

    static func interp(x: [Double], xp: [Double], fp: [Double]) -> [Double] {
        akPerfInterp(x, xp, fp)
    }

    // MARK: - Polyfit degree 1 (same normal equations as np.polyfit for line)

    static func lineFit(x: [Double], y: [Double]) -> (slope: Double, intercept: Double)? {
        let reg = linearRegression(x, y)
        if reg.slope.isNaN || reg.intercept.isNaN { return nil }
        if x.count == 1 { return (0.0, y[0]) }
        return (reg.slope, reg.intercept)
    }
}

// MARK: - SwiftUI Colour helpers

extension Color {
    init(akHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        if cleaned.hasPrefix("rgba") || cleaned.hasPrefix("rgb") {
            let numbers = cleaned
                .replacingOccurrences(of: "rgba(", with: "")
                .replacingOccurrences(of: "rgb(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .split(separator: ",")
                .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            let r = numbers.count > 0 ? numbers[0] / 255.0 : 0
            let g = numbers.count > 1 ? numbers[1] / 255.0 : 0
            let b = numbers.count > 2 ? numbers[2] / 255.0 : 0
            let a = numbers.count > 3 ? numbers[3] : 1.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
            return
        }
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        if cleaned.count == 8 {
            self.init(.sRGB,
                      red: Double((value >> 24) & 0xFF) / 255.0,
                      green: Double((value >> 16) & 0xFF) / 255.0,
                      blue: Double((value >> 8) & 0xFF) / 255.0,
                      opacity: Double(value & 0xFF) / 255.0)
        } else {
            self.init(.sRGB,
                      red: Double((value >> 16) & 0xFF) / 255.0,
                      green: Double((value >> 8) & 0xFF) / 255.0,
                      blue: Double(value & 0xFF) / 255.0,
                      opacity: 1.0)
        }
    }
}
