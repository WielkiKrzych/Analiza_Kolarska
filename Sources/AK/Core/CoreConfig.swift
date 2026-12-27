import Foundation

/// Default configuration values ported from `modules/config.py` that the Core
/// import/validation/preprocessing path uses.
public enum CoreConfig {
    public static let minDFLength = 10
    public static let validationMaxWatts: Double = 3000
    public static let validationMaxHR: Double = 250
    public static let validationMaxCadence: Double = 250
    public static let validationRequiredColumns: [String] = ["time"]
    public static let validationDataColumns: [String] = ["power", "hr", "cadence", "smo2"]

    public static let rollingWindow5Min = 300
    public static let rollingWindow30s = 30
    public static let rollingWindow60s = 60
    public static let smoothWindow = 30
    public static let smoothWindowShort = 5
    public static let resampleThreshold = 10000
    public static let resampleStep = 5
    public static let minWattsActive = 10
    public static let minHRActive = 40
    public static let minRecordsForRolling = 30
}
