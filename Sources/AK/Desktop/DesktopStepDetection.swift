import Foundation

// MARK: - Step detection (modules/calculations/step_detection.py)

enum AKDStepDetection {

    struct RawStep {
        var start: Double
        var end: Double
        var duration: Double
        var avgPower: Double
    }

    struct Segment {
        var start: Double
        var end: Double
        var avgPower: Double
    }

    static func detectStepTestRange(
        _ df: AKDProcessed,
        powerColumn: String = "watts",
        timeColumn: String = "time",
        minStepDuration: Int = 120,
        maxStepDuration: Int = 240,
        minPowerIncrement: Int = 15,
        maxPowerIncrement: Int = 40,
        minSteps: Int = 4,
        powerVariationThreshold: Double = 0.15,
        endPowerDropThreshold: Double = 0.5
    ) -> AKDStepTestRange? {
        if df.n == 0 || !df.has(powerColumn) || !df.has(timeColumn) { return nil }
        let order = AKDThresholdSupport.sortedIndicesByTime(df, timeColumn: timeColumn)
        let time = AKDThresholdSupport.values(df, timeColumn, order)
        let power = AKDThresholdSupport.values(df, powerColumn, order)
        let minVal = AKDMath.minValid(time)
        let maxVal = AKDMath.maxValid(time)
        if minVal.isNaN || maxVal.isNaN { return nil }
        let minTime = minVal
        let maxTime = maxVal
        let totalDuration = maxTime - minTime
        if totalDuration < Double(minStepDuration * minSteps) {
            return AKDStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Data too short (\(AKDMath.formatFixed(totalDuration, 0))s)"]
            )
        }
        let segmentDuration = 30
        var segments: [Segment] = []
        let firstT = AKDMath.pyInt(minTime)
        let lastStart = AKDMath.pyInt(maxTime) - segmentDuration
        var t = firstT
        while t <= lastStart {
            let lo = Double(t)
            let hi = Double(t + segmentDuration)
            var sum = 0.0
            var cnt = 0
            for i in 0..<time.count where time[i] >= lo && time[i] < hi {
                let p = power[i]
                if !p.isNaN {
                    sum += p
                    cnt += 1
                }
            }
            if cnt >= 5 {
                segments.append(Segment(start: lo, end: hi, avgPower: sum / Double(cnt)))
            }
            t += segmentDuration
        }
        if segments.count < minSteps * 4 {
            return AKDStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Not enough segments"]
            )
        }
        let powerTol = 10.0
        var stepsRaw: [RawStep] = []
        var currSeg: [Segment] = [segments[0]]
        for i in 1..<segments.count {
            let groupMean = AKDMath.mean(currSeg.map { $0.avgPower })
            if abs(segments[i].avgPower - groupMean) <= powerTol {
                currSeg.append(segments[i])
            } else {
                let meanPower = AKDMath.mean(currSeg.map { $0.avgPower })
                stepsRaw.append(RawStep(
                    start: currSeg[0].start,
                    end: currSeg[currSeg.count - 1].end,
                    duration: currSeg[currSeg.count - 1].end - currSeg[0].start,
                    avgPower: meanPower
                ))
                currSeg = [segments[i]]
            }
        }
        if !currSeg.isEmpty {
            let meanPower = AKDMath.mean(currSeg.map { $0.avgPower })
            stepsRaw.append(RawStep(
                start: currSeg[0].start,
                end: currSeg[currSeg.count - 1].end,
                duration: currSeg[currSeg.count - 1].end - currSeg[0].start,
                avgPower: meanPower
            ))
        }
        let validSteps = stepsRaw.filter {
            $0.duration >= Double(minStepDuration) && $0.duration <= Double(maxStepDuration + 60)
        }
        if validSteps.count < minSteps {
            return AKDStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Only \(validSteps.count) valid duration steps"]
            )
        }
        let bestSeq = findLongestStepSequence(
            validSteps,
            minPowerIncrement: Double(minPowerIncrement),
            maxPowerIncrement: Double(maxPowerIncrement)
        )
        if bestSeq.count < minSteps {
            return AKDStepTestRange(
                startTime: minTime,
                endTime: maxTime,
                steps: [],
                minPower: 0,
                maxPower: 0,
                isValid: false,
                notes: ["Best sequence too small (\(bestSeq.count))"]
            )
        }
        let lastEnd = bestSeq[bestSeq.count - 1].end
        let maxP = bestSeq[bestSeq.count - 1].avgPower
        var testEnd = maxTime
        var afterPositions: [Int] = []
        for i in 0..<time.count where time[i] > lastEnd { afterPositions.append(i) }
        if !afterPositions.isEmpty {
            let afterPower = afterPositions.map { power[$0] }
            let rolled = AKDMath.rollingMean(afterPower, window: 10, minPeriods: 3, centered: false)
            for (k, v) in rolled.enumerated() {
                if v.isNaN { continue }
                if v < maxP * endPowerDropThreshold {
                    testEnd = time[afterPositions[k]]
                    break
                }
            }
        }
        var detected: [AKDDetectedStep] = []
        for (i, p) in bestSeq.enumerated() {
            let diff = i == 0 ? 0.0 : p.avgPower - bestSeq[i - 1].avgPower
            detected.append(AKDDetectedStep(
                stepNumber: i + 1,
                startTime: p.start,
                endTime: p.end,
                durationSec: p.duration,
                avgPower: p.avgPower,
                powerDiffFromPrev: diff
            ))
        }
        return AKDStepTestRange(
            startTime: bestSeq[0].start,
            endTime: testEnd,
            steps: detected,
            minPower: bestSeq[0].avgPower,
            maxPower: maxP,
            isValid: true,
            notes: ["Detected \(detected.count) steps"]
        )
    }

    static func findLongestStepSequence(
        _ validSteps: [RawStep],
        minPowerIncrement: Double,
        maxPowerIncrement: Double
    ) -> [RawStep] {
        if validSteps.isEmpty { return [] }
        let n = validSteps.count
        if n <= 1 { return validSteps }
        var dp = [Int](repeating: 1, count: n)
        var parent = [Int](repeating: -1, count: n)
        var bestLength = 1
        var bestEndIdx = 0
        for i in 1..<n {
            var bestPrev = -1
            var bestPrevLen = 0
            for j in 0..<i {
                let diff = validSteps[i].avgPower - validSteps[j].avgPower
                if diff >= minPowerIncrement && diff <= maxPowerIncrement {
                    if dp[j] > bestPrevLen {
                        bestPrevLen = dp[j]
                        bestPrev = j
                    }
                }
            }
            if bestPrev >= 0 {
                dp[i] = bestPrevLen + 1
                parent[i] = bestPrev
                if dp[i] > bestLength {
                    bestLength = dp[i]
                    bestEndIdx = i
                }
            }
        }
        var sequence: [RawStep] = []
        var idx = bestEndIdx
        while idx >= 0 {
            sequence.append(validSteps[idx])
            idx = parent[idx]
        }
        return sequence.reversed()
    }

    /// step_detection.py::segment_load_phases
    static func segmentLoadPhases(
        _ df: AKDProcessed,
        powerCol: String = "watts",
        timeCol: String = "time",
        minPhaseDuration: Int = 180
    ) -> (inc: AKDProcessed, dec: AKDProcessed) {
        let empty = AKDThresholdSupport.subset(df, rows: [])
        guard df.n > 0, let power = df.col(powerCol), let time = df.col(timeCol) else {
            return (df, empty)
        }
        let smoothed = AKDMath.rollingMean(
            power, window: 30, minPeriods: 30, centered: true
        )
        var filled = [Double](repeating: 0.0, count: df.n)
        for i in 0..<df.n {
            let s = i < smoothed.count ? smoothed[i] : Double.nan
            filled[i] = s.isNaN ? (i < power.count ? power[i] : Double.nan) : s
        }
        var maxIdx = -1
        var maxVal = -Double.infinity
        for i in 0..<df.n {
            let v = filled[i]
            if !v.isNaN && v > maxVal {
                maxVal = v
                maxIdx = i
            }
        }
        if maxIdx < 0 { return (df, empty) }
        let peakTime = maxIdx < time.count ? time[maxIdx] : Double.nan
        var incRows: [Int] = []
        var decRows: [Int] = []
        for i in 0..<min(df.n, time.count) {
            if time[i] <= peakTime { incRows.append(i) } else { decRows.append(i) }
        }
        let inc = AKDThresholdSupport.subset(df, rows: incRows)
        let dec = AKDThresholdSupport.subset(df, rows: decRows)
        let incTime = inc.col(timeCol) ?? []
        let incMax = AKDMath.maxValid(incTime)
        let incMin = AKDMath.minValid(incTime)
        let duration = (inc.n == 0 || incMax.isNaN || incMin.isNaN) ? 0.0 : (incMax - incMin)
        if duration < Double(minPhaseDuration) {
            return (df, empty)
        }
        return (inc, dec)
    }
}

