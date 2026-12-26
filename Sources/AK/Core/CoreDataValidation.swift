import Foundation

/// Data validation ported from `services/data_validation.py:validate_dataframe`.
///
/// Swift `Ride` only holds `Double` arrays, so the Python dtype/non-numeric
/// conversion step is represented by NaN values from the importer.
public enum CoreDataValidation {
    /// Returns `(isValid, errorMessage)`; the message is empty when valid.
    public static func validate(_ ride: Ride) -> (isValid: Bool, message: String) {
        if ride.columns.isEmpty || ride.rowCount == 0 {
            return (false, "Plik jest pusty lub nie udało się go wczytać.")
        }

        for required in CoreConfig.validationRequiredColumns where !ride.hasColumn(required) {
            return (false, "Brak wymaganej kolumny: '\(required)'")
        }

        if !CoreConfig.validationDataColumns.contains(where: { ride.hasColumn($0) }) {
            return (
                false,
                "Brak wymaganych kolumn danych. Oczekiwane przynajmniej jedna z: \(CoreConfig.validationDataColumns)"
            )
        }

        // Power is mandatory: the whole pipeline reads the power column.
        guard ride.hasColumn("power") else {
            return (false, "Plik musi zawierać kolumnę mocy ('power').")
        }

        if ride.rowCount < CoreConfig.minDFLength {
            return (
                false,
                "Za mało danych (\(ride.rowCount) rekordów). Minimum: \(CoreConfig.minDFLength)."
            )
        }

        if ride.hasColumn("time") {
            let time = ride["time"]
            // Ride stores parsed numbers only; an all-NaN time column comes
            // from non-numeric values (e.g. "string") or an empty column.
            if time.allSatisfy({ $0.isNaN }) {
                return (false, "Kolumna 'time' musi być liczbowa.")
            }
        }

        var validationFailures: [String] = []

        if let invalid = invalidNumericColumn(ride, key: "power") {
            return (false, invalid)
        }
        if let maxWatts = nonNaNMax(ride["power"]), maxWatts > CoreConfig.validationMaxWatts {
            validationFailures.append(
                "Moc maksymalna (\(CoreFormatting.fixed(maxWatts, 0)) W) przekracza limit (\(Int(CoreConfig.validationMaxWatts)) W). Sprawdź jednostki."
            )
        }

        if let invalid = invalidNumericColumn(ride, key: "hr") {
            return (false, invalid)
        }
        if let maxHR = nonNaNMax(ride["hr"]), maxHR > CoreConfig.validationMaxHR {
            validationFailures.append(
                "Tętno maksymalne (\(CoreFormatting.fixed(maxHR, 0)) bpm) przekracza limit (\(Int(CoreConfig.validationMaxHR)) bpm)."
            )
        }

        if let invalid = invalidNumericColumn(ride, key: "cadence") {
            return (false, invalid)
        }
        if let maxCadence = nonNaNMax(ride["cadence"]),
           maxCadence > CoreConfig.validationMaxCadence {
            validationFailures.append(
                "Kadencja (\(CoreFormatting.fixed(maxCadence, 0)) rpm) przekracza limit (\(Int(CoreConfig.validationMaxCadence)) rpm)."
            )
        }

        if !validationFailures.isEmpty {
            return (false, "Błędy walidacji danych:\n" + validationFailures.joined(separator: "\n"))
        }

        return (true, "")
    }

    private static func invalidNumericColumn(_ ride: Ride, key: String) -> String? {
        guard ride.hasColumn(key) else { return nil }
        let values = ride[key]
        if values.allSatisfy({ $0.isNaN }) {
            return "Kolumna '\(key)' zawiera nieprawidłowe dane (nie-liczbowe)."
        }
        return nil
    }

    private static func nonNaNMax(_ values: [Double]) -> Double? {
        var result: Double?
        for value in values where !value.isNaN {
            if let current = result {
                if value > current { result = value }
            } else {
                result = value
            }
        }
        return result
    }
}
