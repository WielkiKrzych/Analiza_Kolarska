import Foundation

/// Converts the shared `Ride` contract (canonical keys `power`, `hr`, `ve`, ...)
/// into the Python reference column names used by the ported History code
/// (`watts`, `heartrate`, `tymeventilation`, ...).
enum HistoryRideAdapter {
    static func rawColumns(from ride: Ride) -> [String: [Double]] {
        var mapped: [String: [Double]] = [:]
        for (rawKey, values) in ride.columns {
            let key = rawKey.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            mapped[key] = values
        }

        if let power = mapped.removeValue(forKey: "power") {
            mapped["watts"] = power
        } else if let watts = mapped["watts"] {
            mapped["watts"] = watts
        }
        if let hr = mapped.removeValue(forKey: "hr") {
            mapped["heartrate"] = hr
        }
        if let ve = mapped.removeValue(forKey: "ve") {
            mapped["tymeventilation"] = ve
        }

        let n = mapped.values.map(\.count).max() ?? 0
        if mapped["time"] == nil || (mapped["time"]?.isEmpty ?? true) {
            mapped["time"] = (0..<n).map { Double($0) }
        }
        let finalCount = max(n, mapped["time"]?.count ?? 0)
        if finalCount == 0 { return [:] }
        for (key, arr) in mapped where arr.count < finalCount {
            mapped[key] = arr + Array(repeating: Double.nan, count: finalCount - arr.count)
        }
        return mapped
    }
}

/// Session preprocessing ported from `modules/calculations/data_processing.py:process_data`.
enum HistoryProcessing {
    static let gapThresholdSeconds: Double = 30.0
    static let interpolationLimit = 30
    static let edgeFillLimit = 5
    static let smoothWindowLong = 30
    static let smoothWindowShort = 5
    static let resampleThreshold = 10000
    static let resampleStep = 5

    static let smoothedColumns: [String] = [
        "watts", "heartrate", "cadence", "smo2", "torque", "core_temperature",
        "skin_temperature", "velocity_smooth", "tymebreathrate", "tymeventilation", "thb"
    ]

    static let nonInterpolatedColumns: Set<String> = ["heat_strain_index"]

    static func processData(_ input: [String: [Double]]) -> HistoryTable {
        let n = input.values.map(\.count).max() ?? 0
        if n == 0 { return HistoryTable(columns: [:], count: 0) }

        var columns: [String: [Double]] = [:]
        for (key, arr) in input {
            if arr.count < n {
                columns[key] = arr + Array(repeating: Double.nan, count: n - arr.count)
            } else {
                columns[key] = arr
            }
        }
        let time = columns["time"] ?? (0..<n).map { Double($0) }

        var order: [Int] = []
        order.reserveCapacity(n)
        for i in 0..<n where time[i].isFinite { order.append(i) }
        if order.isEmpty {
            var empty: [String: [Double]] = [:]
            for key in columns.keys { empty[key] = [] }
            return HistoryTable(columns: empty, count: 0)
        }
        order.sort { lhs, rhs in
            if time[lhs] == time[rhs] { return lhs < rhs }
            return time[lhs] < time[rhs]
        }
        let sortedTime = order.map { time[$0] }

        var gaps: [(Double, Double)] = []
        if sortedTime.count > 1 {
            for i in 1..<sortedTime.count {
                let diff = sortedTime[i] - sortedTime[i - 1]
                if diff > gapThresholdSeconds {
                    gaps.append((sortedTime[i - 1], sortedTime[i]))
                }
            }
        }

        var sorted: [String: [Double]] = [:]
        sorted.reserveCapacity(columns.count)
        for (key, arr) in columns {
            var values = order.map { arr[$0] }
            if !nonInterpolatedColumns.contains(key) {
                values = HistoryMath.linearInterpolateForwardLimited(values, limit: interpolationLimit)
                values = HistoryMath.ffillAll(values)
                values = HistoryMath.bfillAll(values)
            }
            sorted[key] = values
        }
        sorted["time"] = sortedTime

        // Resample onto 1-second bins anchored at the Unix second boundary
        // (pandas TimedeltaIndex.resample("1s") floors sub-second timestamps).
        let startSec = Int(sortedTime[0].rounded(.down))
        let endSec = Int(sortedTime[sortedTime.count - 1].rounded(.down))
        let binCount = max(1, endSec - startSec + 1)

        var binForRow: [Int] = []
        binForRow.reserveCapacity(sortedTime.count)
        for value in sortedTime {
            var bin = Int(value.rounded(.down)) - startSec
            if bin < 0 { bin = 0 }
            if bin >= binCount { bin = binCount - 1 }
            binForRow.append(bin)
        }

        var resampled: [String: [Double]] = [:]
        resampled.reserveCapacity(sorted.count)
        for (key, arr) in sorted {
            var sums = Array(repeating: 0.0, count: binCount)
            var counts = Array(repeating: 0, count: binCount)
            for row in arr.indices {
                let value = arr[row]
                if value.isNaN { continue }
                let bin = binForRow[row]
                sums[bin] += value
                counts[bin] += 1
            }
            var column = Array(repeating: Double.nan, count: binCount)
            for bin in 0..<binCount where counts[bin] > 0 {
                column[bin] = sums[bin] / Double(counts[bin])
            }
            if !nonInterpolatedColumns.contains(key) {
                column = HistoryMath.linearInterpolateForwardLimited(column, limit: interpolationLimit)
                column = HistoryMath.ffillLimited(column, limit: edgeFillLimit)
                column = HistoryMath.bfillLimited(column, limit: edgeFillLimit)
            }
            resampled[key] = column
        }

        let resampledTime = (0..<binCount).map { Double(startSec + $0) }

        // Restore NaNs inside detected recording pauses before smoothing.
        if !gaps.isEmpty {
            for key in resampled.keys where key != "time" && key != "time_min" {
                guard var column = resampled[key] else { continue }
                for i in 0..<column.count {
                    let t = resampledTime[i]
                    for gap in gaps where t > gap.0 && t < gap.1 {
                        column[i] = Double.nan
                        break
                    }
                }
                resampled[key] = column
            }
        }

        resampled["time"] = resampledTime
        resampled["time_min"] = resampledTime.map { $0 / 60.0 }

        for base in smoothedColumns {
            guard let series = resampled[base] else { continue }
            resampled["\(base)_smooth"] = HistoryMath.rollingMean(
                series, window: smoothWindowLong, minPeriods: 1
            )
            resampled["\(base)_smooth_5s"] = HistoryMath.rollingMean(
                series, window: smoothWindowShort, minPeriods: 1
            )
        }

        return HistoryTable(columns: resampled, count: binCount)
    }

