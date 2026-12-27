import Foundation

// MARK: - Constants (modules/calculations/common.py, heat_strain.py, test_validator.py)

public enum PhysioConstants {
    public static let minSamplesHRV = 100
    public static let minSamplesDFAWindow = 30
    public static let minSamplesActive = 60
    public static let minSamplesZ2Drift = 300
    public static let efficiencyFactor = 0.22
    public static let kcalPerJoule = 0.000239
    public static let kcalPerGramCarb = 4.0
    public static let carbFractionBelowVT1 = 0.30
    public static let carbFractionVT1VT2 = 0.70
    public static let carbFractionAboveVT2 = 0.90
    public static let dfaAlphaMin = 0.3
    public static let dfaAlphaMax = 1.5
    public static let minWattsActive = 50.0
    public static let minHRActive = 90.0
    public static let minWattsDecoupling = 50.0
    public static let minHRDecoupling = 60.0
    public static let windowLong = 30
    public static let windowShort = 5

    public static let vt1SlopeThreshold = 0.05
    public static let vt2SlopeThreshold = 0.10
    public static let vt1SlopeSpikeSkip = 0.10
    public static let smo2SlopeSevere = -8.0
    public static let smo2SlopeModerate = -4.0
    public static let smo2TrendThreshold = -0.4
    public static let smo2T2TrendThreshold = -1.5
    public static let defaultPDCDurations = [1, 5, 10, 15, 30, 60, 120, 300, 600, 1200, 2400, 3600]

    public static let slopeConfidenceMax = 0.4
    public static let stabilityConfidenceMax = 0.4
    public static let baseConfidence = 0.2
    public static let maxConfidence = 0.95
    public static let lowerStepWeight = 0.3
    public static let upperStepWeight = 0.7
    public static let vt2MaxPctPmax = 0.95

    public static let coreHSIColumn = "heat_strain_index"
    public static let coreHSIAliases: [String] = ["heat_strain_index", "HeatStrainIndex", "heat strain index", "hsi"]
    public static let hsiZoneBounds: [Double] = [1.0, 3.0, 7.0]
    public static let hsiZoneLabels: [String] = [
        "Brak/niski (0–0.9)",
        "Niski-umiarkowany (1–2.9)",
        "Umiarkowany-wysoki (3–6.9)",
        "Wysoki (7+)"
    ]
    public static let hsiZoneColors: [String] = ["#2ECC71", "#F1C40F", "#E67E22", "#E74C3C"]
    public static let maxSampleGapSeconds = 30.0
    public static let sparseSampleIntervalSeconds = 2.0

    public static let smo2BP2SearchLowMapRatio = 0.75
    public static let smo2BP2SearchHighMapRatio = 1.00
    public static let smo2BP1SearchLowMapRatio = 0.40
    public static let smo2BP1SearchHighMapRatio = 0.75

    public static let validationCriteria: [String: (min: Double, max: Double, weight: Double, description: String)] = [
        "duration": (300, 3600, 0.15, "Czas trwania testu"),
        "steps_count": (3, 20, 0.20, "Liczba stopni testu"),
        "monotonicity": (0.70, 1.0, 0.25, "Monotoniczność wzrostu mocy"),
        "data_gaps": (0, 5, 0.15, "Maksymalna przerwa w danych"),
        "cadence": (60, 120, 0.10, "Kadencja w dozwolonym zakresie"),
        "power_stability": (0.0, 0.15, 0.15, "Stabilność mocy na stopniu")
    ]
}

// MARK: - Frame keyed like a pandas DataFrame

public struct PhysioFrame {
    public var columns: [String: [Double]]
    public var rowCount: Int

    public init(columns: [String: [Double]], rowCount: Int? = nil) {
        self.columns = columns
        self.rowCount = rowCount ?? (columns.values.map { $0.count }.max() ?? 0)
    }

    public init(ride: Ride) {
        self.init(columns: ride.columns)
    }

    /// Build a frame from a raw ride after the full Python `process_data`
    /// pipeline: sort, pause detection (>30 s), interpolation, 1 s resampling,
    /// gap masking and 30 s / 5 s smoothing (`CorePreprocessor.process`).
    /// Rides already processed by the Desktop pipeline are used as-is so the
    /// pause gaps stay masked and smooth columns are not recomputed.
    public static func processed(ride: Ride) -> PhysioFrame {
        if ride.isProcessed {
            return PhysioFrame(ride: ride).standardized()
        }
        return PhysioFrame(ride: CorePreprocessor.process(ride))
    }

    public subscript(key: String) -> [Double] {
        get { columns[key] ?? [] }
        set {
            columns[key] = newValue
            if newValue.count > rowCount { rowCount = newValue.count }
        }
    }

    public func has(_ key: String) -> Bool {
        return columns[key] != nil
    }

