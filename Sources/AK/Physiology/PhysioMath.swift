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
        akPhysioClamp(x, lo, hi)
    }

    public static func sum(_ a: [Double]) -> Double {
        akPhysioSum(a)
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
        akStatsMean(a)
    }

    public static func meanOrZero(_ a: [Double]) -> Double {
        let m = mean(a)
        return m.isNaN ? 0.0 : m
    }

    /// numpy np.mean on an already clean array (NaN propagates).
    public static func npMean(_ a: [Double]) -> Double {
        akPhysioNpMean(a)
    }

    /// numpy np.std default (ddof=0).
    public static func npStd(_ a: [Double]) -> Double {
        akStatsNanStd(a, ddof: 0)
    }

    /// numpy np.var default (ddof=0).
    public static func npVar(_ a: [Double]) -> Double {
        akStatsNanVariance(a, ddof: 0)
    }

    /// numpy np.var skipping NaNs.
    public static func variance(_ a: [Double]) -> Double {
        akStatsNanVariance(a, ddof: 0)
    }

    /// pandas Series.std() default ddof=1, skip NaN.
    public static func sampleStd(_ a: [Double]) -> Double {
        akStatsNanStd(a, ddof: 1)
    }

    public static func minValue(_ a: [Double]) -> Double {
        akStatsNanMin(a)
    }

    public static func maxValue(_ a: [Double]) -> Double {
        akStatsNanMax(a)
    }

    public static func minIgnoringNaN(_ a: [Double]) -> Double { minValue(a) }
    public static func maxIgnoringNaN(_ a: [Double]) -> Double { maxValue(a) }

    public static func argMax(_ a: [Double]) -> Int {
        akPhysioArgMax(a)
    }

    public static func argMin(_ a: [Double]) -> Int {
        akPhysioArgMin(a)
    }

    public static func median(_ valuesIn: [Double]) -> Double {
        akStatsQuantile(valuesIn, 0.5)
    }

    /// Linear-interpolated quantile (pandas quantile / numpy percentile / np.nanpercentile).
    public static func quantile(_ valuesIn: [Double], _ q: Double) -> Double {
        akStatsQuantile(valuesIn, q)
    }

    public static func percentile(_ values: [Double], _ p: Double) -> Double {
        akStatsQuantile(values, p / 100.0)
    }

    // MARK: - Python-like rounding

    public static func pyRound(_ x: Double, _ digits: Int = 0) -> Double {
        akStatsPyRound(x, digits: digits)
    }

    // MARK: - Cumulative / differences / gradient

    public static func cumsum(_ a: [Double]) -> [Double] {
        akPhysioCumsum(a)
    }

    public static func diff(_ a: [Double]) -> [Double] {
        akPhysioDiff(a)
    }

    /// numpy.gradient(y, x) with edge_order=1.
    public static func gradient(_ y: [Double], _ x: [Double]) -> [Double] {
        akPhysioGradient(y, x)
    }

    /// numpy.gradient(y) with unit spacing, edge_order=1.
    public static func gradientUnit(_ y: [Double]) -> [Double] {
        akPhysioGradient(y, nil)
    }

    /// Numba `_fast_gradient` from smo2_thresholds / smo2_advanced: edge values copied from neighbour.
    public static func fastGradient(_ smo2: [Double], _ power: [Double]) -> [Double] {
        akPhysioFastGradient(smo2, power)
    }

    /// Numba `_fast_curvature`: curvature based on fastGradient.
    public static func fastCurvature(_ smo2: [Double], _ power: [Double]) -> [Double] {
        akPhysioFastCurvature(smo2, power)
    }

    // MARK: - Rolling windows (pandas semantics)

    /// pandas rolling mean. `center` labels the window at `i - window / 2` (pandas
    /// uses `window // 2` as the left offset, including for even windows).
    /// Returns NaN when fewer than `minPeriods` non-NaN values fall in the window.
    public static func rollingMean(_ a: [Double], window: Int, minPeriods: Int? = nil, center: Bool = false) -> [Double] {
        let n = a.count
        guard n > 0, window > 0 else { return [] }
        let mp = minPeriods ?? window
        if center {
            // Swift implementation to match original edge-clipping behavior
            let offset = window / 2
            var out = [Double](repeating: Double.nan, count: n)
            for i in 0..<n {
                let start = i - offset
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
        return akSeriesRollingMean(a, window: window, minPeriods: mp, center: false)
    }

    public static func rollingMedian(_ a: [Double], window: Int, minPeriods: Int? = nil, center: Bool = false) -> [Double] {
        let mp = minPeriods ?? window
        return akPhysioRollingMedian(a, window: window, minPeriods: mp, center: center)
    }

    public static func rollingStdSample(_ a: [Double], window: Int, minPeriods: Int = 1) -> [Double] {
        akPhysioRollingStdSample(a, window: window, minPeriods: minPeriods)
    }

    public static func fillNaN(_ a: [Double], with b: [Double]) -> [Double] {
        akPhysioFillNaN(a, b)
    }

    public static func bfill(_ a: [Double]) -> [Double] {
        akPhysioBfill(a)
    }

    public static func ffill(_ a: [Double]) -> [Double] {
        akPhysioFfill(a)
    }

    public static func bfillFFill(_ a: [Double]) -> [Double] {
        akPhysioFfill(akPhysioBfill(a))
    }

    // MARK: - Linear regression / correlation

    public static func linregress(_ xIn: [Double], _ yIn: [Double]) throws -> PhysioLinRegress {
        guard let result = akPhysioLinRegress(xIn, yIn) else {
            throw PhysioError.identicalX
        }
        return PhysioLinRegress(
            slope: result.slope,
            intercept: result.intercept,
            r: result.r,
            p: result.p,
            stderr: result.stderr
        )
    }

    /// scipy.stats.pearsonr (two arrays of equal length, finite pairs).
    public static func pearson(_ xIn: [Double], _ yIn: [Double]) -> Double {
        akPhysioPearson(xIn, yIn)
    }

    /// Polyfit degree 1 (numpy.polyfit) returning [slope, intercept].
    public static func polyfit1(_ x: [Double], _ y: [Double]) -> [Double] {
        let n = Swift.min(x.count, y.count)
        if n < 2 { return [0.0, 0.0] }
        guard let result = akPhysioPolyfit1(x, y) else {
            return [0.0, 0.0]
        }
        return [result.slope, result.intercept]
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
        akPhysioSavgolFilter(y: y, windowLength: windowLength, polyorder: polyorder)
    }

    // MARK: - uniform_filter1d (reflect mode, origin 0)

    public static func uniformFilter1D(_ input: [Double], size: Int) -> [Double] {
        akPhysioUniformFilter1D(input, size: size)
    }

    // MARK: - find_peaks (scipy.signal.find_peaks subset)

    public static func findPeaks(_ x: [Double], distance: Int = 1, prominence: Double? = nil) -> [Int] {
        let prom = prominence ?? 0.0
        return akPhysioFindPeaksProminence(x, distance: distance, prominence: prom)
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
        akPhysioCurveFitExp(x, y)
    }

    /// Mono-exponential kinetics model y = a * (1 - exp(-(t - td) / tau)), 0 for t <= td.
    public static func monoExponential(_ t: Double, _ a: Double, _ tau: Double, _ td: Double) -> Double {
        if t <= td || tau == 0 { return 0.0 }
        return a * (1.0 - exp(-(t - td) / tau))
    }

    public static func curveFitMonoExponential(_ t: [Double], _ yDelta: [Double], amplitudeGuess: Double) -> (a: Double, tau: Double, td: Double)? {
        akPhysioCurveFitMonoExponential(t, yDelta, amplitudeGuess: amplitudeGuess)
    }

    // MARK: - Butterworth (n=2 lowpass) + filtfilt

    public static func butter2Lowpass(wn: Double) -> (b: [Double], a: [Double]) {
        akPhysioButter2Lowpass(wn: wn)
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
        akPhysioFiltfilt(b: b, a: a, x: x, padlen: padlen)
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
        akPhysioTwoSidedTPValue(t, df)
    }

    /// Student t CDF.
    public static func tCDF(_ t: Double, df: Double) -> Double {
        akPhysioTCDF(t, df)
    }

    /// Student t quantile via bisection on the CDF.
    public static func tQuantile(_ p: Double, df: Double) -> Double {
        akPhysioTQuantile(p, df)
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
