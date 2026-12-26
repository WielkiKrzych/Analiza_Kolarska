import Foundation

// MARK: - SmO2 step detection (modules/calculations/metabolic.py) + Moxy pipeline (smo2_thresholds.py)

enum AKDSmO2Detection {

    struct StepSmo2Row {
        var stepNumber: Int
        var startTime: Double
        var endTime: Double
        var avgPower: Double
        var avgHR: Double?
        var avgSmo2: Double
        var slope: Double
        var isT1: Bool = false
        var isT2: Bool = false
    }

    // MARK: detect_smo2_from_steps

    static func detectSmo2FromSteps(
        df: AKDProcessed,
        stepRange: AKDStepTestRange?,
        smo2Column: String? = "smo2",
        powerColumn: String = "watts",
        hrColumn: String? = "hr",
        timeColumn: String = "time",
        smo2T1SlopeThreshold: Double = -0.01,
        smo2T2SlopeThreshold: Double = -0.02
    ) -> AKDStepSmO2Result {
        var result = AKDStepSmO2Result()
        result.notes.append("⚠️ SmO₂ = sygnał LOKALNY - potwierdzaj z VT z wentylacji")
        guard let sr = stepRange, sr.isValid, sr.steps.count >= 3 else {
            result.notes.append("Insufficient steps for SmO2 detection (need > 2)")
            return result
        }
        guard let smo2Col = smo2Column, df.has(smo2Col), let time = df.col(timeColumn), let smo2 = df.col(smo2Col) else {
            result.notes.append("Missing SmO2 column: \(smo2Column ?? "None")")
            return result
        }
        let power = df.col(powerColumn) ?? []
        let hasHR = hrColumn != nil && df.has(hrColumn!)
        let hr = hasHR ? (df.col(hrColumn!) ?? []) : []
        func val(_ arr: [Double], _ i: Int) -> Double { i < arr.count ? arr[i] : Double.nan }

        var allSteps: [StepSmo2Row] = []
        for step in sr.steps.dropFirst() {
            let rows = AKDThresholdSupport.rowsInRange(
                df, timeColumn: timeColumn, lower: step.startTime, upper: step.endTime, inclusiveUpper: false
            )
            if rows.count < 10 { continue }
            let tSlice = rows.map { val(time, $0) }
            let smo2Slice = rows.map { val(smo2, $0) }
            let slope = AKDVentilatory.calculateSlope(timeSeries: tSlice, valueSeries: smo2Slice).slope
            let avgPower = AKDMath.pyRound(AKDMath.meanValid(rows.map { val(power, $0) }), 0)
            let avgHR: Double? = hasHR
                ? AKDMath.pyRound(AKDMath.meanValid(rows.map { val(hr, $0) }), 0)
                : nil
            let avgSmo2 = AKDMath.pyRound(AKDMath.meanValid(smo2Slice), 1)
            allSteps.append(StepSmo2Row(
                stepNumber: step.stepNumber,
                startTime: AKDMath.minValid(tSlice),
                endTime: AKDMath.maxValid(tSlice),
                avgPower: avgPower,
                avgHR: avgHR,
                avgSmo2: avgSmo2,
                slope: AKDMath.pyRound(slope, 5)
            ))
        }

        if allSteps.count < 5 {
            result.notes.append("Too few steps for curvature-based detection (need >= 5)")
            return result
        }

        let powers = allSteps.map { $0.avgPower }
        let smo2s = allSteps.map { $0.avgSmo2 }
        let windowLength = min(5, allSteps.count % 2 == 1 ? allSteps.count : allSteps.count - 1)
        let smo2sSmooth: [Double]
        if windowLength >= 3 {
            smo2sSmooth = AKDMath.savgol5Poly2(smo2s)
        } else {
            smo2sSmooth = smo2s
        }
        let dSmo2 = AKDMath.gradient(smo2sSmooth, powers)
        let ddSmo2 = AKDMath.gradient(dSmo2, powers)

        struct Candidate {
            var idx: Int
            var curv: Double
            var power: Double
        }

        func sortedCandidates(_ list: [Candidate]) -> [Candidate] {
            return list.sorted { a, b in
                if a.curv != b.curv { return a.curv < b.curv }
                return a.idx < b.idx
            }
        }

        let curvatureThresholdLT1 = -0.0005
        let curvatureThresholdLT2 = -0.001
        var candidatesLT1: [Candidate] = []
        var candidatesLT2: [Candidate] = []
        var lt1Idx = -1
        var lt2Idx = -1

        if allSteps.count > 4 {
            for i in 2..<(allSteps.count - 2) {
                if ddSmo2[i] < ddSmo2[i - 1] && ddSmo2[i] < ddSmo2[i + 1] {
                    if ddSmo2[i] < curvatureThresholdLT1 && dSmo2[i] < -0.005 {
                        candidatesLT1.append(Candidate(idx: i, curv: ddSmo2[i], power: powers[i]))
                    }
                }
            }
        }
        let sortedLT1 = sortedCandidates(candidatesLT1)
        if let first = sortedLT1.first {
            lt1Idx = first.idx
            allSteps[lt1Idx].isT1 = true
            let lowerStepIdx = max(0, lt1Idx - 1)
            let lowerPower = allSteps[lowerStepIdx].avgPower
            let upperPower = allSteps[lt1Idx].avgPower
            let centralPower = lowerPower * 0.3 + upperPower * 0.7
            let curvatureStrength = abs(ddSmo2[lt1Idx])
            let slopeConfidence = min(0.3, curvatureStrength * 100.0)
            let rangeWidth = upperPower - lowerPower
            let stabilityConfidence = max(0.0, 0.2 - rangeWidth / 100.0)
            let totalConfidence = min(0.6, 0.1 + slopeConfidence + stabilityConfidence)

            let lowerHR = allSteps[lowerStepIdx].avgHR
            let upperHR = allSteps[lt1Idx].avgHR
            var centralHR: Double? = upperHR
            if let lh = lowerHR, let uh = upperHR, AKDThresholdSupport.truthy(lh), AKDThresholdSupport.truthy(uh) {
                centralHR = lh * 0.3 + uh * 0.7
            }
            let lowerSmo2 = allSteps[lowerStepIdx].avgSmo2
            let upperSmo2 = allSteps[lt1Idx].avgSmo2
            let centralSmo2 = lowerSmo2 * 0.3 + upperSmo2 * 0.7

            result.smo2_1_zone = AKDTransitionZone(
                rangeWatts: (lowerPower, upperPower),
                rangeHR: (lowerHR != nil && upperHR != nil) ? (lowerHR!, upperHR!) : nil,
                midpointVE: nil,
                rangeVE: nil,
                confidence: totalConfidence,
                stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.2 : 0.5,
                method: "smo2_curvature_v2",
                description: "SmO₂ LT1 zone Steps \(allSteps[lowerStepIdx].stepNumber)-\(allSteps[lt1Idx].stepNumber) (LOCAL, curvature-based)",
                variabilityWatts: rangeWidth
            )
            result.smo2_1_watts = AKDMath.pyRound(centralPower, 0)
            result.smo2_1_hr = centralHR.map { AKDMath.pyRound($0, 0) }
            result.smo2_1_step_number = allSteps[lt1Idx].stepNumber
            result.smo2_1_slope = dSmo2[lt1Idx]
            result.smo2_1_value = AKDMath.pyRound(centralSmo2, 1)
            result.notes.append(
                "LT1 (SmO2) zone: \(AKDMath.formatFixed(lowerPower, 0))–\(AKDMath.formatFixed(upperPower, 0)) W (central: \(AKDMath.formatFixed(centralPower, 0)) W, curvature: \(AKDMath.formatFixed(ddSmo2[lt1Idx], 6)), confidence: \(AKDMath.formatFixed(totalConfidence, 2)))"
            )
        }

        if lt1Idx != -1 && allSteps.count > 4 {
            let start = lt1Idx + 2
            let end = allSteps.count - 2
            if start < end {
                for i in start..<end {
                    if ddSmo2[i] < ddSmo2[i - 1] && ddSmo2[i] < ddSmo2[i + 1] {
                        if ddSmo2[i] < curvatureThresholdLT2 && dSmo2[i] < -0.01 {
                            if powers[i] > powers[lt1Idx] + 20 {
                                candidatesLT2.append(Candidate(idx: i, curv: ddSmo2[i], power: powers[i]))
                            }
                        }
                    }
                }
            }
            let sortedLT2 = sortedCandidates(candidatesLT2)
            if let first = sortedLT2.first {
                lt2Idx = first.idx
                allSteps[lt2Idx].isT2 = true
                let lowerStepIdx = max(0, lt2Idx - 1)
                let lowerPower = allSteps[lowerStepIdx].avgPower
                let upperPower = allSteps[lt2Idx].avgPower
                let centralPower = lowerPower * 0.3 + upperPower * 0.7
                let curvatureStrength = abs(ddSmo2[lt2Idx])
                let slopeConfidence = min(0.3, curvatureStrength * 100.0)
                let rangeWidth = upperPower - lowerPower
                let stabilityConfidence = max(0.0, 0.2 - rangeWidth / 100.0)
                let totalConfidence = min(0.6, 0.1 + slopeConfidence + stabilityConfidence)

                let lowerHR = allSteps[lowerStepIdx].avgHR
                let upperHR = allSteps[lt2Idx].avgHR
                var centralHR: Double? = upperHR
                if let lh = lowerHR, let uh = upperHR, AKDThresholdSupport.truthy(lh), AKDThresholdSupport.truthy(uh) {
                    centralHR = lh * 0.3 + uh * 0.7
                }
                let lowerSmo2 = allSteps[lowerStepIdx].avgSmo2
                let upperSmo2 = allSteps[lt2Idx].avgSmo2
                let centralSmo2 = lowerSmo2 * 0.3 + upperSmo2 * 0.7

                result.smo2_2_zone = AKDTransitionZone(
                    rangeWatts: (lowerPower, upperPower),
                    rangeHR: (lowerHR != nil && upperHR != nil) ? (lowerHR!, upperHR!) : nil,
                    midpointVE: nil,
                    rangeVE: nil,
                    confidence: totalConfidence,
                    stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.2 : 0.5,
                    method: "smo2_curvature_v2",
                    description: "SmO₂ LT2 zone Steps \(allSteps[lowerStepIdx].stepNumber)-\(allSteps[lt2Idx].stepNumber) (LOCAL, curvature-based)",
                    variabilityWatts: rangeWidth
                )
                result.smo2_2_watts = AKDMath.pyRound(centralPower, 0)
                result.smo2_2_hr = centralHR.map { AKDMath.pyRound($0, 0) }
                result.smo2_2_step_number = allSteps[lt2Idx].stepNumber
                result.smo2_2_slope = dSmo2[lt2Idx]
                result.smo2_2_value = AKDMath.pyRound(centralSmo2, 1)
                result.notes.append(
                    "LT2 (SmO2) zone: \(AKDMath.formatFixed(lowerPower, 0))–\(AKDMath.formatFixed(upperPower, 0)) W (central: \(AKDMath.formatFixed(centralPower, 0)) W, curvature: \(AKDMath.formatFixed(ddSmo2[lt2Idx], 6)), confidence: \(AKDMath.formatFixed(totalConfidence, 2)))"
                )
            }
        }
        return result
    }

