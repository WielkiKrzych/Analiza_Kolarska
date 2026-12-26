import Foundation

public struct PhysioPowerStep {
    public var start: Int
    public var end: Int
    public var duration: Int
    public var avgPower: Double
}

public struct PhysioFTPEstimate {
    public var ftpWatts: Int?
    public var mapWatts: Int?
    public var mapRatio: Double
    public var model: String
    public var isEstimate: Bool
}

public struct PhysioSmO2RampBreakpoints {
    public var bp1Watts: Int? = nil
    public var bp2Watts: Int? = nil
    public var bp1RSquared: Double? = nil
    public var bp2RSquared: Double? = nil
    public var notes: [String] = []
}

public struct PhysioTrainingZoneSet {
    public var powerZones: [String: (Int, Int)]
    public var hrZones: [String: (Int, Int)]
    public var zoneDescriptions: [String: String]
}

public enum PhysioThresholds {

    // MARK: - Test validator (test_validator.py)

    public static func detectPowerSteps(_ power: [Double], minStepDuration: Int = 30) -> [PhysioPowerStep] {
        let count = power.count
        if count < minStepDuration { return [] }
        var window = min(30, count / 10)
        if window < 5 { window = 5 }
        let smoothRaw = PhysioMath.rollingMean(power, window: window, minPeriods: window, center: true)
        let smoothed = PhysioMath.bfillFFill(smoothRaw)
        let gradient = PhysioMath.gradientUnit(smoothed)
        let stepThreshold = 0.5
        var stepStarts = [0]
        var inTransition = false
        for i in 1..<gradient.count {
            if abs(gradient[i]) > stepThreshold && !inTransition {
                inTransition = true
            } else if abs(gradient[i]) <= stepThreshold && inTransition {
                inTransition = false
                if i - (stepStarts.last ?? 0) >= minStepDuration {
                    stepStarts.append(i)
                }
            }
        }
        var steps: [PhysioPowerStep] = []
        for (i, start) in stepStarts.enumerated() {
            let end = i + 1 < stepStarts.count ? stepStarts[i + 1] : count
            let duration = end - start
            if duration >= minStepDuration {
                let slice = Array(power[start..<end])
                steps.append(PhysioPowerStep(
                    start: start,
                    end: end,
                    duration: duration,
                    avgPower: PhysioMath.npMean(slice)
                ))
            }
        }
        return steps
    }

    public static func calculateMonotonicity(_ power: [Double], window: Int = 30) -> Double {
        if power.count < window { return 0.0 }
        let smoothRaw = PhysioMath.rollingMean(power, window: window, minPeriods: window, center: true)
        let smoothed = PhysioMath.bfillFFill(smoothRaw)
        var increases = 0
        var totalTransitions = 0
        for i in 1..<smoothed.count {
            let d = smoothed[i] - smoothed[i - 1]
            if abs(d) > 1.0 {
                totalTransitions += 1
                if d > 0 { increases += 1 }
            }
        }
        if totalTransitions == 0 { return 1.0 }
        return Double(increases) / Double(totalTransitions)
    }

    public static func detectMaxGap(_ time: [Double]) -> Int {
        if time.count < 2 { return 0 }
        let diffs = PhysioMath.diff(time)
        var maxGap = -Double.greatestFiniteMagnitude
        for d in diffs {
            let gap = d - 1.0
            if gap.isNaN { continue }
            if gap > maxGap { maxGap = gap }
        }
        if maxGap == -Double.greatestFiniteMagnitude { return 0 }
        let truncated = Int(maxGap)
        return max(0, truncated)
    }

    public static func calculatePowerStability(_ power: [Double], steps: [PhysioPowerStep]) -> Double {
        if steps.isEmpty { return 1.0 }
        var cvs: [Double] = []
        for step in steps {
            let start = step.start
            let end = min(step.end, power.count)
            if end - start > 1 {
                let stepPower = Array(power[start..<end])
                let meanP = PhysioMath.npMean(stepPower)
                let stdP = PhysioMath.npStd(stepPower)
                if meanP > 0 {
                    cvs.append(stdP / meanP)
                }
            }
        }
        if cvs.isEmpty { return 0.0 }
        return PhysioMath.npMean(cvs)
    }

