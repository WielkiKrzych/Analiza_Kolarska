import Foundation

/// Canonical column aliases ported from `modules/utils.py`
/// (`_COLUMN_ALIAS_INDEX`) and `modules/calculations/column_aliases.py`.
///
/// Alias priority is deterministic and independent of dictionary iteration:
/// a column that already has its canonical name always wins; otherwise the
/// first matching alias in the ordered list is renamed.
public enum CoreColumnAliases {
    /// Canonical name -> ordered aliases (canonical name first).
    /// Contract keys differ from the Python canonical keys:
    /// `hr` (was heartrate), `power` (was watts), `ve` (was tymeventilation).
    public static let groups: [(canonical: String, aliases: [String])] = [
        ("hr", [
            "hr", "heartrate", "heart rate", "heart_rate", "heart-rate",
            "heart_rate_bpm", "heartrate_bpm", "hr_bpm", "bpm", "pulse", "tętno"
        ]),
        ("power", [
            "power", "watts", "pwr", "moc", "w", "power_w", "power_watts"
        ]),
        ("cadence", [
            "cadence", "cad", "rpm", "cadence_rpm"
        ]),
        ("core_temperature", [
            "core_temperature", "core temperature", "core_temp", "core temp", "temp_central"
        ]),
        ("skin_temperature", [
            "skin_temperature", "skin temperature", "skin_temp", "skin temp"
        ]),
        // Heat Strain Index recorded by the CORE sensor (0-10). "temp" is
        // ambient temperature and must never map to core temperature.
        ("heat_strain_index", [
            "heat_strain_index", "heatstrainindex", "heat strain index", "hsi"
        ]),
        ("ve", [
            "ve", "tymeventilation", "ventilation", "vent"
        ]),
        ("tymebreathrate", [
            "tymebreathrate", "breath rate", "breathing rate", "respiration rate", "br", "rr"
        ]),
        ("thb", [
            "thb", "total_hemoglobin", "total hemoglobin"
        ]),
        ("distance", [
            "distance", "distance_m"
        ])
    ]

    private static let aliasToCanonical: [String: String] = {
        var map: [String: String] = [:]
        for group in groups {
            for alias in group.aliases where map[alias] == nil {
                map[alias] = group.canonical
            }
        }
        return map
    }()

    /// Lowercase + strip, as `normalize_columns_pandas` does.
    public static func normalizedHeader(_ raw: String) -> String {
        raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let smoothSuffixes = ["_smooth_5s", "_smooth_ultra", "_smooth"]

    /// Resolve one column name to its canonical contract key.
    /// Derived preprocessing columns keep their suffix, e.g.
    /// `watts_smooth` -> `power_smooth`, `heartrate_smooth` -> `hr_smooth`.
    public static func canonicalName(for raw: String) -> String {
        let lowered = normalizedHeader(raw)
        if let canonical = aliasToCanonical[lowered] {
            return canonical
        }
        for suffix in smoothSuffixes where lowered.hasSuffix(suffix) {
            let base = String(lowered.dropLast(suffix.count))
            if let canonical = aliasToCanonical[base] {
                return canonical + suffix
            }
            break
        }
        return lowered
    }

    /// Normalize a dictionary of columns: lowercase, resolve aliases and
    /// collisions deterministically. Canonical columns win over aliases.
    public static func normalizedColumns(_ columns: [String: [Double]]) -> [String: [Double]] {
        // Lowercase/strip keys deterministically (sorted raw key breaks ties
        // when two source headers differ only by case/whitespace).
        var lowered: [String: [Double]] = [:]
        for rawKey in columns.keys.sorted() {
            let key = normalizedHeader(rawKey)
            if lowered[key] == nil, let values = columns[rawKey] {
                lowered[key] = values
            }
        }

        var output = lowered

        for group in groups {
            let canonical = group.canonical
            // An existing column with the canonical key (or a smoother variant)
            // wins; aliases then stay under their lowercased names, matching
            // `normalize_columns_pandas` ("existing canonical column wins").
            if output[canonical] != nil {
                continue
            }
            if let match = group.aliases.first(where: { $0 != canonical && output[$0] != nil }),
               let values = output.removeValue(forKey: match) {
                output[canonical] = values
            }
        }

        return output
    }

    /// Same as `normalizedColumns`, but also canonicalizes derived smooth
    /// columns (`watts_smooth` -> `power_smooth`, etc.).
    static func normalizedColumnsForRide(_ columns: [String: [Double]]) -> [String: [Double]] {
        var lowered: [String: [Double]] = [:]
        for rawKey in columns.keys.sorted() {
            let key = normalizedHeader(rawKey)
            if lowered[key] == nil, let values = columns[rawKey] {
                lowered[key] = values
            }
        }

        // First, rename suffixed derivatives using the base canonical mapping.
        // Keys already using the canonical base stay in `plain` and win over
        // alias-derived duplicates.
        var suffixed: [String: [Double]] = [:]
        var plain: [String: [Double]] = [:]
        for key in lowered.keys.sorted() {
            guard let values = lowered[key] else { continue }
            var moved = false
            for suffix in smoothSuffixes where key.hasSuffix(suffix) {
                let base = String(key.dropLast(suffix.count))
                if let mapped = aliasToCanonical[base] {
                    let target = mapped + suffix
                    if target != key {
                        if suffixed[target] == nil {
                            suffixed[target] = values
                        }
                        moved = true
                    }
                    break
                }
            }
            if !moved {
                plain[key] = values
            }
        }

        var output = normalizedColumns(plain)
        for (key, values) in suffixed where output[key] == nil {
            output[key] = values
        }
        return output
    }

    /// HRV value cleaning from `modules/utils.py:_clean_hrv_value`.
    /// Plain numbers pass through; colon-separated values become their mean;
    /// empty / "nan" / non-numeric become NaN.
    public static func cleanHRVValue(_ raw: String) -> Double {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value == "nan" || value.isEmpty {
            return .nan
        }
        if value.contains(":") {
            let rawParts = value.split(separator: ":", omittingEmptySubsequences: true)
            guard !rawParts.isEmpty else { return .nan }
            var parts: [Double] = []
            parts.reserveCapacity(rawParts.count)
            for part in rawParts {
                let cleaned = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let number = Double(cleaned), number.isFinite else { return .nan }
                parts.append(number)
            }
            let sum = parts.reduce(0, +)
            if sum.isFinite {
                return sum / Double(parts.count)
            }
            let divisor = Double(parts.count)
            let scaledMean = parts.reduce(0.0) { $0 + $1 / divisor }
            return scaledMean.isFinite ? scaledMean : .nan
        }
        return parseFiniteDouble(value)
    }

    static func parseFiniteDouble(_ raw: String) -> Double {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .nan
        }
        guard let value = Double(trimmed), value.isFinite else {
            return .nan
        }
        return value
    }
}