    // MARK: Moxy ramp pipeline (smo2_advanced.py::detect_smo2_thresholds_moxy, Summary/PDF)

    struct MoxyStep {
        var step: Int
        var power: Double
        var smo2: Double
        var hr: Double?
        var sd: Double
        var cv: Double
        var oscAmp: Double
        var trend: Double
        var hrSlope: Double?
        var isLastStep: Bool
    }

    static func fastGradient(_ s: [Double], _ p: [Double]) -> [Double] {
        let n = min(s.count, p.count)
        var g = [Double](repeating: 0.0, count: n)
        if n <= 1 { return g }
        if n > 2 {
            for i in 1..<(n - 1) {
                let dp = p[i + 1] - p[i - 1]
                if dp != 0 {
                    g[i] = (s[i + 1] - s[i - 1]) / dp
                }
            }
        }
        g[0] = g[1]
        g[n - 1] = g[n - 2]
        return g
    }

    static func fastCurvature(_ s: [Double], _ p: [Double]) -> [Double] {
        let n = min(s.count, p.count)
        var c = [Double](repeating: 0.0, count: n)
        if n <= 1 { return c }
        let g = fastGradient(s, p)
        if n > 2 {
            for i in 1..<(n - 1) {
                let dp = p[i + 1] - p[i - 1]
                if dp != 0 {
                    c[i] = (g[i + 1] - g[i - 1]) / dp
                }
            }
        }
        c[0] = c[1]
        c[n - 1] = c[n - 2]
        return c
    }

