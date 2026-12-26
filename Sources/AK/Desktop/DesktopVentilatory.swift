import Foundation

// MARK: - Slope helper (modules/calculations/ventilatory.py::calculate_slope)

enum AKDVentilatory {

    static func calculateSlope(timeSeries: [Double], valueSeries: [Double]) -> (slope: Double, intercept: Double, stderr: Double) {
        let count = min(timeSeries.count, valueSeries.count)
        if count < 2 { return (0.0, 0.0, 0.0) }
        var xs: [Double] = []
        var ys: [Double] = []
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        for i in 0..<count {
            let t = timeSeries[i]
            let v = valueSeries[i]
            if !t.isNaN && !v.isNaN {
                xs.append(t)
                ys.append(v)
            }
        }
        if xs.count < 2 { return (0.0, 0.0, 0.0) }
        guard let reg = AKDMath.linregress(xs, ys) else { return (0.0, 0.0, 0.0) }
        return (reg.slope, reg.intercept, reg.stderr)
    }

    // MARK: detect_vt_from_steps

    struct VTStage {
        var rows: [Int]
        var avgPower: Double
        var avgHR: Double?
        var avgVE: Double
        var avgBR: Double?
        var stepNumber: Int
        var startTime: Double
        var endTime: Double
        var veSlope: Double
    }