    /// `services/session_analysis.py:resample_dataframe` — every 5th row above 10k rows.
    static func resampleForDisplay(_ table: HistoryTable) -> HistoryTable {
        guard table.count > resampleThreshold else { return table }
        var out: [String: [Double]] = [:]
        for (key, arr) in table.columns {
            var subset: [Double] = []
            var i = 0
            while i < arr.count {
                subset.append(arr[i])
                i += resampleStep
            }
            out[key] = subset
        }
        return HistoryTable(columns: out, count: (table.count + resampleStep - 1) / resampleStep)
    }

    /// Full displayed pipeline for a ride: process_data + step-5 resample above 10k rows.
    static func processedDisplay(from ride: Ride) -> HistoryTable {
        let raw = HistoryRideAdapter.rawColumns(from: ride)
        return resampleForDisplay(processData(raw))
    }

    /// `modules/calculations/power.py:calculate_normalized_power`.
    static func normalizedPower(_ watts: [Double], window: Int = 30) -> Double {
        guard !watts.isEmpty else { return 0.0 }
        let rolling = HistoryMath.rollingMean(watts, window: window, minPeriods: 1)
        let fourth = rolling.map { $0.isNaN ? Double.nan : pow($0, 4) }
        let avg = HistoryMath.nanMean(fourth)
        if !avg.isNaN {
            let value = pow(avg, 0.25)
            if !value.isNaN && value.isFinite { return value }
        }
        let fallback = HistoryMath.nanMean(watts)
        return fallback.isNaN ? 0.0 : fallback
    }

    /// `calculate_metrics` subset used by history import and the AI Coach fallback fields.
    struct BasicMetrics {
        var avgWatts: Double
        var avgHr: Double
        var avgCadence: Double
        var avgVent: Double
        var avgRr: Double
        var powerHr: Double
        var efFactor: Double
        var workAboveCpKj: Double
    }

