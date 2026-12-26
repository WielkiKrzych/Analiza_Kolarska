import Foundation

/// Preprocessing ported from `modules/calculations/data_processing.py:process_data`.
///
/// Steps (in the same order as the Python implementation):
/// 1. ensure numeric `time`, drop rows with invalid time, sort by time;
/// 2. detect recording pauses (time delta > 30 s);
/// 3. linearly interpolate raw numeric columns (limit 30, then ffill/bfill),
///    except `heat_strain_index` (a recorded sensor series where 0 is valid);
/// 4. resample to 1-second bins anchored at the first timestamp;
/// 5. interpolate resampled gaps (limit 30, ffill 5, bfill 5), except
///    `heat_strain_index`;
/// 6. restore NaN inside detected pauses so gaps are not bridged;
/// 7. add trailing rolling means (30 s and 5 s) for the canonical series.
///
/// Non-finite timestamps/values are treated as missing. A time span too large
/// to resample safely falls back to the sorted original rows (the same
/// fallback Python uses when resampling raises), so pathological gaps never
/// allocate unbounded grids.
public enum CorePreprocessor {
    public static let gapThresholdSeconds: Double = 30.0
    public static let interpolationLimit = 30
    public static let forwardBackwardEdgeLimit = 5
    public static let smoothWindowLong = 30
    public static let smoothWindowShort = 5
    public static let nonInterpolatedColumns: Set<String> = ["heat_strain_index"]

    /// Upper bound for the 1 Hz resampling grid. Normal sessions stay far below
    /// this; larger spans use the sorted-rows fallback instead of huge arrays.
    static let maxResampledBins = 250_000

    /// Contract-keyed series that get `_smooth` / `_smooth_5s` columns
    /// (Python list: watts, heartrate, cadence, smo2, torque,
    /// core_temperature, skin_temperature, velocity_smooth, tymebreathrate,
    /// tymeventilation, thb).
    public static let smoothedColumns: [String] = [
        "power", "hr", "cadence", "smo2", "torque", "core_temperature",
        "skin_temperature", "velocity_smooth", "tymebreathrate", "ve", "thb"
    ]

    public static func process(_ ride: Ride) -> Ride {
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

        // Stable sort by time (ties keep source row order).
        let sortedIndices = validIndices.sorted { lhs, rhs in
            let lt = rawTime[lhs]
            let rt = rawTime[rhs]
            if lt == rt { return lhs < rhs }
            return lt < rt
        }
        let sortedTime = sortedIndices.map { rawTime[$0] }
        let gaps = detectTimeGaps(sortedTime)

        // Raw columns aligned with sorted time, then interpolated (except HSI).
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

        // Resample onto 1-second bins anchored at the first timestamp.
        let anchor = sortedTime[0]
        let lastTime = sortedTime[sortedTime.count - 1]
        let span = lastTime - anchor
        let adjustedSpan = span + 1e-9
        guard span.isFinite,
              span >= 0,
              adjustedSpan.isFinite,
              adjustedSpan < Double(maxResampledBins) else {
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

        // Restore NaNs inside detected recording pauses for every numeric
        // column except time/time_min. Both gaps and the resampled time axis
        // are sorted, so one forward pass is enough.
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

        // Trailing rolling means (window 30 / 5, min_periods = 1).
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

    /// `_detect_time_gaps`: gaps where consecutive sorted timestamps differ by
    /// more than `gapThresholdSeconds` (strictly greater).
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
}
