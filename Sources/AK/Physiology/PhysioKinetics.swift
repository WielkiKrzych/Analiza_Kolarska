import Foundation

public enum PhysioKinetics {

    public static func normalizeSmo2Series(_ series: [Double]) -> [Double] {
        if series.isEmpty { return series }
        let valMin = PhysioMath.quantile(series, 0.02)
        let valMax = PhysioMath.quantile(series, 0.98)
        if valMax <= valMin {
            return series.map { $0.isNaN ? Double.nan : 0.5 }
        }
        return series.map { x in
            if x.isNaN { return Double.nan }
            return PhysioMath.clamp((x - valMin) / (valMax - valMin), 0.0, 1.0)
        }
    }

    public static func detectSmo2Trend(_ timeSeries: [Double], _ smo2Series: [Double]) -> PhysioSmo2Trend {
        if timeSeries.count < 10 {
            return PhysioSmo2Trend(
                slope: 0.0,
                stdErr: nil,
                category: "Niewystarczające dane",
                description: "Za mało punktów danych"
            )
        }
        let lr = try? PhysioMath.linregress(timeSeries, smo2Series)
        let slope = lr?.slope ?? 0.0
        let stdErr = lr?.stderr
        var category = "Stabilny"
        var description = "Równowaga (Stan stały)"
        if slope < -0.05 {
            category = "Szybka deoksygenacja"
            description = "Wysoka intensywność (>> CP). Bardzo szybka ekstrakcja O2."
        } else if slope < -0.01 {
            category = "Deoksygenacja"
            description = "Stan niestały (> CP). Dług tlenowy kumuluje się."
        } else if slope <= 0.01 {
            category = "Równowaga"
            description = "Stan stały. Podaż równa się popytowi."
        } else if slope > 0.05 {
            category = "Szybka reoksygenacja"
            description = "Regeneracja / Reperfuzja."
        } else {
            category = "Reoksygenacja"
            description = "Podaż przewyższa popyt (Regeneracja)."
        }
        return PhysioSmo2Trend(slope: slope, stdErr: stdErr, category: category, description: description)
    }

    public static func classifySmo2Context(_ dfWindow: PhysioFrame, _ smo2TrendResult: PhysioSmo2Trend) -> PhysioSmo2Context {
        let category = smo2TrendResult.category
        let slopeSmo2 = smo2TrendResult.slope
        if category.contains("Niewystarczaj") {
            return PhysioSmo2Context(cause: "Nieznana", explanation: "Niewystarczające dane", type: "")
        }
        let time = dfWindow.colOrEmpty("time")
        var slopeWatts = 0.0
        if let watts = dfWindow.col("watts") {
            if let lr = try? PhysioMath.linregress(time, watts) { slopeWatts = lr.slope }
        }
        var slopeHR = 0.0
        if let hr = dfWindow.col("hr") {
            if let lr = try? PhysioMath.linregress(time, hr) { slopeHR = lr.slope }
        }
        _ = slopeHR
        let avgCadence: Double
        if let cad = dfWindow.col("cadence") {
            let m = PhysioMath.mean(cad)
            avgCadence = m.isNaN ? 90.0 : m
        } else {
            avgCadence = 90.0
        }

        if slopeSmo2 < -0.01 {
            if avgCadence < 65 && avgCadence > 10 {
                return PhysioSmo2Context(
                    cause: "Okluzja mechaniczna",
                    explanation: String(format: "Niska kadencja (%.0f rpm) tworzy wysokie napięcie mięśniowe, fizycznie ograniczając przepływ krwi.", avgCadence),
                    type: "mechanical"
                )
            }
            if slopeWatts > 0.5 {
                return PhysioSmo2Context(
                    cause: "Napędzany popytem",
                    explanation: "Normalna odpowiedź na rosnącą moc wyjściową.",
                    type: "normal"
                )
            }
            if slopeWatts < -0.5 {
                return PhysioSmo2Context(
                    cause: "Utrata efektywności",
                    explanation: "Desaturacja kontynuuje się mimo spadającej mocy. Wskazuje na poważne zmęczenie metaboliczne lub rozjechanie.",
                    type: "warning"
                )
            }
            if abs(slopeWatts) <= 0.5 {
                return PhysioSmo2Context(
                    cause: "Ograniczenie dostawy",
                    explanation: "Desaturacja przy stałej mocy. Podaż tlenu nie może zaspokoić stałego popytu.",
                    type: "limit"
                )
            }
            return PhysioSmo2Context(cause: "Stres metaboliczny", explanation: "Ogólne zużycie przewyższa podaż.", type: "normal")
        } else if abs(slopeSmo2) <= 0.01 {
            return PhysioSmo2Context(cause: "Stan stały", explanation: "Podaż tlenu równa się popytowi.", type: "success")
        } else {
            if slopeWatts < -0.5 {
                return PhysioSmo2Context(cause: "Regeneracja", explanation: "Normalna regeneracja z powodu zmniejszonego obciążenia.", type: "success")
            } else {
                return PhysioSmo2Context(
                    cause: "Przesterowanie / Rozgrzewka",
                    explanation: "Podaż przewyższa popyt mimo stałego/rosnącego obciążenia (efekt rozgrzewki).",
                    type: "success"
                )
            }
        }
    }