    public static func aliases(for name: String) -> [String] {
        switch name.lowercased().trimmingCharacters(in: .whitespaces) {
        case "watts", "power":
            return ["watts", "power", "power_w", "power_watts"]
        case "heartrate", "hr":
            return ["heartrate", "hr", "heart rate", "heart_rate", "bpm", "heartrate_bpm", "heart_rate_bpm", "pulse"]
        case "tymeventilation", "ve":
            return ["tymeventilation", "ve", "ventilation", "ve_lmin"]
        case "tymebreathrate":
            return [
                "tymebreathrate", "tymebreathrate", "br", "rr", "breath_rate", "respiration",
                "trymerespirationrate", "tymerespirationrate", "respirationrate", "respiration_rate",
                "breathing_rate", "bf", "breathrate", "resprate", "respiratory_rate", "breaths",
                "enhancedresprate", "enhanced_resp_rate"
            ]
        case "smo2":
            return ["smo2", "SmO2", "muscle_oxygen"]
        case "thb":
            return ["thb", "total_hemoglobin", "total_hgb"]
        case "hrv":
            return ["hrv", "rmssd", "hrv_rmssd", "rr_interval", "rr", "rr_ms", "ibi", "r-r"]
        case "core_temperature":
            return ["core_temperature", "core_temp", "core temp"]
        case "heat_strain_index", "hsi":
            return PhysioConstants.coreHSIAliases
        case "cadence":
            return ["cadence", "cadence_rpm"]
        case "time":
            return ["time", "seconds"]
        case "watts_smooth":
            return ["watts_smooth", "power_smooth"]
        case "heartrate_smooth":
            return ["heartrate_smooth", "hr_smooth"]
        default:
            return [name]
        }
    }

    /// Python `df[name]` with column_aliases resolution.
    public func col(_ name: String) -> [Double]? {
        if let v = columns[name] { return v }
        let lowered = name.lowercased().trimmingCharacters(in: .whitespaces)
        if let v = columns[lowered] { return v }
        let aliases = PhysioFrame.aliases(for: name)
        for alias in aliases {
            if let v = columns[alias] { return v }
        }
        let lowerMap = Dictionary(columns.keys.map { ($0.lowercased().trimmingCharacters(in: .whitespaces), $0) }, uniquingKeysWith: { a, _ in a })
        for alias in aliases {
            if let actual = lowerMap[alias] { return columns[actual] }
        }
        // partial matching used by HRV / RR helpers
        if name.lowercased() == "hrv" || name.lowercased() == "rr" {
            for key in columns.keys.sorted() {
                let lk = key.lowercased()
                if lk == "rr" || lk.contains("hrv") || lk.contains("ibi") || lk.contains("r-r") || lk.contains("rr_") {
                    return columns[key]
                }
            }
        }
        return nil
    }

    public func colOrEmpty(_ name: String) -> [Double] {
        return col(name) ?? []
    }

    public mutating func set(_ key: String, _ values: [Double]) {
        self[key] = values
    }

    public func with(_ key: String, _ values: [Double]) -> PhysioFrame {
        var copy = self
        copy[key] = values
        return copy
    }

    /// Build a frame with canonical aliases and the derived columns produced by process_data / UI.
    public func standardized() -> PhysioFrame {
        var out = self
        if out.rowCount == 0 {
            out.rowCount = out.columns.values.map { $0.count }.max() ?? 0
        }
        if out.col("time") == nil {
            out.columns["time"] = (0..<out.rowCount).map { Double($0) }
        }
        let time = out.columns["time"] ?? []
        if out.columns["time_min"] == nil && !time.isEmpty {
            out.columns["time_min"] = time.map { $0 / 60.0 }
        }
        func addAliasIfMissing(_ target: String, _ sourceNames: [String]) {
            if out.columns[target] != nil { return }
            for source in sourceNames {
                if let v = out.columns[source] {
                    out.columns[target] = v
                    return
                }
            }
        }
        addAliasIfMissing("watts", ["power", "power_w", "power_watts"])
        addAliasIfMissing("power", ["watts"])
        addAliasIfMissing("heartrate", ["hr", "heart_rate", "heart_rate_bpm", "bpm"])
        addAliasIfMissing("hr", ["heartrate", "heart_rate", "heart_rate_bpm", "bpm"])
        addAliasIfMissing("tymeventilation", ["ve", "ventilation", "ve_lmin"])
        addAliasIfMissing("ve", ["tymeventilation", "ventilation", "ve_lmin"])
        addAliasIfMissing("tymebreathrate", ["breathrate", "breath_rate", "br", "rr", "respiration"])
        addAliasIfMissing("smo2", ["SmO2", "muscle_oxygen"])
        addAliasIfMissing("thb", ["total_hemoglobin", "total_hgb"])
        addAliasIfMissing("core_temperature", ["core_temp", "core temp"])

        func adoptSmooth(_ legacyBase: String, _ canonicalBase: String) {
            for suffix in ["_smooth", "_smooth_5s"] {
                let legacyKey = legacyBase + suffix
                let canonicalKey = canonicalBase + suffix
                if out.columns[legacyKey] == nil, let v = out.columns[canonicalKey] {
                    out.columns[legacyKey] = v
                }
                if out.columns[canonicalKey] == nil, let v = out.columns[legacyKey] {
                    out.columns[canonicalKey] = v
                }
            }
        }
        adoptSmooth("watts", "power")
        adoptSmooth("heartrate", "hr")
        adoptSmooth("tymeventilation", "ve")

        let smoothCols = [
            "watts", "heartrate", "cadence", "smo2", "torque", "core_temperature",
            "skin_temperature", "velocity_smooth", "tymebreathrate", "tymeventilation", "thb"
        ]
        for c in smoothCols {
            if let values = out.columns[c] {
                if out.columns["\(c)_smooth"] == nil {
                    out.columns["\(c)_smooth"] = PhysioMath.rollingMean(values, window: PhysioConstants.windowLong, minPeriods: 1)
                }
                if out.columns["\(c)_smooth_5s"] == nil {
                    out.columns["\(c)_smooth_5s"] = PhysioMath.rollingMean(values, window: PhysioConstants.windowShort, minPeriods: 1)
                }
            }
        }
        if let recorded = PhysioHeatStrain.validatedHSISeries(frame: out) {
            out.columns["hsi"] = recorded
        }
        if let vals = out.columns["time"], vals.count > out.rowCount {
            out.rowCount = vals.count
        }
        return out
    }
}