    static func detectVtFromSteps(
        df: AKDProcessed,
        stepRange: AKDStepTestRange?,
        veColumn: String? = "tymeventilation",
        powerColumn: String = "watts",
        hrColumn: String? = "hr",
        timeColumn: String = "time",
        vt1SlopeThreshold: Double = 0.05,
        vt2SlopeThreshold: Double = 0.05
    ) -> AKDStepVTResult {
        var result = AKDStepVTResult()
        guard let sr = stepRange, sr.isValid, sr.steps.count >= 2 else {
            result.notes.append("Insufficient steps for VT detection")
            return result
        }
        guard let veCol = veColumn, df.has(veCol), let time = df.col(timeColumn) else {
            result.notes.append("Missing VE column: \(veColumn ?? "nil")")
            return result
        }
        let hasHR = hrColumn != nil && df.has(hrColumn!)
        let ve = df.col(veCol) ?? []
        let power = df.col(powerColumn) ?? []
        let hrArr: [Double] = hasHR ? (df.col(hrColumn!) ?? []) : []
        let brColumn: String? = ["tymebreathrate", "br", "rr", "breath_rate"].first { df.has($0) }
        let brArr: [Double] = brColumn != nil ? (df.col(brColumn!) ?? []) : []

        func value(_ arr: [Double], _ i: Int) -> Double { i < arr.count ? arr[i] : Double.nan }

        var stages: [VTStage] = []
        for step in sr.steps.dropFirst() {
            let rows = AKDThresholdSupport.rowsInRange(
                df, timeColumn: timeColumn, lower: step.startTime, upper: step.endTime, inclusiveUpper: false
            )
            if rows.count < 10 { continue }
            let tVals = rows.map { value(time, $0) }
            let veVals = rows.map { value(ve, $0) }
            let slope = calculateSlope(timeSeries: tVals, valueSeries: veVals).slope
            let avgPower = AKDMath.meanValid(rows.map { value(power, $0) })
            let avgHR: Double? = hasHR ? AKDMath.meanValid(rows.map { value(hrArr, $0) }) : nil
            let avgVE = AKDMath.meanValid(veVals)
            let avgBR: Double? = brColumn != nil
                ? AKDMath.meanValid(rows.map { value(brArr, $0) })
                : nil
            let times = rows.map { value(time, $0) }
            stages.append(VTStage(
                rows: rows,
                avgPower: avgPower,
                avgHR: avgHR,
                avgVE: avgVE,
                avgBR: avgBR,
                stepNumber: step.stepNumber,
                startTime: AKDMath.minValid(times),
                endTime: AKDMath.maxValid(times),
                veSlope: slope
            ))
        }
        if stages.isEmpty {
            result.notes.append("No valid stages generated for analysis")
            return result
        }

        struct SearchHit {
            var nextStart: Int
            var slope: Double
            var stageIndex: Int
            var windowStart: Int
        }

        func search(startIdx: Int, threshold: Double) -> SearchHit? {
            let n = stages.count
            if startIdx >= n { return nil }
            for i in startIdx..<n {
                let maxW = min(6, n - i)
                for w in 1...maxW {
                    var combined: [Int] = []
                    for s in stages[i..<(i + w)] { combined.append(contentsOf: s.rows) }
                    if combined.count < 5 { continue }
                    let tVals = combined.map { value(time, $0) }
                    let veVals = combined.map { value(ve, $0) }
                    let slope = calculateSlope(timeSeries: tVals, valueSeries: veVals).slope
                    if slope > threshold {
                        return SearchHit(nextStart: i + w, slope: slope, stageIndex: i + w - 1, windowStart: i)
                    }
                }
            }
            return nil
        }

        let spikeHit = search(startIdx: 0, threshold: 0.10)
        let vt1Start = (spikeHit != nil) ? spikeHit!.nextStart : 0
        if let hit = spikeHit {
            let sStage = stages[hit.stageIndex]
            result.notes.append(
                "Skipped spike > 0.1 at Step \(sStage.stepNumber) (Slope: \(AKDMath.formatFixed(hit.slope, 4)))"
            )
        }

        // VT1: Python uses module constant VT1_SLOPE_THRESHOLD (0.05); the parameter is ignored.
        let v1Hit = search(startIdx: vt1Start, threshold: 0.05)
        if let v1 = v1Hit {
            let v1Stage = stages[v1.stageIndex]
            let v1StartIdx = v1.windowStart
            let lowerStepIdx = max(0, v1StartIdx - 1)
            let lowerPower = lowerStepIdx < stages.count ? stages[lowerStepIdx].avgPower : v1Stage.avgPower
            let upperPower = v1Stage.avgPower
            let centralPower = lowerPower * 0.3 + upperPower * 0.7

            let slopeConfidence = min(0.4, v1.slope * 4.0)
            let rangeWidth = upperPower - lowerPower
            let stabilityConfidence = max(0.0, 0.4 - rangeWidth / 100.0)

            var variancePenalty = 0.0
            let stepVEValues = stages[v1StartIdx..<v1.nextStart].map { $0.avgVE }
            if stepVEValues.count > 1 {
                let veVariance = AKDMath.numpyVar(stepVEValues)
                variancePenalty = min(0.5, veVariance / 20.0)
            }
            let totalConfidence = min(0.95, 0.2 + slopeConfidence + stabilityConfidence - variancePenalty)

            let lowerHR: Double? = AKDThresholdSupport.truthy(stages[lowerStepIdx].avgHR) ? stages[lowerStepIdx].avgHR : nil
            let upperHR: Double? = AKDThresholdSupport.truthy(v1Stage.avgHR) ? v1Stage.avgHR : nil
            var centralHR: Double? = v1Stage.avgHR
            if let lh = lowerHR, let uh = upperHR {
                centralHR = lh * 0.3 + uh * 0.7
            }
            let lowerVE = stages[lowerStepIdx].avgVE
            let upperVE = v1Stage.avgVE
            let centralVE = lowerVE * 0.3 + upperVE * 0.7
            let rangeHR: (Double, Double)? = (lowerHR != nil && upperHR != nil) ? (lowerHR!, upperHR!) : nil

            result.vt1Zone = AKDTransitionZone(
                rangeWatts: (lowerPower, upperPower),
                rangeHR: rangeHR,
                midpointVE: centralVE,
                rangeVE: [lowerVE, upperVE],
                confidence: totalConfidence,
                stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.4 : 0.5,
                method: "step_ve_slope_range",
                description: "VT1 zone spanning Steps \(stages[lowerStepIdx].stepNumber)-\(v1Stage.stepNumber)",
                variabilityWatts: rangeWidth
            )
            result.vt1Watts = AKDMath.pyRound(centralPower, 0)
            result.vt1HR = centralHR.map { AKDMath.pyRound($0, 0) }
            result.vt1VE = AKDMath.pyRound(v1Stage.avgVE, 1)
            result.vt1BR = v1Stage.avgBR.map { AKDMath.pyRound($0, 0) }
            result.vt1VESlope = AKDMath.pyRound(v1.slope, 4)
            result.vt1StepNumber = v1Stage.stepNumber
            result.notes.append(
                "VT1 zone: \(AKDMath.formatFixed(lowerPower, 0))–\(AKDMath.formatFixed(upperPower, 0)) W (central: \(AKDMath.formatFixed(centralPower, 0)) W, confidence: \(AKDMath.formatFixed(totalConfidence, 2)))"
            )
        }

        // VT2 (uses the passed vt2_slope_threshold parameter)
        let v2Start = (v1Hit != nil) ? v1Hit!.nextStart : vt1Start
        let v2Hit = search(startIdx: v2Start, threshold: vt2SlopeThreshold)
        if let v2 = v2Hit {
            let v2Stage = stages[v2.stageIndex]
            let v2StartIdx = v2.windowStart
            var allowed = true
            if v1Hit != nil, let vt1W = result.vt1Watts {
                allowed = v2Stage.avgPower > vt1W
            }
            if allowed {
                let lowerStepIdx = max(0, v2StartIdx - 1)
                let lowerPower = lowerStepIdx < stages.count ? stages[lowerStepIdx].avgPower : v2Stage.avgPower
                let upperPower = v2Stage.avgPower
                let centralPower = lowerPower * 0.3 + upperPower * 0.7

                let slopeConfidence = min(0.4, v2.slope * 4.0)
                let rangeWidth = upperPower - lowerPower
                let stabilityConfidence = max(0.0, 0.4 - rangeWidth / 100.0)
                let totalConfidence = min(0.95, 0.2 + slopeConfidence + stabilityConfidence)

                let lowerHR: Double? = AKDThresholdSupport.truthy(stages[lowerStepIdx].avgHR) ? stages[lowerStepIdx].avgHR : nil
                let upperHR: Double? = AKDThresholdSupport.truthy(v2Stage.avgHR) ? v2Stage.avgHR : nil
                var centralHR: Double? = v2Stage.avgHR
                if let lh = lowerHR, let uh = upperHR {
                    centralHR = lh * 0.3 + uh * 0.7
                }
                let lowerVE = stages[lowerStepIdx].avgVE
                let upperVE = v2Stage.avgVE
                let centralVE = lowerVE * 0.3 + upperVE * 0.7
                let rangeHR: (Double, Double)? = (lowerHR != nil && upperHR != nil) ? (lowerHR!, upperHR!) : nil

                result.vt2Zone = AKDTransitionZone(
                    rangeWatts: (lowerPower, upperPower),
                    rangeHR: rangeHR,
                    midpointVE: centralVE,
                    rangeVE: [lowerVE, upperVE],
                    confidence: totalConfidence,
                    stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.4 : 0.5,
                    method: "step_ve_slope_range",
                    description: "VT2 zone spanning Steps \(stages[lowerStepIdx].stepNumber)-\(v2Stage.stepNumber)",
                    variabilityWatts: rangeWidth
                )
                result.vt2Watts = AKDMath.pyRound(centralPower, 0)
                result.vt2HR = centralHR.map { AKDMath.pyRound($0, 0) }
                result.vt2VE = AKDMath.pyRound(v2Stage.avgVE, 1)
                result.vt2BR = v2Stage.avgBR.map { AKDMath.pyRound($0, 0) }
                result.vt2VESlope = AKDMath.pyRound(v2.slope, 4)
                result.vt2StepNumber = v2Stage.stepNumber
                result.notes.append(
                    "VT2 zone: \(AKDMath.formatFixed(lowerPower, 0))–\(AKDMath.formatFixed(upperPower, 0)) W (central: \(AKDMath.formatFixed(centralPower, 0)) W, confidence: \(AKDMath.formatFixed(totalConfidence, 2)))"
                )
            }
        }
        return result
    }

