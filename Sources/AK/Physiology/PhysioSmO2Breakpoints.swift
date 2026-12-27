import Foundation

public struct PhysioExpDmaxT2Result {
    public var t2Power: Double
    public var t2SmO2: Double
    public var distance: Double
    public var slopeAtT2: Double
    public var confidence: Double
    public var method: String
}

public enum PhysioSmO2Breakpoints {

    static func arange(_ start: Double, _ stop: Double, _ step: Double) -> [Double] {
        var out: [Double] = []
        if step <= 0 { return out }
        var v = start
        var guardCount = 0
        while v < stop - 1e-12 && guardCount < 1_000_000 {
            out.append(v)
            v += step
            guardCount += 1
        }
        return out
    }

    static func rampPrefix(_ frame: PhysioFrame, powerCol: String, includePeak: Bool) -> PhysioFrame {
        let power = frame.colOrEmpty(powerCol)
        if power.isEmpty { return PhysioFrame(columns: [:], rowCount: 0) }
        let maxIdx = PhysioMath.argMax(power)
        let end = includePeak ? maxIdx + 1 : maxIdx
        let n = min(max(end, 0), frame.rowCount)
        return PhysioStepDetection.subsetFrame(frame, indices: Array(0..<n))
    }

    // MARK: - 2-segment double linear

    public static func detectDoubleLinear(
        _ frame: PhysioFrame,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        bpRange: (Double, Double) = (250, 380),
        forceBp: Double? = nil
    ) -> PhysioSmO2BreakpointResult {
        var result = PhysioSmO2BreakpointResult(method: "2-segment")
        guard let smo2 = frame.col(smo2Col), frame.col(powerCol) != nil else {
            result.notes.append("Missing required columns")
            return result
        }
        let ramp = rampPrefix(frame, powerCol: powerCol, includePeak: false)
        if ramp.rowCount < 100 {
            result.notes.append("Insufficient data points")
            return result
        }
        let rampSmo2 = ramp.colOrEmpty(smo2Col)
        let rampPower = ramp.colOrEmpty(powerCol)
        _ = smo2
        let window = max(5, min(51, (ramp.rowCount / 10) * 2 + 1))
        let x = rampPower
        let y = PhysioMath.savgolFilter(rampSmo2, windowLength: window, polyorder: 3)

        var bestRss = Double.infinity
        var bestBp: Double? = nil
        var bestSlopes: (Double, Double)? = nil

        if let fbp = forceBp {
            do {
                let fit = try fitPiecewise2(x, y, fbp)
                bestRss = fit.rss
                bestBp = fbp
                bestSlopes = fit.slopes
                result.notes.append("Using forced breakpoint: \(fbp)W")
            } catch {
                result.notes.append("Forced breakpoint failed: \(error)")
            }
        }
        if bestBp == nil {
            let search = searchBreakpoint2(x, y, bpRange)
            bestBp = search.bp
            bestSlopes = search.slopes
            bestRss = search.rss
        }
        guard let bp = bestBp, let slopes = bestSlopes else {
            result.notes.append("Could not find valid breakpoint")
            return result
        }
        _ = bestRss

        let yPred = predictPiecewise2(x, y, bp, slopes)
        var ssRes = 0.0
        let meanY = PhysioMath.npMean(y)
        var ssTot = 0.0
        for i in 0..<x.count {
            let d = y[i] - yPred[i]
            ssRes += d * d
            let t = y[i] - meanY
            ssTot += t * t
        }
        let rSquared = ssTot > 0 ? 1.0 - ssRes / ssTot : 0.0

        var bpIdx = 0
        var bestDist = Double.infinity
        for i in 0..<x.count {
            let d = abs(x[i] - bp)
            if d < bestDist { bestDist = d; bpIdx = i }
        }

        result.bp1Power = bp
        result.bp1SmO2 = y[bpIdx]
        result.slope1 = slopes.0
        result.slope2 = slopes.1
        result.rSquared = rSquared
        result.isValid = true
        let slopeChange = abs(slopes.1 - slopes.0)
        result.confidence = min(1.0, rSquared * 0.5 + min(slopeChange * 10, 0.5))
        result.notes.append(String(format: "BP1 (LT1): %.0fW @ %.1f%% SmO2", bp, y[bpIdx]))
        result.notes.append(String(format: "Slopes: %.4f → %.4f", slopes.0, slopes.1))
        result.notes.append(String(format: "R² = %.3f", rSquared))
        result.notes.append("Method: 2-segment (double-linear, ICC=0.80)")
        return result
    }