// MARK: - Threshold types (threshold_types.py)

public struct PhysioTransitionZone {
    public var rangeWatts: (Double, Double)
    public var rangeHR: (Double, Double)? = nil
    public var midpointVE: Double? = nil
    public var midpointBR: Double? = nil
    public var rangeVE: [Double]? = nil
    public var confidence: Double = 0.0
    public var stabilityScore: Double = 0.0
    public var method: String = ""
    public var description: String = ""
    public var detectionSources: [String] = []
    public var variabilityWatts: Double = 0.0

    public init(
        rangeWatts: (Double, Double),
        rangeHR: (Double, Double)? = nil,
        midpointVE: Double? = nil,
        midpointBR: Double? = nil,
        rangeVE: [Double]? = nil,
        confidence: Double = 0.0,
        stabilityScore: Double = 0.0,
        method: String = "",
        description: String = "",
        detectionSources: [String] = [],
        variabilityWatts: Double = 0.0
    ) {
        self.rangeWatts = rangeWatts
        self.rangeHR = rangeHR
        self.midpointVE = midpointVE
        self.midpointBR = midpointBR
        self.rangeVE = rangeVE
        self.confidence = confidence
        self.stabilityScore = stabilityScore
        self.method = method
        self.description = description
        self.detectionSources = detectionSources
        self.variabilityWatts = variabilityWatts
    }

    public var midpointWatts: Double { (rangeWatts.0 + rangeWatts.1) / 2.0 }
    public var rangeWidthWatts: Double { rangeWatts.1 - rangeWatts.0 }
    public var midpointHR: Double? {
        if let r = rangeHR { return (r.0 + r.1) / 2.0 }
        return nil
    }
    public func isHighConfidence(_ threshold: Double = 0.7) -> Bool { confidence >= threshold }
    public func isStable(_ threshold: Double = 0.7) -> Bool { stabilityScore >= threshold }
}

public struct PhysioThresholdResult {
    public var zoneName: String
    public var zoneType: String
    public var description: String
    public var slopeValue: Double
    public var powerAtThreshold: Double? = nil
    public var hrAtThreshold: Double? = nil
}

public struct PhysioHysteresisResult {
    public var vt1IncZone: PhysioTransitionZone? = nil
    public var vt1DecZone: PhysioTransitionZone? = nil
    public var vt2IncZone: PhysioTransitionZone? = nil
    public var vt2DecZone: PhysioTransitionZone? = nil
    public var vt1ShiftWatts: Double? = nil
    public var vt2ShiftWatts: Double? = nil
    public var warnings: [String] = []
    public init() {}
}

public struct PhysioSensitivityResult {
    public var vt1StabilityScore: Double = 0.0
    public var vt2StabilityScore: Double = 0.0
    public var vt1VariabilityWatts: Double = 0.0
    public var vt2VariabilityWatts: Double = 0.0
    public var isVT1Unreliable: Bool = false
    public var isVT2Unreliable: Bool = false
    public var details: [String] = []
    public init() {}
}

public struct PhysioDetectedStep: Equatable {
    public var stepNumber: Int
    public var startTime: Double
    public var endTime: Double
    public var durationSec: Double
    public var avgPower: Double
    public var powerDiffFromPrev: Double = 0.0
}

public struct PhysioStepTestRange {
    public var startTime: Double
    public var endTime: Double
    public var steps: [PhysioDetectedStep]
    public var minPower: Double
    public var maxPower: Double
    public var isValid: Bool = true
    public var notes: [String] = []
}

