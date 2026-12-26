import Foundation

public enum PhysioError: Error, Equatable {
    case identicalX
    case invalidInput(String)
    case fitFailed
}

public struct PhysioLinRegress {
    public var slope: Double = 0
    public var intercept: Double = 0
    public var r: Double = 0
    public var p: Double = 0
    public var stderr: Double = 0
}

/// Numerical helpers replicating the numpy / pandas / scipy behaviour used by the Python calculations.
public enum PhysioMath {

    // MARK: - Basic statistics

    public static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        return Swift.min(Swift.max(x, lo), hi)
    }

    public static func sum(_ a: [Double]) -> Double {
        var s = 0.0
        for v in a { s += v }
        return s
    }

    public static func finiteValues(_ a: [Double]) -> [Double] {
        return a.filter { $0.isFinite }
    }

    public static func countFinite(_ a: [Double]) -> Int {
        var n = 0
        for v in a where v.isFinite { n += 1 }
        return n
    }

    /// pandas mean(): skips NaN, returns NaN for no valid values.
    public static func mean(_ a: [Double]) -> Double {
        var s = 0.0
        var n = 0
        for v in a where !v.isNaN {
            s += v
            n += 1
        }
        return n > 0 ? s / Double(n) : Double.nan
    }

    public static func meanOrZero(_ a: [Double]) -> Double {
        let m = mean(a)
        return m.isNaN ? 0.0 : m
    }

    /// numpy np.mean on an already clean array (NaN propagates).
    public static func npMean(_ a: [Double]) -> Double {
        if a.isEmpty { return Double.nan }
        return sum(a) / Double(a.count)
    }

    /// numpy np.std default (ddof=0).
    public static func npStd(_ a: [Double]) -> Double {
        if a.isEmpty { return Double.nan }
        let m = npMean(a)
        var s = 0.0
        for v in a { let d = v - m; s += d * d }
        return sqrt(s / Double(a.count))
    }

    /// numpy np.var default (ddof=0).
    public static func npVar(_ a: [Double]) -> Double {
        if a.isEmpty { return Double.nan }
        let m = npMean(a)
        var s = 0.0
        for v in a { let d = v - m; s += d * d }
        return s / Double(a.count)
    }

    /// numpy np.var skipping NaNs (used on pandas Series converted to numpy; np.var does NOT skip NaN).
    /// In ventilatory step VT the series comes from aggregated stage `avg_ve` values without NaN.
    public static func variance(_ a: [Double]) -> Double {
        return npVar(a)
    }

    /// pandas Series.std() default ddof=1, skip NaN.
    public static func sampleStd(_ a: [Double]) -> Double {
        var vals: [Double] = []
        for v in a where !v.isNaN { vals.append(v) }
        if vals.count < 2 { return Double.nan }
        let m = npMean(vals)
        var s = 0.0
        for v in vals { let d = v - m; s += d * d }
        return sqrt(s / Double(vals.count - 1))
    }

    public static func minValue(_ a: [Double]) -> Double {
        var m = Double.nan
        for v in a where !v.isNaN {
            if m.isNaN || v < m { m = v }
        }
        return m
    }

    public static func maxValue(_ a: [Double]) -> Double {
        var m = Double.nan
        for v in a where !v.isNaN {
            if m.isNaN || v > m { m = v }
        }
        return m
    }

    public static func minIgnoringNaN(_ a: [Double]) -> Double { minValue(a) }
    public static func maxIgnoringNaN(_ a: [Double]) -> Double { maxValue(a) }

    public static func argMax(_ a: [Double]) -> Int {
        guard !a.isEmpty else { return 0 }
        var best = 0
        for i in 1..<a.count {
            if a[i] > a[best] { best = i }
        }
        return best
    }

    public static func argMin(_ a: [Double]) -> Int {
        guard !a.isEmpty else { return 0 }
        var best = 0
        for i in 1..<a.count {
            if a[i] < a[best] { best = i }
        }
        return best
    }

    public static func median(_ valuesIn: [Double]) -> Double {
        let values = valuesIn.filter { !$0.isNaN }.sorted()
        let n = values.count
        if n == 0 { return Double.nan }
        if n % 2 == 1 { return values[n / 2] }
        return (values[n / 2 - 1] + values[n / 2]) / 2.0
    }

    /// Linear-interpolated quantile (pandas quantile / numpy percentile / np.nanpercentile).
    public static func quantile(_ valuesIn: [Double], _ q: Double) -> Double {
        let values = valuesIn.filter { !$0.isNaN }.sorted()
        guard !values.isEmpty else { return Double.nan }
        let pos = Double(values.count - 1) * q
        let lo = Int(floor(pos))
        let hi = Int(ceil(pos))
        if lo == hi { return values[lo] }
        let frac = pos - Double(lo)
        return values[lo] * (1.0 - frac) + values[hi] * frac
    }

    public static func percentile(_ values: [Double], _ p: Double) -> Double {
        return quantile(values, p / 100.0)
    }

    // MARK: - Python-like rounding

    public static func pyRound(_ x: Double, _ digits: Int = 0) -> Double {
        guard x.isFinite else { return x }
        if digits == 0 {
            return x.rounded(.toNearestOrEven)
        }
        let p = pow(10.0, Double(digits))
        return (x * p).rounded(.toNearestOrEven) / p
    }

    // MARK: - Cumulative / differences / gradient

    public static func cumsum(_ a: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: a.count)
        var run = 0.0
        for i in 0..<a.count {
            run += a[i]
            out[i] = run
        }
        return out
    }

    public static func diff(_ a: [Double]) -> [Double] {
        guard a.count >= 2 else { return [] }
        var out = [Double](repeating: 0, count: a.count - 1)
        for i in 1..<a.count { out[i - 1] = a[i] - a[i - 1] }
        return out
    }

    /// numpy.gradient(y, x) with edge_order=1.
    public static func gradient(_ y: [Double], _ x: [Double]) -> [Double] {
        let n = y.count
        guard n > 0 else { return [] }
        if n == 1 { return [0.0] }
        if n == 2 {
            let d = x.count == 2 ? (x[1] - x[0]) : 1.0
            let g = d == 0 ? 0.0 : (y[1] - y[0]) / d
            return [g, g]
        }
        var out = [Double](repeating: 0, count: n)
        let x0 = x.count == n ? x : (0..<n).map { Double($0) }
        out[0] = (x0[1] - x0[0]) == 0 ? 0.0 : (y[1] - y[0]) / (x0[1] - x0[0])
        for i in 1..<(n - 1) {
            let dx = x0[i + 1] - x0[i - 1]
            out[i] = dx == 0 ? 0.0 : (y[i + 1] - y[i - 1]) / dx
        }
        out[n - 1] = (x0[n - 1] - x0[n - 2]) == 0 ? 0.0 : (y[n - 1] - y[n - 2]) / (x0[n - 1] - x0[n - 2])
        return out
    }

    /// numpy.gradient(y) with unit spacing, edge_order=1.
    public static func gradientUnit(_ y: [Double]) -> [Double] {
        let n = y.count
        guard n > 0 else { return [] }
        if n == 1 { return [0.0] }
        if n == 2 { let g = y[1] - y[0]; return [g, g] }
        var out = [Double](repeating: 0, count: n)
        out[0] = y[1] - y[0]
        for i in 1..<(n - 1) { out[i] = (y[i + 1] - y[i - 1]) / 2.0 }
        out[n - 1] = y[n - 1] - y[n - 2]
        return out
    }

    /// Numba `_fast_gradient` from smo2_thresholds / smo2_advanced: edge values copied from neighbour.
    public static func fastGradient(_ smo2: [Double], _ power: [Double]) -> [Double] {
        let n = smo2.count
        guard n > 0 else { return [] }
        var grad = [Double](repeating: 0, count: n)
        if n == 1 { return grad }
        for i in 1..<(n - 1) {
            let dp = power[i + 1] - power[i - 1]
            if dp != 0 { grad[i] = (smo2[i + 1] - smo2[i - 1]) / dp }
        }
        grad[0] = n > 1 ? grad[1] : 0
        grad[n - 1] = n > 1 ? grad[n - 2] : 0
        return grad
    }

    /// Numba `_fast_curvature`: curvature based on fastGradient.
    public static func fastCurvature(_ smo2: [Double], _ power: [Double]) -> [Double] {
        let n = smo2.count
        guard n > 0 else { return [] }
        let grad = fastGradient(smo2, power)
        var curv = [Double](repeating: 0, count: n)
        if n == 1 { return curv }
        for i in 1..<(n - 1) {
            let dp = power[i + 1] - power[i - 1]
            if dp != 0 { curv[i] = (grad[i + 1] - grad[i - 1]) / dp }
        }
        curv[0] = n > 1 ? curv[1] : 0
        curv[n - 1] = n > 1 ? curv[n - 2] : 0
        return curv
    }

    // MARK: - Rolling windows (pandas semantics)

    /// pandas rolling mean. `center` labels the window at `i - window / 2` (pandas
    /// uses `window // 2` as the left offset, including for even windows).
    /// Returns NaN when fewer than `minPeriods` non-NaN values fall in the window.
    public static func rollingMean(_ a: [Double], window: Int, minPeriods: Int? = nil, center: Bool = false) -> [Double] {
        let n = a.count
        guard n > 0, window > 0 else { return [] }
        let mp = minPeriods ?? window
        let offset = center ? window / 2 : 0
        var out = [Double](repeating: Double.nan, count: n)
        for i in 0..<n {
            let start = center ? i - offset : i - window + 1
            let end = start + window - 1
            let lo = Swift.max(0, start)
            let hi = Swift.min(n - 1, end)
            if lo > hi { continue }
            var s = 0.0
            var count = 0
            for j in lo...hi where !a[j].isNaN {
                s += a[j]
                count += 1
            }
            if count >= mp && count > 0 {
                out[i] = s / Double(count)
            }
        }
        return out
    }

    public static func rollingMedian(_ a: [Double], window: Int, minPeriods: Int? = nil, center: Bool = false) -> [Double] {
        let n = a.count
        guard n > 0, window > 0 else { return [] }
        let mp = minPeriods ?? window
        let offset = center ? window / 2 : 0
        var out = [Double](repeating: Double.nan, count: n)
        for i in 0..<n {
            let start = center ? i - offset : i - window + 1
            let end = start + window - 1
            let lo = Swift.max(0, start)
            let hi = Swift.min(n - 1, end)
            if lo > hi { continue }
            var vals: [Double] = []
            for j in lo...hi where !a[j].isNaN { vals.append(a[j]) }
            if vals.count >= mp && !vals.isEmpty {
                out[i] = median(vals)
            }
        }
        return out
    }

    public static func rollingStdSample(_ a: [Double], window: Int, minPeriods: Int = 1) -> [Double] {
        let n = a.count
        guard n > 0 else { return [] }
        var out = [Double](repeating: Double.nan, count: n)
        for i in 0..<n {
            let lo = Swift.max(0, i - window + 1)
            var vals: [Double] = []
            for j in lo...i where !a[j].isNaN { vals.append(a[j]) }
            if vals.count >= minPeriods && vals.count >= 2 {
                let m = npMean(vals)
                var s = 0.0
                for v in vals { let d = v - m; s += d * d }
                out[i] = sqrt(s / Double(vals.count - 1))
            }
        }
        return out
    }

    public static func fillNaN(_ a: [Double], with b: [Double]) -> [Double] {
        var out = a
        for i in 0..<Swift.min(a.count, b.count) where out[i].isNaN {
            out[i] = b[i]
        }
        return out
    }

    public static func bfill(_ a: [Double]) -> [Double] {
        var out = a
        var nextValid = Double.nan
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            if !out[i].isNaN { nextValid = out[i] }
            else if !nextValid.isNaN { out[i] = nextValid }
        }
        return out
    }

    public static func ffill(_ a: [Double]) -> [Double] {
        var out = a
        var lastValid = Double.nan
        for i in 0..<a.count {
            if !out[i].isNaN { lastValid = out[i] }
            else if !lastValid.isNaN { out[i] = lastValid }
        }
        return out
    }

    public static func bfillFFill(_ a: [Double]) -> [Double] {
        return ffill(bfill(a))
    }

    // MARK: - Linear regression / correlation

    public static func linregress(_ xIn: [Double], _ yIn: [Double]) throws -> PhysioLinRegress {
        var x: [Double] = []
        var y: [Double] = []
        let n0 = Swift.min(xIn.count, yIn.count)
        for i in 0..<n0 {
            let xv = xIn[i]
            let yv = yIn[i]
            if xv.isFinite && yv.isFinite {
                x.append(xv)
                y.append(yv)
            }
        }
        let n = x.count
        if n < 2 {
            return PhysioLinRegress(slope: 0, intercept: 0, r: 0, p: 0, stderr: 0)
        }
        let mx = npMean(x)
        let my = npMean(y)
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        var allSameX = true
        for i in 0..<n {
            let dx = x[i] - mx
            let dy = y[i] - my
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
            if x[i] != x[0] { allSameX = false }
        }
        if allSameX {
            throw PhysioError.identicalX
        }
        let slope = sxy / sxx
        let intercept = my - slope * mx
        let r: Double
        if syy == 0 || sxx == 0 {
            r = Double.nan
        } else {
            r = clamp(sxy / sqrt(sxx * syy), -1.0, 1.0)
        }
        let df = Double(n - 2)
        var stderr = 0.0
        if n > 2 && syy > 0 {
            let r2 = r.isNaN ? 0.0 : r * r
            let oneMinus = Swift.max(0.0, 1.0 - r2)
            stderr = sqrt(oneMinus * (syy / sxx) / df)
        } else if n > 2 {
            stderr = 0.0
        }
        var p = 0.0
        if n > 2 && stderr > 0 && slope != 0 {
            let t = slope / stderr
            p = twoSidedTPValue(t: abs(t), df: df)
        } else if n == 2 {
            p = 0.0
        } else if n > 2 && stderr == 0 && slope != 0 {
            p = 0.0
        } else if n > 2 {
            p = 1.0
        }
        return PhysioLinRegress(slope: slope, intercept: intercept, r: r, p: p, stderr: stderr)
    }

    /// scipy.stats.pearsonr (two arrays of equal length, finite pairs).
    public static func pearson(_ xIn: [Double], _ yIn: [Double]) -> Double {
        var x: [Double] = []
        var y: [Double] = []
        let n0 = Swift.min(xIn.count, yIn.count)
        for i in 0..<n0 where xIn[i].isFinite && yIn[i].isFinite {
            x.append(xIn[i])
            y.append(yIn[i])
        }
        let n = x.count
        if n < 2 { return 0.0 }
        let mx = npMean(x)
        let my = npMean(y)
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for i in 0..<n {
            let dx = x[i] - mx
            let dy = y[i] - my
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }
        if sxx == 0 || syy == 0 { return Double.nan }
        return clamp(sxy / sqrt(sxx * syy), -1.0, 1.0)
    }

    /// Polyfit degree 1 (numpy.polyfit) returning [slope, intercept].
    public static func polyfit1(_ x: [Double], _ y: [Double]) -> [Double] {
        let n = Swift.min(x.count, y.count)
        if n < 2 { return [0.0, 0.0] }
        let lr = try? linregress(Array(x.prefix(n)), Array(y.prefix(n)))
        return [lr?.slope ?? 0.0, lr?.intercept ?? 0.0]
    }

    // MARK: - Savitzky-Golay

    private static func solveLinearSystem(_ aIn: [[Double]], _ bIn: [Double]) -> [Double]? {
        let n = bIn.count
        var a = aIn
        var b = bIn
        for col in 0..<n {
            var pivot = col
            var maxVal = abs(a[col][col])
            for row in (col + 1)..<n {
                if abs(a[row][col]) > maxVal {
                    maxVal = abs(a[row][col])
                    pivot = row
                }
            }
            if maxVal < 1e-14 { return nil }
            if pivot != col {
                a.swapAt(pivot, col)
                b.swapAt(pivot, col)
            }
            let div = a[col][col]
            for j in col..<n { a[col][j] /= div }
            b[col] /= div
            for row in 0..<n where row != col {
                let factor = a[row][col]
                if factor != 0 {
                    for j in col..<n { a[row][j] -= factor * a[col][j] }
                    b[row] -= factor * b[col]
                }
            }
        }
        return b
    }

    public static func savgolCoeffs(windowLength: Int, polyorder: Int) -> [Double] {
        let half = windowLength / 2
        let m = polyorder + 1
        var ata = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
        for i in -half...half {
            var powers = [Double](repeating: 1, count: 2 * polyorder + 1)
            for p in 1...(2 * polyorder) { powers[p] = powers[p - 1] * Double(i) }
            for r in 0..<m {
                for c in 0..<m {
                    ata[r][c] += powers[r + c]
                }
            }
        }
        var e0 = [Double](repeating: 0, count: m)
        e0[0] = 1.0
        guard let coeff = solveLinearSystem(ata, e0) else { return [Double](repeating: 0, count: windowLength) }
        // coefficient for offset i is sum_k coeff[k] * i^k
        var out = [Double](repeating: 0, count: windowLength)
        for (idx, i) in (-half...half).enumerated() {
            var val = 0.0
            var p = 1.0
            for k in 0..<m {
                val += coeff[k] * p
                p *= Double(i)
            }
            out[idx] = val
        }
        return out
    }

    private static func polyEval(_ coeffs: [Double], _ x: Double) -> Double {
        var val = 0.0
        for c in coeffs.reversed() { val = val * x + c }
        return val
    }

    private static func polyfit(_ x: [Double], _ y: [Double], degree: Int) -> [Double]? {
        let m = degree + 1
        var ata = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
        var aty = [Double](repeating: 0, count: m)
        for i in 0..<x.count {
            var powers = [Double](repeating: 1, count: 2 * degree + 1)
            for p in 1...(2 * degree) { powers[p] = powers[p - 1] * x[i] }
            for r in 0..<m {
                aty[r] += powers[r] * y[i]
                for c in 0..<m { ata[r][c] += powers[r + c] }
            }
        }
        return solveLinearSystem(ata, aty)
    }

    /// scipy.signal.savgol_filter with mode='interp' (default).
    public static func savgolFilter(_ y: [Double], windowLength: Int, polyorder: Int) -> [Double] {
        let n = y.count
        var w = windowLength
        if w % 2 == 0 { w += 1 }
        if w > n { w = n % 2 == 1 ? n : n - 1 }
        if w < 3 || polyorder >= w { return y }
        if w > n { return y }
        let half = w / 2
        let coeffs = savgolCoeffs(windowLength: w, polyorder: polyorder)
        var out = y
        for i in half..<(n - half) {
            var val = 0.0
            for k in 0..<w {
                val += coeffs[k] * y[i - half + k]
            }
            out[i] = val
        }
        if half > 0 {
            let firstX = (0..<w).map { Double($0) }
            let firstY = Array(y[0..<w])
            if let c = polyfit(firstX, firstY, degree: polyorder) {
                for i in 0..<half { out[i] = polyEval(c, Double(i)) }
            }
            let lastX = (0..<w).map { Double($0) }
            let lastY = Array(y[(n - w)..<n])
            if let c = polyfit(lastX, lastY, degree: polyorder) {
                for i in (n - half)..<n {
                    out[i] = polyEval(c, Double(i - (n - w)))
                }
            }
        }
        return out
    }

    // MARK: - uniform_filter1d (reflect mode, origin 0)

    public static func uniformFilter1D(_ input: [Double], size: Int) -> [Double] {
        let n = input.count
        if n == 0 || size <= 1 { return input }
        let half = size / 2
        // scipy reflect: pad with mirror excluding edge value
        func reflected(_ idx: Int) -> Double {
            var i = idx
            if n == 1 { return input[0] }
            // period 2*(n-1)
            while i < 0 || i >= n {
                if i < 0 { i = -i }
                if i >= n { i = 2 * (n - 1) - i }
            }
            return input[i]
        }
        var out = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var s = 0.0
            for k in (i - half)..<(i - half + size) {
                s += reflected(k)
            }
            out[i] = s / Double(size)
        }
        return out
    }

    // MARK: - find_peaks (scipy.signal.find_peaks subset)

    public static func findPeaks(_ x: [Double], distance: Int = 1, prominence: Double? = nil) -> [Int] {
        let n = x.count
        guard n >= 3 else { return [] }
        // Local maxima: points strictly greater than neighbours (plateau midpoint handling).
        var raw: [Int] = []
        var i = 1
        while i < n - 1 {
            if x[i] > x[i - 1] {
                var j = i
                while j + 1 < n && x[j + 1] == x[i] { j += 1 }
                if j < n - 1 && x[j] > x[j + 1] {
                    raw.append((i + j) / 2)
                }
                i = j + 1
            } else {
                i += 1
            }
        }
        // Prominence filter.
        var kept: [Int] = []
        for p in raw {
            var leftMin = x[p]
            var k = p - 1
            while k >= 0 {
                leftMin = Swift.min(leftMin, x[k])
                if x[k] > x[p] { break }
                k -= 1
            }
            var rightMin = x[p]
            k = p + 1
            while k < n {
                rightMin = Swift.min(rightMin, x[k])
                if x[k] > x[p] { break }
                k += 1
            }
            let prom = x[p] - Swift.max(leftMin, rightMin)
            if let req = prominence {
                if prom >= req { kept.append(p) }
            } else {
                kept.append(p)
            }
        }
        // Distance filter: keep the highest peak when two are closer than `distance`.
        if distance > 1 && kept.count > 1 {
            var order = kept.sorted { x[$0] > x[$1] }
            var selected: [Int] = []
            for p in order {
                var ok = true
                for s in selected where abs(s - p) < distance {
                    ok = false
                    break
                }
                if ok { selected.append(p) }
            }
            kept = selected.sorted()
        }
        return kept
    }

    // MARK: - Curve fitting (bounded Levenberg-Marquardt with numeric Jacobian)

    public static func fitLeastSquares(
        x: [Double],
        y: [Double],
        initial: [Double],
        lower: [Double],
        upper: [Double],
        maxIter: Int = 200,
        model: ([Double], Double) -> Double
    ) -> [Double]? {
        let n = x.count
        let m = initial.count
        if n < m || m == 0 { return nil }
        var p = [Double](repeating: 0, count: m)
        for j in 0..<m {
            let hi = Swift.max(lower[j], upper[j])
            p[j] = clamp(initial[j], lower[j], hi)
        }
        func residual(_ params: [Double]) -> [Double] {
            var r = [Double](repeating: 0, count: n)
            for i in 0..<n { r[i] = y[i] - model(params, x[i]) }
            return r
        }
        var r = residual(p)
        var cost = sum(r.map { $0 * $0 })
        if !cost.isFinite { return nil }
        var lambda = 1e-3
        for _ in 0..<maxIter {
            // numerical Jacobian (n x m)
            var jac = [[Double]](repeating: [Double](repeating: 0, count: m), count: n)
            for j in 0..<m {
                let hi = Swift.max(lower[j], upper[j])
                var h = Swift.max(1e-7, abs(p[j]) * 1e-7)
                var pPlus = p
                var pMinus = p
                var pp = p[j] + h
                var pm = p[j] - h
                if pp > hi { pp = hi; pm = Swift.max(lower[j], hi - 2 * h) }
                if pm < lower[j] { pm = lower[j]; pp = Swift.min(hi, lower[j] + 2 * h) }
                pPlus[j] = pp
                pMinus[j] = pm
                let denom = pp - pm
                let fPlus = (0..<n).map { model(pPlus, x[$0]) }
                let fMinus = (0..<n).map { model(pMinus, x[$0]) }
                for i in 0..<n {
                    jac[i][j] = denom == 0 ? 0 : (fPlus[i] - fMinus[i]) / denom
                }
            }
            var jtj = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
            var jtr = [Double](repeating: 0, count: m)
            for i in 0..<n {
                for a in 0..<m {
                    jtr[a] += jac[i][a] * r[i]
                    for b in 0..<m {
                        jtj[a][b] += jac[i][a] * jac[i][b]
                    }
                }
            }
            var aMat = jtj
            for j in 0..<m {
                aMat[j][j] += lambda * Swift.max(jtj[j][j], 1e-12)
            }
            let rhs = jtr.map { -$0 }
            guard let delta = solveLinearSystem(aMat, rhs) else {
                lambda *= 10
                if lambda > 1e12 { break }
                continue
            }
            var candidate = [Double](repeating: 0, count: m)
            for j in 0..<m {
                let hi = Swift.max(lower[j], upper[j])
                candidate[j] = clamp(p[j] + delta[j], lower[j], hi)
            }
            let rc = residual(candidate)
            let newCost = sum(rc.map { $0 * $0 })
            if newCost.isFinite && newCost < cost {
                let improvement = cost - newCost
                p = candidate
                r = rc
                cost = newCost
                lambda = Swift.max(lambda * 0.3, 1e-12)
                if improvement <= 1e-12 * Swift.max(1.0, cost) { break }
            } else {
                lambda *= 10
                if lambda > 1e12 { break }
            }
        }
        if !cost.isFinite { return nil }
        return p
    }

    public static func expModel(_ x: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        return a * exp(b * x) + c
    }

    /// scipy.optimize.curve_fit for y = a * exp(b * x) + c with the Python bounds.
    public static func curveFitExp(_ x: [Double], _ y: [Double]) -> (a: Double, b: Double, c: Double)? {
        let yMax = maxValue(y)
        let yMin = minValue(y)
        let yRange = yMax - yMin
        let aInit = -yRange
        let bInit = -0.01
        let cInit = yMax
        guard let p = fitLeastSquares(
            x: x, y: y,
            initial: [aInit, bInit, cInit],
            lower: [-Double.greatestFiniteMagnitude, -1.0, -Double.greatestFiniteMagnitude],
            upper: [0.0, 0.0, Double.greatestFiniteMagnitude],
            maxIter: 400,
            model: { params, xv in expModel(xv, params[0], params[1], params[2]) }
        ) else { return nil }
        if p.contains(where: { !$0.isFinite }) { return nil }
        return (p[0], p[1], p[2])
    }

    /// Mono-exponential kinetics model y = a * (1 - exp(-(t - td) / tau)), 0 for t <= td.
    public static func monoExponential(_ t: Double, _ a: Double, _ tau: Double, _ td: Double) -> Double {
        if t <= td || tau == 0 { return 0.0 }
        return a * (1.0 - exp(-(t - td) / tau))
    }

    public static func curveFitMonoExponential(_ t: [Double], _ yDelta: [Double], amplitudeGuess: Double) -> (a: Double, tau: Double, td: Double)? {
        guard let p = fitLeastSquares(
            x: t, y: yDelta,
            initial: [amplitudeGuess, 30.0, 5.0],
            lower: [-100.0, 1.0, 0.0],
            upper: [100.0, 120.0, 30.0],
            maxIter: 400,
            model: { params, tv in monoExponential(tv, params[0], params[1], params[2]) }
        ) else { return nil }
        if p.contains(where: { !$0.isFinite }) { return nil }
        return (p[0], p[1], p[2])
    }

    // MARK: - Butterworth (n=2 lowpass) + filtfilt

    public static func butter2Lowpass(wn: Double) -> (b: [Double], a: [Double]) {
        let k = tan(Double.pi * wn / 2.0)
        let k2 = k * k
        let norm = 1.0 + sqrt(2.0) * k + k2
        let b0 = k2 / norm
        let b1 = 2.0 * b0
        let b2 = b0
        let a1 = 2.0 * (k2 - 1.0) / norm
        let a2 = (1.0 - sqrt(2.0) * k + k2) / norm
        return ([b0, b1, b2], [1.0, a1, a2])
    }

    private static func lfilterWithZI(_ b: [Double], _ a: [Double], _ x: [Double], zi: [Double]) -> (y: [Double], zf: [Double]) {
        let n = x.count
        let order = Swift.max(b.count, a.count) - 1
        var state = [Double](repeating: 0, count: Swift.max(order, 0))
        for i in 0..<Swift.min(zi.count, state.count) { state[i] = zi[i] }
        var y = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let xi = x[i]
            let y0 = (b.count > 0 ? b[0] * xi : 0.0) + (state.count > 0 ? state[0] : 0.0)
            y[i] = y0 / (a.count > 0 ? a[0] : 1.0)
            var newState = [Double](repeating: 0, count: state.count)
            for k in 0..<state.count {
                var val = (k + 1 < state.count ? state[k + 1] : 0.0)
                if k + 1 < b.count { val += b[k + 1] * xi }
                if k + 1 < a.count { val -= a[k + 1] * y0 }
                newState[k] = val
            }
            state = newState
        }
        return (y, state)
    }

    public static func filtfilt(_ b: [Double], _ a: [Double], _ x: [Double], padlen: Int) -> [Double] {
        let n = x.count
        if n < 3 { return x }
        let pad = Swift.max(0, Swift.min(padlen, n - 1))
        // odd reflection padding
        var ext = [Double](repeating: 0, count: n + 2 * pad)
        for i in 0..<pad {
            ext[pad - 1 - i] = 2.0 * x[0] - x[i + 1]
        }
        for i in 0..<n { ext[pad + i] = x[i] }
        for i in 0..<pad {
            ext[pad + n + i] = 2.0 * x[n - 1] - x[n - 2 - i]
        }
        // zi for constant steady state
        let a0 = a.first ?? 1.0
        let bb = b.map { $0 / a0 }
        let aa = a.map { $0 / a0 }
        let order = Swift.max(bb.count, aa.count) - 1
        var zi = [Double](repeating: 0, count: order)
        if order >= 1 {
            let b1 = bb.count > 1 ? bb[1] : 0.0
            let b2 = bb.count > 2 ? bb[2] : 0.0
            let a1 = aa.count > 1 ? aa[1] : 0.0
            let a2 = aa.count > 2 ? aa[2] : 0.0
            if order == 1 {
                zi[0] = b1 - a1 * bb[0]
            } else {
                zi[0] = b1 + b2 - a1 - a2
                zi[1] = b2 - a2
            }
        }
        let initZi = zi.map { $0 * ext[0] }
        let fwd = lfilterWithZI(bb, aa, ext, zi: initZi).y
        let rev = Array(fwd.reversed())
        let ziRev = zi.map { $0 * rev[0] }
        let bwd = lfilterWithZI(bb, aa, rev, zi: ziRev).y
        let res = Array(bwd.reversed())
        if pad == 0 { return res }
        return Array(res[pad..<(pad + n)])
    }

    // MARK: - Student t distribution

    private static func lgammaValue(_ x: Double) -> Double {
        return lgamma(x)
    }

    private static func betacf(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let maxIter = 200
        let eps = 3e-12
        let fpmin = 1e-300
        let qab = a + b
        let qap = a + 1.0
        let qam = a - 1.0
        var c = 1.0
        var d = 1.0 - qab * x / qap
        if abs(d) < fpmin { d = fpmin }
        d = 1.0 / d
        var h = d
        for m in 1...maxIter {
            let m2 = Double(2 * m)
            let aa = Double(m) * (b - Double(m)) * x / ((qam + m2) * (a + m2))
            d = 1.0 + aa * d
            if abs(d) < fpmin { d = fpmin }
            c = 1.0 + aa / c
            if abs(c) < fpmin { c = fpmin }
            d = 1.0 / d
            h *= d * c
            let aa2 = -(a + Double(m)) * (qab + Double(m)) * x / ((a + m2) * (qap + m2))
            d = 1.0 + aa2 * d
            if abs(d) < fpmin { d = fpmin }
            c = 1.0 + aa2 / c
            if abs(c) < fpmin { c = fpmin }
            d = 1.0 / d
            let del = d * c
            h *= del
            if abs(del - 1.0) < eps { break }
        }
        return h
    }

    public static func regularizedIncompleteBeta(_ xIn: Double, _ a: Double, _ b: Double) -> Double {
        if xIn <= 0 { return 0 }
        if xIn >= 1 { return 1 }
        let bt = exp(lgammaValue(a + b) - lgammaValue(a) - lgammaValue(b) + a * log(xIn) + b * log(1.0 - xIn))
        if xIn < (a + 1.0) / (a + b + 2.0) {
            return bt * betacf(a, b, xIn) / a
        } else {
            return 1.0 - bt * betacf(b, a, 1.0 - xIn) / b
        }
    }

    /// Two-sided p-value for a Student t statistic.
    public static func twoSidedTPValue(t: Double, df: Double) -> Double {
        if df <= 0 { return Double.nan }
        if t == 0 { return 1.0 }
        let x = df / (df + t * t)
        return regularizedIncompleteBeta(x, df / 2.0, 0.5)
    }

    /// Student t CDF.
    public static func tCDF(_ t: Double, df: Double) -> Double {
        if df <= 0 { return Double.nan }
        let x = df / (df + t * t)
        let ib = regularizedIncompleteBeta(x, df / 2.0, 0.5)
        if t >= 0 { return 1.0 - 0.5 * ib }
        return 0.5 * ib
    }

    /// Student t quantile via bisection on the CDF.
    public static func tQuantile(_ p: Double, df: Double) -> Double {
        if df <= 0 { return Double.nan }
        if p <= 0 { return -Double.infinity }
        if p >= 1 { return Double.infinity }
        if p == 0.5 { return 0 }
        let positive = p > 0.5
        let target = positive ? p : 1.0 - p
        var lo = 0.0
        var hi = 1.0
        while tCDF(hi, df: df) < target && hi < 1e6 { hi *= 2.0 }
        for _ in 0..<100 {
            let mid = (lo + hi) / 2.0
            if tCDF(mid, df: df) < target { lo = mid } else { hi = mid }
        }
        let val = (lo + hi) / 2.0
        return positive ? val : -val
    }

    // MARK: - Misc

    public static func timeString(_ seconds: Double) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    public static func formatTimeShort(_ seconds: Double) -> String {
        let h = Int(seconds / 3600.0)
        let m = Int((seconds.truncatingRemainder(dividingBy: 3600.0)) / 60.0)
        let s = Int(seconds.truncatingRemainder(dividingBy: 60.0))
        if h > 0 { return String(format: "%02d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
