import Foundation

/// Numeric helpers shared by the Desktop module.
/// Mirrors pandas / numpy / scipy semantics used by the Python reference app.
enum AKDMath {

    // MARK: - Python-style rounding / formatting

    /// Python `round(value, digits)` (round-half-to-even on the binary value).
    static func pyRound(_ value: Double, _ digits: Int = 0) -> Double {
        if !value.isFinite { return value }
        let factor = pow(10.0, Double(digits))
        return (value * factor).rounded(.toNearestOrEven) / factor
    }

    static func formatFixed(_ value: Double, _ digits: Int) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value > 0 ? "inf" : "-inf" }
        return String(format: "%.\(digits)f", value)
    }

    static func formatInt(_ value: Double) -> String {
        return formatFixed(value, 0)
    }

    /// Python `int(x)` for a Double (truncation toward zero).
    static func pyInt(_ value: Double) -> Int {
        if !value.isFinite { return 0 }
        return Int(value)
    }

    static func isNaN(_ v: Double) -> Bool { v.isNaN }
    static func isFinite(_ v: Double) -> Bool { v.isFinite }

    // MARK: - NaN-aware reductions (pandas semantics: skipna=True)

    static func countValid(_ values: [Double]) -> Int {
        var count = 0
        for v in values where !v.isNaN { count += 1 }
        return count
    }

    static func sumValid(_ values: [Double]) -> Double {
        var sum = 0.0
        for v in values where !v.isNaN { sum += v }
        return sum
    }

    /// pandas `Series.mean()`: NaN if empty or all-NaN.
    static func meanValid(_ values: [Double]) -> Double {
        var sum = 0.0
        var count = 0
        for v in values where !v.isNaN {
            sum += v
            count += 1
        }
        return count > 0 ? sum / Double(count) : Double.nan
    }

    static func minValid(_ values: [Double]) -> Double {
        var result = Double.nan
        for v in values where !v.isNaN {
            if result.isNaN || v < result { result = v }
        }
        return result
    }

    static func maxValid(_ values: [Double]) -> Double {
        var result = Double.nan
        for v in values where !v.isNaN {
            if result.isNaN || v > result { result = v }
        }
        return result
    }

    /// pandas `Series.std()` (ddof=1), NaN when fewer than 2 valid values.
    static func stdValid(_ values: [Double], ddof: Int = 1) -> Double {
        var sum = 0.0
        var count = 0
        for v in values where !v.isNaN {
            sum += v
            count += 1
        }
        if count - ddof <= 0 { return Double.nan }
        let mean = sum / Double(count)
        var ss = 0.0
        for v in values where !v.isNaN {
            let d = v - mean
            ss += d * d
        }
        return (ss / Double(count - ddof)).squareRoot()
    }

    /// numpy `np.mean` (propagates NaN).
    static func numpyMean(_ values: [Double]) -> Double {
        if values.isEmpty { return Double.nan }
        var sum = 0.0
        for v in values {
            if v.isNaN { return Double.nan }
            sum += v
        }
        return sum / Double(values.count)
    }

    /// numpy `np.std` (ddof=0, propagates NaN).
    static func numpyStd(_ values: [Double]) -> Double {
        if values.isEmpty { return Double.nan }
        let mean = numpyMean(values)
        if mean.isNaN { return Double.nan }
        var ss = 0.0
        for v in values {
            if v.isNaN { return Double.nan }
            let d = v - mean
            ss += d * d
        }
        return (ss / Double(values.count)).squareRoot()
    }

    static func numpyVar(_ values: [Double]) -> Double {
        let s = numpyStd(values)
        return s.isNaN ? Double.nan : s * s
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let n = sorted.count
        if n == 0 { return Double.nan }
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    }

    static func medianValid(_ values: [Double]) -> Double {
        return median(values.filter { !$0.isNaN })
    }

    static func sum(_ values: [Double]) -> Double {
        return values.reduce(0.0, +)
    }

    static func mean(_ values: [Double]) -> Double {
        if values.isEmpty { return Double.nan }
        return values.reduce(0.0, +) / Double(values.count)
    }

    // MARK: - Rolling windows (pandas bounds)

    /// Inclusive index range of the rolling window ending at `index`.
    /// Trailing: [i - window + 1, i]. Centered: odd -> [i - W/2, i + W/2],
    /// even -> [i - W/2, i + W/2 - 1].
    static func windowBounds(index: Int, count: Int, window: Int, centered: Bool) -> (lo: Int, hi: Int) {
        if window <= 0 || count == 0 { return (0, -1) }
        var lo: Int
        var hi: Int
        if centered {
            let left = window / 2
            let right = window - left - 1
            lo = index - left
            hi = index + right
        } else {
            lo = index - window + 1
            hi = index
        }
        if lo < 0 { lo = 0 }
        if hi > count - 1 { hi = count - 1 }
        return (lo, hi)
    }

    static func rollingMean(
        _ values: [Double],
        window: Int,
        minPeriods: Int? = nil,
        centered: Bool = false
    ) -> [Double] {
        let n = values.count
        let minP = minPeriods ?? window
        var out = [Double](repeating: Double.nan, count: n)
        if window <= 0 || n == 0 { return out }
        for i in 0..<n {
            let (lo, hi) = windowBounds(index: i, count: n, window: window, centered: centered)
            if hi < lo { continue }
            var sum = 0.0
            var cnt = 0
            if lo <= hi {
                for j in lo...hi {
                    let v = values[j]
                    if !v.isNaN {
                        sum += v
                        cnt += 1
                    }
                }
            }
            if cnt >= minP && cnt > 0 {
                out[i] = sum / Double(cnt)
            }
        }
        return out
    }

    static func rollingStd(
        _ values: [Double],
        window: Int,
        minPeriods: Int? = nil,
        centered: Bool = false,
        ddof: Int = 1
    ) -> [Double] {
        let n = values.count
        let minP = minPeriods ?? window
        var out = [Double](repeating: Double.nan, count: n)
        if window <= 0 || n == 0 { return out }
        for i in 0..<n {
            let (lo, hi) = windowBounds(index: i, count: n, window: window, centered: centered)
            if hi < lo { continue }
            var sum = 0.0
            var cnt = 0
            for j in lo...hi {
                let v = values[j]
                if !v.isNaN {
                    sum += v
                    cnt += 1
                }
            }
            if cnt >= minP && cnt - ddof > 0 {
                let mean = sum / Double(cnt)
                var ss = 0.0
                for j in lo...hi {
                    let v = values[j]
                    if !v.isNaN {
                        let d = v - mean
                        ss += d * d
                    }
                }
                out[i] = (ss / Double(cnt - ddof)).squareRoot()
            }
        }
        return out
    }

    static func rollingMedian(
        _ values: [Double],
        window: Int,
        minPeriods: Int? = nil,
        centered: Bool = false
    ) -> [Double] {
        let n = values.count
        let minP = minPeriods ?? window
        var out = [Double](repeating: Double.nan, count: n)
        if window <= 0 || n == 0 { return out }
        for i in 0..<n {
            let (lo, hi) = windowBounds(index: i, count: n, window: window, centered: centered)
            if hi < lo { continue }
            var vals: [Double] = []
            vals.reserveCapacity(hi - lo + 1)
            for j in lo...hi {
                let v = values[j]
                if !v.isNaN { vals.append(v) }
            }
            if vals.count >= minP && !vals.isEmpty {
                out[i] = median(vals)
            }
        }
        return out
    }

    /// `series.rolling(window, min_periods: window).mean().max()` as an Optional.
    static func maxRollingMean(_ values: [Double], window: Int, minPeriods: Int? = nil) -> Double? {
        let rolled = rollingMean(values, window: window, minPeriods: minPeriods ?? window, centered: false)
        let m = maxValid(rolled)
        return m.isNaN ? nil : m
    }

    static func cumsum(_ values: [Double]) -> [Double] {
        var out = [Double](repeating: 0.0, count: values.count)
        var acc = 0.0
        for (i, v) in values.enumerated() {
            acc += v
            out[i] = acc
        }
        return out
    }

    /// bfill then ffill on row order (used after centered rolling with NaNs at edges).
    static func backFillThenForwardFill(_ values: [Double]) -> [Double] {
        var out = values
        let n = out.count
        if n == 0 { return out }
        var nextValid = Double.nan
        var i = n - 1
        while i >= 0 {
            if !out[i].isNaN {
                nextValid = out[i]
            } else if !nextValid.isNaN {
                out[i] = nextValid
            }
            i -= 1
        }
        var lastValid = Double.nan
        for j in 0..<n {
            if !out[j].isNaN {
                lastValid = out[j]
            } else if !lastValid.isNaN {
                out[j] = lastValid
            }
        }
        return out
    }

    // MARK: - Linear regression (scipy.stats.linregress)

    struct LinregressResult {
        var slope: Double
        var intercept: Double
        var r: Double
        var stderr: Double
        var pvalue: Double
    }

    /// scipy.stats.linregress over already cleaned pairs.
    /// Returns nil when input length < 2 or all x identical (ValueError in scipy).
    static func linregress(_ xIn: [Double], _ yIn: [Double]) -> LinregressResult? {
        let count = min(xIn.count, yIn.count)
        if count < 2 { return nil }
        var sx = 0.0
        var sy = 0.0
        var n = 0
        var xMin = Double.infinity
        var xMax = -Double.infinity
        for i in 0..<count {
            let xv = xIn[i]
            let yv = yIn[i]
            if xv.isNaN || yv.isNaN { continue }
            sx += xv
            sy += yv
            n += 1
            if xv < xMin { xMin = xv }
            if xv > xMax { xMax = xv }
        }
        if n < 2 { return nil }
        if xMin == xMax {
            return nil
        }
        let mx = sx / Double(n)
        let my = sy / Double(n)
        var ssxm = 0.0
        var ssym = 0.0
        var ssxym = 0.0
        for i in 0..<count {
            let xv = xIn[i]
            let yv = yIn[i]
            if xv.isNaN || yv.isNaN { continue }
            let dx = xv - mx
            let dy = yv - my
            ssxm += dx * dx
            ssym += dy * dy
            ssxym += dx * dy
        }
        if ssxm == 0 {
            return nil
        }
        let slope = ssxym / ssxm
        let intercept = my - slope * mx
        var r: Double
        if ssym == 0 {
            r = 0.0
        } else {
            r = ssxym / (ssxm * ssym).squareRoot()
            if r > 1.0 { r = 1.0 }
            if r < -1.0 { r = -1.0 }
        }
        var stderr = 0.0
        let df = n - 2
        if df > 0 {
            let val = (1.0 - r * r) * ssym / ssxm / Double(df)
            stderr = val > 0 ? val.squareRoot() : 0.0
        }
        // Two-sided p-value via t distribution would need the incomplete beta;
        // Desktop never displays p, keep NaN marker.
        return LinregressResult(slope: slope, intercept: intercept, r: r, stderr: stderr, pvalue: Double.nan)
    }

    /// numpy.polyfit(..., 1) over finite pairs. Returns slope/intercept.
    static func polyfit1(_ xIn: [Double], _ yIn: [Double]) -> (slope: Double, intercept: Double)? {
        let count = min(xIn.count, yIn.count)
        var xs: [Double] = []
        var ys: [Double] = []
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        for i in 0..<count {
            let xv = xIn[i]
            let yv = yIn[i]
            if xv.isFinite && yv.isFinite {
                xs.append(xv)
                ys.append(yv)
            }
        }
        if xs.count < 2 { return nil }
        let mx = xs.reduce(0.0, +) / Double(xs.count)
        let my = ys.reduce(0.0, +) / Double(ys.count)
        var sxx = 0.0
        var sxy = 0.0
        for i in 0..<xs.count {
            let dx = xs[i] - mx
            sxx += dx * dx
            sxy += dx * (ys[i] - my)
        }
        if sxx == 0 { return nil }
        let slope = sxy / sxx
        let intercept = my - slope * mx
        if !slope.isFinite || !intercept.isFinite { return nil }
        return (slope, intercept)
    }

    // MARK: - Gradients (numpy)

    /// numpy.gradient(y) with unit spacing (edge_order=1).
    static func gradient(_ y: [Double]) -> [Double] {
        let n = y.count
        if n == 0 { return [] }
        if n == 1 { return [0.0] }
        var g = [Double](repeating: 0.0, count: n)
        g[0] = y[1] - y[0]
        g[n - 1] = y[n - 1] - y[n - 2]
        if n > 2 {
            for i in 1..<(n - 1) {
                g[i] = (y[i + 1] - y[i - 1]) / 2.0
            }
        }
        return g
    }

    /// numpy.gradient(y, x) with non-uniform coordinates (edge_order=1).
    static func gradient(_ y: [Double], _ x: [Double]) -> [Double] {
        let n = min(y.count, x.count)
        if n == 0 { return [] }
        if n == 1 { return [0.0] }
        var g = [Double](repeating: 0.0, count: n)
        let dx0 = x[1] - x[0]
        g[0] = dx0 != 0 ? (y[1] - y[0]) / dx0 : 0.0
        let dxn = x[n - 1] - x[n - 2]
        g[n - 1] = dxn != 0 ? (y[n - 1] - y[n - 2]) / dxn : 0.0
        if n > 2 {
            for i in 1..<(n - 1) {
                let dx = x[i + 1] - x[i - 1]
                g[i] = dx != 0 ? (y[i + 1] - y[i - 1]) / dx : 0.0
            }
        }
        return g
    }

    // MARK: - Interpolation (pandas Series.interpolate(method="linear", limit=...))

    /// Full linear interpolation by position for interior NaN runs; leading/trailing NaNs stay NaN.
    static func interpolateLinearAll(_ values: [Double]) -> [Double] {
        let n = values.count
        var out = values
        if n == 0 { return out }
        var i = 0
        while i < n {
            if out[i].isNaN {
                let start = i
                while i < n && out[i].isNaN { i += 1 }
                let end = i // first valid after run (or n)
                if start > 0 && end < n {
                    let left = out[start - 1]
                    let right = out[end]
                    let steps = Double(end - (start - 1))
                    for k in start..<end {
                        let frac = Double(k - (start - 1)) / steps
                        out[k] = left + (right - left) * frac
                    }
                }
            } else {
                i += 1
            }
        }
        return out
    }

    /// pandas interpolate(method="linear", limit=limit): interior runs fill only the
    /// first `limit` positions with linear values; remaining stay NaN (caller ffills).
    static func interpolateLinearLimit(_ values: [Double], limit: Int) -> [Double] {
        let n = values.count
        var out = values
        if n == 0 { return out }
        var i = 0
        while i < n {
            if out[i].isNaN {
                let start = i
                while i < n && out[i].isNaN { i += 1 }
                let end = i
                if start > 0 && end < n {
                    let left = out[start - 1]
                    let right = out[end]
                    let steps = Double(end - (start - 1))
                    let runLen = end - start
                    let fillCount = min(runLen, limit)
                    for k in 0..<fillCount {
                        let pos = start + k
                        let frac = Double(pos - (start - 1)) / steps
                        out[pos] = left + (right - left) * frac
                    }
                }
            } else {
                i += 1
            }
        }
        return out
    }

    static func forwardFill(_ values: [Double], limit: Int? = nil) -> [Double] {
        var out = values
        var lastValid = Double.nan
        var run = 0
        for i in 0..<out.count {
            if !out[i].isNaN {
                lastValid = out[i]
                run = 0
            } else if !lastValid.isNaN {
                if let lim = limit {
                    if run < lim {
                        out[i] = lastValid
                        run += 1
                    } else {
                        run += 1
                    }
                } else {
                    out[i] = lastValid
                }
            }
        }
        return out
    }

    static func backwardFill(_ values: [Double], limit: Int? = nil) -> [Double] {
        var out = values
        var nextValid = Double.nan
        var i = out.count - 1
        var run = 0
        while i >= 0 {
            if !out[i].isNaN {
                nextValid = out[i]
                run = 0
            } else if !nextValid.isNaN {
                if let lim = limit {
                    if run < lim {
                        out[i] = nextValid
                        run += 1
                    } else {
                        run += 1
                    }
                } else {
                    out[i] = nextValid
                }
            }
            i -= 1
        }
        return out
    }

    /// interpolate(method="linear", limit=30).ffill().bfill()
    static func interpolateLimitFfillBfill(_ values: [Double], limit: Int = 30) -> [Double] {
        let interp = interpolateLinearLimit(values, limit: limit)
        let ff = forwardFill(interp, limit: nil)
        return backwardFill(ff, limit: nil)
    }

    // MARK: - Savitzky-Golay (window 5, polyorder 2, mode="interp")

    /// Fits a degree-2 polynomial to `ys` at positions 0...(count-1) and evaluates at `target`.
    private static func evalPoly2(_ ys: [Double], target: Double) -> Double {
        // Normal equations for degree 2 with x = 0..<n
        let n = ys.count
        let count = Double(n)
        var s1 = 0.0, s2 = 0.0, s3 = 0.0, s4 = 0.0
        var t0 = 0.0, t1 = 0.0, t2 = 0.0
        for i in 0..<n {
            let x = Double(i)
            let x2 = x * x
            s1 += x
            s2 += x2
            s3 += x2 * x
            s4 += x2 * x2
            t0 += ys[i]
            t1 += x * ys[i]
            t2 += x2 * ys[i]
        }
        // Solve 3x3 linear system (a0 + a1 x + a2 x^2)
        let a: [[Double]] = [
            [count, s1, s2, t0],
            [s1, s2, s3, t1],
            [s2, s3, s4, t2]
        ]
        if let sol = solve3(a) {
            return sol[0] + sol[1] * target + sol[2] * target * target
        }
        return ys[min(max(Int(target.rounded()), 0), n - 1)]
    }

    private static func solve3(_ m: [[Double]]) -> [Double]? {
        var a = m
        for col in 0..<3 {
            var pivot = col
            for r in col..<3 where abs(a[r][col]) > abs(a[pivot][col]) { pivot = r }
            if abs(a[pivot][col]) < 1e-15 { return nil }
            if pivot != col { a.swapAt(pivot, col) }
            let pv = a[col][col]
            for c in col..<4 { a[col][c] /= pv }
            for r in 0..<3 where r != col {
                let factor = a[r][col]
                if factor != 0 {
                    for c in col..<4 { a[r][c] -= factor * a[col][c] }
                }
            }
        }
        return [a[0][3], a[1][3], a[2][3]]
    }

    /// scipy.signal.savgol_filter(values, window_length=5, polyorder=2), mode="interp".
    static func savgol5Poly2(_ values: [Double]) -> [Double] {
        let n = values.count
        if n == 0 { return [] }
        if n < 5 { return values }
        var out = [Double](repeating: 0.0, count: n)
        let coeffs: [Double] = [-3.0, 12.0, 17.0, 12.0, -3.0]
        for i in 2..<(n - 2) {
            var acc = 0.0
            for k in -2...2 {
                acc += coeffs[k + 2] * values[i + k]
            }
            out[i] = acc / 35.0
        }
        let firstWindow = Array(values[0..<5])
        out[0] = evalPoly2(firstWindow, target: 0)
        out[1] = evalPoly2(firstWindow, target: 1)
        let lastWindow = Array(values[(n - 5)..<n])
        out[n - 2] = evalPoly2(lastWindow, target: 3)
        out[n - 1] = evalPoly2(lastWindow, target: 4)
        return out
    }

    // MARK: - Misc

    /// Python `round`-style signed percent formatting.
    static func percentString(_ value: Double, decimals: Int = 1) -> String {
        return formatFixed(value, decimals) + "%"
    }
}