public struct PhysioCriterionDetail {
    public var value: Double? = nil
    public var display: String = ""
    public var expected: String = ""
    public var note: String? = nil
    public var error: String? = nil
    public var steps: [[String: Double]] = []
}

public struct PhysioTestValidityReport {
    public var status: String = "invalid" // valid, conditional, invalid
    public var criteria: [String: Bool] = [:]
    public var criteriaDetails: [String: PhysioCriterionDetail] = [:]
    public var qualityScore: Double = 0.0
    public var recommendations: [String] = []
    public var warnings: [String] = []

    public var isValid: Bool { status != "invalid" }
    public var hasWarnings: Bool { !warnings.isEmpty }
    public var qualityLabel: String {
        if qualityScore >= 80 { return "Wysoka" }
        if qualityScore >= 50 { return "Średnia" }
        return "Niska"
    }
}

public struct PhysioEnhancedThresholdResult {
    public var valueWatts: Double
    public var valueHR: Double? = nil
    public var valueSecondary: Double? = nil
    public var confidence: Double = 0.0
    public var ciLow: Double = 0.0
    public var ciHigh: Double = 0.0
    public var method: String = "unknown"
    public var signalsUsed: [String] = []
    public var confidenceFactors: [String: Double] = [:]
    public var notes: [String] = []

    public var isHighConfidence: Bool { confidence >= 0.8 }
    public var isMediumConfidence: Bool { confidence >= 0.6 && confidence < 0.8 }
    public var isLowConfidence: Bool { confidence < 0.6 }
    public var ciWidth: Double { ciHigh - ciLow }
    public func toLegacyDict() -> [String: Double?] {
        return ["value": valueWatts, "hr": valueHR, "confidence": confidence]
    }
}

public struct PhysioStepVTAnalysisRow {
    public var stepNumber: Int
    public var avgPower: Double
    public var avgHR: Double?
    public var avgVE: Double
    public var avgBR: Double?
    public var veSlope: Double
    public var startTime: Double
    public var endTime: Double
    public var isSkipped: Bool
    public var isVT1: Bool
    public var isVT2: Bool
}

public struct PhysioStepVTResult {
    public var vt1Zone: PhysioTransitionZone? = nil
    public var vt2Zone: PhysioTransitionZone? = nil
    public var vt1Watts: Double? = nil
    public var vt1HR: Double? = nil
    public var vt1VE: Double? = nil
    public var vt1BR: Double? = nil
    public var vt1StepNumber: Int? = nil
    public var vt1VESlope: Double? = nil
    public var vt2Watts: Double? = nil
    public var vt2HR: Double? = nil
    public var vt2VE: Double? = nil
    public var vt2BR: Double? = nil
    public var vt2StepNumber: Int? = nil
    public var vt2VESlope: Double? = nil
    public var stepAnalysis: [PhysioStepVTAnalysisRow] = []
    public var notes: [String] = []

    public var vt1Confidence: Double { vt1Zone?.confidence ?? 0.5 }
    public var vt2Confidence: Double { vt2Zone?.confidence ?? 0.5 }
}

public struct PhysioStepSmO2AnalysisRow {
    public var stepNumber: Int
    public var startTime: Double
    public var endTime: Double
    public var avgPower: Double
    public var avgHR: Double?
    public var avgSmO2: Double
    public var slope: Double
    public var isT1: Bool
    public var isT2: Bool
    public var isSkipped: Bool
}

public struct PhysioStepSmO2Result {
    public var smo2_1Zone: PhysioTransitionZone? = nil
    public var smo2_2Zone: PhysioTransitionZone? = nil
    public var smo2_1Watts: Double? = nil
    public var smo2_1HR: Double? = nil
    public var smo2_1StepNumber: Int? = nil
    public var smo2_1Slope: Double? = nil
    public var smo2_2Watts: Double? = nil
    public var smo2_2HR: Double? = nil
    public var smo2_2StepNumber: Int? = nil
    public var smo2_2Slope: Double? = nil
    public var smo2_1Value: Double? = nil
    public var smo2_2Value: Double? = nil
    public var stepAnalysis: [PhysioStepSmO2AnalysisRow] = []
    public var notes: [String] = []
    public var signalType: String = "LOCAL"
    public var isSupportingOnly: Bool = true
    public var limitations: [String] = [
        "SmO₂ odzwierciedla utlenowanie JEDNEGO mięśnia, nie całego ciała",
        "Pozycja sensora znacząco wpływa na odczyty",
        "Użyj SmO₂ do potwierdzenia VT1/VT2 z wentylacji, nie jako samodzielny próg",
        "Zmienność międzyosobnicza jest wysoka (baseline 60-80%)"
    ]

    public init() {}