    // MARK: Smoothing helpers (optional savgol/butterworth via Physiology)

    static func legacyMedianWindow(count: Int) -> Int {
        var window = min(45, max(30, count / 40))
        if window % 2 == 0 { window += 1 }
        return window
    }

    static func moxySampleRate(count: Int, time: [Double]?) -> Double {
        if let t = time {
            let tMin = AKDMath.minValid(t)
            let tMax = AKDMath.maxValid(t)
            if !tMin.isNaN && !tMax.isNaN && tMax > tMin {
                return Double(count) / (tMax - tMin)
            }
        }
        return 1.0
    }

    static func adaptiveMoxyWindow(count: Int, time: [Double]?) -> Int {
        let sampleRate = moxySampleRate(count: count, time: time)
        let scaled = 30.0 * sampleRate
        let target = scaled.isFinite ? Int(min(max(scaled, 0.0), 1_000_000.0)) : 45
        var window = min(45, max(5, target))
        if window % 2 == 0 { window += 1 }
        return window
    }

    static func smoothSmo2(
        _ smo2: [Double],
        count: Int? = nil,
        time: [Double]?,
        method: String
    ) -> [Double] {
        let n = count ?? smo2.count
        if method == "savgol" {
            let window = adaptiveMoxyWindow(count: n, time: time)
            let polyorder = min(3, window - 1)
            return PhysioMath.savgolFilter(smo2, windowLength: window, polyorder: polyorder)
        }
        if method == "butterworth" {
            let window = adaptiveMoxyWindow(count: n, time: time)
            let sampleRate = moxySampleRate(count: n, time: time)
            let cutoff = 0.2
            let nyquist = sampleRate / 2.0
            if cutoff < nyquist {
                let ba = PhysioMath.butter2Lowpass(wn: cutoff / nyquist)
                let padlen = min(3 * max(ba.b.count, ba.a.count), max(smo2.count - 1, 0))
                return PhysioMath.filtfilt(ba.b, ba.a, smo2, padlen: padlen)
            }
            return AKDMath.rollingMedian(smo2, window: window, minPeriods: 1, centered: true)
        }
        return AKDMath.rollingMedian(
            smo2, window: legacyMedianWindow(count: n), minPeriods: 1, centered: true
        )
    }

    static func detectSmo2ThresholdsMoxy(
        df: AKDProcessed,
        stepDurationSec: Int = 180,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        hrCol: String? = "hr",
        timeCol: String = "time",
        cpWatts: Int? = nil,
        hrMax: Int? = nil,
        vt1Watts: Double? = nil,
        rcpOnsetWatts: Double? = nil,
        rcpSteadyWatts: Double? = nil,
        attMm: Double? = nil,
        smoothingMethod: String = "median"
    ) -> AKDSmo2ThresholdResult {
        return detectSmo2ThresholdsMoxyCore(
            df: df, stepDurationSec: stepDurationSec, smo2Col: smo2Col,
            powerCol: powerCol, hrCol: hrCol, timeCol: timeCol,
            cpWatts: cpWatts, hrMax: hrMax, vt1Watts: vt1Watts,
            rcpOnsetWatts: rcpOnsetWatts, rcpSteadyWatts: rcpSteadyWatts,
            attMm: attMm, smoothingMethod: smoothingMethod, extended: false
        ).base
    }

