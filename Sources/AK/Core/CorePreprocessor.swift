import Foundation

/// Preprocessing 1 Hz — port z Swift `CorePreprocessor`.
///
/// Implementacja deleguje obliczenia do Rust przez C ABI FFI (see
/// `AKCoreFFI.swift`). Przy błędzie FFI fallbackuje na oryginalną
/// implementację Swift poniżej, aby zachować pełną funkcjonalność.
public enum CorePreprocessor {
    public static let gapThresholdSeconds: Double = 30.0
    public static let interpolationLimit = 30
    public static let forwardBackwardEdgeLimit = 5
    public static let smoothWindowLong = 30
    public static let smoothWindowShort = 5
    public static let nonInterpolatedColumns: Set<String> = ["heat_strain_index"]

    public static let smoothedColumns: [String] = [
        "power", "hr", "cadence", "smo2", "torque", "core_temperature",
        "skin_temperature", "velocity_smooth", "tymebreathrate", "ve", "thb"
    ]

    /// Główna funkcja preprocessing — odpowiada Swift `CorePreprocessor.process(_:)`.
    /// Deleguje do Rust przez FFI.
    public static func process(_ ride: Ride) -> Ride {
        do {
            var akRide = try AKRide(name: ride.name)
            for key in ride.columns.keys {
                try akRide.addColumn(key: key, values: ride.columns[key] ?? [])
            }
            var processed = akRide
            try processed.preprocess()

            let columns = processed.allColumns()
            var result = Ride(columns: columns, name: processed.name)
            result.isProcessed = true
            return result
        } catch {
            return processSwift(ride)
        }
    }

    /// Wykrywa przerwy w nagrywaniu (czas delta > gapThresholdSeconds).
    static func detectTimeGaps(_ sortedTime: [Double]) -> [(start: Double, end: Double)] {
        guard sortedTime.count > 1 else { return [] }
        var gaps: [(start: Double, end: Double)] = []
        for index in 1..<sortedTime.count {
            let diff = sortedTime[index] - sortedTime[index - 1]
            if diff > gapThresholdSeconds {
                gaps.append((sortedTime[index - 1], sortedTime[index]))
            }
        }
        return gaps
    }

    // MARK: - Fallback (oryginalna implementacja Swift)

