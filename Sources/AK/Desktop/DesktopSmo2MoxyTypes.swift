import Foundation

/// Extended Moxy ramp-test result (`AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended`).
/// Carries the validation branches absent from the legacy `AKDSmo2ThresholdResult`
/// while keeping `base` identical to the Summary/PDF T1/T2_onset detection.
struct AKDMoxyThresholdResult {
    var base: AKDSmo2ThresholdResult
    var zones: [PhysioSmO2Zone] = []
    var attMm: Double? = nil
    var attWarning: Bool = false
    var attUnreliable: Bool = false
    var smo2Baseline: Double? = nil
    var t2ExpDmaxWatts: Double? = nil
    var t2ExpDmaxSmO2: Double? = nil
    var segBP1Watts: Double? = nil
    var segBP2Watts: Double? = nil
    var vt1CorrelationWatts: Double? = nil
    var rcpOnsetCorrelationWatts: Double? = nil
    var rcpSteadyCorrelationWatts: Double? = nil
    var smoothingMethod: String = "median"

    init(base: AKDSmo2ThresholdResult) {
        self.base = base
    }

    var t1Watts: Double? { base.t1Watts }
    var t1HR: Double? { base.t1HR }
    var t1Smo2: Double? { base.t1Smo2 }
    var t2OnsetWatts: Double? { base.t2OnsetWatts }
    var t2OnsetHR: Double? { base.t2OnsetHR }
    var t2OnsetSmo2: Double? { base.t2OnsetSmo2 }
    var t2Watts: Double? { base.t2Watts }
    var t2InflectionType: String? { base.t2InflectionType }
    var physiologicalAgreement: String { base.physiologicalAgreement }
    var analysisNotes: [String] { base.analysisNotes }
}
