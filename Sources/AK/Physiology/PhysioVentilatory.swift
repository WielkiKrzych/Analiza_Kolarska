import Foundation

public struct PhysioVT1HeuristicResult {
    public var slope: Double
    public var startTime: Double
    public var endTime: Double
    public var avgPower: Double
    public var avgHR: Double
    public var avgVE: Double
    public var idxEnd: Int
}

public enum PhysioVentilatory {

    /// calculate_slope: linear regression slope and standard error, NaN pairs skipped.
    public static func calculateSlope(_ timeSeries: [Double], _ valueSeries: [Double]) throws -> (slope: Double, intercept: Double, stdErr: Double) {
        if timeSeries.count < 2 || valueSeries.count < 2 {
            return (0, 0, 0)
        }
        let n = Swift.min(timeSeries.count, valueSeries.count)
        var xs: [Double] = []
        var ys: [Double] = []
        for i in 0..<n {
            let t = timeSeries[i]
            let v = valueSeries[i]
            if t.isNaN || v.isNaN { continue }
            xs.append(t)
            ys.append(v)
        }
        if xs.count < 2 {
            return (0, 0, 0)
        }
        let lr = try PhysioMath.linregress(xs, ys)
        return (lr.slope, lr.intercept, lr.stderr)
    }

    static func safeCalculateSlope(_ t: [Double], _ v: [Double]) -> (slope: Double, intercept: Double, stdErr: Double) {
        return (try? calculateSlope(t, v)) ?? (0, 0, 0)
    }

    public static func detectVT1PeaksHeuristic(
        _ frame: PhysioFrame,
        timeColumn: String = "time",
        veColumn: String = "tymeventilation"
    ) -> (result: PhysioVT1HeuristicResult?, notes: [String]) {
        let time = frame.colOrEmpty(timeColumn)
        let ve = frame.colOrEmpty(veColumn)
        if frame.rowCount < 120 {
            return (nil, ["Data too short for peak analysis"])
        }
        let veSmoothRaw = PhysioMath.rollingMean(ve, window: 20, minPeriods: 20, center: true)
        let veSmooth = PhysioMath.fillNaN(veSmoothRaw, with: ve)
        let peaks = PhysioMath.findPeaks(veSmooth, distance: 60, prominence: 1.5)
        if peaks.count < 2 {
            return (nil, ["Found only \(peaks.count) peaks (need 2+)"])
        }
        let p1Idx = peaks[0]
        let p2Idx = peaks[1]
        let p1Time = p1Idx < time.count ? time[p1Idx] : Double.nan
        let p2Time = p2Idx < time.count ? time[p2Idx] : Double.nan
        var segIdx: [Int] = []
        for i in 0..<frame.rowCount {
            let tv = i < time.count ? time[i] : Double.nan
            if tv >= p1Time && tv <= p2Time { segIdx.append(i) }
        }
        if segIdx.count < 10 {
            return (nil, ["Segment between peaks too short"])
        }
        let segTime = segIdx.map { i in i < time.count ? time[i] : Double.nan }
        let segVE = segIdx.map { i in i < ve.count ? ve[i] : Double.nan }
        let segPower = segIdx.map { i in
            let p = frame.colOrEmpty("watts")
            return i < p.count ? p[i] : Double.nan
        }
        let segHR = segIdx.map { i in
            let h = frame.colOrEmpty("hr")
            return i < h.count ? h[i] : Double.nan
        }
        let slope = (try? calculateSlope(segTime, segVE).slope) ?? 0.0
        if slope > 0.05 {
            let result = PhysioVT1HeuristicResult(
                slope: slope,
                startTime: p1Time,
                endTime: p2Time,
                avgPower: PhysioMath.mean(segPower),
                avgHR: PhysioMath.mean(segHR),
                avgVE: PhysioMath.mean(segVE),
                idxEnd: p2Idx
            )
            let note = String(format: "Peak-to-Peak: Found Slope %.4f between %.0fs and %.0fs", slope, p1Time, p2Time)
            return (result, [note])
        } else {
            let note = String(format: "Peak-to-Peak: Slope %.4f too low (<= 0.05) between peaks", slope)
            return (nil, [note])
        }
    }