// MARK: - Test validation (modules/calculations/test_validator.py)

enum AKDTestValidator {
    static let criteriaWeights: [String: Double] = [
        "duration": 0.15,
        "steps_count": 0.20,
        "monotonicity": 0.25,
        "data_gaps": 0.15,
        "cadence": 0.10,
        "power_stability": 0.15
    ]

    static func validateRampTest(
        _ df: AKDProcessed,
        powerColumn: String = "watts",
        timeColumn: String = "time",
        cadenceColumn: String? = "cadence"
    ) -> AKDTestValidityReport {
        var criteria: [String: Bool] = [:]
        var order: [String] = []
        var details: [String: AKDValidationCriterionDetail] = [:]
        var recommendations: [String] = []
        var warnings: [String] = []

        let hasPower = df.has(powerColumn)
        let hasTime = df.has(timeColumn)
        let hasCadence = cadenceColumn != nil && df.has(cadenceColumn!)

        func addCriterion(_ key: String, _ passed: Bool) {
            criteria[key] = passed
            order.append(key)
        }

        let durationSec = Double(df.n)
        let durationMin = durationSec / 60.0
        let minDur = 300.0
        let maxDur = 3600.0
        addCriterion("duration", minDur <= durationSec && durationSec <= maxDur)
        details["duration"] = AKDValidationCriterionDetail(
            valueDisplay: "\(AKDMath.formatFixed(durationMin, 1)) min",
            expected: "\(AKDMath.formatFixed(minDur / 60, 0))-\(AKDMath.formatFixed(maxDur / 60, 0)) min",
            error: nil
        )
        if durationSec < minDur {
            recommendations.append("Test zbyt krótki (\(AKDMath.formatFixed(durationMin, 1)) min). Minimum: 5 minut.")
        } else if durationSec > maxDur {
            warnings.append("Test bardzo długi (\(AKDMath.formatFixed(durationMin, 1)) min). Sprawdź czy to ramp test.")
        }

        if hasPower {
            let power = df.col(powerColumn) ?? []
            let steps = detectPowerSteps(power)
            let stepsCount = steps.count
            let minSteps = 3
            let maxSteps = 20
            addCriterion("steps_count", stepsCount >= minSteps && stepsCount <= maxSteps)
            details["steps_count"] = AKDValidationCriterionDetail(
                valueDisplay: "\(stepsCount) stopni",
                expected: "\(minSteps)-\(maxSteps) stopni",
                error: nil
            )
            if stepsCount < minSteps {
                recommendations.append("Wykryto tylko \(stepsCount) stopni. Minimum: 3 dla wiarygodnej analizy.")
            }

            let monotonicity = calculateMonotonicity(power)
            let minMono = 0.70
            addCriterion("monotonicity", monotonicity >= minMono)
            details["monotonicity"] = AKDValidationCriterionDetail(
                valueDisplay: "\(AKDMath.formatFixed(monotonicity * 100, 0))%",
                expected: "≥\(AKDMath.formatFixed(minMono * 100, 0))%",
                error: nil
            )
            if monotonicity < minMono {
                recommendations.append(
                    "Niska monotoniczność (\(AKDMath.formatFixed(monotonicity * 100, 0))%). Test powinien mieć stopniowo rosnącą moc."
                )
            }

            let powerCV = calculatePowerStability(power, steps: steps)
            let maxCV = 0.15
            addCriterion("power_stability", powerCV <= maxCV)
            details["power_stability"] = AKDValidationCriterionDetail(
                valueDisplay: "\(AKDMath.formatFixed(powerCV * 100, 1))% CV",
                expected: "≤\(AKDMath.formatFixed(maxCV * 100, 0))%",
                error: nil
            )
            if powerCV > maxCV {
                warnings.append("Wysoka zmienność mocy na stopniu (\(AKDMath.formatFixed(powerCV * 100, 1))%). Może wpłynąć na dokładność.")
            }
        } else {
            addCriterion("steps_count", false)
            addCriterion("monotonicity", false)
            addCriterion("power_stability", false)
            details["steps_count"] = AKDValidationCriterionDetail(
                valueDisplay: nil, expected: nil, error: "Brak kolumny mocy"
            )
            recommendations.append("Brak danych mocy - analiza nie będzie możliwa.")
        }

        if hasTime {
            let time = df.col(timeColumn) ?? []
            let maxGap = detectMaxGap(time)
            let maxGapAllowed = 5
            addCriterion("data_gaps", maxGap <= maxGapAllowed)
            details["data_gaps"] = AKDValidationCriterionDetail(
                valueDisplay: "\(maxGap)s",
                expected: "≤\(maxGapAllowed)s",
                error: nil
            )
            if maxGap > maxGapAllowed {
                warnings.append("Przerwa w danych: \(maxGap)s. Może wpłynąć na dokładność.")
            }
        } else {
            addCriterion("data_gaps", true)
            details["data_gaps"] = AKDValidationCriterionDetail(
                valueDisplay: nil, expected: nil, error: nil
            )
        }

        if hasCadence, let cadenceCol = cadenceColumn, let raw = df.col(cadenceCol) {
            let cadence = raw.filter { !$0.isNaN }
            if !cadence.isEmpty {
                let minCad = 60.0
                let maxCad = 120.0
                let inRange = Double(cadence.filter { $0 >= minCad && $0 <= maxCad }.count) / Double(cadence.count)
                addCriterion("cadence", inRange >= 0.8)
                details["cadence"] = AKDValidationCriterionDetail(
                    valueDisplay: "\(AKDMath.formatFixed(inRange * 100, 0))% w zakresie",
                    expected: "\(AKDMath.formatFixed(minCad, 0))-\(AKDMath.formatFixed(maxCad, 0)) rpm (≥80%)",
                    error: nil
                )
                if inRange < 0.8 {
                    warnings.append("Kadencja poza optymalnym zakresem (60-120 rpm).")
                }
            } else {
                addCriterion("cadence", true)
                details["cadence"] = AKDValidationCriterionDetail(valueDisplay: nil, expected: nil, error: nil)
            }
        } else {
            addCriterion("cadence", true)
            details["cadence"] = AKDValidationCriterionDetail(valueDisplay: nil, expected: nil, error: nil)
        }

        let qualityScore = calculateQualityScore(criteria, order: order)
        let status: String
        if qualityScore >= 80 && criteria.values.allSatisfy({ $0 }) {
            status = "valid"
        } else if qualityScore >= 50 {
            status = "conditional"
        } else {
            status = "invalid"
        }
        return AKDTestValidityReport(
            status: status,
            criteria: criteria,
            criteriaOrder: order,
            details: details,
            qualityScore: qualityScore,
            recommendations: recommendations,
            warnings: warnings
        )
    }