    public func getConfidenceModifier() -> Double {
        if smo2_1Watts != nil && smo2_2Watts != nil { return 0.15 }
        if smo2_1Watts != nil || smo2_2Watts != nil { return 0.10 }
        return 0.0
    }

    public func getInterpretationNote() -> String {
        if isSupportingOnly {
            return "⚠️ SmO₂ to sygnał LOKALNY - używaj do potwierdzenia VT, nie jako samodzielny próg"
        }
        return ""
    }
}

public struct PhysioStepTestResult {
    public var vt1Watts: Double? = nil
    public var vt2Watts: Double? = nil
    public var lt1Watts: Double? = nil
    public var lt2Watts: Double? = nil
    public var vt1Zone: PhysioTransitionZone? = nil
    public var vt2Zone: PhysioTransitionZone? = nil
    public var hysteresis: PhysioHysteresisResult? = nil
    public var sensitivity: PhysioSensitivityResult? = nil
    public var vt1HR: Double? = nil
    public var vt2HR: Double? = nil
    public var stepsAnalyzed: Int = 0
    public var analysisNotes: [String] = []
    public var stepVEAnalysis: [PhysioStepVTAnalysisRow] = []
    public var vt1VE: Double? = nil
    public var vt1BR: Double? = nil
    public var vt2VE: Double? = nil
    public var vt2BR: Double? = nil
    public var smo2_1Watts: Double? = nil
    public var smo2_2Watts: Double? = nil
    public var smo2_1HR: Double? = nil
    public var smo2_2HR: Double? = nil
    public var smo2_1Value: Double? = nil
    public var smo2_2Value: Double? = nil
    public var stepSmO2Analysis: [PhysioStepSmO2AnalysisRow] = []
    public var stepRange: PhysioStepTestRange? = nil
    public var validationReport: PhysioTestValidityReport? = nil
    public init() {}
}

// MARK: - SmO2 types

public struct PhysioSmO2AdvancedMetrics {
    public var slopePer100w: Double = 0.0
    public var halftimeReoxySec: Double? = nil
    public var hrCouplingR: Double = 0.0
    public var driftPct: Double = 0.0
    public var limiterType: String = "unknown"
    public var limiterConfidence: Double = 0.0
    public var interpretation: String = ""
    public var recommendations: [String] = []
    public var slopeR2: Double = 0.0
    public var dataQuality: String = "unknown"
    public var phase1ToPhase2Power: Double? = nil
    public var phase1ToPhase2SmO2: Double? = nil
    public var smo2Min: Double? = nil
    public var smo2MinPower: Double? = nil
    public var smo2MinTime: Double? = nil
    public var vo2maxEstMlkg: Double? = nil
    public var smo2minConfidence: String = ""
    public init() {}
}

public struct PhysioSmO2BreakpointResult {
    public var bp1Power: Double? = nil
    public var bp1SmO2: Double? = nil
    public var bp2Power: Double? = nil
    public var bp2SmO2: Double? = nil
    public var slope1: Double? = nil
    public var slope2: Double? = nil
    public var slope3: Double? = nil
    public var rSquared: Double? = nil
    public var method: String = "3-segment"
    public var isValid: Bool = false
    public var confidence: Double = 0.0
    public var notes: [String] = []
    public init(method: String = "3-segment") { self.method = method }
}

public struct PhysioExpDmaxResult {
    public var breakpointPower: Double? = nil
    public var breakpointSmO2: Double? = nil
    public var maxDistance: Double? = nil
    public var rSquared: Double? = nil
    public var confidence: Double = 0.0
    public var isValid: Bool = false
    public var notes: [String] = []
    public init() {}
}

public struct PhysioSmO2Zone {
    public var zone: Int
    public var name: String
    public var powerMin: Double
    public var powerMax: Double
    public var description: String
    public var training: String
}

public struct PhysioSmO2StepRow {
    public var step: Int
    public var power: Double
    public var smo2: Double
    public var hr: Double?
    public var endTime: Double?
    public var sd: Double
    public var cv: Double
    public var oscAmp: Double
    public var trend: Double
    public var hrSlope: Double?
    public var isLastStep: Bool
    public var gradient: Double = 0.0
    public var curvature: Double = 0.0
}

