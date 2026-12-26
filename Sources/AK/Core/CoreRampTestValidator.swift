import Foundation

public enum CoreTestValidityStatus: String, Equatable, Sendable {
    case valid
    case conditional
    case invalid
}

public struct CoreValidationStepInfo: Equatable, Sendable {
    public var avgPower: Double
    public var duration: Double

    public init(avgPower: Double, duration: Double) {
        self.avgPower = avgPower
        self.duration = duration
    }
}

public struct CoreCriterionDetail: Equatable, Sendable {
    public var value: Double?
    public var valueDisplay: String?
    public var expected: String?
    public var error: String?
    public var note: String?
    public var steps: [CoreValidationStepInfo]?

    public init(
        value: Double? = nil,
        valueDisplay: String? = nil,
        expected: String? = nil,
        error: String? = nil,
        note: String? = nil,
        steps: [CoreValidationStepInfo]? = nil
    ) {
        self.value = value
        self.valueDisplay = valueDisplay
        self.expected = expected
        self.error = error
        self.note = note
        self.steps = steps
    }
}

public struct CoreTestValidityReport: Equatable, Sendable {
    public var status: CoreTestValidityStatus
    public var criteria: [String: Bool]
    public var criteriaDetails: [String: CoreCriterionDetail]
    public var qualityScore: Double
    public var recommendations: [String]
    public var warnings: [String]

    public init(
        status: CoreTestValidityStatus,
        criteria: [String: Bool] = [:],
        criteriaDetails: [String: CoreCriterionDetail] = [:],
        qualityScore: Double = 0.0,
        recommendations: [String] = [],
        warnings: [String] = []
    ) {
        self.status = status
        self.criteria = criteria
        self.criteriaDetails = criteriaDetails
        self.qualityScore = qualityScore
        self.recommendations = recommendations
        self.warnings = warnings
    }

    public var isValid: Bool { status != .invalid }
    public var hasWarnings: Bool { !warnings.isEmpty }

    public var qualityLabel: String {
        if qualityScore >= 80 { return "Wysoka" }
        if qualityScore >= 50 { return "Średnia" }
        return "Niska"
    }
}

/// Ramp-test validation ported from `modules/calculations/test_validator.py`.
public enum CoreRampTestValidator {
    struct PowerStep {
        var start: Int
        var end: Int
        var duration: Double
        var avgPower: Double
    }

    struct Criterion {
        var min: Double
        var max: Double
        var weight: Double
        var description: String
    }

    static let validationCriteria: [String: Criterion] = [
        "duration": Criterion(min: 300, max: 3600, weight: 0.15, description: "Czas trwania testu"),
        "steps_count": Criterion(min: 3, max: 20, weight: 0.20, description: "Liczba stopni testu"),
        "monotonicity": Criterion(min: 0.70, max: 1.0, weight: 0.25, description: "Monotoniczność wzrostu mocy"),
        "data_gaps": Criterion(min: 0, max: 5, weight: 0.15, description: "Maksymalna przerwa w danych"),
        "cadence": Criterion(min: 60, max: 120, weight: 0.10, description: "Kadencja w dozwolonym zakresie"),
        "power_stability": Criterion(min: 0.0, max: 0.15, weight: 0.15, description: "Stabilność mocy na stopniu")
    ]