    public static func calculateResaturationMetrics(_ timeSeries: [Double], _ smo2Series: [Double]) -> PhysioResaturationMetrics? {
        if timeSeries.count < 10 { return nil }
        let n = min(timeSeries.count, smo2Series.count)
        let t = timeSeries.prefix(n).map { $0 - timeSeries[0] }
        let y = Array(smo2Series.prefix(n))
        let minVal = PhysioMath.minValue(y)
        let maxVal = PhysioMath.maxValue(y)
        let rangeVal = maxVal - minVal
        if rangeVal.isNaN || rangeVal <= 0.0 {
            return PhysioResaturationMetrics(tHalf: 0, tauEst: 0, resatRate: 0, recoveryScore: 0)
        }
        let target50 = minVal + rangeVal * 0.5
        var idx50: Int? = nil
        for i in 0..<y.count where y[i] >= target50 {
            idx50 = i
            break
        }
        let tHalf: Double
        if let idx = idx50 {
            tHalf = t[idx]
        } else {
            tHalf = t[t.count - 1]
        }
        var windowLimitIdx = PhysioVentilatory.lowerBound(Array(t), 30.0)
        if windowLimitIdx < 5 {
            windowLimitIdx = t.count
        }
        var slope = 0.0
        if windowLimitIdx >= 2 {
            if let lr = try? PhysioMath.linregress(Array(t.prefix(windowLimitIdx)), Array(y.prefix(windowLimitIdx))) {
                slope = lr.slope
            }
        }
        let tauEst = tHalf > 0 ? tHalf / 0.693 : 0
        var score = max(0.0, min(100.0, 100.0 - (tauEst - 30.0) * (100.0 / 60.0)))
        if tauEst < 30 { score = 100 }
        return PhysioResaturationMetrics(tHalf: tHalf, tauEst: tauEst, resatRate: slope, recoveryScore: score)
    }

    public static func calculateSignalLag(_ referenceSeries: [Double], _ targetSeries: [Double], maxLag: Int = 60) -> Double {
        let minLen = min(referenceSeries.count, targetSeries.count)
        let refRaw = Array(referenceSeries.prefix(minLen))
        let tgtRaw = Array(targetSeries.prefix(minLen))
        if minLen < maxLag * 2 { return 0.0 }
        let refMean = PhysioMath.npMean(refRaw)
        let tgtMean = PhysioMath.npMean(tgtRaw)
        let refStd = PhysioMath.sampleStd(refRaw)
        let tgtStd = PhysioMath.sampleStd(tgtRaw)
        let ref = refRaw.map { ($0 - refMean) / (refStd + 1e-9) }
        let tgt = tgtRaw.map { ($0 - tgtMean) / (tgtStd + 1e-9) }
        let n = min(ref.count, tgt.count)
        var bestLag = 0
        var bestCorr = -Double.infinity
        for lag in -maxLag...maxLag {
            var corr = 0.0
            // c[k] = sum_i in1[i+k] * in2[i], in1 = tgt, in2 = ref
            var i = max(0, -lag)
            let iEnd = min(n, n - lag)
            if i >= iEnd { continue }
            while i < iEnd {
                corr += tgt[i + lag] * ref[i]
                i += 1
            }
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }
        return Double(bestLag)
    }

    public static func analyzeTemporalSequence(_ dfWindow: PhysioFrame) -> [String: Double] {
        var results: [String: Double] = [:]
        guard let watts = dfWindow.col("watts") else { return results }
        if let hr = dfWindow.col("hr") {
            results["hr_lag"] = calculateSignalLag(watts, hr, maxLag: 90)
        }
        if let smo2 = dfWindow.col("smo2") {
            let inverted = smo2.map { -$0 }
            results["smo2_lag"] = calculateSignalLag(watts, inverted, maxLag: 60)
        }
        return results
    }