    /// Full Moxy result including the validation branches omitted by the legacy
    /// Summary/PDF path: Exp-Dmax T2, 4-knot regression, ATT flags, baseline and
    /// 4-domain zones. T1/T2_onset detection is identical to the legacy method.
    static func detectSmo2ThresholdsMoxyExtended(
        df: AKDProcessed,
        stepDurationSec: Int = 180,
        smo2Col: String = "smo2",
        powerCol: String = "watts",
        hrCol: String? = "hr",
        timeCol: String = "time",
        cpWatts: Int? = nil,
        hrMax: Int? = nil,
        vt1Watts: Double? = nil,
        rcpOnsetWatts: Double? = nil,
        rcpSteadyWatts: Double? = nil,
        attMm: Double? = nil,
        smoothingMethod: String = "median"
    ) -> AKDMoxyThresholdResult {
        return detectSmo2ThresholdsMoxyCore(
            df: df, stepDurationSec: stepDurationSec, smo2Col: smo2Col,
            powerCol: powerCol, hrCol: hrCol, timeCol: timeCol,
            cpWatts: cpWatts, hrMax: hrMax, vt1Watts: vt1Watts,
            rcpOnsetWatts: rcpOnsetWatts, rcpSteadyWatts: rcpSteadyWatts,
            attMm: attMm, smoothingMethod: smoothingMethod, extended: true
        )
    }