    static func fitPiecewise2(
        _ x: [Double], _ y: [Double], _ bp: Double
    ) throws -> (rss: Double, slopes: (Double, Double)) {
        var sx1: [Double] = []
        var sy1: [Double] = []
        var sx2: [Double] = []
        var sy2: [Double] = []
        for i in 0..<x.count {
            if x[i] < bp {
                sx1.append(x[i]); sy1.append(y[i])
            } else {
                sx2.append(x[i]); sy2.append(y[i])
            }
        }
        var slope1 = 0.0
        if sx1.count > 1 {
            slope1 = try PhysioMath.linregress(sx1, sy1).slope
        } else {
            slope1 = 0.0
        }
        var slope2 = 0.0
        if sx2.count > 1 {
            slope2 = try PhysioMath.linregress(sx2, sy2).slope
        } else {
            slope2 = slope1
        }
        _ = sy1.isEmpty ? nil : PhysioMath.mean(sy1)
        _ = sy2.isEmpty ? nil : PhysioMath.mean(sy2)
        let slopes = (slope1, slope2)
        let yPred = predictPiecewise2(x, y, bp, slopes)
        var rss = 0.0
        for i in 0..<x.count {
            let d = y[i] - yPred[i]
            rss += d * d
        }
        return (rss, slopes)
    }

    static func predictPiecewise2(_ x: [Double], _ y: [Double], _ bp: Double, _ slopes: (Double, Double)) -> [Double] {
        var yPred = [Double](repeating: 0, count: x.count)
        var x1: [Double] = []
        var y1: [Double] = []
        for i in 0..<x.count where x[i] < bp {
            x1.append(x[i]); y1.append(y[i])
        }
        let x1Mean = x1.isEmpty ? 0 : PhysioMath.npMean(x1)
        let y1Mean = y1.isEmpty ? 0 : PhysioMath.npMean(y1)
        var idx1: [Int] = []
        var idx2: [Int] = []
        for i in 0..<x.count {
            if x[i] < bp { idx1.append(i) } else { idx2.append(i) }
        }
        if !idx1.isEmpty {
            let intercept1 = y1Mean - slopes.0 * x1Mean
            for i in idx1 { yPred[i] = slopes.0 * x[i] + intercept1 }
        }
        if !idx2.isEmpty {
            let yBp: Double
            if !idx1.isEmpty {
                yBp = slopes.0 * bp + (y1Mean - slopes.0 * x1Mean)
            } else {
                yBp = y[0]
            }
            let intercept2 = yBp - slopes.1 * bp
            for i in idx2 { yPred[i] = slopes.1 * x[i] + intercept2 }
        }
        return yPred
    }

    static func searchBreakpoint2(_ x: [Double], _ y: [Double], _ bpRange: (Double, Double)) -> (bp: Double?, slopes: (Double, Double)?, rss: Double) {
        var bestRss = Double.infinity
        var bestBp: Double? = nil
        var bestSlopes: (Double, Double)? = nil
        let bpCoarse = arange(bpRange.0, bpRange.1, 10)
        for bp in bpCoarse {
            if let fit = try? fitPiecewise2(x, y, bp), fit.rss < bestRss {
                bestRss = fit.rss
                bestBp = bp
                bestSlopes = fit.slopes
            }
        }
        guard let coarseBp = bestBp else {
            return (nil, nil, Double.infinity)
        }
        let fineStart = max(bpRange.0, coarseBp - 10)
        let fineStop = min(bpRange.1, coarseBp + 11)
        let bpFine = arange(fineStart, fineStop, 1)
        for bp in bpFine {
            if let fit = try? fitPiecewise2(x, y, bp), fit.rss < bestRss {
                bestRss = fit.rss
                bestBp = bp
                bestSlopes = fit.slopes
            }
        }
        return (bestBp, bestSlopes, bestRss)
    }

    // MARK: - Exp-Dmax

    public static func expModel(_ x: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        return a * exp(b * x) + c
    }

