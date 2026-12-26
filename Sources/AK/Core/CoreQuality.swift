import Foundation

public struct CoreSignalQualityReport: Equatable, Sendable {
    public var score: Double
    public var isValid: Bool
    public var issues: [String]

    public init(score: Double, isValid: Bool, issues: [String]) {
        self.score = score
        self.isValid = isValid
        self.issues = issues
    }
}

public struct CoreStepTestProtocolReport: Equatable, Sendable {
    public var isValid: Bool
    public var issues: [String]
    public var protocolType: String?
    public var stepsDetected: Int?
    public var powerRange: ClosedRange<Double>?
    public var notes: [String]
    public var slope: Double?
    public var rSquared: Double?

    public init(
        isValid: Bool,
        issues: [String],
        protocolType: String? = nil,
        stepsDetected: Int? = nil,
        powerRange: ClosedRange<Double>? = nil,
        notes: [String] = [],
        slope: Double? = nil,
        rSquared: Double? = nil
    ) {
        self.isValid = isValid
        self.issues = issues
        self.protocolType = protocolType
        self.stepsDetected = stepsDetected
        self.powerRange = powerRange
        self.notes = notes
        self.slope = slope
        self.rSquared = rSquared
    }
}

public struct CoreDataSuitabilityReport: Equatable, Sendable {
    public var isValid: Bool
    public var issues: [String]

    public init(isValid: Bool, issues: [String]) {
        self.isValid = isValid
        self.issues = issues
    }
}

/// Data quality checks ported from `modules/calculations/quality.py`.
public enum CoreQuality {
    /// `check_signal_quality`: dropout, range and noise checks on one series.
    public static func checkSignalQuality(
        _ values: [Double],
        metricName: String = "Metric",
        validRange: ClosedRange<Double> = 0.0...1000.0
    ) -> CoreSignalQualityReport {
        if values.isEmpty {
            return CoreSignalQualityReport(
                score: 0.0,
                isValid: false,
                issues: ["\(metricName): No data"]
            )
        }

        var issues: [String] = []
        var score = 1.0

        let total = values.count
        let nanCount = values.reduce(0) { $0 + ($1.isNaN ? 1 : 0) }
        let pctNaN = Double(nanCount) / Double(total) * 100.0
        if pctNaN > 20.0 {
            score -= 0.5
            issues.append(
                "\(metricName): High dropout rate (\(CoreFormatting.fixed(pctNaN, 1))% missing)"
            )
        } else if pctNaN > 5.0 {
            score -= 0.1
            issues.append("\(metricName): Moderate dropouts (\(CoreFormatting.fixed(pctNaN, 1))%)")
        }

        let validData = values.filter { !$0.isNaN }
        if validData.isEmpty {
            return CoreSignalQualityReport(
                score: 0.0,
                isValid: false,
                issues: ["\(metricName): All Empty"]
            )
        }

        let lower = validRange.lowerBound
        let upper = validRange.upperBound
        let outOfRange = validData.reduce(0) { $0 + (($1 < lower || $1 > upper) ? 1 : 0) }
        let pctOut = Double(outOfRange) / Double(validData.count) * 100.0
        if pctOut > 10.0 {
            score -= 0.3
            issues.append(
                "\(metricName): Values out of range (\(CoreFormatting.fixed(pctOut, 1))%)"
            )
        }

        if validData.count > 1 {
            var diffSum = 0.0
            for index in 1..<validData.count {
                diffSum += abs(validData[index] - validData[index - 1])
            }
            let meanDiff = diffSum / Double(validData.count - 1)
            let maxValue = validData.max() ?? Double.nan
            let minValue = validData.min() ?? Double.nan
            let dataRange = maxValue - minValue
            if dataRange > 0 {
                let noiseRatio = meanDiff / dataRange
                if noiseRatio > 0.05 {
                    score -= 0.3
                    issues.append("\(metricName): High Signal Noise")
                }
            }
        }

        let clamped = max(0.0, min(1.0, score))
        return CoreSignalQualityReport(
            score: CoreNumericSeries.round(clamped, digits: 2),
            isValid: clamped > 0.5,
            issues: issues
        )
    }

    /// `check_step_test_protocol`: a valid staircase (via step detection) or a
    /// continuous linear ramp (slope >= 0.05 W/s and R² >= 0.5).
    public static func checkStepTestProtocol(
        _ ride: Ride,
        minStepDurationSec: Int = 120
    ) -> CoreStepTestProtocolReport {
        guard ride.hasColumn("time"), ride.hasColumn("power") else {
            return CoreStepTestProtocolReport(
                isValid: false,
                issues: ["Missing time or watts columns"]
            )
        }

        let stepRange = CoreStepDetection.detectStepTestRange(
            ride,
            powerColumn: "power",
            timeColumn: "time",
            minStepDuration: minStepDurationSec,
            maxStepDuration: 300,
            minPowerIncrement: 15,
            maxPowerIncrement: 40,
            minSteps: 4
        )

        if let stepRange, stepRange.isValid,
           stepRange.minPower.isFinite, stepRange.maxPower.isFinite,
           stepRange.minPower <= stepRange.maxPower {
            return CoreStepTestProtocolReport(
                isValid: true,
                issues: [],
                protocolType: "staircase",
                stepsDetected: stepRange.steps.count,
                powerRange: stepRange.minPower...stepRange.maxPower,
                notes: stepRange.notes,
                slope: nil,
                rSquared: nil
            )
        }

        let times = ride["time"]
        let powers = ride["power"]
        let regression = CoreStatistics.linearRegression(x: times, y: powers)
        let slope = regression.slope
        let rSquared = regression.rValue * regression.rValue

        if slope >= 0.05 && rSquared >= 0.5 {
            return CoreStepTestProtocolReport(
                isValid: true,
                issues: [],
                protocolType: "continuous_ramp",
                slope: CoreNumericSeries.round(slope, digits: 3),
                rSquared: CoreNumericSeries.round(rSquared, digits: 2)
            )
        }

        var issues: [String] = []
        issues.append(
            "Power slope too low (\(CoreFormatting.fixed(slope, 3)) W/s). Not a Ramp Test."
        )
        if let stepRange {
            issues.append(contentsOf: stepRange.notes)
        }
        if rSquared < 0.5 {
            issues.append(
                "Power profile is not linear (R²=\(CoreFormatting.fixed(rSquared, 2))). Irregular load."
            )
        }

        let finitePowers = powers.filter { !$0.isNaN }
        let pMax = finitePowers.max() ?? Double.nan
        let pMin = finitePowers.min() ?? Double.nan
        if (pMax - pMin) < 50.0 {
            issues.append("Power range too small (<50W) for threshold detection.")
        }

        return CoreStepTestProtocolReport(
            isValid: false,
            issues: issues,
            slope: CoreNumericSeries.round(slope, digits: 2),
            rSquared: CoreNumericSeries.round(rSquared, digits: 2)
        )
    }

    /// `check_data_suitability`: at least 300 rows (<5 min is flagged).
    public static func checkDataSuitability(_ ride: Ride) -> CoreDataSuitabilityReport {
        var issues: [String] = []
        if ride.rowCount < 300 {
            issues.append("Duration too short (< 5 min)")
        }
        return CoreDataSuitabilityReport(isValid: issues.isEmpty, issues: issues)
    }
}