    private static func processSwift(_ ride: Ride) -> Ride {
        let rowCount = ride.rowCount
        let dataKeys = ride.columns.keys
            .filter { $0 != "time" && $0 != "time_min" }
            .sorted()

        guard rowCount > 0 else {
            return makeEmptyResult(rideName: ride.name, dataKeys: dataKeys)
        }

        let rawTime: [Double]
        if let time = ride.columns["time"], time.count == rowCount {
            rawTime = time
        } else {
            rawTime = (0..<rowCount).map { Double($0) }
        }

        let validIndices = (0..<rowCount).filter { rawTime[$0].isFinite }
        guard !validIndices.isEmpty else {
            return makeEmptyResult(rideName: ride.name, dataKeys: dataKeys)
        }

        let sortedIndices = validIndices.sorted { lhs, rhs in
            let lt = rawTime[lhs]
            let rt = rawTime[rhs]
            if lt == rt { return lhs < rhs }
            return lt < rt
        }
        let sortedTime = sortedIndices.map { rawTime[$0] }
        let gaps = detectTimeGaps(sortedTime)

        var rawColumns: [String: [Double]] = [:]
        rawColumns.reserveCapacity(dataKeys.count)
        for key in dataKeys {
            let source = ride.columns[key]!
            var values = sortedIndices.map { index -> Double in
                guard index < source.count else { return Double.nan }
                let value = source[index]
                return value.isFinite ? value : Double.nan
            }
            if !nonInterpolatedColumns.contains(key) {
                values = CoreNumericSeries.linearInterpolateForwardLimited(
                    values, limit: interpolationLimit
                )
                values = CoreNumericSeries.bfillAll(CoreNumericSeries.ffillAll(values))
            }
            rawColumns[key] = values
        }

        let anchor = sortedTime[0]
        let lastTime = sortedTime[sortedTime.count - 1]
        let span = lastTime - anchor
        let adjustedSpan = span + 1e-9
        guard span.isFinite,
              span >= 0,
              adjustedSpan.isFinite,
              adjustedSpan < Double(250_000) else {
            return makeFallbackResult(
                rideName: ride.name, sortedTime: sortedTime, columns: rawColumns
            )
        }
        let lastBin = Int(adjustedSpan.rounded(.down))
        let binCount = lastBin + 1

        var binForRow: [Int] = []
        binForRow.reserveCapacity(sortedTime.count)
        for value in sortedTime {
            let rawBin = ((value - anchor) + 1e-9).rounded(.down)
            let clampedBin = min(max(rawBin, 0.0), Double(lastBin))
            var bin = Int(clampedBin)
            if bin < 0 { bin = 0 }
            if bin > lastBin { bin = lastBin }
            binForRow.append(bin)
        }

        var resampled: [String: [Double]] = [:]
        resampled.reserveCapacity(dataKeys.count)
        for key in dataKeys {
            let values = rawColumns[key]!
            var sums = Array(repeating: 0.0, count: binCount)
            var means = Array(repeating: Double.nan, count: binCount)
            var counts = Array(repeating: 0, count: binCount)
            for row in values.indices {
                let value = values[row]
                guard value.isFinite else { continue }
                let bin = binForRow[row]
                let previousCount = counts[bin]
                sums[bin] += value
                if previousCount == 0 {
                    means[bin] = value
                } else {
                    let total = Double(previousCount + 1)
                    let candidate = means[bin] * (Double(previousCount) / total) + value / total
                    if candidate.isFinite {
                        means[bin] = candidate
                    } else {
                        let half = means[bin] / 2.0 + value / 2.0
                        means[bin] = half.isFinite ? half : means[bin]
                    }
                }
                counts[bin] = previousCount + 1
            }
            var column = Array(repeating: Double.nan, count: binCount)
            for bin in 0..<binCount where counts[bin] > 0 {
                if sums[bin].isFinite {
                    column[bin] = sums[bin] / Double(counts[bin])
                } else {
                    column[bin] = means[bin]
                }
            }
            if !nonInterpolatedColumns.contains(key) {
                column = CoreNumericSeries.linearInterpolateForwardLimited(
                    column, limit: interpolationLimit
                )
                column = CoreNumericSeries.ffillLimited(
                    column, limit: forwardBackwardEdgeLimit
                )
                column = CoreNumericSeries.bfillLimited(
                    column, limit: forwardBackwardEdgeLimit
                )
            }
            resampled[key] = column
        }

        let time = (0..<binCount).map { anchor + Double($0) }

        if !gaps.isEmpty {
            for key in dataKeys {
                var column = resampled[key]!
                var gapIndex = 0
                for index in time.indices {
                    while gapIndex < gaps.count && time[index] >= gaps[gapIndex].end {
                        gapIndex += 1
                    }
                    if gapIndex >= gaps.count { break }
                    if time[index] > gaps[gapIndex].start {
                        column[index] = Double.nan
                    }
                }
                resampled[key] = column
            }
        }

        for base in smoothedColumns {
            guard let series = resampled[base] else { continue }
            resampled["\(base)_smooth"] = CoreNumericSeries.rollingMean(
                series, window: smoothWindowLong, minPeriods: 1
            )
            resampled["\(base)_smooth_5s"] = CoreNumericSeries.rollingMean(
                series, window: smoothWindowShort, minPeriods: 1
            )
        }

        resampled["time"] = time
        resampled["time_min"] = time.map { $0 / 60.0 }
        return Ride(columns: resampled, name: ride.name)
    }

    private static func makeFallbackResult(
        rideName: String,
        sortedTime: [Double],
        columns: [String: [Double]]
    ) -> Ride {
        var output = columns
        output["time"] = sortedTime
        output["time_min"] = sortedTime.map { $0 / 60.0 }
        for base in smoothedColumns {
            guard let series = output[base] else { continue }
            output["\(base)_smooth"] = CoreNumericSeries.rollingMean(
                series, window: smoothWindowLong, minPeriods: 1
            )
            output["\(base)_smooth_5s"] = CoreNumericSeries.rollingMean(
                series, window: smoothWindowShort, minPeriods: 1
            )
        }
        return Ride(columns: output, name: rideName)
    }

    private static func makeEmptyResult(rideName: String, dataKeys: [String]) -> Ride {
        var columns: [String: [Double]] = [:]
        for key in dataKeys {
            columns[key] = []
        }
        for base in smoothedColumns where columns[base] != nil {
            columns["\(base)_smooth"] = []
            columns["\(base)_smooth_5s"] = []
        }
        columns["time"] = []
        columns["time_min"] = []
        return Ride(columns: columns, name: rideName)
    }
}