    public static func validateRampTest(
        _ ride: Ride,
        powerColumn: String = "power",
        timeColumn: String = "time",
        cadenceColumn: String? = "cadence"
    ) -> CoreTestValidityReport {
        var criteria: [String: Bool] = [:]
        var details: [String: CoreCriterionDetail] = [:]
        var recommendations: [String] = []
        var warnings: [String] = []

        let hasPower = ride.hasColumn(powerColumn)
        let hasTime = ride.hasColumn(timeColumn)
        let cadenceName: String? = {
            guard let cadenceColumn, !cadenceColumn.isEmpty else { return nil }
            return ride.hasColumn(cadenceColumn) ? cadenceColumn : nil
        }()
        let hasCadence = cadenceName != nil

        let durationSec = Double(ride.rowCount)
        let durationMin = durationSec / 60.0
        let durationCriterion = validationCriteria["duration"]!
        criteria["duration"] = durationSec >= durationCriterion.min && durationSec <= durationCriterion.max
        details["duration"] = CoreCriterionDetail(
            value: durationSec,
            valueDisplay: "\(CoreFormatting.fixed(durationMin, 1)) min",
            expected: "\(CoreFormatting.fixed(durationCriterion.min / 60.0, 0))-\(CoreFormatting.fixed(durationCriterion.max / 60.0, 0)) min"
        )

        if durationSec < durationCriterion.min {
            recommendations.append(
                "Test zbyt krótki (\(CoreFormatting.fixed(durationMin, 1)) min). Minimum: 5 minut."
            )
        } else if durationSec > durationCriterion.max {
            warnings.append(
                "Test bardzo długi (\(CoreFormatting.fixed(durationMin, 1)) min). Sprawdź czy to ramp test."
            )
        }

        if hasPower {
            let power = ride[powerColumn]
            let steps = detectPowerSteps(power)
            let stepsCount = steps.count
            let stepsCriterion = validationCriteria["steps_count"]!
            criteria["steps_count"] = Double(stepsCount) >= stepsCriterion.min && Double(stepsCount) <= stepsCriterion.max
            details["steps_count"] = CoreCriterionDetail(
                value: Double(stepsCount),
                valueDisplay: "\(stepsCount) stopni",
                expected: "\(Int(stepsCriterion.min))-\(Int(stepsCriterion.max)) stopni",
                steps: steps.map {
                    CoreValidationStepInfo(avgPower: $0.avgPower, duration: $0.duration)
                }
            )
            if Double(stepsCount) < stepsCriterion.min {
                recommendations.append(
                    "Wykryto tylko \(stepsCount) stopni. Minimum: 3 dla wiarygodnej analizy."
                )
            }

            let monotonicity = calculateMonotonicity(power)
            let monotonicityCriterion = validationCriteria["monotonicity"]!
            criteria["monotonicity"] = monotonicity >= monotonicityCriterion.min
            details["monotonicity"] = CoreCriterionDetail(
                value: monotonicity,
                valueDisplay: "\(CoreFormatting.fixed(monotonicity * 100.0, 0))%",
                expected: "≥\(CoreFormatting.fixed(monotonicityCriterion.min * 100.0, 0))%"
            )
            if monotonicity < monotonicityCriterion.min {
                recommendations.append(
                    "Niska monotoniczność (\(CoreFormatting.fixed(monotonicity * 100.0, 0))%). Test powinien mieć stopniowo rosnącą moc."
                )
            }

            let powerCV = calculatePowerStability(power, steps: steps)
            let stabilityCriterion = validationCriteria["power_stability"]!
            criteria["power_stability"] = powerCV <= stabilityCriterion.max
            details["power_stability"] = CoreCriterionDetail(
                value: powerCV,
                valueDisplay: "\(CoreFormatting.fixed(powerCV * 100.0, 1))% CV",
                expected: "≤\(CoreFormatting.fixed(stabilityCriterion.max * 100.0, 0))%"
            )
            if powerCV > stabilityCriterion.max {
                warnings.append(
                    "Wysoka zmienność mocy na stopniu (\(CoreFormatting.fixed(powerCV * 100.0, 1))%). Może wpłynąć na dokładność."
                )
            }
        } else {
            criteria["steps_count"] = false
            criteria["monotonicity"] = false
            criteria["power_stability"] = false
            details["steps_count"] = CoreCriterionDetail(value: 0, error: "Brak kolumny mocy")
            recommendations.append("Brak danych mocy - analiza nie będzie możliwa.")
        }

        if hasTime {
            let time = ride[timeColumn]
            let maxGap = detectMaxGap(time)
            let gapCriterion = validationCriteria["data_gaps"]!
            criteria["data_gaps"] = Double(maxGap) <= gapCriterion.max
            details["data_gaps"] = CoreCriterionDetail(
                value: Double(maxGap),
                valueDisplay: "\(maxGap)s",
                expected: "≤\(Int(gapCriterion.max))s"
            )
            if Double(maxGap) > gapCriterion.max {
                warnings.append(
                    "Przerwa w danych: \(maxGap)s. Może wpłynąć na dokładność."
                )
            }
        } else {
            criteria["data_gaps"] = true
            details["data_gaps"] = CoreCriterionDetail(value: 0, note: "Brak kolumny czasu")
        }

        if hasCadence, let cadenceName {
            let cadence = ride[cadenceName].filter { !$0.isNaN }
            if !cadence.isEmpty {
                let cadenceCriterion = validationCriteria["cadence"]!
                let inRange = cadence.reduce(0) {
                    $0 + (($1 >= cadenceCriterion.min && $1 <= cadenceCriterion.max) ? 1 : 0)
                }
                let cadenceInRange = Double(inRange) / Double(cadence.count)
                criteria["cadence"] = cadenceInRange >= 0.8
                details["cadence"] = CoreCriterionDetail(
                    value: cadenceInRange,
                    valueDisplay: "\(CoreFormatting.fixed(cadenceInRange * 100.0, 0))% w zakresie",
                    expected: "\(Int(cadenceCriterion.min))-\(Int(cadenceCriterion.max)) rpm (≥80%)"
                )
                if cadenceInRange < 0.8 {
                    warnings.append("Kadencja poza optymalnym zakresem (60-120 rpm).")
                }
            } else {
                criteria["cadence"] = true
                details["cadence"] = CoreCriterionDetail(value: nil, note: "Brak danych kadencji")
            }
        } else {
            criteria["cadence"] = true
            details["cadence"] = CoreCriterionDetail(value: nil, note: "Brak danych kadencji")
        }

        let qualityScore = calculateQualityScore(criteria: criteria, details: details)
        let allPassed = criteria.values.allSatisfy { $0 }
        let status: CoreTestValidityStatus
        if qualityScore >= 80 && allPassed {
            status = .valid
        } else if qualityScore >= 50 {
            status = .conditional
        } else {
            status = .invalid
        }

        return CoreTestValidityReport(
            status: status,
            criteria: criteria,
            criteriaDetails: details,
            qualityScore: qualityScore,
            recommendations: recommendations,
            warnings: warnings
        )
    }