    public static func detectPhysiologicalState(_ dfWindow: PhysioFrame, smo2Col: String = "smo2") -> PhysioPhysiologicalState {
        if dfWindow.rowCount < 10 {
            return PhysioPhysiologicalState(state: "NIEZNANY", confidence: 0.0, details: nil)
        }
        let time = dfWindow.colOrEmpty("time")
        var slopeWatts = 0.0
        if let watts = dfWindow.col("watts") {
            if let lr = try? PhysioMath.linregress(time, watts) { slopeWatts = lr.slope }
        }
        var slopeHR = 0.0
        if let hr = dfWindow.col("hr") {
            if let lr = try? PhysioMath.linregress(time, hr) { slopeHR = lr.slope }
        }
        var slopeSmo2 = 0.0
        if let smo2 = dfWindow.col(smo2Col) {
            if let lr = try? PhysioMath.linregress(time, smo2) { slopeSmo2 = lr.slope }
        }
        if slopeSmo2 > 0.05 {
            let confidence = min(1.0, slopeSmo2 * 10)
            return PhysioPhysiologicalState(state: "RECOVERY", confidence: confidence, details: "SmO2 rising")
        }
        if slopeSmo2 < -0.05 {
            if slopeWatts < -0.5 {
                return PhysioPhysiologicalState(state: "FATIGUE", confidence: 0.8, details: "Power dropping, SmO2 dropping")
            } else {
                return PhysioPhysiologicalState(state: "NON_STEADY", confidence: 0.9, details: "High demand (Deox)")
            }
        } else {
            if slopeHR > 0.05 {
                return PhysioPhysiologicalState(state: "NON_STEADY", confidence: 0.7, details: "HR drift detected")
            } else if slopeWatts > 0.5 {
                return PhysioPhysiologicalState(state: "RAMP_UP", confidence: 0.8, details: "Power rising")
            } else {
                return PhysioPhysiologicalState(state: "STEADY_STATE", confidence: 0.9, details: "All signals stable")
            }
        }
    }

    public static func generateStateTimeline(_ frame: PhysioFrame, windowSizeSec: Int = 30, stepSec: Int = 10) -> [PhysioStateSegment] {
        guard frame.has("time") else { return [] }
        let time = frame.colOrEmpty("time")
        let tMin = PhysioMath.minValue(time)
        let tMax = PhysioMath.maxValue(time)
        var segments: [PhysioStateSegment] = []
        var currentState: String? = nil
        var currentSegmentStart = tMin
        var currentConfidences: [Double] = []
        var starts: [Double] = []
        var tStart = tMin
        while tStart < tMax - Double(windowSizeSec) {
            starts.append(tStart)
            tStart += Double(stepSec)
        }
        for tStartVal in starts {
            let tEnd = tStartVal + Double(windowSizeSec)
            var idx: [Int] = []
            for i in 0..<frame.rowCount {
                let tv = i < time.count ? time[i] : Double.nan
                if tv >= tStartVal && tv < tEnd { idx.append(i) }
            }
            if idx.count < 5 { continue }
            let window = PhysioStepDetection.subsetFrame(frame, indices: idx)
            let res = detectPhysiologicalState(window)
            let state = res.state
            let conf = res.confidence
            if currentState == nil {
                currentState = state
                currentSegmentStart = tStartVal
                currentConfidences = [conf]
            } else if state != currentState {
                let avgConf = currentConfidences.reduce(0, +) / Double(currentConfidences.count)
                segments.append(PhysioStateSegment(
                    start: currentSegmentStart,
                    end: tStartVal,
                    state: currentState!,
                    confidence: avgConf
                ))
                currentState = state
                currentSegmentStart = tStartVal
                currentConfidences = [conf]
            } else {
                currentConfidences.append(conf)
            }
        }
        if let cs = currentState {
            let avgConf = currentConfidences.reduce(0, +) / Double(currentConfidences.count)
            segments.append(PhysioStateSegment(start: currentSegmentStart, end: tMax, state: cs, confidence: avgConf))
        }
        return segments
    }