    static func calculateMetrics(_ table: HistoryTable, cp: Double) -> BasicMetrics {
        let nonEmpty = table.count > 0
        let avgWatts = nonEmpty ? meanOrZero(table, "watts") : 0.0
        let avgHr = nonEmpty ? meanOrZero(table, "heartrate") : 0.0
        let avgCadence = nonEmpty ? meanOrZero(table, "cadence") : 0.0
        let avgVent = nonEmpty ? meanOrZero(table, "tymeventilation") : 0.0
        let avgRr = nonEmpty ? meanOrZero(table, "tymebreathrate") : 0.0
        let powerHr = avgHr > 0 ? avgWatts / avgHr : 0.0
        let npEst = avgWatts * 1.05
        let efFactor = avgHr > 0 ? npEst / avgHr : 0.0

        var workAboveCpKj = 0.0
        if table.has("watts") {
            let t = table.values("time")
            let w = table.values("watts")
            if t.count == w.count, !w.isEmpty {
                var dt = Array(repeating: 0.0, count: w.count)
                if w.count > 1 {
                    for i in 1..<w.count { dt[i] = t[i] - t[i - 1] }
                    if w.count > 1 {
                        if w.count > 2 {
                            dt[0] = dt[1] > 0 ? dt[1] : HistoryMath.median(Array(dt[1...]))
                        } else {
                            dt[0] = dt[1] > 0 ? dt[1] : 1.0
                        }
                    }
                } else {
                    dt[0] = 1.0
                }
                var energy = 0.0
                for i in 0..<w.count {
                    let excess = max(w[i] - cp, 0.0)
                    if excess.isFinite && dt[i].isFinite {
                        energy += excess * dt[i]
                    }
                }
                workAboveCpKj = energy / 1000.0
            } else if !w.isEmpty {
                let excess: [Double] = w.map { max($0 - cp, 0.0) }
                workAboveCpKj = HistoryMath.nanMeanOrZero(excess) * Double(w.count) / 1000.0
            }
        }

        return BasicMetrics(
            avgWatts: avgWatts,
            avgHr: avgHr,
            avgCadence: avgCadence,
            avgVent: avgVent,
            avgRr: avgRr,
            powerHr: powerHr,
            efFactor: efFactor,
            workAboveCpKj: workAboveCpKj
        )
    }

    static func meanOrZero(_ table: HistoryTable, _ key: String) -> Double {
        guard table.has(key), table.count > 0 else { return 0.0 }
        let value = HistoryMath.nanMean(table.values(key))
        return value.isNaN ? 0.0 : value
    }

    /// `df[col].rolling(window, min_periods=window).mean().max()` as Optional.
    static func maxRollingMean(_ values: [Double], window: Int) -> Double? {
        guard values.count >= window else { return nil }
        let rolling = HistoryMath.rollingMean(values, window: window, minPeriods: window)
        let best = HistoryMath.nanMax(rolling)
        return best.isNaN ? nil : best
    }

    /// `services/data_validation.py:validate_dataframe` (numeric Ride input).
    static func validateRaw(_ raw: [String: [Double]]) -> String? {
        let keys = Set(raw.keys)
        let rowCount = raw.values.map(\.count).max() ?? 0
        if rowCount == 0 {
            return "Plik jest pusty lub nie udało się go wczytać."
        }
        if !keys.contains("time") {
            return "Brak wymaganej kolumny: 'time'"
        }
        let dataColumns = ["watts", "heartrate", "cadence", "smo2", "power"]
        if !dataColumns.contains(where: { keys.contains($0) }) {
            return "Brak wymaganych kolumn danych. Oczekiwane przynajmniej jedna z: ['watts', 'heartrate', 'cadence', 'smo2', 'power']"
        }
        if !keys.contains("watts") {
            return "Plik musi zawierać kolumnę mocy ('watts')."
        }
        if rowCount < 10 {
            return "Za mało danych (\(rowCount) rekordów). Minimum: 10."
        }
        if let time = raw["time"] {
            let hasValidTime = time.contains { !$0.isNaN }
            if !hasValidTime {
                return "Kolumna 'time' zawiera same wartości puste (NaN)."
            }
        }

        var failures: [String] = []
        if let watts = raw["watts"] {
            let maxW = HistoryMath.nanMax(watts)
            if maxW > 3000 {
                failures.append("Moc maksymalna (\(HistoryMath.formatFixed(maxW, 0)) W) przekracza limit (3000 W). Sprawdź jednostki.")
            }
        }
        if let hr = raw["heartrate"] {
            let maxHr = HistoryMath.nanMax(hr)
            if maxHr > 250 {
                failures.append("Tętno maksymalne (\(HistoryMath.formatFixed(maxHr, 0)) bpm) przekracza limit (250 bpm).")
            }
        }
        if let cadence = raw["cadence"] {
            let maxCad = HistoryMath.nanMax(cadence)
            if maxCad > 250 {
                failures.append("Kadencja (\(HistoryMath.formatFixed(maxCad, 0)) rpm) przekracza limit (250 rpm).")
            }
        }
        if !failures.isEmpty {
            return "Błędy walidacji danych:\n" + failures.joined(separator: "\n")
        }
        return nil
    }
}