    private static func detectSmo2ThresholdsMoxyCore(
        df: AKDProcessed,
        stepDurationSec: Int,
        smo2Col: String,
        powerCol: String,
        hrCol: String?,
        timeCol: String,
        cpWatts: Int?,
        hrMax: Int?,
        vt1Watts: Double?,
        rcpOnsetWatts: Double?,
        rcpSteadyWatts: Double?,
        attMm: Double?,
        smoothingMethod: String,
        extended: Bool
    ) -> AKDMoxyThresholdResult {
        var result = AKDSmo2ThresholdResult()
        var attFlagValue: Double? = nil
        var attWarning = false
        var attUnreliable = false
        var zones: [PhysioSmO2Zone] = []
        var smo2BaselineOut: Double? = nil
        var t2ExpDmaxWatts: Double? = nil
        var t2ExpDmaxSmo2: Double? = nil
        var segBP1Watts: Double? = nil
        var segBP2Watts: Double? = nil
        var vt1CorrelationWatts: Double? = nil
        var rcpOnsetCorrelationWatts: Double? = nil
        var rcpSteadyCorrelationWatts: Double? = nil

        func makeOutput() -> AKDMoxyThresholdResult {
            var out = AKDMoxyThresholdResult(base: result)
            out.attMm = attFlagValue
            out.attWarning = attWarning
            out.attUnreliable = attUnreliable
            out.zones = zones
            out.smo2Baseline = smo2BaselineOut
            out.t2ExpDmaxWatts = t2ExpDmaxWatts
            out.t2ExpDmaxSmO2 = t2ExpDmaxSmo2
            out.segBP1Watts = segBP1Watts
            out.segBP2Watts = segBP2Watts
            out.vt1CorrelationWatts = vt1CorrelationWatts
            out.rcpOnsetCorrelationWatts = rcpOnsetCorrelationWatts
            out.rcpSteadyCorrelationWatts = rcpSteadyCorrelationWatts
            out.smoothingMethod = smoothingMethod
            return out
        }

        if let att = attMm {
            attFlagValue = att
            if att > 15 {
                attUnreliable = true
                attWarning = true
                result.analysisNotes.append("CRITICAL: ATT=\(att)mm > 15mm - SmO2 readings UNRELIABLE")
            } else if att > 10 {
                attWarning = true
                result.analysisNotes.append("WARNING: ATT=\(att)mm > 10mm - reduced signal quality")
            }
        }
        guard df.has(smo2Col) else {
            result.analysisNotes.append("❌ Brak kolumny SmO2")
            return makeOutput()
        }
        guard df.has(powerCol) else {
            result.analysisNotes.append("❌ Brak kolumny mocy")
            return makeOutput()
        }
        guard let smo2Raw = df.col(smo2Col), let powerRaw = df.col(powerCol) else {
            result.analysisNotes.append("❌ Brak kolumny mocy")
            return makeOutput()
        }
        let n = df.n
        let hasHR = hrCol != nil && !hrCol!.isEmpty && df.has(hrCol!)
        let hrRaw = hasHR ? (df.col(hrCol!) ?? []) : []
        let timeRaw: [Double]? = df.has(timeCol) ? df.col(timeCol) : nil
        _ = hrMax
        _ = cpWatts
        _ = rcpSteadyWatts

        func at(_ arr: [Double], _ i: Int) -> Double {
            i >= 0 && i < arr.count ? arr[i] : Double.nan
        }

        // 1. Preprocessing: centered rolling median, window min(45, max(30, len // 40))
        // (modules/calculations/smo2_advanced.py::detect_smo2_thresholds_moxy),
        // or optional savgol/butterworth smoothing via Physiology helpers.
        let smo2Smooth = smoothSmo2(smo2Raw, count: n, time: timeRaw, method: smoothingMethod)
        let maxPower = AKDMath.maxValid((0..<n).map { at(powerRaw, $0) })

        // Group all rows by step (floor(time / step_duration_sec)); no 60 s exclusion
        // and no ΔSmO2 baseline correction in the Summary/PDF algorithm.
        var stepsOfRow = [Int](repeating: 0, count: n)
        if let t = timeRaw {
            for k in 0..<n {
                let v = at(t, k)
                stepsOfRow[k] = v.isFinite ? Int(floor(v / Double(stepDurationSec))) : 0
            }
        } else {
            for k in 0..<n {
                stepsOfRow[k] = k / max(1, stepDurationSec)
            }
        }
        var uniqueSteps: [Int] = []
        var stepCounts: [Int: Int] = [:]
        for s in stepsOfRow {
            if stepCounts[s] == nil {
                uniqueSteps.append(s)
                stepCounts[s] = 1
            } else {
                stepCounts[s]! += 1
            }
        }
        uniqueSteps.sort()
        let lastStep: Int? = uniqueSteps.count > 1 ? uniqueSteps.last : nil
        let validSteps = uniqueSteps.filter { (stepCounts[$0] ?? 0) >= 30 }
        if validSteps.isEmpty {
            result.analysisNotes.append("⚠️ Za mało danych w stopniach")
            return makeOutput()
        }

        func aggregateStep(_ stepNum: Int) -> MoxyStep {
            var rowIdx: [Int] = []
            for k in 0..<n where stepsOfRow[k] == stepNum { rowIdx.append(k) }
            let last90 = rowIdx.count >= 90 ? Array(rowIdx.suffix(90)) : rowIdx
            let last60 = rowIdx.count >= 60 ? Array(rowIdx.suffix(60)) : rowIdx

            let avgPower = AKDMath.meanValid(last60.map { at(powerRaw, $0) })
            let avgSmo2 = AKDMath.meanValid(last60.map { at(smo2Smooth, $0) })
            let avgHR: Double? = hasHR ? AKDMath.meanValid(last60.map { at(hrRaw, $0) }) : nil
            let sdSmo2 = AKDMath.stdValid(last90.map { at(smo2Smooth, $0) }, ddof: 1)
            let cv = avgSmo2 > 0 ? (sdSmo2 / avgSmo2 * 100.0) : 0.0
            let oscAmp = AKDMath.maxValid(last60.map { at(smo2Smooth, $0) })
                - AKDMath.minValid(last60.map { at(smo2Smooth, $0) })

            var trend = 0.0
            if last90.count >= 60, let t = timeRaw {
                let tFirst = at(t, last90[0])
                let tLast = at(t, last90[last90.count - 1])
                let timeRange = tLast - tFirst
                if timeRange > 0 {
                    let change = at(smo2Smooth, last90[last90.count - 1]) - at(smo2Smooth, last90[0])
                    trend = change / (timeRange / 60.0)
                }
            }
            var hrSlope: Double? = nil
            if hasHR && last90.count >= 30 {
                let hrVals = last90.map { at(hrRaw, $0) }
                if hrVals.count > 2 {
                    let xs = (0..<hrVals.count).map { Double($0) }
                    if hrVals.contains(where: { !$0.isFinite }) {
                        hrSlope = Double.nan
                    } else if let fit = AKDMath.polyfit1(xs, hrVals) {
                        hrSlope = fit.slope
                    } else {
                        hrSlope = Double.nan
                    }
                }
            }
            return MoxyStep(
                step: stepNum,
                power: avgPower,
                smo2: avgSmo2,
                hr: avgHR,
                sd: sdSmo2,
                cv: cv,
                oscAmp: oscAmp,
                trend: trend,
                hrSlope: hrSlope,
                isLastStep: stepNum == lastStep
            )
        }

        let stepRows = validSteps.map { aggregateStep($0) }
        if stepRows.count < 4 {
            result.analysisNotes.append("⚠️ Za mało stopni (\(stepRows.count))")
            return makeOutput()
        }

        let smo2Vals = stepRows.map { $0.smo2 }
        let powerVals = stepRows.map { $0.power }
        let gradient = fastGradient(smo2Vals, powerVals)
        let curvature = fastCurvature(smo2Vals, powerVals)

        // 4. SmO2_T1 detection (LT1 analog)
        var t1Idx: Int? = nil
        var t1IsSystemic = false
        var t1Confidence = 0
        let vt1Truthy = AKDThresholdSupport.truthy(vt1Watts)
        let t1PowerMin = vt1Truthy ? vt1Watts! * 0.85 : 0.0
        let t1PowerMax = vt1Truthy ? vt1Watts! * 1.15 : maxPower

        if stepRows.count > 2 {
            for i in 1..<(stepRows.count - 1) {
                let row = stepRows[i]
                let nextRow = stepRows[i + 1]
                if row.isLastStep || nextRow.isLastStep { continue }
                if row.cv > 6.0 {
                    result.analysisNotes.append(
                        "❌ Step \(row.step) rejected: CV=\(AKDMath.formatFixed(row.cv, 1))% > 6%"
                    )
                    continue
                }
                if vt1Truthy && !(row.power >= t1PowerMin && row.power <= t1PowerMax) { continue }
                let trendOK = row.trend < -0.4 && nextRow.trend < -0.4
                let cvOK = row.cv < 4.0
                var hrLinear = true
                if let hs = row.hrSlope {
                    hrLinear = hs > 0
                }
                if trendOK && cvOK && hrLinear {
                    t1Idx = i
                    if vt1Truthy, let vt1 = vt1Watts {
                        let pctDiff = abs(row.power - vt1) / vt1 * 100.0
                        if pctDiff <= 10 {
                            t1IsSystemic = true
                            t1Confidence += 30
                            result.analysisNotes.append("✓ T1 zgodny z VT1 ±\(AKDMath.formatFixed(pctDiff, 0))%")
                        } else if pctDiff <= 15 {
                            t1Confidence += 15
                            result.analysisNotes.append("⚠️ T1 w zakresie VT1 ±\(AKDMath.formatFixed(pctDiff, 0))%")
                        }
                    } else {
                        t1Confidence += 20
                    }
                    if row.cv < 2.0 { t1Confidence += 10 }
                    if abs(row.trend) > 0.6 { t1Confidence += 10 }
                    break
                }
            }
        }

        if t1Idx == nil {
            result.analysisNotes.append("⚠️ T1 nie wykryto")
        } else if let idx = t1Idx {
            let row = stepRows[idx]
            result.t1Watts = Double(AKDMath.pyInt(row.power))
            result.t1Smo2 = AKDMath.pyRound(row.smo2, 1)
            if let h = row.hr, !h.isNaN {
                result.t1HR = Double(AKDMath.pyInt(h))
            } else {
                result.t1HR = nil
            }
            result.t1Gradient = AKDMath.pyRound(gradient[idx], 4)
            result.t1Trend = AKDMath.pyRound(row.trend, 2)
            result.t1SD = AKDMath.pyRound(row.sd, 2)
            result.t1Step = row.step
            let flag = t1IsSystemic ? "🟢 Systemic" : "🟡 Local"
            result.analysisNotes.append(
                "SmO₂ T1: \(AKDMath.pyInt(row.power))W @ \(AKDMath.formatFixed(result.t1Smo2 ?? row.smo2, 1))% (slope=\(AKDMath.formatFixed(result.t1Trend ?? row.trend, 2))%/min, CV=\(AKDMath.formatFixed(row.cv, 1))%) [\(flag)]"
            )
        }

        // 5. SmO2_T2_onset detection (RCP analog)
        var t2OnsetIdx: Int? = nil
        var t2OnsetIsSystemic = false
        var t2Confidence = 0
        let minT2Power: Double
        if AKDThresholdSupport.truthy(result.t1Watts) {
            minT2Power = result.t1Watts! * 1.20
        } else if vt1Truthy {
            minT2Power = vt1Watts! * 1.20
        } else {
            minT2Power = 0.0
        }
        let rcpTruthy = AKDThresholdSupport.truthy(rcpOnsetWatts)
        let t2PowerMin = rcpTruthy ? rcpOnsetWatts! * 0.85 : minT2Power
        let t2PowerMax = rcpTruthy ? rcpOnsetWatts! * 1.15 : maxPower
        let searchStart = t1Idx != nil ? t1Idx! + 1 : 2
        let t1Osc: Double
        if let idx = t1Idx {
            t1Osc = stepRows[idx].oscAmp
        } else {
            t1Osc = AKDMath.medianValid(stepRows.map { $0.oscAmp })
        }
        var validRows: [Int] = []
        if searchStart < stepRows.count {
            for i in searchStart..<stepRows.count {
                let row = stepRows[i]
                if row.isLastStep { continue }
                if row.power < minT2Power { continue }
                if rcpTruthy && !(row.power >= t2PowerMin && row.power <= t2PowerMax) { continue }
                if row.cv > 6.0 {
                    result.analysisNotes.append(
                        "❌ Step \(row.step) rejected: CV=\(AKDMath.formatFixed(row.cv, 1))% > 6%"
                    )
                    continue
                }
                validRows.append(i)
            }
        }
        if !validRows.isEmpty {
            var bestIdx = validRows[0]
            var bestAbs = abs(curvature[bestIdx])
            for i in validRows.dropFirst() {
                let a = abs(curvature[i])
                if a > bestAbs {
                    bestAbs = a
                    bestIdx = i
                }
            }
            let bestRow = stepRows[bestIdx]
            let trendSevere = bestRow.trend < -1.5
            let oscIncreasing = bestRow.oscAmp > t1Osc * 1.3
            if trendSevere || abs(curvature[bestIdx]) > 0.0003 {
                t2OnsetIdx = bestIdx
                if trendSevere { t2Confidence += 20 }
                if oscIncreasing { t2Confidence += 15 }
                if abs(curvature[bestIdx]) > 0.0005 {
                    t2Confidence += 15
                } else if abs(curvature[bestIdx]) > 0.0003 {
                    t2Confidence += 10
                }
                if rcpTruthy, let rcp = rcpOnsetWatts {
                    let pctDiff = abs(bestRow.power - rcp) / rcp * 100.0
                    if pctDiff <= 10 {
                        t2OnsetIsSystemic = true
                        t2Confidence += 30
                        result.analysisNotes.append("✓ T2_onset zgodny z VT2/RCP ±\(AKDMath.formatFixed(pctDiff, 0))%")
                    } else if pctDiff <= 15 {
                        t2Confidence += 15
                        result.analysisNotes.append("⚠️ T2_onset w zakresie VT2/RCP ±\(AKDMath.formatFixed(pctDiff, 0))%")
                    } else {
                        result.analysisNotes.append(
                            "❌ T2_onset poza VT2/RCP ±15%: Local Perfusion Limitation"
                        )
                    }
                } else {
                    t2Confidence += 20
                }
            }
        }
        if t2OnsetIdx == nil {
            result.analysisNotes.append("⚠️ T2_onset nie wykryto")
        } else if let idx = t2OnsetIdx {
            let row = stepRows[idx]
            result.t2OnsetWatts = Double(AKDMath.pyInt(row.power))
            result.t2OnsetSmo2 = AKDMath.pyRound(row.smo2, 1)
            if let h = row.hr, !h.isNaN {
                result.t2OnsetHR = Double(AKDMath.pyInt(h))
            } else {
                result.t2OnsetHR = nil
            }
            result.t2OnsetGradient = AKDMath.pyRound(gradient[idx], 4)
            result.t2OnsetCurvature = AKDMath.pyRound(curvature[idx], 5)
            result.t2OnsetSD = AKDMath.pyRound(row.sd, 2)
            result.t2OnsetStep = row.step
            result.t2Watts = result.t2OnsetWatts
            result.t2HR = result.t2OnsetHR
            result.t2Smo2 = result.t2OnsetSmo2
            let flag = t2OnsetIsSystemic ? "🟢 Systemic" : "🟡 Local"
            result.analysisNotes.append(
                "SmO₂ T2_onset: \(AKDMath.pyInt(row.power))W @ \(AKDMath.formatFixed(result.t2OnsetSmo2 ?? row.smo2, 1))% (slope=\(AKDMath.formatFixed(row.trend, 1))%/min, curv=\(AKDMath.formatFixed(curvature[idx], 5))) [\(flag)]"
            )
        }

        if extended {
            // BP2 inflection type (Feldmann 2022)
            if let t2Step = result.t2OnsetStep {
                let postRows = stepRows.filter { $0.step > t2Step }
                if !postRows.isEmpty, let t2Row = stepRows.first(where: { $0.step == t2Step }) {
                    let postMean = AKDMath.meanValid(postRows.map { $0.smo2 })
                    let t2Smo2 = t2Row.smo2
                    let inflection: String
                    if postMean > t2Smo2 + 1.0 {
                        inflection = "positive"
                    } else if postMean < t2Smo2 - 1.0 {
                        inflection = "negative"
                    } else {
                        inflection = "neutral"
                    }
                    result.t2InflectionType = inflection
                    result.analysisNotes.append(
                        "ℹ BP2 inflection: \(inflection) (T2=\(AKDMath.formatFixed(t2Smo2, 1))% → post=\(AKDMath.formatFixed(postMean, 1))%)"
                    )
                }
            }

            func padded(_ values: [Double]) -> [Double] {
                if values.count == n { return values }
                if values.count > n { return Array(values.prefix(n)) }
                return values + Array(repeating: Double.nan, count: n - values.count)
            }
            let timeVals: [Double]
            if let t = timeRaw {
                timeVals = padded(t)
            } else {
                timeVals = (0..<n).map { Double($0) }
            }
            let powerValsPadded = padded(powerRaw)
            let smoothPadded = padded(smo2Smooth)

            // ΔSmO2 baseline (first step window, falling back to the first 10 samples).
            var baselineCount = 0
            var baselineVals: [Double] = []
            for k in 0..<n where timeVals[k] <= Double(stepDurationSec) {
                baselineCount += 1
                baselineVals.append(smoothPadded[k])
            }
            let smo2Baseline: Double
            if baselineCount > 5 {
                smo2Baseline = AKDMath.meanValid(baselineVals)
            } else {
                smo2Baseline = AKDMath.meanValid(Array(smoothPadded.prefix(min(10, smoothPadded.count))))
            }
            smo2BaselineOut = smo2Baseline

            let smoothedCol = "smo2_smooth"
            var workColumns: [String: [Double]] = [
                "time": timeVals,
                powerCol: powerValsPadded,
                smoothedCol: smoothPadded
            ]
            if hasHR, let hrName = hrCol {
                workColumns[hrName] = padded(hrRaw)
            }
            let workFrame = PhysioFrame(columns: workColumns, rowCount: n)

            // Exp-Dmax T2 (Sendra-Pérez 2024) via Physiology implementation.
            let expMinPower: Double
            if let t1 = result.t1Watts, AKDThresholdSupport.truthy(t1) {
                expMinPower = max(t1 * 1.2, 100)
            } else {
                expMinPower = 100
            }
            let expResult = PhysioSmO2Breakpoints.detectExpDmax(
                workFrame, smo2Col: smoothedCol, powerCol: powerCol,
                minPower: expMinPower, baseline: smo2Baseline
            )
            if expResult.isValid, let bp = expResult.breakpointPower {
                t2ExpDmaxWatts = bp
                t2ExpDmaxSmo2 = expResult.breakpointSmO2
                result.analysisNotes.append(String(
                    format: "ℹ Exp-Dmax T2: %.0fW (confidence=%.2f)",
                    bp, expResult.confidence
                ))
            }

            // 4-Knot segmented regression cross-validation (Feldmann 2022).
            let segResult = PhysioSmO2Breakpoints.detectSmo2Breakpoints(
                workFrame, smo2Col: smoothedCol, powerCol: powerCol, method: "3-segment"
            )
            if segResult.isValid {
                segBP1Watts = segResult.bp1Power
                segBP2Watts = segResult.bp2Power
                let r2 = segResult.rSquared ?? 0
                if let b1 = segBP1Watts {
                    result.analysisNotes.append(String(
                        format: "ℹ 4-Knot BP1: %.0fW (R²=%.3f)", b1, r2
                    ))
                }
                if let b2 = segBP2Watts {
                    result.analysisNotes.append(String(
                        format: "ℹ 4-Knot BP2: %.0fW (R²=%.3f)", b2, r2
                    ))
                }
            }
        }

        result.analysisNotes.append(
            "ℹ️ T2_steady N/A w teście rampowym (brak plateau do detekcji MLSS_local)"
        )

        // 7. Hierarchy validation + confidence score
        if AKDThresholdSupport.truthy(result.t1Watts),
           AKDThresholdSupport.truthy(result.t2OnsetWatts),
           let t1 = result.t1Watts, let t2 = result.t2OnsetWatts, t1 >= t2 {
            result.analysisNotes.append("⚠️ Hierarchy violated: T1 >= T2_onset")
            result.t1Watts = nil
            t1Confidence = 0
        }

        if extended {
            if let vt1 = vt1Watts, AKDThresholdSupport.truthy(vt1), let t1 = result.t1Watts {
                vt1CorrelationWatts = abs(t1 - vt1)
            }
            if let rcp = rcpOnsetWatts, AKDThresholdSupport.truthy(rcp), let t2 = result.t2OnsetWatts {
                rcpOnsetCorrelationWatts = abs(t2 - rcp)
            }
            if let expW = t2ExpDmaxWatts, let t2 = result.t2OnsetWatts {
                let divergence = abs(expW - t2) / max(t2, 1) * 100.0
                if divergence <= 10 {
                    t2Confidence += 15
                    result.analysisNotes.append(String(
                        format: "✅ Exp-Dmax agrees with step T2 (Δ%.1f%%)", divergence
                    ))
                } else if divergence <= 20 {
                    result.analysisNotes.append(String(
                        format: "ℹ Exp-Dmax vs step T2: Δ%.1f%%", divergence
                    ))
                } else {
                    result.analysisNotes.append(String(
                        format: "⚠ Exp-Dmax vs step T2 divergent (Δ%.1f%%)", divergence
                    ))
                }
            }
            if let b1 = segBP1Watts, let t1 = result.t1Watts {
                let divergence = abs(b1 - t1) / max(t1, 1) * 100.0
                if divergence <= 15 {
                    t1Confidence += 10
                    result.analysisNotes.append(String(
                        format: "✅ 4-Knot BP1 agrees with step T1 (Δ%.1f%%)", divergence
                    ))
                } else {
                    result.analysisNotes.append(String(
                        format: "ℹ 4-Knot BP1 vs step T1: Δ%.1f%%", divergence
                    ))
                }
            }
            if let b2 = segBP2Watts, let t2 = result.t2OnsetWatts {
                let divergence = abs(b2 - t2) / max(t2, 1) * 100.0
                if divergence <= 15 {
                    t2Confidence += 10
                    result.analysisNotes.append(String(
                        format: "✅ 4-Knot BP2 agrees with step T2 (Δ%.1f%%)", divergence
                    ))
                } else {
                    result.analysisNotes.append(String(
                        format: "ℹ 4-Knot BP2 vs step T2: Δ%.1f%%", divergence
                    ))
                }
            }
        }

        var totalConfidence = t1Confidence + t2Confidence
        if AKDThresholdSupport.truthy(result.t1Watts),
           AKDThresholdSupport.truthy(result.t2OnsetWatts) {
            totalConfidence += 20
        }
        totalConfidence = min(100, totalConfidence)

        let systemicCount = (t1IsSystemic ? 1 : 0) + (t2OnsetIsSystemic ? 1 : 0)
        if systemicCount >= 2 {
            result.physiologicalAgreement = "high"
            result.analysisNotes.append("🟢 High systemic agreement (confidence: \(totalConfidence)%)")
        } else if systemicCount == 1 {
            result.physiologicalAgreement = "moderate"
            result.analysisNotes.append("🟡 Moderate agreement (confidence: \(totalConfidence)%)")
        } else {
            result.physiologicalAgreement = "low"
            result.analysisNotes.append("🔴 Low agreement - Local Perfusion Limitation (confidence: \(totalConfidence)%)")
        }

        // 8. Build 4-domain zones
        if extended {
            let maxPowerInt = AKDMath.pyInt(maxPower)
            var builtZones: [PhysioSmO2Zone] = []
            if let t1 = result.t1Watts, AKDThresholdSupport.truthy(t1) {
                builtZones.append(PhysioSmO2Zone(
                    zone: 1, name: "Stable Aerobic",
                    powerMin: 0, powerMax: t1,
                    description: "<T1 - stable O₂ extraction",
                    training: "Endurance / Recovery"
                ))
            }
            if let t1 = result.t1Watts, AKDThresholdSupport.truthy(t1),
               let t2 = result.t2OnsetWatts, AKDThresholdSupport.truthy(t2) {
                builtZones.append(PhysioSmO2Zone(
                    zone: 2, name: "Progressive Extraction",
                    powerMin: t1, powerMax: t2,
                    description: "T1→T2 - progressive O₂ extraction",
                    training: "Tempo / Threshold"
                ))
            }
            if let t2 = result.t2OnsetWatts, AKDThresholdSupport.truthy(t2) {
                builtZones.append(PhysioSmO2Zone(
                    zone: 3, name: "Non-Steady Severe",
                    powerMin: t2, powerMax: Double(maxPowerInt),
                    description: "T2→end - compensatory desaturation",
                    training: "VO₂max intervals"
                ))
            }
            builtZones.append(PhysioSmO2Zone(
                zone: 4, name: "Ischemic Collapse",
                powerMin: Double(maxPowerInt), powerMax: Double(maxPowerInt),
                description: "Post-failure artefact",
                training: "N/A"
            ))
            zones = builtZones
        }

        result.analysisNotes.append(
            "Ramp Test Pipeline: T1+T2_onset only, no T2_steady. Confidence: \(totalConfidence)%."
        )
        return makeOutput()
    }
}