    // MARK: detect_vt_transition_zone (fallback sliding window)

    struct WindowSample {
        var avgWatts: Double
        var avgHR: Double
        var stdErr: Double
    }

    static func detectVtTransitionZone(
        _ df: AKDProcessed,
        windowDuration: Int = 60,
        stepSize: Int = 10,
        veColumn: String = "tymeventilation",
        powerColumn: String = "watts",
        hrColumn: String? = "hr",
        timeColumn: String = "time"
    ) -> (AKDTransitionZone?, AKDTransitionZone?) {
        if df.n < windowDuration { return (nil, nil) }
        guard let timeRaw = df.col(timeColumn), let veRaw = df.col(veColumn), let wattsRaw = df.col(powerColumn) else {
            return (nil, nil)
        }
        let minTime = AKDMath.pyInt(AKDMath.minValid(timeRaw))
        let maxTime = AKDMath.pyInt(AKDMath.maxValid(timeRaw))
        var starts: [Double] = []
        var s = minTime
        while s < maxTime - windowDuration {
            starts.append(Double(s))
            s += stepSize
        }
        if starts.isEmpty { return (nil, nil) }

        // Stable order of non-NaN times.
        var order: [Int] = []
        for i in 0..<min(df.n, timeRaw.count) where !timeRaw[i].isNaN { order.append(i) }
        order.sort { a, b in
            let ta = timeRaw[a]
            let tb = timeRaw[b]
            if ta != tb { return ta < tb }
            return a < b
        }
        func column(_ arr: [Double]) -> [Double] {
            return order.map { i in i < arr.count ? arr[i] : Double.nan }
        }
        let hasHR = hrColumn != nil && df.has(hrColumn!)
        let t = column(timeRaw)
        let ve = column(veRaw)
        let watts = column(wattsRaw)
        let hr = hasHR ? column(df.col(hrColumn!) ?? []) : [Double](repeating: Double.nan, count: order.count)
        let n = t.count

        func lowerBound(_ value: Double) -> Int {
            var lo = 0
            var hi = n
            while lo < hi {
                let mid = (lo + hi) / 2
                if t[mid] < value { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }

        var vt1Candidates: [WindowSample] = []
        var vt2Candidates: [WindowSample] = []
        let z = 1.96
        for start in starts {
            let lo = lowerBound(start)
            let hi = lowerBound(start + Double(windowDuration))
            let count = hi - lo
            if count < 10 { continue }
            let tSlice = Array(t[lo..<hi])
            let veSlice = Array(ve[lo..<hi])
            guard let reg = AKDMath.linregress(tSlice, veSlice) else { continue }
            let slope = reg.slope
            let err = reg.stderr
            let avgWatts = AKDMath.meanValid(Array(watts[lo..<hi]))
            let avgHR = hasHR ? AKDMath.meanValid(Array(hr[lo..<hi])) : Double.nan
            let low = slope - z * err
            let up = slope + z * err
            if low <= 0.05 && 0.05 <= up && 0.02 <= slope && slope <= 0.08 {
                vt1Candidates.append(WindowSample(avgWatts: avgWatts, avgHR: avgHR, stdErr: err))
            }
            if low <= 0.15 && 0.15 <= up && 0.10 <= slope && slope <= 0.20 {
                vt2Candidates.append(WindowSample(avgWatts: avgWatts, avgHR: avgHR, stdErr: err))
            }
        }

        func process(_ candidates: [WindowSample], threshold: Double, errScale: Double) -> AKDTransitionZone? {
            if candidates.isEmpty { return nil }
            let errs = candidates.map { $0.stdErr }
            let avgErr = AKDMath.meanValid(errs)
            let wattsArr = candidates.map { $0.avgWatts }
            let minW = AKDMath.minValid(wattsArr)
            let maxW = AKDMath.maxValid(wattsArr)
            var rangeHR: (Double, Double)? = nil
            if hasHR {
                let hrArr = candidates.map { $0.avgHR }
                let minH = AKDMath.minValid(hrArr)
                let maxH = AKDMath.maxValid(hrArr)
                if minH != 0 { // NaN != 0 is true (Python truthiness of NaN)
                    rangeHR = (minH, maxH)
                }
            }
            let conf = max(0.1, min(1.0, 1.0 - (avgErr * errScale)))
            return AKDTransitionZone(
                rangeWatts: (minW, maxW),
                rangeHR: rangeHR,
                midpointVE: nil,
                rangeVE: nil,
                confidence: conf,
                stabilityScore: 0.0,
                method: "Sliding Window (threshold \(threshold))",
                description: "Region where slope CI overlaps \(threshold).",
                variabilityWatts: 0.0
            )
        }

        return (
            process(vt1Candidates, threshold: 0.05, errScale: 100),
            process(vt2Candidates, threshold: 0.15, errScale: 50)
        )
    }

    // MARK: run_sensitivity_analysis

    static func runSensitivityAnalysis(
        _ df: AKDProcessed,
        veColumn: String,
        powerColumn: String,
        hrColumn: String?,
        timeColumn: String
    ) -> AKDSensitivityResult {
        let wins = [30, 45, 60, 90]
        var r1: [Double] = []
        var r2: [Double] = []
        for w in wins {
            let (v1, v2) = detectVtTransitionZone(
                df, windowDuration: w, stepSize: 5,
                veColumn: veColumn, powerColumn: powerColumn,
                hrColumn: hrColumn, timeColumn: timeColumn
            )
            if let z1 = v1 { r1.append((z1.rangeWatts.0 + z1.rangeWatts.1) / 2.0) }
            if let z2 = v2 { r2.append((z2.rangeWatts.0 + z2.rangeWatts.1) / 2.0) }
        }
        var res = AKDSensitivityResult()

        var veNoise = 0.0
        if let rawVE = df.col(veColumn) {
            let veData = rawVE.filter { !$0.isNaN }
            if veData.count > 10 {
                let rolled = AKDMath.rollingStd(veData, window: 30, minPeriods: 5, centered: false, ddof: 1)
                let mean = AKDMath.meanValid(rolled)
                veNoise = mean.isNaN ? 0.0 : mean
            }
        }

        func analyze(_ values: [Double], _ name: String) -> (Double, Double, Bool) {
            if values.count >= 2 {
                let std = AKDMath.numpyStd(values)
                let baseScore = max(0.0, min(1.0, 1.0 - (std / 50.0)))
                let noisePenalty = min(0.3, max(0.0, (veNoise - 1.0) / 10.0))
                let score = max(0.0, baseScore - noisePenalty)
                res.details.append("\(name) variability: \(AKDMath.formatFixed(std, 1))W")
                return (std, score, std > 30.0)
            }
            res.details.append("\(name) not enough data points.")
            return (0.0, 0.5, false)
        }

        let a1 = analyze(r1, "VT1")
        let a2 = analyze(r2, "VT2")
        res.vt1VariabilityWatts = a1.0
        res.vt1StabilityScore = a1.1
        res.isVT1Unreliable = a1.2
        res.vt2VariabilityWatts = a2.0
        res.vt2StabilityScore = a2.1
        res.isVT2Unreliable = a2.2
        return res
    }

    // MARK: analyze_step_test (thresholds.py)

    static func analyzeStepTest(
        _ df: AKDProcessed,
        stepDurationSec: Int = 180,
        powerColumn: String = "watts",
        veColumn: String? = "tymeventilation",
        smo2Column: String? = "smo2",
        hrColumn: String? = "hr",
        timeColumn: String = "time",
        validateData: Bool = true
    ) -> AKDStepTestResult {
        var result = AKDStepTestResult()
        let hasVE = veColumn != nil && df.has(veColumn!)
        let hasSMO2 = smo2Column != nil && df.has(smo2Column!)
        let hasPower = df.has(powerColumn)
        let hasTime = df.has(timeColumn)

        if !hasTime {
            result.analysisNotes.append("Brak kolumny czasu")
            return result
        }

        if validateData {
            let report = AKDTestValidator.validateRampTest(
                df, powerColumn: powerColumn, timeColumn: timeColumn, cadenceColumn: "cadence"
            )
            result.validationReport = report
            result.analysisNotes.append(
                "📊 Jakość danych: \(report.qualityLabel) (\(AKDMath.formatFixed(report.qualityScore, 0))%)"
            )
            if report.hasWarnings {
                for w in report.warnings { result.analysisNotes.append("⚠️ \(w)") }
            }
            if !report.recommendations.isEmpty {
                for r in report.recommendations { result.analysisNotes.append("💡 \(r)") }
            }
            if !report.isValid {
                result.analysisNotes.append("❌ Dane nie przeszły walidacji - analiza może być niedokładna")
            }
        }

        var stepRange: AKDStepTestRange? = nil
        var dfTest = df

        if hasPower {
            stepRange = AKDStepDetection.detectStepTestRange(
                df, powerColumn: powerColumn, timeColumn: timeColumn
            )
            result.stepRange = stepRange
            if let sr = stepRange, sr.isValid {
                let rows = AKDThresholdSupport.rowsInRange(
                    df, timeColumn: timeColumn,
                    lower: sr.startTime, upper: sr.endTime, inclusiveUpper: true
                )
                dfTest = AKDThresholdSupport.subset(df, rows: rows)
                result.stepsAnalyzed = sr.steps.count
                result.analysisNotes.append("✅ Wykryto test schodkowy: \(sr.steps.count) stopni")
                for n in sr.notes { result.analysisNotes.append("  • \(n)") }

                if hasVE {
                    let vtRes = detectVtFromSteps(
                        df: df, stepRange: sr,
                        veColumn: veColumn, powerColumn: powerColumn,
                        hrColumn: hrColumn, timeColumn: timeColumn,
                        vt1SlopeThreshold: 0.07, vt2SlopeThreshold: 0.10
                    )
                    result.vt1Watts = vtRes.vt1Watts
                    result.vt1HR = vtRes.vt1HR
                    result.vt2Watts = vtRes.vt2Watts
                    result.vt2HR = vtRes.vt2HR
                    result.vt1VE = vtRes.vt1VE
                    result.vt1BR = vtRes.vt1BR
                    result.vt2VE = vtRes.vt2VE
                    result.vt2BR = vtRes.vt2BR
                    // Note: Python analyze_step_test does not copy vt_res zones into the
                    // aggregated result (only the fallback path sets vt1_zone/vt2_zone).
                    result.analysisNotes.append(contentsOf: vtRes.notes)
                }
                if hasSMO2 {
                    let smo2Res = AKDSmO2Detection.detectSmo2FromSteps(
                        df: df, stepRange: sr,
                        smo2Column: smo2Column, powerColumn: powerColumn,
                        hrColumn: hrColumn, timeColumn: timeColumn
                    )
                    result.smo2_1_watts = smo2Res.smo2_1_watts
                    result.smo2_1_hr = smo2Res.smo2_1_hr
                    result.smo2_2_watts = smo2Res.smo2_2_watts
                    result.smo2_2_hr = smo2Res.smo2_2_hr
                    result.smo2_1_value = smo2Res.smo2_1_value
                    result.smo2_2_value = smo2Res.smo2_2_value
                    result.analysisNotes.append(contentsOf: smo2Res.notes)
                }
            } else {
                let notes = stepRange?.notes ?? ["Nie znaleziono prawidłowego testu schodkowego"]
                for n in notes { result.analysisNotes.append("⚠️ \(n)") }
                result.analysisNotes.append("Używanie detekcji legacy (sliding window)")
            }
        }

        if hasVE && hasPower && result.vt1Watts == nil {
            let (dfInc, dfDec) = AKDStepDetection.segmentLoadPhases(
                dfTest, powerCol: powerColumn, timeCol: timeColumn
            )
            let (vt1Inc, vt2Inc) = detectVtTransitionZone(
                dfInc, windowDuration: 60, stepSize: 5,
                veColumn: veColumn!, powerColumn: powerColumn,
                hrColumn: hrColumn, timeColumn: timeColumn
            )
            result.vt1Zone = vt1Inc
            result.vt2Zone = vt2Inc
            if let z1 = vt1Inc {
                result.vt1Watts = (z1.rangeWatts.0 + z1.rangeWatts.1) / 2.0
                result.vt1HR = z1.rangeHR.map { ($0.0 + $0.1) / 2.0 }
            }
            if let z2 = vt2Inc {
                result.vt2Watts = (z2.rangeWatts.0 + z2.rangeWatts.1) / 2.0
                result.vt2HR = z2.rangeHR.map { ($0.0 + $0.1) / 2.0 }
            }
            if let v1 = result.vt1Watts, let v2 = result.vt2Watts {
                if v1 >= v2 {
                    if v1 > v2 {
                        result.vt1Watts = v2 * 0.75
                        result.vt2Watts = v1 * 1.1
                        result.analysisNotes.append("⚠️ VT1/VT2 values were inverted and have been corrected")
                    }
                }
                if result.vt1Watts! <= 0 || result.vt2Watts! <= 0 {
                    result.analysisNotes.append("⚠️ VT1/VT2 detection returned zero values - check data quality")
                }
            }
            if dfDec.n > 0 {
                let (vt1Dec, vt2Dec) = detectVtTransitionZone(
                    dfDec, windowDuration: 60, stepSize: 5,
                    veColumn: veColumn!, powerColumn: powerColumn,
                    hrColumn: hrColumn, timeColumn: timeColumn
                )
                var h = AKDHysteresisResult(
                    vt1IncZone: vt1Inc, vt1DecZone: vt1Dec,
                    vt2IncZone: vt2Inc, vt2DecZone: vt2Dec,
                    vt1ShiftWatts: nil, vt2ShiftWatts: nil
                )
                if let i1 = vt1Inc, let d1 = vt1Dec {
                    h.vt1ShiftWatts = (d1.rangeWatts.0 + d1.rangeWatts.1) / 2.0 - (i1.rangeWatts.0 + i1.rangeWatts.1) / 2.0
                }
                if let i2 = vt2Inc, let d2 = vt2Dec {
                    h.vt2ShiftWatts = (d2.rangeWatts.0 + d2.rangeWatts.1) / 2.0 - (i2.rangeWatts.0 + i2.rangeWatts.1) / 2.0
                }
                result.hysteresis = h
            }
            result.sensitivity = runSensitivityAnalysis(
                dfInc, veColumn: veColumn!, powerColumn: powerColumn,
                hrColumn: hrColumn, timeColumn: timeColumn
            )
        }
        return result
    }

    // MARK: detect_session_thresholds (modules/ui/summary.py)

    static func detectSessionThresholds(
        _ df: AKDProcessed,
        cpInput: Double
    ) -> (threshold: AKDStepTestResult, smo2: AKDSmo2ThresholdResult?) {
        let hrCol: String? = ["hr", "heartrate", "heart_rate", "bpm"].first { df.has($0) }
        let veCol: String? = df.has("tymeventilation") ? "tymeventilation" : nil
        let smo2Col: String? = df.has("smo2") ? "smo2" : nil

        let threshold = analyzeStepTest(
            df,
            stepDurationSec: 180,
            powerColumn: "watts",
            veColumn: veCol,
            smo2Column: smo2Col,
            hrColumn: hrCol,
            timeColumn: "time",
            validateData: true
        )

        var smo2Result: AKDSmo2ThresholdResult? = nil
        if let sc = smo2Col {
            var hrMax: Int? = nil
            if let hc = hrCol, let hrVals = df.col(hc) {
                let m = AKDMath.maxValid(hrVals)
                if !m.isNaN { hrMax = AKDMath.pyInt(m) }
            }
            let cpWatts: Int? = cpInput > 0 ? AKDMath.pyInt(cpInput) : nil
            smo2Result = AKDSmO2Detection.detectSmo2ThresholdsMoxy(
                df: df,
                stepDurationSec: 180,
                smo2Col: sc,
                powerCol: "watts",
                hrCol: hrCol,
                timeCol: "time",
                cpWatts: cpWatts,
                hrMax: hrMax,
                vt1Watts: threshold.vt1Watts,
                rcpOnsetWatts: threshold.vt2Watts
            )
        }
        return (threshold, smo2Result)
    }
}