    public static func calculateQualityScore(criteria: [String: Bool]) -> Double {
        if criteria.isEmpty { return 0.0 }
        var totalWeight = 0.0
        var weightedScore = 0.0
        for (criterion, passed) in criteria {
            let weight = PhysioConstants.validationCriteria[criterion]?.weight ?? 0.1
            totalWeight += weight
            if passed { weightedScore += weight }
        }
        if totalWeight == 0 { return 0.0 }
        return PhysioMath.pyRound((weightedScore / totalWeight) * 100.0, 1)
    }

    public static func validateRampTest(
        _ frame: PhysioFrame,
        powerColumn: String = "watts",
        timeColumn: String = "time",
        cadenceColumn: String? = "cadence"
    ) -> PhysioTestValidityReport {
        var report = PhysioTestValidityReport()
        var criteria: [String: Bool] = [:]
        var details: [String: PhysioCriterionDetail] = [:]
        var recommendations: [String] = []
        var warnings: [String] = []

        let hasPower = frame.col(powerColumn) != nil
        let hasTime = frame.col(timeColumn) != nil
        let hasCadence = cadenceColumn != nil && frame.col(cadenceColumn!) != nil

        let durationSec = Double(frame.rowCount)
        let durationMin = durationSec / 60.0
        let minDur = PhysioConstants.validationCriteria["duration"]!.min
        let maxDur = PhysioConstants.validationCriteria["duration"]!.max
        criteria["duration"] = minDur <= durationSec && durationSec <= maxDur
        details["duration"] = PhysioCriterionDetail(
            value: durationSec,
            display: String(format: "%.1f min", durationMin),
            expected: String(format: "%.0f-%.0f min", minDur / 60.0, maxDur / 60.0)
        )
        if durationSec < minDur {
            recommendations.append(String(format: "Test zbyt krótki (%.1f min). Minimum: 5 minut.", durationMin))
        } else if durationSec > maxDur {
            warnings.append(String(format: "Test bardzo długi (%.1f min). Sprawdź czy to ramp test.", durationMin))
        }

        if hasPower {
            let power = frame.colOrEmpty(powerColumn)
            let steps = detectPowerSteps(power)
            let stepsCount = steps.count
            let minSteps = PhysioConstants.validationCriteria["steps_count"]!.min
            let maxSteps = PhysioConstants.validationCriteria["steps_count"]!.max
            criteria["steps_count"] = Double(stepsCount) >= minSteps && Double(stepsCount) <= maxSteps
            details["steps_count"] = PhysioCriterionDetail(
                value: Double(stepsCount),
                display: "\(stepsCount) stopni",
                expected: String(format: "%.0f-%.0f stopni", minSteps, maxSteps),
                steps: steps.map { ["avg_power": $0.avgPower, "duration": Double($0.duration)] }
            )
            if Double(stepsCount) < minSteps {
                recommendations.append("Wykryto tylko \(stepsCount) stopni. Minimum: 3 dla wiarygodnej analizy.")
            }
            let monotonicity = calculateMonotonicity(power)
            let minMono = PhysioConstants.validationCriteria["monotonicity"]!.min
            criteria["monotonicity"] = monotonicity >= minMono
            details["monotonicity"] = PhysioCriterionDetail(
                value: monotonicity,
                display: String(format: "%.0f%%", monotonicity * 100),
                expected: String(format: "≥%.0f%%", minMono * 100)
            )
            if monotonicity < minMono {
                recommendations.append(String(format: "Niska monotoniczność (%.0f%%). Test powinien mieć stopniowo rosnącą moc.", monotonicity * 100))
            }
            let powerCv = calculatePowerStability(power, steps: steps)
            let maxCv = PhysioConstants.validationCriteria["power_stability"]!.max
            criteria["power_stability"] = powerCv <= maxCv
            details["power_stability"] = PhysioCriterionDetail(
                value: powerCv,
                display: String(format: "%.1f%% CV", powerCv * 100),
                expected: String(format: "≤%.0f%%", maxCv * 100)
            )
            if powerCv > maxCv {
                warnings.append(String(format: "Wysoka zmienność mocy na stopniu (%.1f%%). Może wpłynąć na dokładność.", powerCv * 100))
            }
        } else {
            criteria["steps_count"] = false
            criteria["monotonicity"] = false
            criteria["power_stability"] = false
            details["steps_count"] = PhysioCriterionDetail(value: 0, display: "", expected: "", error: "Brak kolumny mocy")
            recommendations.append("Brak danych mocy - analiza nie będzie możliwa.")
        }

        if hasTime {
            let time = frame.colOrEmpty(timeColumn)
            let maxGap = detectMaxGap(time)
            let maxGapAllowed = PhysioConstants.validationCriteria["data_gaps"]!.max
            criteria["data_gaps"] = Double(maxGap) <= maxGapAllowed
            details["data_gaps"] = PhysioCriterionDetail(
                value: Double(maxGap),
                display: "\(maxGap)s",
                expected: String(format: "≤%.0fs", maxGapAllowed)
            )
            if Double(maxGap) > maxGapAllowed {
                warnings.append("Przerwa w danych: \(maxGap)s. Może wpłynąć na dokładność.")
            }
        } else {
            criteria["data_gaps"] = true
            details["data_gaps"] = PhysioCriterionDetail(value: 0, display: "", expected: "", note: "Brak kolumny czasu")
        }

        if hasCadence, let cad = frame.col(cadenceColumn!) {
            let cadence = cad.filter { !$0.isNaN }
            if !cadence.isEmpty {
                let minCad = PhysioConstants.validationCriteria["cadence"]!.min
                let maxCad = PhysioConstants.validationCriteria["cadence"]!.max
                let inRange = cadence.filter { $0 >= minCad && $0 <= maxCad }.count
                let fraction = Double(inRange) / Double(cadence.count)
                criteria["cadence"] = fraction >= 0.8
                details["cadence"] = PhysioCriterionDetail(
                    value: fraction,
                    display: String(format: "%.0f%% w zakresie", fraction * 100),
                    expected: String(format: "%.0f-%.0f rpm (≥80%%)", minCad, maxCad)
                )
                if fraction < 0.8 {
                    warnings.append("Kadencja poza optymalnym zakresem (60-120 rpm).")
                }
            } else {
                criteria["cadence"] = true
                details["cadence"] = PhysioCriterionDetail(value: nil, display: "", expected: "", note: "Brak danych kadencji")
            }
        } else {
            criteria["cadence"] = true
            details["cadence"] = PhysioCriterionDetail(value: nil, display: "", expected: "", note: "Brak danych kadencji")
        }

        let qualityScore = calculateQualityScore(criteria: criteria)
        let status: String
        if qualityScore >= 80 && criteria.values.allSatisfy({ $0 }) {
            status = "valid"
        } else if qualityScore >= 50 {
            status = "conditional"
        } else {
            status = "invalid"
        }
        report.status = status
        report.criteria = criteria
        report.criteriaDetails = details
        report.qualityScore = qualityScore
        report.recommendations = recommendations
        report.warnings = warnings
        return report
    }