    internal struct VTStage {
        var timeData: [Double]
        var veData: [Double]
        var avgPower: Double
        var avgHR: Double?
        var avgVE: Double
        var avgBR: Double?
        var stepNumber: Int
        var startTime: Double
        var endTime: Double
        var veSlope: Double
    }

    /// detect_vt_from_steps – recursive window scan over steps (skips the first step).
    public static func detectVTFromSteps(
        _ frame: PhysioFrame,
        stepRange: PhysioStepTestRange,
        veColumn: String = "tymeventilation",
        powerColumn: String = "watts",
        hrColumn: String = "hr",
        timeColumn: String = "time",
        vt1SlopeThreshold: Double = 0.05,
        vt2SlopeThreshold: Double = 0.05
    ) -> PhysioStepVTResult {
        var result = PhysioStepVTResult()
        if !stepRange.isValid || stepRange.steps.count < 2 {
            result.notes.append("Insufficient steps for VT detection")
            return result
        }
        guard let ve = frame.col(veColumn) else {
            result.notes.append("Missing VE column: \(veColumn)")
            return result
        }
        let time = frame.colOrEmpty(timeColumn)
        let power = frame.colOrEmpty(powerColumn)
        let hr = frame.col(hrColumn)
        let hasHR = hr != nil
        let brColumn: String? = ["tymebreathrate", "br", "rr", "breath_rate"].first { frame.col($0) != nil }
        let br = brColumn.flatMap { frame.col($0) }

        var stages: [VTStage] = []
        for step in stepRange.steps.dropFirst() {
            var idx: [Int] = []
            for i in 0..<frame.rowCount {
                let tv = i < time.count ? time[i] : Double.nan
                if tv >= step.startTime && tv < step.endTime { idx.append(i) }
            }
            if idx.count < 10 { continue }
            let stageTime = idx.map { $0 < time.count ? time[$0] : Double.nan }
            let stageVE = idx.map { $0 < ve.count ? ve[$0] : Double.nan }
            let stagePower = idx.map { $0 < power.count ? power[$0] : Double.nan }
            let stageHR = hr.map { arr in idx.map { $0 < arr.count ? arr[$0] : Double.nan } }
            let stageBR = br.map { arr in idx.map { $0 < arr.count ? arr[$0] : Double.nan } }
            let slope = safeCalculateSlope(stageTime, stageVE).slope
            stages.append(VTStage(
                timeData: stageTime,
                veData: stageVE,
                avgPower: PhysioMath.mean(stagePower),
                avgHR: hasHR ? PhysioMath.mean(stageHR ?? []) : nil,
                avgVE: PhysioMath.mean(stageVE),
                avgBR: brColumn != nil ? PhysioMath.mean(stageBR ?? []) : nil,
                stepNumber: step.stepNumber,
                startTime: PhysioMath.minValue(stageTime),
                endTime: PhysioMath.maxValue(stageTime),
                veSlope: slope
            ))
        }
        if stages.isEmpty {
            result.notes.append("No valid stages generated for analysis")
            return result
        }

        func search(_ startIdx: Int, _ threshold: Double) -> (idx: Int?, slope: Double?, stage: VTStage?, startIdx: Int?)? {
            let n = stages.count
            if startIdx >= n { return nil }
            for i in startIdx..<n {
                let maxW = min(6, n - i)
                for w in 1...maxW {
                    var combinedTime: [Double] = []
                    var combinedVE: [Double] = []
                    for k in i..<(i + w) {
                        combinedTime.append(contentsOf: stages[k].timeData)
                        combinedVE.append(contentsOf: stages[k].veData)
                    }
                    if combinedTime.count < 5 { continue }
                    let slope = safeCalculateSlope(combinedTime, combinedVE).slope
                    if slope > threshold {
                        return (i + w, slope, stages[i + w - 1], i)
                    }
                }
            }
            return nil
        }

        let spikeRes = search(0, PhysioConstants.vt1SlopeSpikeSkip)
        let sStage = spikeRes?.stage
        let vt1Start: Int
        if let sr = spikeRes, let st = sr.stage {
            vt1Start = sr.idx ?? 0
            result.notes.append(String(format: "Skipped spike > %.2f at Step %d (Slope: %.4f)", PhysioConstants.vt1SlopeSpikeSkip, st.stepNumber, sr.slope ?? 0))
        } else {
            vt1Start = 0
        }

        let v1 = search(vt1Start, PhysioConstants.vt1SlopeThreshold)
        let v1Stage = v1?.stage
        var v1Idx: Int? = nil
        var v1StartIdx: Int? = nil
        if let v1 = v1, let stage = v1.stage, let v1End = v1.idx, let v1StartIndex = v1.startIdx {
            v1Idx = v1End
            v1StartIdx = v1StartIndex
            let v1Slope = v1.slope ?? 0
            let lowerStepIdx = max(0, v1StartIndex - 1)
            let lowerPower = lowerStepIdx < stages.count ? stages[lowerStepIdx].avgPower : stage.avgPower
            let upperPower = stage.avgPower
            let centralPower = lowerPower * PhysioConstants.lowerStepWeight + upperPower * PhysioConstants.upperStepWeight
            let slopeConfidence = min(PhysioConstants.slopeConfidenceMax, v1Slope * 4)
            let rangeWidth = upperPower - lowerPower
            let stabilityConfidence = max(0.0, PhysioConstants.stabilityConfidenceMax - rangeWidth / 100.0)
            let stepVEValues = Array(stages[v1StartIndex..<v1End]).map { $0.avgVE }
            var variancePenalty = 0.0
            if stepVEValues.count > 1 {
                let veVariance = PhysioMath.npVar(stepVEValues)
                variancePenalty = min(0.5, veVariance / 20.0)
            }
            let totalConfidence = min(
                PhysioConstants.maxConfidence,
                PhysioConstants.baseConfidence + slopeConfidence + stabilityConfidence - variancePenalty
            )
            let lowerHR = stages[lowerStepIdx].avgHR
            let upperHR = stage.avgHR
            let lowerHRTruthy = PhysioStepDetection.truthy(lowerHR)
            let upperHRTruthy = PhysioStepDetection.truthy(upperHR)
            let centralHR: Double?
            if lowerHRTruthy && upperHRTruthy {
                centralHR = (lowerHR ?? 0) * 0.3 + (upperHR ?? 0) * 0.7
            } else {
                centralHR = upperHR
            }
            let lowerVE = stages[lowerStepIdx].avgVE
            let upperVE = stage.avgVE
            let centralVE = lowerVE * 0.3 + upperVE * 0.7
            result.vt1Zone = PhysioTransitionZone(
                rangeWatts: (lowerPower, upperPower),
                rangeHR: (lowerHRTruthy && upperHRTruthy) ? (lowerHR!, upperHR!) : nil,
                midpointVE: centralVE,
                rangeVE: [lowerVE, upperVE],
                confidence: totalConfidence,
                stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.4 : 0.5,
                method: "step_ve_slope_range",
                description: "VT1 zone spanning Steps \(stages[lowerStepIdx].stepNumber)-\(stage.stepNumber)",
                detectionSources: ["VE"],
                variabilityWatts: rangeWidth
            )
            result.vt1Watts = PhysioMath.pyRound(centralPower, 0)
            result.vt1HR = (centralHR != nil && centralHR != 0) ? PhysioMath.pyRound(centralHR!, 0) : nil
            result.vt1VE = PhysioMath.pyRound(stage.avgVE, 1)
            result.vt1BR = (stage.avgBR != nil && stage.avgBR != 0) ? PhysioMath.pyRound(stage.avgBR!, 0) : nil
            result.vt1VESlope = PhysioMath.pyRound(v1Slope, 4)
            result.vt1StepNumber = stage.stepNumber
            let note = String(
                format: "VT1 zone: %.0f–%.0f W (central: %.0f W, confidence: %.2f)",
                lowerPower, upperPower, centralPower, totalConfidence
            )
            result.notes.append(note)
        }

        let v2Start = v1Stage != nil ? (v1Idx ?? vt1Start) : vt1Start
        let v2 = search(v2Start, vt2SlopeThreshold)
        let v2Stage = v2?.stage
        if let v2 = v2, let stage = v2.stage, let v2StartIndex = v2.startIdx {
            let passesVT1: Bool
            if v1Stage == nil {
                passesVT1 = true
            } else if let vt1w = result.vt1Watts {
                passesVT1 = stage.avgPower > vt1w
            } else {
                passesVT1 = true
            }
            if passesVT1 {
                let v2Slope = v2.slope ?? 0
                let lowerStepIdx = max(0, v2StartIndex - 1)
                let lowerPower = lowerStepIdx < stages.count ? stages[lowerStepIdx].avgPower : stage.avgPower
                let upperPower = stage.avgPower
                let centralPower = lowerPower * 0.3 + upperPower * 0.7
                let slopeConfidence = min(0.4, v2Slope * 4)
                let rangeWidth = upperPower - lowerPower
                let stabilityConfidence = max(0.0, 0.4 - rangeWidth / 100.0)
                let totalConfidence = min(0.95, 0.2 + slopeConfidence + stabilityConfidence)
                let lowerHR = stages[lowerStepIdx].avgHR
                let upperHR = stage.avgHR
                let lowerHRTruthy = PhysioStepDetection.truthy(lowerHR)
                let upperHRTruthy = PhysioStepDetection.truthy(upperHR)
                let centralHR: Double?
                if lowerHRTruthy && upperHRTruthy {
                    centralHR = (lowerHR ?? 0) * 0.3 + (upperHR ?? 0) * 0.7
                } else {
                    centralHR = upperHR
                }
                let lowerVE = stages[lowerStepIdx].avgVE
                let upperVE = stage.avgVE
                let centralVE = lowerVE * 0.3 + upperVE * 0.7
                result.vt2Zone = PhysioTransitionZone(
                    rangeWatts: (lowerPower, upperPower),
                    rangeHR: (lowerHRTruthy && upperHRTruthy) ? (lowerHR!, upperHR!) : nil,
                    midpointVE: centralVE,
                    rangeVE: [lowerVE, upperVE],
                    confidence: totalConfidence,
                    stabilityScore: stabilityConfidence > 0 ? stabilityConfidence / 0.4 : 0.5,
                    method: "step_ve_slope_range",
                    description: "VT2 zone spanning Steps \(stages[lowerStepIdx].stepNumber)-\(stage.stepNumber)",
                    detectionSources: ["VE"],
                    variabilityWatts: rangeWidth
                )
                result.vt2Watts = PhysioMath.pyRound(centralPower, 0)
                result.vt2HR = (centralHR != nil && centralHR != 0) ? PhysioMath.pyRound(centralHR!, 0) : nil
                result.vt2VE = PhysioMath.pyRound(stage.avgVE, 1)
                result.vt2BR = (stage.avgBR != nil && stage.avgBR != 0) ? PhysioMath.pyRound(stage.avgBR!, 0) : nil
                result.vt2VESlope = PhysioMath.pyRound(v2Slope, 4)
                result.vt2StepNumber = stage.stepNumber
                let note = String(
                    format: "VT2 zone: %.0f–%.0f W (central: %.0f W, confidence: %.2f)",
                    lowerPower, upperPower, centralPower, totalConfidence
                )
                result.notes.append(note)
            }
        }

        result.stepAnalysis = stages.map { s in
            PhysioStepVTAnalysisRow(
                stepNumber: s.stepNumber,
                avgPower: s.avgPower,
                avgHR: s.avgHR,
                avgVE: s.avgVE,
                avgBR: s.avgBR,
                veSlope: s.veSlope,
                startTime: s.startTime,
                endTime: s.endTime,
                isSkipped: sStage != nil && s.stepNumber == sStage!.stepNumber,
                isVT1: v1Stage != nil && s.stepNumber == result.vt1StepNumber,
                isVT2: v2Stage != nil && s.stepNumber == result.vt2StepNumber
            )
        }
        return result
    }