public struct PhysioSmO2ThresholdResult {
    public var t1Watts: Int? = nil
    public var t1HR: Int? = nil
    public var t1Smo2: Double? = nil
    public var t1Gradient: Double? = nil
    public var t1Trend: Double? = nil
    public var t1SD: Double? = nil
    public var t1Step: Int? = nil
    public var t2OnsetWatts: Int? = nil
    public var t2OnsetHR: Int? = nil
    public var t2OnsetSmO2: Double? = nil
    public var t2OnsetGradient: Double? = nil
    public var t2OnsetCurvature: Double? = nil
    public var t2OnsetSD: Double? = nil
    public var t2OnsetStep: Int? = nil
    public var t2SteadyWatts: Int? = nil
    public var t2SteadyHR: Int? = nil
    public var t2SteadySmO2: Double? = nil
    public var t2SteadyGradient: Double? = nil
    public var t2SteadyTrend: Double? = nil
    public var t2SteadySD: Double? = nil
    public var t2SteadyStep: Int? = nil
    public var t2Watts: Int? = nil
    public var t2HR: Int? = nil
    public var t2SmO2: Double? = nil
    public var t2Gradient: Double? = nil
    public var t2Step: Int? = nil
    public var zones: [PhysioSmO2Zone] = []
    public var vt1CorrelationWatts: Int? = nil
    public var rcpOnsetCorrelationWatts: Int? = nil
    public var rcpSteadyCorrelationWatts: Int? = nil
    public var physiologicalAgreement: String = "not_checked"
    public var analysisNotes: [String] = []
    public var method: String = "moxy_3point"
    public var stepData: [PhysioSmO2StepRow] = []
    public var attMm: Double? = nil
    public var attWarning: Bool = false
    public var attUnreliable: Bool = false
    public var smo2Baseline: Double? = nil
    public var dsmo2T1: Double? = nil
    public var dsmo2T2Onset: Double? = nil
    public var t2ExpDmaxWatts: Double? = nil
    public var t2ExpDmaxSmO2: Double? = nil
    public var t2InflectionType: String? = nil
    public var segBP1Watts: Double? = nil
    public var segBP2Watts: Double? = nil
    public init() {}
}

// MARK: - Ventilation / kinetics types

public struct PhysioVentilationMetrics {
    public var veAvg: Double = 0.0
    public var veMax: Double = 0.0
    public var rrAvg: Double = 0.0
    public var rrMax: Double = 0.0
    public var veRrRatio: Double = 0.0
    public var veSlope: Double = 0.0
    public var veBreakpointWatts: Double? = nil
    public var rrBreakpointWatts: Double? = nil
    public var breathingPattern: String = "unknown"
    public var controlStatus: String = "unknown"
    public var controlConfidence: Double = 0.0
    public var interpretation: String = ""
    public var recommendations: [[String: String]] = []
    public var veProfile: [[String: Double]] = []
    public var rrProfile: [[String: Double]] = []
    public init() {}
}

public struct PhysioSmo2Trend {
    public var slope: Double
    public var stdErr: Double?
    public var category: String
    public var description: String
}

public struct PhysioSmo2Context {
    public var cause: String
    public var explanation: String
    public var type: String
}

public struct PhysioResaturationMetrics {
    public var tHalf: Double = 0
    public var tauEst: Double = 0
    public var resatRate: Double = 0
    public var recoveryScore: Double = 0
}

public struct PhysioPhysiologicalState {
    public var state: String
    public var confidence: Double
    public var details: String?
}

public struct PhysioStateSegment {
    public var start: Double
    public var end: Double
    public var state: String
    public var confidence: Double
}

public struct PhysioSmo2KineticsFit {
    public var amplitude: Double
    public var tau: Double
    public var timeDelay: Double
    public var rSquared: Double
    public var baseline: Double
    public var steadyState: Double
}

// MARK: - Thermal / heat / drift types

public struct PhysioThermalDecayResult {
    public var decayPctPerC: Double = 0
    public var rSquared: Double = 0
    public var isSignificant: Bool = false
    public var message: String = ""
}

public struct PhysioThermalPrediction {
    public var targetTemp: Double
    public var tempDelta: Double
    public var baselineTemp: Double
    public var cpBaseline: Double
    public var cpDegraded: Double
    public var cpLossPct: Double
    public var ftpBaseline: Double
    public var ftpDegraded: Double
    public var ftpLossPct: Double
    public var wPrimeBaseline: Double
    public var wPrimeDegraded: Double
    public var wPrimeLossPct: Double
    public var hrBaseline: Double
    public var hrAtThreshold: Double
    public var hrCostIncrease: Double
    public var tteBaselineMin: Double
    public var tteDegradedMin: Double
    public var tteReductionPct: Double
    public var hsiEstimated: Double
    public var riskLevel: String
    public var riskColor: String
    public var riskLabel: String
    public var decayPctPerC: Double
    public var hrIncreasePerC: Double
}

public struct PhysioHeatStrainSummary {
    public var peakHSI: Double
    public var meanHSI: Double
    public var totalSeconds: Double
    public var sampleIntervalSec: Double
    public var zoneSeconds: [String: Double]
    public var zonePct: [String: Double]
    public var timeAbove1Seconds: Double
    public var timeAbove1Pct: Double
    public var timeHighSeconds: Double
    public var timeHighPct: Double
}

public struct PhysioThermoProfile {
    public var maxCoreTemp: Double = 0.0
    public var minCoreTemp: Double = 0.0
    public var deltaCoreTemp: Double = 0.0
    public var deltaPer10min: Double = 0.0
    public var timeTo38_0: Double? = nil
    public var timeTo38_5: Double? = nil
    public var peakHSI: Double = 0.0
    public var meanHSI: Double = 0.0
    public var heatTolerance: String = "unknown"
    public var classificationColor: String = "#808080"
    public var mechanismDescription: String = ""
    public var hrEfConnection: String = ""
    public var recommendations: [String] = []
    public var dataPoints: Int = 0
    public var confidence: Double = 0.0
}