    static func detectPowerSteps(_ power: [Double], minStepDuration: Int = 30) -> [AKDStepDetection.RawStep] {
        let n = power.count
        if n < minStepDuration { return [] }
        var window = min(30, n / 10)
        if window < 5 { window = 5 }
        let rolled = AKDMath.rollingMean(power, window: window, minPeriods: window, centered: true)
        let smoothed = AKDMath.backFillThenForwardFill(rolled)
        let gradient = AKDMath.gradient(smoothed)
        let stepThreshold = 0.5
        var stepStarts = [0]
        var inTransition = false
        if n > 1 {
            for i in 1..<n {
                if abs(gradient[i]) > stepThreshold && !inTransition {
                    inTransition = true
                } else if abs(gradient[i]) <= stepThreshold && inTransition {
                    inTransition = false
                    if i - stepStarts[stepStarts.count - 1] >= minStepDuration {
                        stepStarts.append(i)
                    }
                }
            }
        }
        var steps: [AKDStepDetection.RawStep] = []
        for (idx, start) in stepStarts.enumerated() {
            let end = idx + 1 < stepStarts.count ? stepStarts[idx + 1] : n
            let duration = end - start
            if duration >= minStepDuration && start < end {
                let avgPower = AKDMath.numpyMean(Array(power[start..<end]))
                steps.append(AKDStepDetection.RawStep(
                    start: Double(start), end: Double(end),
                    duration: Double(duration), avgPower: avgPower
                ))
            }
        }
        return steps
    }