    public static func pointToLineDistance(px: Double, py: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        let lineLen = sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))
        if lineLen == 0 { return 0 }
        return abs((y2 - y1) * px - (x2 - x1) * py + x2 * y1 - y2 * x1) / lineLen
    }

    public static func detectExpDmax(
        _ frame: PhysioFrame,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        minPower: Double = 100.0,
        baseline: Double? = nil
    ) -> PhysioExpDmaxResult {
        var result = PhysioExpDmaxResult()
        guard let smo2 = frame.col(smo2Col), let powerAll = frame.col(powerCol) else {
            result.notes.append("Missing required columns")
            return result
        }
        let rampAll = rampPrefix(frame, powerCol: powerCol, includePeak: true)
        let rampSmo2 = rampAll.colOrEmpty(smo2Col)
        let rampPower = rampAll.colOrEmpty(powerCol)
        _ = smo2; _ = powerAll
        var x: [Double] = []
        var yRaw: [Double] = []
        for i in 0..<rampAll.rowCount where rampPower[i] >= minPower {
            x.append(rampPower[i])
            var v = rampSmo2[i]
            if let base = baseline { v = base - v }
            yRaw.append(v)
        }
        if x.count < 30 {
            result.notes.append("Insufficient data points (need >= 30)")
            return result
        }
        let window = max(5, min(21, (x.count / 5) * 2 + 1))
        let y = PhysioMath.savgolFilter(yRaw, windowLength: window, polyorder: 2)
        guard let fit = PhysioExpDmaxSolver.curveFitExp(x, y) else {
            result.notes.append("Exp-Dmax fitting failed: fit did not converge")
            return result
        }
        let yExp = x.map { expModel($0, fit.a, fit.b, fit.c) }
        let xFirst = x[0]
        let yFirst = yExp[0]
        let xLast = x[x.count - 1]
        let yLast = yExp[yExp.count - 1]
        var maxDist = 0.0
        var maxIdx = 0
        for i in 0..<x.count {
            let dist = pointToLineDistance(px: x[i], py: yExp[i], x1: xFirst, y1: yFirst, x2: xLast, y2: yLast)
            if dist > maxDist {
                maxDist = dist
                maxIdx = i
            }
        }
        var ssRes = 0.0
        let meanY = PhysioMath.npMean(y)
        var ssTot = 0.0
        for i in 0..<x.count {
            let d = y[i] - yExp[i]
            ssRes += d * d
            let t = y[i] - meanY
            ssTot += t * t
        }
        let rSquared = ssTot > 0 ? 1.0 - ssRes / ssTot : 0.0
        result.breakpointPower = x[maxIdx]
        result.breakpointSmO2 = y[maxIdx]
        result.maxDistance = maxDist
        result.rSquared = rSquared
        result.isValid = true
        result.notes.append(String(format: "Exp-Dmax threshold: %.0fW @ %.1f%% SmO2", x[maxIdx], y[maxIdx]))
        result.notes.append(String(format: "Max distance: %.3f", maxDist))
        result.notes.append(String(format: "Exp fit R² = %.3f", rSquared))
        result.notes.append("Method: Exp-Dmax (ICC = 0.79-0.91 for T2)")
        return result
    }

    public static func detectT2ExpDmax(
        power: [Double],
        smo2: [Double],
        minLastSegment: Int = 3,
        baseline: Double? = nil
    ) -> PhysioExpDmaxT2Result? {
        if power.count < 30 || smo2.count < 30 || power.count != smo2.count { return nil }
        let x = power
        var y = smo2
        if let base = baseline { y = y.map { base - $0 } }
        guard let fit = PhysioExpDmaxSolver.curveFitExp(x, y) else { return nil }
        let yExp = x.map { expModel($0, fit.a, fit.b, fit.c) }
        let xFirst = x[0]
        let yFirst = yExp[0]
        let xLast = x[x.count - 1]
        let yLast = yExp[yExp.count - 1]
        var maxDist = 0.0
        var maxIdx = 0
        for i in 0..<x.count {
            let dist = pointToLineDistance(px: x[i], py: yExp[i], x1: xFirst, y1: yFirst, x2: xLast, y2: yLast)
            if dist > maxDist {
                maxDist = dist
                maxIdx = i
            }
        }
        let pointsAfter = x.count - maxIdx - 1
        if pointsAfter < minLastSegment { return nil }
        let slopeAtT2: Double
        if maxIdx < x.count - 1 {
            let dx = x[x.count - 1] - x[maxIdx]
            slopeAtT2 = dx == 0 ? 0 : (y[y.count - 1] - y[maxIdx]) / dx
        } else {
            slopeAtT2 = 0
        }
        return PhysioExpDmaxT2Result(
            t2Power: x[maxIdx],
            t2SmO2: y[maxIdx],
            distance: maxDist,
            slopeAtT2: slopeAtT2,
            confidence: 0.85,
            method: "exp_dmax"
        )
    }

    // MARK: - 3-segment regression

    public static func detectSegmented(
        _ frame: PhysioFrame,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        bp1Range: (Double, Double) = (250, 330),
        bp2Range: (Double, Double) = (340, 420),
        minSeparation: Double = 40,
        forceBp1: Double? = nil,
        forceBp2: Double? = nil
    ) -> PhysioSmO2BreakpointResult {
        var result = PhysioSmO2BreakpointResult(method: "3-segment")
        guard frame.col(smo2Col) != nil, frame.col(powerCol) != nil else {
            result.notes.append("Missing required columns")
            return result
        }
        let ramp = rampPrefix(frame, powerCol: powerCol, includePeak: false)
        if ramp.rowCount < 100 {
            result.notes.append("Insufficient data points")
            return result
        }
        let rampSmo2 = ramp.colOrEmpty(smo2Col)
        let rampPower = ramp.colOrEmpty(powerCol)
        let window = max(5, min(51, (ramp.rowCount / 10) * 2 + 1))
        let x = rampPower
        let y = PhysioMath.savgolFilter(rampSmo2, windowLength: window, polyorder: 3)

        var bestRss = Double.infinity
        var bestBp1: Double? = nil
        var bestBp2: Double? = nil
        var bestSlopes: (Double, Double, Double)? = nil

        if let fb1 = forceBp1, let fb2 = forceBp2 {
            if fb2 > fb1 + minSeparation {
                if let fit = try? fitPiecewise3(x, y, fb1, fb2) {
                    bestRss = fit.rss
                    bestBp1 = fb1
                    bestBp2 = fb2
                    bestSlopes = fit.slopes
                    result.notes.append("Using forced breakpoints: \(fb1)W, \(fb2)W")
                } else {
                    result.notes.append("Forced breakpoints failed")
                }
            } else {
                result.notes.append("Forced breakpoints too close, using auto-detection")
            }
        }
        if bestBp1 == nil {
            let search = twoPhaseSearch(x, y, bp1Range, bp2Range, minSeparation)
            bestBp1 = search.bp1
            bestBp2 = search.bp2
            bestSlopes = search.slopes
            bestRss = search.rss
        }
        guard let bp1 = bestBp1, let bp2 = bestBp2, let slopes = bestSlopes else {
            result.notes.append("Could not find valid breakpoints")
            return result
        }
        _ = bestRss

        let yPred = predictPiecewise3(x, y, bp1, bp2, slopes)
        var ssRes = 0.0
        let meanY = PhysioMath.npMean(y)
        var ssTot = 0.0
        for i in 0..<x.count {
            let d = y[i] - yPred[i]
            ssRes += d * d
            let t = y[i] - meanY
            ssTot += t * t
        }
        let rSquared = ssTot > 0 ? 1.0 - ssRes / ssTot : 0.0
        func nearestIdx(_ target: Double) -> Int {
            var idx = 0
            var best = Double.infinity
            for i in 0..<x.count {
                let d = abs(x[i] - target)
                if d < best { best = d; idx = i }
            }
            return idx
        }
        let bp1Idx = nearestIdx(bp1)
        let bp2Idx = nearestIdx(bp2)
        result.bp1Power = bp1
        result.bp1SmO2 = y[bp1Idx]
        result.bp2Power = bp2
        result.bp2SmO2 = y[bp2Idx]
        result.slope1 = slopes.0
        result.slope2 = slopes.1
        result.slope3 = slopes.2
        result.rSquared = rSquared
        result.isValid = true
        result.confidence = min(1.0, rSquared * 0.7 + 0.1)
        result.notes.append(String(format: "BP1 (LT1): %.0fW @ %.1f%% SmO2", bp1, y[bp1Idx]))
        result.notes.append(String(format: "BP2 (LT2): %.0fW @ %.1f%% SmO2", bp2, y[bp2Idx]))
        result.notes.append(String(format: "Slopes: %.4f, %.4f, %.4f", slopes.0, slopes.1, slopes.2))
        result.notes.append(String(format: "R² = %.3f", rSquared))
        result.notes.append("Method: 3-segment (for simultaneous LT1+LT2)")
        if !(280 <= bp1 && bp1 <= 310) { result.notes.append("⚠️ BP1 outside expected range (280-310W)") }
        if !(360 <= bp2 && bp2 <= 400) { result.notes.append("⚠️ BP2 outside expected range (360-400W)") }
        return result
    }

    static func linSlopeOrZero(_ x: [Double], _ y: [Double], fallbackSlope: Double, fallbackIntercept: Double) -> (Double, Double) {
        if x.count > 1, let lr = try? PhysioMath.linregress(x, y) {
            return (lr.slope, lr.intercept)
        }
        return (fallbackSlope, fallbackIntercept)
    }

    static func fitPiecewise3(
        _ x: [Double], _ y: [Double], _ bp1: Double, _ bp2: Double
    ) throws -> (rss: Double, slopes: (Double, Double, Double)) {
        var sx1: [Double] = []; var sy1: [Double] = []
        var sx2: [Double] = []; var sy2: [Double] = []
        var sx3: [Double] = []; var sy3: [Double] = []
        for i in 0..<x.count {
            if x[i] < bp1 {
                sx1.append(x[i]); sy1.append(y[i])
            } else if x[i] >= bp1 && x[i] < bp2 {
                sx2.append(x[i]); sy2.append(y[i])
            } else {
                sx3.append(x[i]); sy3.append(y[i])
            }
        }
        let s1: Double
        let i1: Double
        if sx1.count > 1 {
            let lr = try PhysioMath.linregress(sx1, sy1)
            s1 = lr.slope; i1 = lr.intercept
        } else {
            s1 = 0.0
            i1 = sx1.isEmpty ? (y.first ?? 0) : PhysioMath.npMean(sy1)
        }
        let s2: Double
        let i2: Double
        if sx2.count > 1 {
            let lr = try PhysioMath.linregress(sx2, sy2)
            s2 = lr.slope; i2 = lr.intercept
        } else {
            s2 = s1
            i2 = sx2.isEmpty ? (y.count > 0 ? y[y.count / 2] : 0) : PhysioMath.npMean(sy2)
        }
        let s3: Double
        let i3: Double
        if sx3.count > 1 {
            let lr = try PhysioMath.linregress(sx3, sy3)
            s3 = lr.slope; i3 = lr.intercept
        } else {
            s3 = s2
            i3 = sx3.isEmpty ? (y.last ?? 0) : PhysioMath.npMean(sy3)
        }
        var rss = 0.0
        for i in 0..<sx1.count {
            let d = sy1[i] - (s1 * sx1[i] + i1)
            rss += d * d
        }
        for i in 0..<sx2.count {
            let d = sy2[i] - (s2 * sx2[i] + i2)
            rss += d * d
        }
        for i in 0..<sx3.count {
            let d = sy3[i] - (s3 * sx3[i] + i3)
            rss += d * d
        }
        return (rss, (s1, s2, s3))
    }

    static func predictPiecewise3(_ x: [Double], _ y: [Double], _ bp1: Double, _ bp2: Double, _ slopes: (Double, Double, Double)) -> [Double] {
        var yPred = [Double](repeating: 0, count: x.count)
        var idx1: [Int] = []
        var idx2: [Int] = []
        var idx3: [Int] = []
        for i in 0..<x.count {
            if x[i] < bp1 { idx1.append(i) }
            else if x[i] >= bp1 && x[i] < bp2 { idx2.append(i) }
            else { idx3.append(i) }
        }
        if !idx1.isEmpty {
            let xMean = PhysioMath.npMean(idx1.map { x[$0] })
            let yMean = PhysioMath.npMean(idx1.map { y[$0] })
            let intercept1 = yMean - slopes.0 * xMean
            for i in idx1 { yPred[i] = slopes.0 * x[i] + intercept1 }
        }
        if !idx1.isEmpty && !idx2.isEmpty {
            let yBp1 = yPred[idx1[idx1.count - 1]]
            let intercept2 = yBp1 - slopes.1 * bp1
            for i in idx2 { yPred[i] = slopes.1 * x[i] + intercept2 }
        }
        if !idx2.isEmpty && !idx3.isEmpty {
            let yBp2 = yPred[idx2[idx2.count - 1]]
            let intercept3 = yBp2 - slopes.2 * bp2
            for i in idx3 { yPred[i] = slopes.2 * x[i] + intercept3 }
        }
        return yPred
    }

    static func twoPhaseSearch(
        _ x: [Double], _ y: [Double],
        _ bp1Range: (Double, Double), _ bp2Range: (Double, Double),
        _ minSeparation: Double
    ) -> (bp1: Double?, bp2: Double?, slopes: (Double, Double, Double)?, rss: Double) {
        var bestRss = Double.infinity
        var bestBp1: Double? = nil
        var bestBp2: Double? = nil
        var bestSlopes: (Double, Double, Double)? = nil
        let bp1Coarse = arange(bp1Range.0, bp1Range.1, 20)
        let bp2Coarse = arange(bp2Range.0, bp2Range.1, 20)
        for bp1 in bp1Coarse {
            for bp2 in bp2Coarse {
                if bp2 <= bp1 + minSeparation { continue }
                if let fit = try? fitPiecewise3(x, y, bp1, bp2), fit.rss < bestRss {
                    bestRss = fit.rss
                    bestBp1 = bp1
                    bestBp2 = bp2
                    bestSlopes = fit.slopes
                }
            }
        }
        guard let coarseBp1 = bestBp1, let coarseBp2 = bestBp2 else {
            return (nil, nil, nil, Double.infinity)
        }
        let bp1Fine = arange(max(bp1Range.0, coarseBp1 - 15), min(bp1Range.1, coarseBp1 + 17), 2)
        let bp2Fine = arange(max(bp2Range.0, coarseBp2 - 15), min(bp2Range.1, coarseBp2 + 17), 2)
        for bp1 in bp1Fine {
            for bp2 in bp2Fine {
                if bp2 <= bp1 + minSeparation { continue }
                if let fit = try? fitPiecewise3(x, y, bp1, bp2), fit.rss < bestRss {
                    bestRss = fit.rss
                    bestBp1 = bp1
                    bestBp2 = bp2
                    bestSlopes = fit.slopes
                }
            }
        }
        return (bestBp1, bestBp2, bestSlopes, bestRss)
    }

    // MARK: - Unified

    public static func detectSmo2Breakpoints(
        _ frame: PhysioFrame,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        method: String = "2-segment",
        baseline: Double? = nil,
        bpRange: (Double, Double) = (250, 380),
        bp1Range: (Double, Double) = (250, 330),
        bp2Range: (Double, Double) = (340, 420),
        minSeparation: Double = 40,
        minPower: Double = 100.0
    ) -> PhysioSmO2BreakpointResult {
        if method == "2-segment" {
            return detectDoubleLinear(frame, smo2Col: smo2Col, powerCol: powerCol, bpRange: bpRange)
        } else if method == "3-segment" {
            return detectSegmented(frame, smo2Col: smo2Col, powerCol: powerCol, bp1Range: bp1Range, bp2Range: bp2Range, minSeparation: minSeparation)
        } else if method == "exp-dmax" {
            let result = detectExpDmax(frame, smo2Col: smo2Col, powerCol: powerCol, minPower: minPower, baseline: baseline)
            var out = PhysioSmO2BreakpointResult(method: "exp-dmax")
            out.bp1Power = result.breakpointPower
            out.bp1SmO2 = result.breakpointSmO2
            out.rSquared = result.rSquared
            out.isValid = result.isValid
            out.notes = result.notes
            return out
        }
        var out = PhysioSmO2BreakpointResult(method: method)
        out.notes.append("Unknown method: \(method). Use '2-segment', '3-segment', or 'exp-dmax'")
        return out
    }
}
