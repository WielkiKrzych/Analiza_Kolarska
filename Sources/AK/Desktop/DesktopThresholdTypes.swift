import Foundation

// MARK: - Result types (modules/calculations/threshold_types.py, smo2_thresholds.py)

struct AKDDetectedStep {
    var stepNumber: Int
    var startTime: Double
    var endTime: Double
    var durationSec: Double
    var avgPower: Double
    var powerDiffFromPrev: Double
}

struct AKDStepTestRange {
    var startTime: Double
    var endTime: Double
    var steps: [AKDDetectedStep]
    var minPower: Double
    var maxPower: Double
    var isValid: Bool
    var notes: [String]
}

struct AKDTransitionZone {
    var rangeWatts: (Double, Double)
    var rangeHR: (Double, Double)?
    var midpointVE: Double?
    var rangeVE: [Double]?
    var confidence: Double
    var stabilityScore: Double
    var method: String
    var description: String
    var variabilityWatts: Double

    var midpointWatts: Double { (rangeWatts.0 + rangeWatts.1) / 2.0 }
}

struct AKDValidationCriterionDetail {
    var valueDisplay: String?
    var expected: String?
    var error: String?
}

struct AKDTestValidityReport {
    var status: String
    var criteria: [String: Bool]
    var criteriaOrder: [String]
    var details: [String: AKDValidationCriterionDetail]
    var qualityScore: Double
    var recommendations: [String]
    var warnings: [String]

    var isValid: Bool { status != "invalid" }
    var hasWarnings: Bool { !warnings.isEmpty }
    var qualityLabel: String {
        if qualityScore >= 80 { return "Wysoka" }
        if qualityScore >= 50 { return "Średnia" }
        return "Niska"
    }
}

struct AKDStepVTResult {
    var vt1Zone: AKDTransitionZone?
    var vt2Zone: AKDTransitionZone?
    var vt1Watts: Double?
    var vt1HR: Double?
    var vt1VE: Double?
    var vt1BR: Double?
    var vt1StepNumber: Int?
    var vt1VESlope: Double?
    var vt2Watts: Double?
    var vt2HR: Double?
    var vt2VE: Double?
    var vt2BR: Double?
    var vt2StepNumber: Int?
    var vt2VESlope: Double?
    var notes: [String] = []
}

struct AKDStepSmO2Result {
    var smo2_1_zone: AKDTransitionZone?
    var smo2_2_zone: AKDTransitionZone?
    var smo2_1_watts: Double?
    var smo2_1_hr: Double?
    var smo2_1_step_number: Int?
    var smo2_1_slope: Double?
    var smo2_2_watts: Double?
    var smo2_2_hr: Double?
    var smo2_2_step_number: Int?
    var smo2_2_slope: Double?
    var smo2_1_value: Double?
    var smo2_2_value: Double?
    var notes: [String] = []
}

struct AKDHysteresisResult {
    var vt1IncZone: AKDTransitionZone?
    var vt1DecZone: AKDTransitionZone?
    var vt2IncZone: AKDTransitionZone?
    var vt2DecZone: AKDTransitionZone?
    var vt1ShiftWatts: Double?
    var vt2ShiftWatts: Double?
    var warnings: [String] = []
}

struct AKDSensitivityResult {
    var vt1StabilityScore: Double = 0.0
    var vt2StabilityScore: Double = 0.0
    var vt1VariabilityWatts: Double = 0.0
    var vt2VariabilityWatts: Double = 0.0
    var isVT1Unreliable: Bool = false
    var isVT2Unreliable: Bool = false
    var details: [String] = []
}

struct AKDStepTestResult {
    var vt1Watts: Double?
    var vt2Watts: Double?
    var lt1Watts: Double?
    var lt2Watts: Double?
    var vt1Zone: AKDTransitionZone?
    var vt2Zone: AKDTransitionZone?
    var hysteresis: AKDHysteresisResult?
    var sensitivity: AKDSensitivityResult?
    var vt1HR: Double?
    var vt2HR: Double?
    var stepsAnalyzed: Int = 0
    var analysisNotes: [String] = []
    var vt1VE: Double?
    var vt1BR: Double?
    var vt2VE: Double?
    var vt2BR: Double?
    var smo2_1_watts: Double?
    var smo2_1_hr: Double?
    var smo2_2_watts: Double?
    var smo2_2_hr: Double?
    var smo2_1_value: Double?
    var smo2_2_value: Double?
    var stepRange: AKDStepTestRange?
    var validationReport: AKDTestValidityReport?
}

struct AKDSmo2ThresholdResult {
    var t1Watts: Double? = nil
    var t1HR: Double? = nil
    var t1Smo2: Double? = nil
    var t1Gradient: Double? = nil
    var t1Trend: Double? = nil
    var t1SD: Double? = nil
    var t1Step: Int? = nil
    var t2OnsetWatts: Double? = nil
    var t2OnsetHR: Double? = nil
    var t2OnsetSmo2: Double? = nil
    var t2OnsetGradient: Double? = nil
    var t2OnsetCurvature: Double? = nil
    var t2OnsetSD: Double? = nil
    var t2OnsetStep: Int? = nil
    var t2Watts: Double? = nil
    var t2HR: Double? = nil
    var t2Smo2: Double? = nil
    var t2InflectionType: String? = nil
    var physiologicalAgreement: String = "not_checked"
    var analysisNotes: [String] = []
    var smo2Baseline: Double? = nil
}

enum AKDThresholdSupport {
    static func truthy(_ value: Double?) -> Bool {
        guard let v = value else { return false }
        if v.isNaN { return true }
        return v != 0
    }

    static func rowsInRange(
        _ df: AKDProcessed,
        timeColumn: String,
        lower: Double,
        upper: Double,
        inclusiveUpper: Bool
    ) -> [Int] {
        guard let time = df.col(timeColumn) else { return [] }
        var rows: [Int] = []
        rows.reserveCapacity(df.n)
        for i in 0..<min(df.n, time.count) {
            let t = time[i]
            let okLower = t >= lower
            let okUpper = inclusiveUpper ? t <= upper : t < upper
            if okLower && okUpper { rows.append(i) }
        }
        return rows
    }

    static func subset(_ df: AKDProcessed, rows: [Int]) -> AKDProcessed {
        var cols: [String: [Double]] = [:]
        for (key, values) in df.columns {
            cols[key] = rows.map { i in i < values.count ? values[i] : Double.nan }
        }
        return AKDProcessed(columns: cols, n: rows.count)
    }

    static func sortedIndicesByTime(_ df: AKDProcessed, timeColumn: String) -> [Int] {
        guard let time = df.col(timeColumn) else { return Array(0..<df.n) }
        var order = Array(0..<min(df.n, time.count))
        order.sort { a, b in
            let ta = time[a]
            let tb = time[b]
            if ta != tb { return ta < tb }
            return a < b
        }
        return order
    }

    static func values(_ df: AKDProcessed, _ column: String, _ rows: [Int]) -> [Double] {
        guard let col = df.col(column) else {
            return [Double](repeating: Double.nan, count: rows.count)
        }
        return rows.map { i in i < col.count ? col[i] : Double.nan }
    }
}