public struct PhysioCardiacDriftProfile {
    public var efStart: Double = 0.0
    public var efEnd: Double = 0.0
    public var deltaEfAbs: Double = 0.0
    public var deltaEfPct: Double = 0.0
    public var efVsTempSlope: Double = 0.0
    public var tempAt10pctDrop: Double? = nil
    public var hsiPeak: Double = 0.0
    public var smo2DriftPct: Double = 0.0
    public var hrDriftPct: Double = 0.0
    public var driftClassification: String = "unknown"
    public var driftType: String = "unknown"
    public var classificationColor: String = "#808080"
    public var mechanismDescription: String = ""
    public var keySignalsSummary: String = ""
    public var trainingImplications: [String] = []
    public var dataPoints: Int = 0
    public var confidence: Double = 0.0
}

public struct PhysioCardiovascularMetrics {
    public var pulsePower: Double = 0.0
    public var efficiencyFactor: Double = 0.0
    public var hrDriftPct: Double = 0.0
    public var hrRecovery1min: Double? = nil
    public var cciAvg: Double = 0.0
    public var cciBreakpointWatts: Double? = nil
    public var cciBreakpointHR: Double? = nil
    public var efficiencyStatus: String = "unknown"
    public var efficiencyConfidence: Double = 0.0
    public var interpretation: String = ""
    public var recommendations: [[String: String]] = []
    public var cciProfile: [[String: Double]] = []
}

public struct PhysioSessionEfficiency {
    public var date: String = ""
    public var overallEf: Double = 0
    public var zone1Ef: Double = 0
    public var zone2Ef: Double = 0
    public var zone3Ef: Double = 0
    public var zone4Ef: Double = 0
    public var zone5Ef: Double = 0
    public var efStart: Double = 0
    public var efEnd: Double = 0
    public var efDeltaPct: Double = 0
    public init(date: String = "", overallEf: Double = 0, zone1Ef: Double = 0, zone2Ef: Double = 0, zone3Ef: Double = 0, zone4Ef: Double = 0, zone5Ef: Double = 0, efStart: Double = 0, efEnd: Double = 0, efDeltaPct: Double = 0) {
        self.date = date
        self.overallEf = overallEf
        self.zone1Ef = zone1Ef
        self.zone2Ef = zone2Ef
        self.zone3Ef = zone3Ef
        self.zone4Ef = zone4Ef
        self.zone5Ef = zone5Ef
        self.efStart = efStart
        self.efEnd = efEnd
        self.efDeltaPct = efDeltaPct
    }
}

public struct PhysioEfficiencyTrend {
    public var sessions: [PhysioSessionEfficiency]
    public var overallTrendSlope: Double
    public var overallTrendR: Double
    public var direction: String
    public var zoneTrends: [String: Double]
}

// MARK: - Fueling / nutrition types

public struct PhysioFuelingStep {
    public var timeMin: Double
    public var action: String
    public var carbG: Double
    public var fluidMl: Double
    public var sodiumMg: Double
    public var glycogenBalance: Double
    public var notes: String
}

public struct PhysioFuelingPlan {
    public var durationHours: Double
    public var targetPower: Double
    public var weight: Double
    public var carbIntakeGH: Double
    public var sodiumMgH: Double
    public var fluidMlH: Double
    public var glycogenStoresG: Double
    public var planSteps: [PhysioFuelingStep] = []
}

public struct PhysioGlycogenResult {
    public var choGPerHour: Double
    public var choBase: Double
    public var totalModifier: Double
    public var intensityPct: Double
    public var breakdown: [String: Double]
    public var warnings: [String]
}

// MARK: - HRV / quality / interpretation / misc result types

public struct PhysioDFAResult {
    public var time: [Double] = []
    public var alpha1: [Double] = []
    public var rmssd: [Double] = []
    public var sdnn: [Double] = []
    public var meanRR: [Double] = []
}

public struct PhysioHRVQuality {
    public var isUncertain: Bool
    public var reasons: [String]
    public var qualityGrade: String
}

public struct PhysioQualityResult {
    public var score: Double
    public var isValid: Bool
    public var issues: [String]
}

public struct PhysioProtocolResult {
    public var isValid: Bool
    public var issues: [String]
    public var protocolType: String? = nil
    public var stepsDetected: Int? = nil
    public var powerRange: (Double, Double)? = nil
    public var notes: [String] = []
    public var slope: Double? = nil
    public var rSquared: Double? = nil
}