    public static func fitSmo2Kinetics(_ frame: PhysioFrame, startIdx: Int, endIdx: Int, column: String = "smo2") -> PhysioSmo2KineticsFit? {
        guard frame.col(column) != nil, frame.has("time") else { return nil }
        if endIdx <= startIdx || endIdx > frame.rowCount { return nil }
        let window = PhysioStepDetection.subsetFrame(frame, indices: Array(startIdx..<endIdx))
        if window.rowCount < 30 { return nil }
        let tRaw = window.colOrEmpty("time")
        let yRaw = window.colOrEmpty(column)
        let t0 = tRaw[0]
        let t = tRaw.map { $0 - t0 }
        var tt: [Double] = []
        var yy: [Double] = []
        for i in 0..<min(t.count, yRaw.count) {
            if !yRaw[i].isNaN && !t[i].isNaN {
                tt.append(t[i])
                yy.append(yRaw[i])
            }
        }
        if tt.count < 30 { return nil }
        let amplitudeGuess = yy[yy.count - 1] - yy[0]
        let y0 = yy[0]
        let yDelta = yy.map { $0 - y0 }
        guard let fit = PhysioMath.curveFitMonoExponential(tt, yDelta, amplitudeGuess: amplitudeGuess) else {
            return nil
        }
        let yPred = tt.map { PhysioMath.monoExponential($0, fit.a, fit.tau, fit.td) + y0 }
        var ssRes = 0.0
        let meanY = PhysioMath.npMean(yy)
        var ssTot = 0.0
        for i in 0..<yy.count {
            let d = yy[i] - yPred[i]
            ssRes += d * d
            let tDiff = yy[i] - meanY
            ssTot += tDiff * tDiff
        }
        let rSquared = ssTot > 0 ? 1.0 - ssRes / ssTot : 0.0
        return PhysioSmo2KineticsFit(
            amplitude: PhysioMath.pyRound(fit.a, 2),
            tau: PhysioMath.pyRound(fit.tau, 1),
            timeDelay: PhysioMath.pyRound(fit.td, 1),
            rSquared: PhysioMath.pyRound(rSquared, 3),
            baseline: PhysioMath.pyRound(y0, 1),
            steadyState: PhysioMath.pyRound(y0 + fit.a, 1)
        )
    }

    public static func getTauInterpretation(_ tau: Double) -> String {
        if tau < 15 { return "⚡ Bardzo szybka kinetyka - doskonały system tlenowy" }
        if tau < 25 { return "🟢 Szybka kinetyka - dobra wydolność tlenowa" }
        if tau < 40 { return "🟡 Umiarkowana kinetyka - przeciętna adaptacja" }
        if tau < 60 { return "🟠 Wolna kinetyka - ograniczona dostawa tlenu" }
        return "🔴 Bardzo wolna kinetyka - wymagana praca nad bazą tlenową"
    }

    public static func calculateO2Deficit(_ frame: PhysioFrame, intervalStart: Int, intervalEnd: Int, steadyStateSmo2: Double) -> Double? {
        guard let smo2 = frame.col("smo2") else { return nil }
        let start = max(0, intervalStart)
        let end = min(intervalEnd, min(smo2.count, frame.rowCount))
        if end <= start { return nil }
        var deficit = 0.0
        for i in start..<end {
            let v = smo2[i]
            let diff = steadyStateSmo2 - v
            if diff.isNaN { return Double.nan }
            if diff > 0 { deficit += diff }
        }
        return PhysioMath.pyRound(deficit, 1)
    }

    public static func detectSmo2Breakpoints(_ frame: PhysioFrame, windowSize: Int = 60, threshold: Double = 0.5) -> [Int] {
        guard let smo2 = frame.col("smo2") else { return [] }
        let smo2Smooth = PhysioMath.rollingMean(smo2, window: 10, minPeriods: 10)
        let derivative = PhysioMath.gradientUnit(smo2Smooth)
        var breakpoints: [Int] = []
        if derivative.count > windowSize * 2 {
            for i in windowSize..<(derivative.count - windowSize) {
                let before = PhysioMath.npMean(Array(derivative[(i - windowSize)..<i]))
                let after = PhysioMath.npMean(Array(derivative[i..<(i + windowSize)]))
                if abs(after - before) > threshold {
                    breakpoints.append(i)
                }
            }
        }
        if !breakpoints.isEmpty {
            var merged: [Int] = [breakpoints[0]]
            for bp in breakpoints.dropFirst() {
                if bp - merged[merged.count - 1] > 30 {
                    merged.append(bp)
                }
            }
            return merged
        }
        return []
    }
}