    // MARK: - Internal checks (ported 1:1)

    static func detectPowerSteps(_ power: [Double], minStepDuration: Int = 30) -> [PowerStep] {
        if power.count < minStepDuration { return [] }
        var window = min(30, power.count / 10)
        if window < 5 { window = 5 }

        let smoothed = CoreNumericSeries.centeredRollingMean(power, window: window)
        var gradient = Array(repeating: Double.nan, count: smoothed.count)
        if smoothed.count >= 2 {
            gradient[0] = smoothed[1] - smoothed[0]
            if smoothed.count > 2 {
                for index in 1..<(smoothed.count - 1) {
                    gradient[index] = (smoothed[index + 1] - smoothed[index - 1]) / 2.0
                }
            }
            gradient[smoothed.count - 1] = smoothed[smoothed.count - 1] - smoothed[smoothed.count - 2]
        }

        let stepThreshold = 0.5
        var stepStarts = [0]
        var inTransition = false
        if gradient.count > 1 {
            for index in 1..<gradient.count {
                let absGradient = abs(gradient[index])
                if absGradient > stepThreshold && !inTransition {
                    inTransition = true
                } else if absGradient <= stepThreshold && inTransition {
                    inTransition = false
                    if index - (stepStarts.last ?? 0) >= minStepDuration {
                        stepStarts.append(index)
                    }
                }
            }
        }

        var steps: [PowerStep] = []
        for (index, start) in stepStarts.enumerated() {
            let end = index + 1 < stepStarts.count ? stepStarts[index + 1] : power.count
            let duration = Double(end - start)
            if duration >= Double(minStepDuration) {
                let slice = start < end ? Array(power[start..<end]) : []
                steps.append(
                    PowerStep(
                        start: start,
                        end: end,
                        duration: duration,
                        avgPower: numpyMean(slice)
                    )
                )
            }
        }
        return steps
    }

    static func calculateMonotonicity(_ power: [Double], window: Int = 30) -> Double {
        if power.count < window { return 0.0 }
        let smoothed = CoreNumericSeries.centeredRollingMean(power, window: window)
        var increases = 0
        var totalTransitions = 0
        if smoothed.count > 1 {
            for index in 1..<smoothed.count {
                let diff = smoothed[index] - smoothed[index - 1]
                if abs(diff) > 1.0 {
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
        var maxGapValue = -Double.infinity
        var found = false
        for index in 1..<time.count {
            let gap = time[index] - time[index - 1] - 1.0
            if gap.isNaN { continue }
            if !found || gap > maxGapValue {
                maxGapValue = gap
                found = true
            }
        }
        guard found, maxGapValue > 0 else { return 0 }
        guard maxGapValue.isFinite else { return Int.max }
        guard maxGapValue < Double(Int.max) else { return Int.max }
        let truncated = Int(maxGapValue.rounded(.towardZero))
        return max(0, truncated)
    }

    static func calculatePowerStability(_ power: [Double], steps: [PowerStep]) -> Double {
        if steps.isEmpty { return 1.0 }
        var cvs: [Double] = []
        for step in steps {
            guard step.start >= 0, step.end <= power.count, step.start < step.end else { continue }
            let stepPower = Array(power[step.start..<step.end])
            if stepPower.count > 1 {
                let meanPower = numpyMean(stepPower)
                let stdPower = numpyStdPopulation(stepPower)
                if meanPower > 0 {
                    cvs.append(stdPower / meanPower)
                }
            }
        }
        if cvs.isEmpty { return 0.0 }
        return cvs.reduce(0, +) / Double(cvs.count)
    }

    static func calculateQualityScore(
        criteria: [String: Bool],
        details: [String: CoreCriterionDetail] = [:]
    ) -> Double {
        if criteria.isEmpty { return 0.0 }
        var totalWeight = 0.0
        var weightedScore = 0.0
        for (criterion, passed) in criteria {
            let weight = validationCriteria[criterion]?.weight ?? 0.1
            totalWeight += weight
            if passed { weightedScore += weight }
        }
        if totalWeight == 0 { return 0.0 }
        return CoreNumericSeries.round((weightedScore / totalWeight) * 100.0, digits: 1)
    }

    /// numpy mean: propagates NaN and returns NaN for an empty slice.
    private static func numpyMean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return Double.nan }
        var sum = 0.0
        for value in values {
            if value.isNaN { return Double.nan }
            sum += value
        }
        return sum / Double(values.count)
    }

    /// numpy std (ddof = 0): propagates NaN and returns NaN for an empty slice.
    private static func numpyStdPopulation(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return Double.nan }
        for value in values where value.isNaN { return Double.nan }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return variance.squareRoot()
    }
}