public struct PhysioInterpretationResult {
    public var diagnostics: [String] = []
    public var prescriptions: [String] = []
    public var warnings: [String] = []
    public var uncertainties: [String] = []
    public var conflicts: [String] = []
    public var dataQualityNote: String = ""
    public var isValid: Bool = true
    public var confidenceLevel: String = "high"

    public func getSummary() -> String {
        if confidenceLevel == "low" { return "❓ Interpretacja niepewna - dane niskiej jakości" }
        if confidenceLevel == "medium" { return "⚠️ Interpretacja z zastrzeżeniami" }
        return "✅ Interpretacja wiarygodna"
    }
}

public struct PhysioOcclusionProfile {
    public var occlusionIndex: Double = 0.0
    public var regressionSlope: Double = 0.0
    public var regressionR2: Double = 0.0
    public var smo2Baseline: Double = 0.0
    public var torqueAtBaseline: Double = 0.0
    public var torqueAtMinus10: Double = 0.0
    public var torqueAtMinus20: Double = 0.0
    public var classification: String = "unknown"
    public var classificationColor: String = "#808080"
    public var mechanismDescription: String = ""
    public var ridingStyleImpact: String = ""
    public var trainingRecommendations: [String] = []
    public var dataPoints: Int = 0
    public var confidence: Double = 0.0
}

public struct PhysioPlateauResult {
    public var metricName: String
    public var isPlateaued: Bool
    public var plateauStartDate: String?
    public var confidence: Double
    public var weeksSinceChange: Double
    public var rateCiLower: Double
    public var rateCiUpper: Double
    public var description: String
}

public struct PhysioCanonicalMetric {
    public var value: Double = 0.0
    public var source: String = "none"
    public var confidence: Double = 0.0
    public var alternatives: [String: Double] = [:]
    public func isValid() -> Bool { value > 0 && source != "none" }

    public func toDict() -> [String: Any] {
        var alternativesOut: [String: Double] = [:]
        for (key, v) in alternatives {
            alternativesOut[key] = PhysioMath.pyRound(v, 2)
        }
        return [
            "value": PhysioMath.pyRound(value, 2),
            "source": source,
            "confidence": PhysioMath.pyRound(confidence, 2),
            "alternatives": alternativesOut
        ]
    }
}

public struct PhysioCanonicalPhysiology {
    public var vo2max = PhysioCanonicalMetric()
    public var vlamax = PhysioCanonicalMetric()
    public var cpWatts = PhysioCanonicalMetric()
    public var ftpWatts = PhysioCanonicalMetric()
    public var weightKg = PhysioCanonicalMetric()
    public var pmaxWatts = PhysioCanonicalMetric()
    public var wPrimeKj = PhysioCanonicalMetric()
    public init() {}
}

public struct PhysioTrainingSession {
    public var name: String = ""
    public var powerRange: String = ""
    public var duration: String = ""
    public var adaptationGoal: String = ""
    public var expectedSmo2: String = ""
    public var expectedHR: String = ""
    public var expectedVE: String = ""
    public var failureCriteria: String = ""
    public var frequency: String = ""
    public init() {}
}

public struct PhysioTrainingBlock {
    public var name: String = ""
    public var durationWeeks: Int = 6
    public var primaryFocus: String = ""
    public var sessions: [PhysioTrainingSession] = []
    public var kpiProgress: [String] = []
    public var kpiRegress: [String] = []
    public init() {}
}

public struct PhysioMetabolicProfile {
    public var vo2max: Double = 0.0
    public var vo2maxSource: String = "unknown"
    public var vo2maxConfidence: Double = 0.0
    public var vlamax: Double = 0.0
    public var cpWatts: Double = 0.0
    public var ftpWatts: Double = 0.0
    public var wPrimeKj: Double = 0.0
    public var vo2maxVlamaxRatio: Double = 0.0
    public var anaerobicReservePct: Double = 0.0
    public var phenotype: String = "unknown"
    public var limiter: String = "unknown"
    public var limiterConfidence: Double = 0.0
    public var adaptationTarget: String = "unknown"
    public var strategyInterpretation: String = ""
    public init() {}
}

public struct PhysioMetabolicStrategy {
    public var profile = PhysioMetabolicProfile()
    public var trainingBlock = PhysioTrainingBlock()
    public init() {}
}

public struct PhysioMetrics {
    public var avgWatts: Double = 0.0
    public var avgHR: Double = 0.0
    public var avgCadence: Double = 0.0
    public var avgVent: Double = 0.0
    public var avgRR: Double = 0.0
    public var powerHR: Double = 0.0
    public var efFactor: Double = 0.0
    public var workAboveCPkJ: Double = 0.0
}

public struct PhysioDriftMetrics {
    public var hrDriftSlope: Double?
    public var hrDriftPvalue: Double?
    public var smo2Slope: Double?
    public var smo2Pvalue: Double?
    public var correlationPowerHR: Double?
    public var correlationPowerSmo2: Double?
    public var segmentDurationMin: Double
    public var avgPower: Double
}
