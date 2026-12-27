import Foundation

/// Canonical column names shared by every Swift module.
///
/// The data model keeps only numeric series (`[Double]`). Column names are
/// normalized once, on construction, to the contract keys:
/// `time` (seconds), `power`, `hr`, `cadence`, `smo2`, `ve`, `temp`, and
/// lowercase names for everything else. Missing values are `Double.nan`;
/// a missing column reads as `[]`.
public struct Ride: Equatable, Sendable {
    public var columns: [String: [Double]]
    public var name: String
    /// True when the ride has already gone through the full `process_data`
    /// pipeline (1 s resampling, pause-gap masking, smoothing) and must not be
    /// preprocessed a second time.
    internal var isProcessed = false

    public init(columns: [String: [Double]], name: String) {
        let normalized = CoreColumnAliases.normalizedColumnsForRide(columns)
        let rowCount = normalized.values.map(\.count).max() ?? 0
        var aligned: [String: [Double]] = [:]
        aligned.reserveCapacity(normalized.count)
        for (key, values) in normalized {
            if values.count < rowCount {
                aligned[key] = values + Array(repeating: Double.nan, count: rowCount - values.count)
            } else {
                aligned[key] = values
            }
        }
        self.columns = aligned
        self.name = name
    }

    /// Number of rows/records in the ride.
    public var rowCount: Int {
        columns.values.map(\.count).max() ?? 0
    }

    public subscript(_ key: String) -> [Double] {
        let lowered = CoreColumnAliases.normalizedHeader(key)
        if let exact = columns[lowered] {
            return exact
        }
        let canonical = CoreColumnAliases.canonicalName(for: key)
        return columns[canonical] ?? []
    }

    /// True when the column is present (aliases resolve to canonical keys).
    public func hasColumn(_ key: String) -> Bool {
        let lowered = CoreColumnAliases.normalizedHeader(key)
        if columns[lowered] != nil {
            return true
        }
        return columns[CoreColumnAliases.canonicalName(for: key)] != nil
    }
}

/// Athlete and analysis settings shared by all tabs.
///
/// Core fields mirror the values every module needs directly. The remaining
/// sidebar parameters live in `extra` under their Python-side keys
/// (`rider_height`, `rider_age`, `is_male`, `vt1_watts`, `vt2_watts`,
/// `vt1_vent`, `vt2_vent`, `crank_length`). `wPrime` is stored in joules.
public struct Settings: Equatable, Sendable {
    public var ftp: Double
    public var weight: Double
    public var cp: Double
    public var wPrime: Double
    public var maxHR: Double
    public var extra: [String: Double]

    /// Defaults mirror the hardcoded values in the Python app:
    /// `modules/settings.py` (weight, height, age, sex, CP, W', VT1/VT2, crank)
    /// plus the explicit FTP default from the Thermal tab (275 W) and the
    /// calculation-layer max-HR default (185 bpm).
    public init() {
        self.ftp = 275.0
        self.weight = 97.0
        self.cp = 380.0
        self.wPrime = 15600.0
        self.maxHR = 185.0
        self.extra = [
            CoreSettingKey.riderHeight: 180.0,
            CoreSettingKey.riderAge: 30.0,
            CoreSettingKey.isMale: 1.0,
            CoreSettingKey.vt1Watts: 310.0,
            CoreSettingKey.vt2Watts: 360.0,
            CoreSettingKey.vt1Vent: 73.0,
            CoreSettingKey.vt2Vent: 105.0,
            CoreSettingKey.crankLength: 165.0
        ]
    }
}

/// Keys used inside `Settings.extra`, matching the Python parameter names.
public enum CoreSettingKey {
    public static let riderHeight = "rider_height"
    public static let riderAge = "rider_age"
    public static let isMale = "is_male"
    public static let vt1Watts = "vt1_watts"
    public static let vt2Watts = "vt2_watts"
    public static let vt1Vent = "vt1_vent"
    public static let vt2Vent = "vt2_vent"
    public static let crankLength = "crank_length"
}

public extension Settings {
    static let defaultRiderHeight = 180.0
    static let defaultRiderAge = 30.0
    static let defaultIsMale = 1.0
    static let defaultVT1Watts = 310.0
    static let defaultVT2Watts = 360.0
    static let defaultVT1Vent = 73.0
    static let defaultVT2Vent = 105.0
    static let defaultCrankLength = 165.0

    var riderHeight: Double {
        get { extra[CoreSettingKey.riderHeight] ?? Self.defaultRiderHeight }
        set { extra[CoreSettingKey.riderHeight] = newValue }
    }

    var riderAge: Double {
        get { extra[CoreSettingKey.riderAge] ?? Self.defaultRiderAge }
        set { extra[CoreSettingKey.riderAge] = newValue }
    }

    /// Boolean wrapper over `extra["is_male"]` (1 = male, 0 = female).
    var isMale: Bool {
        get { (extra[CoreSettingKey.isMale] ?? Self.defaultIsMale) > 0.5 }
        set { extra[CoreSettingKey.isMale] = newValue ? 1.0 : 0.0 }
    }

    var vt1Watts: Double {
        get { extra[CoreSettingKey.vt1Watts] ?? Self.defaultVT1Watts }
        set { extra[CoreSettingKey.vt1Watts] = newValue }
    }

    var vt2Watts: Double {
        get { extra[CoreSettingKey.vt2Watts] ?? Self.defaultVT2Watts }
        set { extra[CoreSettingKey.vt2Watts] = newValue }
    }

    var vt1Vent: Double {
        get { extra[CoreSettingKey.vt1Vent] ?? Self.defaultVT1Vent }
        set { extra[CoreSettingKey.vt1Vent] = newValue }
    }

    var vt2Vent: Double {
        get { extra[CoreSettingKey.vt2Vent] ?? Self.defaultVT2Vent }
        set { extra[CoreSettingKey.vt2Vent] = newValue }
    }

    var crankLength: Double {
        get { extra[CoreSettingKey.crankLength] ?? Self.defaultCrankLength }
        set { extra[CoreSettingKey.crankLength] = newValue }
    }
}