    // MARK: - analyze_step_test orchestration

    public static func analyzeStepTest(
        _ frame: PhysioFrame,
        stepDurationSec: Int = 180,
        powerColumn: String = "watts",
        veColumn: String = "tymeventilation",
        smo2Column: String = "smo2",
        hrColumn: String = "hr",
        timeColumn: String = "time",
        validateData: Bool = true
    ) -> PhysioStepTestResult {
        var result = PhysioStepTestResult()
        let hasVE = frame.col(veColumn) != nil
        let hasSMO2 = frame.col(smo2Column) != nil
        let hasPower = frame.col(powerColumn) != nil
        let hasTime = frame.col(timeColumn) != nil

        if !hasTime {
            result.analysisNotes.append("Brak kolumny czasu")
            return result
        }

        if validateData {
            let validationReport = validateRampTest(frame, powerColumn: powerColumn, timeColumn: timeColumn)
            result.validationReport = validationReport
            if !validationReport.qualityLabel.isEmpty {
                let note = String(format: "📊 Jakość danych: %@ (%.0f%%)", validationReport.qualityLabel, validationReport.qualityScore)
                result.analysisNotes.append(note)
            }
            if validationReport.hasWarnings {
                result.analysisNotes.append(contentsOf: validationReport.warnings.map { "⚠️ \($0)" })
            }
            if !validationReport.recommendations.isEmpty {
                result.analysisNotes.append(contentsOf: validationReport.recommendations.map { "💡 \($0)" })
            }
            if !validationReport.isValid {
                result.analysisNotes.append("❌ Dane nie przeszły walidacji - analiza może być niedokładna")
            }
        }

        var stepRange: PhysioStepTestRange? = nil
        var dfTest = frame

        if hasPower {
            stepRange = PhysioStepDetection.detectStepTestRange(frame, powerColumn: powerColumn, timeColumn: timeColumn)
            result.stepRange = stepRange
            if let sr = stepRange, sr.isValid {
                let time = frame.colOrEmpty(timeColumn)
                var indices: [Int] = []
                for i in 0..<frame.rowCount {
                    let tv = i < time.count ? time[i] : Double.nan
                    if tv >= sr.startTime && tv <= sr.endTime { indices.append(i) }
                }
                dfTest = PhysioStepDetection.subsetFrame(frame, indices: indices)
                result.stepsAnalyzed = sr.steps.count
                result.analysisNotes.append("✅ Wykryto test schodkowy: \(sr.steps.count) stopni")
                result.analysisNotes.append(contentsOf: sr.notes.map { "  • \($0)" })

                if hasVE {
                    let vtRes = PhysioVentilatory.detectVTFromSteps(
                        frame, stepRange: sr, veColumn: veColumn, powerColumn: powerColumn,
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
                    result.analysisNotes.append(contentsOf: vtRes.notes)
                    result.stepVEAnalysis = vtRes.stepAnalysis
                }
                if hasSMO2 {
                    let smo2Res = PhysioMetabolic.detectSmO2FromSteps(
                        frame, stepRange: sr, smo2Column: smo2Column, powerColumn: powerColumn,
                        hrColumn: hrColumn, timeColumn: timeColumn
                    )
                    result.smo2_1Watts = smo2Res.smo2_1Watts
                    result.smo2_1HR = smo2Res.smo2_1HR
                    result.smo2_2Watts = smo2Res.smo2_2Watts
                    result.smo2_2HR = smo2Res.smo2_2HR
                    result.smo2_1Value = smo2Res.smo2_1Value
                    result.smo2_2Value = smo2Res.smo2_2Value
                    result.stepSmO2Analysis = smo2Res.stepAnalysis
                }
            } else {
                let notes = stepRange?.notes ?? ["Nie znaleziono prawidłowego testu schodkowego"]
                result.analysisNotes.append(contentsOf: notes.map { "⚠️ \($0)" })
                result.analysisNotes.append("Używanie detekcji legacy (sliding window)")
            }
        }

        if hasVE && hasPower && result.vt1Watts == nil {
            let dfTemp = dfTest
            let phases = PhysioStepDetection.segmentLoadPhases(dfTemp, powerCol: powerColumn, timeCol: timeColumn)
            let dfInc = phases.inc
            let dfDec = phases.dec
            let zones = (try? PhysioVentilatory.detectVTTransitionZone(
                dfInc, windowDuration: 60, stepSize: 5, veColumn: veColumn,
                powerColumn: powerColumn, hrColumn: hrColumn, timeColumn: timeColumn
            )) ?? (nil, nil)
            let vt1Inc = zones.0
            let vt2Inc = zones.1
            result.vt1Zone = vt1Inc
            result.vt2Zone = vt2Inc
            if let z = vt1Inc {
                result.vt1Watts = (z.rangeWatts.0 + z.rangeWatts.1) / 2.0
                result.vt1HR = z.rangeHR.map { ($0.0 + $0.1) / 2.0 }
            }
            if let z = vt2Inc {
                result.vt2Watts = (z.rangeWatts.0 + z.rangeWatts.1) / 2.0
                result.vt2HR = z.rangeHR.map { ($0.0 + $0.1) / 2.0 }
            }
            if let vt1w = result.vt1Watts, let vt2w = result.vt2Watts, vt1w != 0 && vt2w != 0 {
                if vt1w >= vt2w {
                    if vt1w > vt2w {
                        result.vt1Watts = vt2w * 0.75
                        result.vt2Watts = vt1w * 1.1
                        result.analysisNotes.append("⚠️ VT1/VT2 values were inverted and have been corrected")
                    }
                }
                if let a = result.vt1Watts, let b = result.vt2Watts, a <= 0 || b <= 0 {
                    result.analysisNotes.append("⚠️ VT1/VT2 detection returned zero values - check data quality")
                }
            }
            if dfDec.rowCount > 0 {
                let decZones = (try? PhysioVentilatory.detectVTTransitionZone(
                    dfDec, windowDuration: 60, stepSize: 5, veColumn: veColumn,
                    powerColumn: powerColumn, hrColumn: hrColumn, timeColumn: timeColumn
                )) ?? (nil, nil)
                let vt1Dec = decZones.0
                let vt2Dec = decZones.1
                var h = PhysioHysteresisResult()
                h.vt1IncZone = vt1Inc
                h.vt1DecZone = vt1Dec
                h.vt2IncZone = vt2Inc
                h.vt2DecZone = vt2Dec
                if let inc = vt1Inc, let dec = vt1Dec {
                    h.vt1ShiftWatts = (dec.rangeWatts.0 + dec.rangeWatts.1) / 2.0 - (inc.rangeWatts.0 + inc.rangeWatts.1) / 2.0
                }
                if let inc = vt2Inc, let dec = vt2Dec {
                    h.vt2ShiftWatts = (dec.rangeWatts.0 + dec.rangeWatts.1) / 2.0 - (inc.rangeWatts.0 + inc.rangeWatts.1) / 2.0
                }
                result.hysteresis = h
            }
            result.sensitivity = PhysioVentilatory.runSensitivityAnalysis(
                dfInc, veColumn: veColumn, powerColumn: powerColumn, hrColumn: hrColumn, timeColumn: timeColumn
            )
        }
        return result
    }

    // MARK: - Training zones

    public static func calculateTrainingZonesFromThresholds(
        vt1Watts: Int,
        vt2Watts: Int,
        cp: Int? = nil,
        maxHR: Int = 185
    ) -> PhysioTrainingZoneSet {
        let cpVal = Double(cp ?? vt2Watts)
        let v1 = Double(vt1Watts != 0 ? vt1Watts : 0)
        let v2 = Double(vt2Watts != 0 ? vt2Watts : 0)
        let gap = v2 - v1
        let midpoint = Int((v1 + v2) / 2.0)
        let z3Split = Int(v1 + gap * 0.35)
        let mh = Double(maxHR)

        let powerZones: [String: (Int, Int)] = [
            "Z1_Recovery": (0, Int(v1 * 0.75)),
            "Z2_Endurance": (Int(v1 * 0.75), Int(v1)),
            "Z3a_LowTempo": (Int(v1), z3Split),
            "Z3b_SweetSpot": (z3Split, midpoint),
            "Z4_Threshold": (midpoint, Int(v2)),
            "Z5_VO2max": (Int(v2), Int(cpVal * 1.2)),
            "Z6_Anaerobic": (Int(cpVal * 1.2), Int(cpVal * 1.5))
        ]
        let hrZones: [String: (Int, Int)] = [
            "Z1_Recovery": (0, Int(mh * 0.6)),
            "Z2_Endurance": (Int(mh * 0.6), Int(mh * 0.7)),
            "Z3a_LowTempo": (Int(mh * 0.7), Int(mh * 0.75)),
            "Z3b_SweetSpot": (Int(mh * 0.75), Int(mh * 0.8)),
            "Z4_Threshold": (Int(mh * 0.8), Int(mh * 0.9)),
            "Z5_VO2max": (Int(mh * 0.9), maxHR)
        ]
        let descriptions: [String: String] = [
            "Z1_Recovery": "Regeneracja",
            "Z2_Endurance": "Baza tlenowa",
            "Z3a_LowTempo": "Tempo niskie (komfortowe)",
            "Z3b_SweetSpot": "Sweet Spot (twarde tempo)",
            "Z4_Threshold": "Próg FTP",
            "Z5_VO2max": "VO2max",
            "Z6_Anaerobic": "Beztlenowa"
        ]
        return PhysioTrainingZoneSet(powerZones: powerZones, hrZones: hrZones, zoneDescriptions: descriptions)
    }

    // MARK: - Ramp helpers

    public static func estimateFTPFromRamp(_ dfSteps: PhysioFrame?, mapRatio: Double = 0.75) -> PhysioFTPEstimate {
        guard let df = dfSteps, df.rowCount > 0, let power = df.col("power") else {
            return PhysioFTPEstimate(
                ftpWatts: nil, mapWatts: nil, mapRatio: mapRatio,
                model: "MAP × ratio (ramp)", isEstimate: true
            )
        }
        let maxP = PhysioMath.maxValue(power)
        let mapWatts = Int(PhysioMath.pyRound(maxP))
        let ftp = Int(PhysioMath.pyRound(Double(mapWatts) * mapRatio))
        let pct = Int(PhysioMath.pyRound(mapRatio * 100.0))
        return PhysioFTPEstimate(
            ftpWatts: ftp,
            mapWatts: mapWatts,
            mapRatio: mapRatio,
            model: "FTP = \(pct)% × MAP (ostatni ukończony stopień)",
            isEstimate: true
        )
    }

    public static func detectSmO2RampBreakpoints(
        _ frame: PhysioFrame,
        mapWatts: Double,
        smo2Column: String = "smo2",
        powerColumn: String = "watts"
    ) -> PhysioSmO2RampBreakpoints {
        var out = PhysioSmO2RampBreakpoints()
        guard let smo2 = frame.col(smo2Column) else {
            out.notes.append("Brak danych SmO₂ — progi mięśniowe pominięte.")
            return out
        }
        let validCount = smo2.filter { !$0.isNaN }.count
        if validCount < 30 {
            out.notes.append("Brak danych SmO₂ — progi mięśniowe pominięte.")
            return out
        }
        let two = PhysioSmO2Breakpoints.detectDoubleLinear(frame, smo2Col: smo2Column, powerCol: powerColumn)
        if two.isValid, let bp1 = two.bp1Power {
            out.bp1Watts = Int(PhysioMath.pyRound(bp1))
            out.bp1RSquared = two.rSquared
        }
        let three = PhysioSmO2Breakpoints.detectSegmented(
            frame, smo2Col: smo2Column, powerCol: powerColumn,
            bp1Range: (PhysioConstants.smo2BP1SearchLowMapRatio * mapWatts, PhysioConstants.smo2BP1SearchHighMapRatio * mapWatts),
            bp2Range: (PhysioConstants.smo2BP2SearchLowMapRatio * mapWatts, PhysioConstants.smo2BP2SearchHighMapRatio * mapWatts)
        )
        if three.isValid, let bp2 = three.bp2Power {
            out.bp2Watts = Int(PhysioMath.pyRound(bp2))
            out.bp2RSquared = three.rSquared
            if out.bp1Watts != nil, let threeBP1 = three.bp1Power {
                let spread = abs(threeBP1 - Double(out.bp1Watts!))
                if spread > 30 {
                    let note = String(
                        format: "⚠️ BP1 zależy od modelu: 2-segmentowy %dW, 3-segmentowy %.0fW (różnica %.0fW). Raportowana jest wartość 2-segmentowa.",
                        out.bp1Watts!, threeBP1, spread
                    )
                    out.notes.append(note)
                }
            }
        }
        return out
    }

    /// common.py:validate_threshold_vs_pmax - physiologically plausible threshold vs Pmax.
    public static func validateThresholdVsPmax(
        thresholdWatts: Double?,
        pmaxWatts: Double,
        thresholdName: String = "VT2",
        maxRatio: Double = PhysioConstants.vt2MaxPctPmax
    ) -> (isValid: Bool, confidencePenalty: Double, message: String) {
        guard let t = thresholdWatts, pmaxWatts > 0 else {
            return (true, 0.0, "")
        }
        let ratio = t / pmaxWatts
        if ratio > maxRatio {
            let pct = String(format: "%.0f", maxRatio * 100.0)
            return (
                false,
                0.3,
                "⚠️ \(thresholdName) (\(t)W) > \(pct)% of Pmax (\(pmaxWatts)W) → UNRELIABLE, confidence -0.3"
            )
        }
        return (true, 0.0, "")
    }

    // MARK: - Confidence / stability helpers (threshold_types.py)

    public static func calculateDetectionConfidence(
        detections: [Double?],
        agreementThreshold: Double = 20.0
    ) -> (confidence: Double, rangeWatts: (Double, Double), variability: Double) {
        if detections.isEmpty { return (0.0, (0.0, 0.0), 0.0) }
        let valid: [Double] = detections.compactMap { d in
            guard let d = d, d > 0 else { return nil }
            return d
        }
        if valid.isEmpty { return (0.0, (0.0, 0.0), 0.0) }
        if valid.count == 1 {
            let v = valid[0]
            return (0.5, (v - 10, v + 10), 0.0)
        }
        let minVal = valid.min()!
        let maxVal = valid.max()!
        let rangeWidth = maxVal - minVal
        let variability = PhysioMath.npStd(valid)
        var confidence: Double
        if rangeWidth <= agreementThreshold {
            confidence = 1.0 - (rangeWidth / agreementThreshold) * 0.4
        } else {
            let excess = rangeWidth - agreementThreshold
            confidence = max(0.2, 0.6 - excess / 100.0)
        }
        let sourceBonus = min(0.1, Double(valid.count - 1) * 0.05)
        confidence = min(1.0, confidence + sourceBonus)
        return (PhysioMath.pyRound(confidence, 2), (minVal, maxVal), PhysioMath.pyRound(variability, 1))
    }

    public static func calculateTemporalStability(
        thresholdHistory: [Double?],
        maxCvForStable: Double = 0.05
    ) -> (stabilityScore: Double, variabilityWatts: Double) {
        if thresholdHistory.count < 2 { return (0.0, 0.0) }
        let valid: [Double] = thresholdHistory.compactMap { v in
            guard let v = v, v > 0 else { return nil }
            return v
        }
        if valid.count < 2 { return (0.0, 0.0) }
        let meanVal = PhysioMath.npMean(valid)
        let stdVal = PhysioMath.npStd(valid)
        if meanVal == 0 { return (0.0, 0.0) }
        let cv = stdVal / meanVal
        var stability: Double
        if cv <= maxCvForStable {
            stability = 1.0 - (cv / maxCvForStable) * 0.3
        } else {
            stability = max(0.0, 0.7 - (cv - maxCvForStable) * 5.0)
        }
        return (PhysioMath.pyRound(stability, 2), PhysioMath.pyRound(stdVal, 1))
    }

    public static func createTransitionZone(
        detections: [Double?],
        detectionSources: [String],
        hrDetections: [Double?]? = nil,
        historicalValues: [Double?]? = nil,
        method: String = "multi-source",
        agreementThreshold: Double = 20.0
    ) -> PhysioTransitionZone {
        let calc = calculateDetectionConfidence(detections: detections, agreementThreshold: agreementThreshold)
        var stabilityScore = 0.0
        if let hist = historicalValues, hist.count >= 2 {
            stabilityScore = calculateTemporalStability(thresholdHistory: hist).stabilityScore
        }
        var rangeHR: (Double, Double)? = nil
        if let hrs = hrDetections {
            let valid = hrs.compactMap { h -> Double? in
                guard let h = h, h > 0 else { return nil }
                return h
            }
            if let mn = valid.min(), let mx = valid.max() {
                rangeHR = (mn, mx)
            }
        }
        let sourcesStr = detectionSources.isEmpty ? "unknown" : detectionSources.joined(separator: ", ")
        var desc = "Detected via \(sourcesStr)"
        if calc.confidence >= 0.8 {
            desc += " (high confidence)"
        } else if calc.confidence >= 0.5 {
            desc += " (moderate confidence)"
        } else {
            desc += " (low confidence)"
        }
        return PhysioTransitionZone(
            rangeWatts: calc.rangeWatts,
            rangeHR: rangeHR,
            confidence: calc.confidence,
            stabilityScore: stabilityScore,
            method: method,
            description: desc,
            detectionSources: detectionSources,
            variabilityWatts: calc.variability
        )
    }
}