    static func calculateMonotonicity(_ power: [Double], window: Int = 30) -> Double {
        let n = power.count
        if n < window { return 0.0 }
        let rolled = AKDMath.rollingMean(power, window: window, minPeriods: window, centered: true)
        let smoothed = AKDMath.backFillThenForwardFill(rolled)
        var increases = 0
        var totalTransitions = 0
        if n > 1 {
            for i in 1..<n {
                let diff = smoothed[i] - smoothed[i - 1]
                if abs(diff) > 1 {
                    totalTransitions += 1
                    if diff > 0 { increases += 1 }
                }
            }
        }
        if totalTransitions == 0 { return 1.0 }
        return Double(increases) / Double(totalTransitions)
    }

    static func detectMaxGap(_ time: [Double]) -> Int {
        if time.count < 2 { return 0 }
        var maxGap = -Double.infinity
        for i in 1..<time.count {
            let d = time[i] - time[i - 1] - 1.0
            if d > maxGap { maxGap = d }
        }
        if maxGap == -Double.infinity { return 0 }
        let asInt = AKDMath.pyInt(maxGap)
        return max(0, asInt)
    }

    static func calculatePowerStability(_ power: [Double], steps: [AKDStepDetection.RawStep]) -> Double {
        if steps.isEmpty { return 1.0 }
        var cvs: [Double] = []
        for step in steps {
            let start = AKDMath.pyInt(step.start)
            let end = AKDMath.pyInt(step.end)
            if start < 0 || end > power.count || end <= start { continue }
            let stepPower = Array(power[start..<end])
            if stepPower.count > 1 {
                let meanP = AKDMath.numpyMean(stepPower)
                let stdP = AKDMath.numpyStd(stepPower)
                if meanP > 0 && !meanP.isNaN {
                    cvs.append(stdP / meanP)
                }
            }
        }
        if cvs.isEmpty { return 0.0 }
        return AKDMath.numpyMean(cvs)
    }

    static func calculateQualityScore(_ criteria: [String: Bool], order: [String]) -> Double {
        if criteria.isEmpty { return 0.0 }
        var totalWeight = 0.0
        var weightedScore = 0.0
        for key in order {
            guard let passed = criteria[key] else { continue }
            let weight = criteriaWeights[key] ?? 0.1
            totalWeight += weight
            if passed { weightedScore += weight }
        }
        if totalWeight == 0 { return 0.0 }
        return AKDMath.pyRound((weightedScore / totalWeight) * 100.0, 1)
    }
}