    // MARK: - Sliding-window transition zone

    internal struct CandidateRow {
        var avgWatts: Double
        var avgHR: Double?
        var stdErr: Double
    }

    static func lowerBound(_ arr: [Double], _ value: Double) -> Int {
        var lo = 0
        var hi = arr.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if arr[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// detect_vt_transition_zone – exact equivalent of the sliding-window reference.
    public static func detectVTTransitionZone(
        _ frame: PhysioFrame,
        windowDuration: Int = 60,
        stepSize: Int = 10,
        veColumn: String = "tymeventilation",
        powerColumn: String = "watts",
        hrColumn: String? = "hr",
        timeColumn: String = "time"
    ) throws -> (PhysioTransitionZone?, PhysioTransitionZone?) {
        if frame.rowCount < windowDuration {
            return (nil, nil)
        }
        guard let veRaw = frame.col(veColumn), let powerRaw = frame.col(powerColumn) else {
            return (nil, nil)
        }
        let timeRaw = frame.colOrEmpty(timeColumn)
        let hasHR = hrColumn != nil && frame.col(hrColumn!) != nil
        let hrRaw = hasHR ? frame.colOrEmpty(hrColumn!) : []

        let minTime = PhysioMath.minValue(timeRaw)
        let maxTime = PhysioMath.maxValue(timeRaw)
        if minTime.isNaN || maxTime.isNaN { return (nil, nil) }
        let startT = Int(minTime)
        let stopT = Int(maxTime) - windowDuration
        if startT >= stopT { return (nil, nil) }

        // Sort rows by time once (stable).
        var order: [Int] = []
        for i in 0..<frame.rowCount where i < timeRaw.count && !timeRaw[i].isNaN {
            order.append(i)
        }
        order.sort { a, b in
            if timeRaw[a] == timeRaw[b] { return a < b }
            return timeRaw[a] < timeRaw[b]
        }
        let tSorted = order.map { timeRaw[$0] }
        let veSorted = order.map { PhysioStepDetection.value(veRaw, $0) }
        let wSorted = order.map { PhysioStepDetection.value(powerRaw, $0) }
        let hrSorted = hasHR ? order.map { PhysioStepDetection.value(hrRaw, $0) } : []

        let Z = 1.96
        var vt1Candidates: [CandidateRow] = []
        var vt2Candidates: [CandidateRow] = []
        var t = startT
        while t < stopT {
            let t0 = Double(t)
            let t1 = Double(t + windowDuration)
            let lo = lowerBound(tSorted, t0)
            let hi = lowerBound(tSorted, t1)
            let count = hi - lo
            if count < 10 {
                t += stepSize
                continue
            }
            var xs: [Double] = []
            var ys: [Double] = []
            var powerVals: [Double] = []
            var hrVals: [Double] = []
            for idx in lo..<hi {
                let pv = wSorted[idx]
                if !pv.isNaN { powerVals.append(pv) }
                if hasHR {
                    let hv = hrSorted[idx]
                    if !hv.isNaN { hrVals.append(hv) }
                }
                let tv = tSorted[idx]
                let vv = veSorted[idx]
                if !tv.isNaN && !vv.isNaN {
                    xs.append(tv)
                    ys.append(vv)
                }
            }
            var slope = 0.0
            var err = 0.0
            if xs.count >= 2 {
                let lr = try PhysioMath.linregress(xs, ys)
                slope = lr.slope
                err = lr.stderr
            }
            let low = slope - Z * err
            let up = slope + Z * err
            let avgWatts = powerVals.isEmpty ? Double.nan : PhysioMath.npMean(powerVals)
            let avgHR: Double? = hasHR ? (hrVals.isEmpty ? Double.nan : PhysioMath.npMean(hrVals)) : nil
            let row = CandidateRow(avgWatts: avgWatts, avgHR: avgHR, stdErr: err)
            if low <= 0.05 && 0.05 <= up && 0.02 <= slope && slope <= 0.08 {
                vt1Candidates.append(row)
            }
            if low <= 0.15 && 0.15 <= up && 0.10 <= slope && slope <= 0.20 {
                vt2Candidates.append(row)
            }
            t += stepSize
        }

        func process(_ candidates: [CandidateRow], threshold: Double, errScale: Double) -> PhysioTransitionZone? {
            if candidates.isEmpty { return nil }
            let watts = candidates.map { $0.avgWatts }.filter { !$0.isNaN }
            if watts.isEmpty { return nil }
            let minW = watts.min()!
            let maxW = watts.max()!
            var rangeHR: (Double, Double)? = nil
            if hasHR {
                let hrs = candidates.compactMap { $0.avgHR }.filter { !$0.isNaN }
                if let minH = hrs.min(), minH != 0 {
                    rangeHR = (minH, hrs.max()!)
                }
            }
            let avgErr = PhysioMath.npMean(candidates.map { $0.stdErr })
            let confidence = max(0.1, min(1.0, 1.0 - avgErr * errScale))
            return PhysioTransitionZone(
                rangeWatts: (minW, maxW),
                rangeHR: rangeHR,
                confidence: confidence,
                method: "Sliding Window (threshold \(threshold))",
                description: "Region where slope CI overlaps \(threshold)."
            )
        }

        return (process(vt1Candidates, threshold: 0.05, errScale: 100), process(vt2Candidates, threshold: 0.15, errScale: 50))
    }

    public static func runSensitivityAnalysis(
        _ frame: PhysioFrame,
        veColumn: String = "tymeventilation",
        powerColumn: String = "watts",
        hrColumn: String = "hr",
        timeColumn: String = "time"
    ) -> PhysioSensitivityResult {
        let wins = [30, 45, 60, 90]
        var r1: [Double] = []
        var r2: [Double] = []
        for w in wins {
            if let zones = try? detectVTTransitionZone(
                frame, windowDuration: w, stepSize: 5, veColumn: veColumn,
                powerColumn: powerColumn, hrColumn: hrColumn, timeColumn: timeColumn
            ) {
                if let v1 = zones.0 { r1.append((v1.rangeWatts.0 + v1.rangeWatts.1) / 2.0) }
                if let v2 = zones.1 { r2.append((v2.rangeWatts.0 + v2.rangeWatts.1) / 2.0) }
            }
        }
        var res = PhysioSensitivityResult()

        var veNoise = 0.0
        if let veDataRaw = frame.col(veColumn) {
            let veData = veDataRaw.filter { !$0.isNaN }
            if veData.count > 10 {
                let rolling = PhysioMath.rollingStdSample(veData, window: 30, minPeriods: 5)
                let m = PhysioMath.mean(rolling)
                veNoise = m.isNaN ? 0.0 : m
            }
        }

        func analyze(_ r: [Double], _ name: String) -> (Double, Double, Bool) {
            if r.count >= 2 {
                let std = PhysioMath.npStd(r)
                let baseScore = max(0.0, min(1.0, 1.0 - std / 50.0))
                let noisePenalty = min(0.3, max(0.0, (veNoise - 1.0) / 10.0))
                let score = max(0.0, baseScore - noisePenalty)
                res.details.append(String(format: "%@ variability: %.1fW", name, std))
                return (std, score, std > 30.0)
            }
            res.details.append("\(name) not enough data points.")
            return (0.0, 0.5, false)
        }

        let a1 = analyze(r1, "VT1")
        res.vt1VariabilityWatts = a1.0
        res.vt1StabilityScore = a1.1
        res.isVT1Unreliable = a1.2
        let a2 = analyze(r2, "VT2")
        res.vt2VariabilityWatts = a2.0
        res.vt2StabilityScore = a2.1
        res.isVT2Unreliable = a2.2
        return res
    }
}
