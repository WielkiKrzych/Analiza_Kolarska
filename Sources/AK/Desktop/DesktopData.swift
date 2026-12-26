import Foundation
import CryptoKit

// MARK: - Constants (mirrors modules/config.py, calculations/common.py, heat_strain.py)

enum AKDConstants {
    static let minSamplesActive = 60
    static let minSamplesZ2Drift = 300
    static let minWattsDecoupling = 50.0
    static let minHRDecoupling = 60.0
    static let windowLong = 30
    static let windowShort = 5
    static let minRecordsForRolling = 30
    static let gapThresholdSeconds = 30.0
    static let resampleThreshold = 10000
    static let resampleStep = 5
    static let maxSampleGapSeconds = 30.0
    static let hsiZoneLabels = [
        "Brak/niski (0–0.9)",
        "Niski-umiarkowany (1–2.9)",
        "Umiarkowany-wysoki (3–6.9)",
        "Wysoki (7+)"
    ]
    static let hsiZoneBounds: [Double] = [1.0, 3.0, 7.0]
    static let smoothColumns = [
        "watts", "heartrate", "cadence", "smo2", "torque", "core_temperature",
        "skin_temperature", "velocity_smooth", "tymebreathrate", "tymeventilation", "thb"
    ]
    static let defaultPDCDurations = [1, 5, 10, 15, 30, 60, 120, 300, 600, 1200, 2400, 3600]
}

// MARK: - Input frame (Python-side column names mapped from the Core Ride)

struct AKDInputFrame {
    var columns: [String: [Double]]
    var n: Int

    func has(_ name: String) -> Bool { columns[name] != nil }
    func col(_ name: String) -> [Double]? { columns[name] }
}

enum AKDFrameBuilder {
    /// Ordered alias lists; the first present key wins.
    static let canonicalAliases: [(name: String, aliases: [String])] = [
        ("watts", ["power", "watts", "pwr"]),
        ("heartrate", ["hr", "heartrate", "heart_rate", "hr_bpm", "bpm"]),
        ("cadence", ["cadence", "cad"]),
        ("smo2", ["smo2"]),
        ("tymeventilation", ["ve", "tymeventilation", "ventilation"]),
        ("tymebreathrate", ["tymebreathrate", "breathrate", "breath_rate", "br"]),
        ("thb", ["thb"]),
        ("heat_strain_index", ["heat_strain_index", "heatstrainindex", "heat strain index", "hsi"]),
        ("torque", ["torque"]),
        ("core_temperature", ["core_temperature"]),
        ("skin_temperature", ["skin_temperature"]),
        ("velocity_smooth", ["velocity_smooth"]),
        ("time", ["time"])
    ]

    static func frame(from ride: Ride) -> AKDInputFrame {
        // Normalize keys deterministically (lowercase, trimmed); canonical keys already
        // follow the Core contract, other columns keep their lowercase names.
        var lower: [String: [Double]] = [:]
        for rawKey in ride.columns.keys.sorted() {
            guard let values = ride.columns[rawKey] else { continue }
            let key = rawKey.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if lower[key] == nil {
                lower[key] = values
            }
        }

        var consumed = Set<String>()
        var columns: [String: [Double]] = [:]

        for entry in canonicalAliases {
            if let match = entry.aliases.first(where: { lower[$0] != nil }), let values = lower[match] {
                columns[entry.name] = values
                consumed.insert(match)
            }
        }

        // Keep remaining columns under lowercase names.
        for (key, values) in lower {
            if consumed.contains(key) { continue }
            if columns[key] == nil && !canonicalAliases.contains(where: { $0.name == key }) {
                columns[key] = values
            }
        }

        var n = 0
        for values in columns.values { n = max(n, values.count) }
        if n == 0 {
            return AKDInputFrame(columns: [:], n: 0)
        }

        // Align every column to n rows (NaN padding), like pandas column alignment.
        for key in Array(columns.keys) {
            guard let values = columns[key] else { continue }
            if values.count < n {
                columns[key] = values + Array(repeating: Double.nan, count: n - values.count)
            } else if values.count > n {
                columns[key] = Array(values[0..<n])
            }
        }
        if columns["time"] == nil {
            columns["time"] = (0..<n).map { Double($0) }
        }
        return AKDInputFrame(columns: columns, n: n)
    }
}

// MARK: - Processed frame

struct AKDProcessed {
    var columns: [String: [Double]]
    var n: Int

    func has(_ name: String) -> Bool { columns[name] != nil }
    func col(_ name: String) -> [Double]? { columns[name] }
    var time: [Double] { columns["time"] ?? [] }

    static let empty = AKDProcessed(columns: ["time": [], "time_min": []], n: 0)

    func rowIndices(where predicate: (Int) -> Bool) -> [Int] {
        var out: [Int] = []
        for i in 0..<n where predicate(i) { out.append(i) }
        return out
    }

    func resampledByStride(_ stride: Int) -> AKDProcessed {
        if stride <= 1 || n <= stride { return self }
        var out: [String: [Double]] = [:]
        for (key, values) in columns {
            var picked: [Double] = []
            var i = 0
            while i < values.count {
                picked.append(values[i])
                i += stride
            }
            out[key] = picked
        }
        return AKDProcessed(columns: out, n: (n + stride - 1) / stride)
    }
}

enum AKDProcessing {

    /// Port of modules/calculations/data_processing.py::process_data.
    static func processData(_ frame: AKDInputFrame) -> AKDProcessed {
        let n = frame.n
        if n == 0 {
            var cols: [String: [Double]] = [:]
            for (k, _) in frame.columns { cols[k] = [] }
            cols["time"] = []
            cols["time_min"] = []
            return AKDProcessed(columns: cols, n: 0)
        }
        let rawTime = frame.columns["time"] ?? (0..<n).map { Double($0) }

        // Drop rows with NaN time, sort by time (stable).
        var order: [Int] = []
        order.reserveCapacity(n)
        for i in 0..<n where !rawTime[i].isNaN { order.append(i) }
        order.sort { a, b in
            let ta = rawTime[a]
            let tb = rawTime[b]
            if ta != tb { return ta < tb }
            return a < b
        }
        if order.isEmpty {
            var cols: [String: [Double]] = [:]
            for (k, _) in frame.columns { cols[k] = [] }
            cols["time"] = []
            cols["time_min"] = []
            return AKDProcessed(columns: cols, n: 0)
        }

        let times = order.map { rawTime[$0] }

        // Detect recording pauses [prev, cur] with gap > 30s.
        var gaps: [(Double, Double)] = []
        if times.count > 1 {
            for i in 1..<times.count {
                if times[i] - times[i - 1] > AKDConstants.gapThresholdSeconds {
                    gaps.append((times[i - 1], times[i]))
                }
            }
        }

        // Pull numeric columns in sorted-row order; linear interpolate (limit 30) + ffill + bfill.
        var sortedCols: [String: [Double]] = [:]
        for (key, values) in frame.columns {
            var col = [Double](repeating: Double.nan, count: order.count)
            for (pos, src) in order.enumerated() {
                col[pos] = src < values.count ? values[src] : Double.nan
            }
            if key != "heat_strain_index" {
                col = AKDMath.interpolateLimitFfillBfill(col, limit: AKDConstants.gapThresholdSecondsInt)
            }
            sortedCols[key] = col
        }

        // Resample to 1 s bins anchored at the first timestamp.
        let start = times[0]
        let last = times[times.count - 1]
        let binCount = max(1, Int(floor((last - start) + 1e-9)) + 1)

        var resampled: [String: [Double]] = [:]
        var labels = [Double](repeating: 0.0, count: binCount)
        for k in 0..<binCount {
            labels[k] = start + Double(k)
        }

        for (key, values) in sortedCols {
            var sums = [Double](repeating: 0.0, count: binCount)
            var counts = [Int](repeating: 0, count: binCount)
            for (pos, t) in times.enumerated() {
                var k = Int(floor(t - start + 1e-9))
                if k < 0 { k = 0 }
                if k >= binCount { k = binCount - 1 }
                let v = pos < values.count ? values[pos] : Double.nan
                if !v.isNaN {
                    sums[k] += v
                    counts[k] += 1
                }
            }
            var out = [Double](repeating: Double.nan, count: binCount)
            for k in 0..<binCount where counts[k] > 0 {
                out[k] = sums[k] / Double(counts[k])
            }
            resampled[key] = out
        }

        // Second interpolation pass on resampled columns.
        var interpolated: [String: [Double]] = [:]
        for (key, values) in resampled {
            if key == "heat_strain_index" {
                interpolated[key] = values
                continue
            }
            var col = AKDMath.interpolateLinearLimit(values, limit: AKDConstants.gapThresholdSecondsInt)
            col = AKDMath.forwardFill(col, limit: 5)
            col = AKDMath.backwardFill(col, limit: 5)
            interpolated[key] = col
        }
        resampled = interpolated

        resampled["time"] = labels
        resampled["time_min"] = labels.map { $0 / 60.0 }

        // Restore NaN in gap regions so charts show breaks.
        if !gaps.isEmpty {
            let dataKeys = Array(resampled.keys.filter { $0 != "time" && $0 != "time_min" })
            for k in 0..<binCount {
                let t = labels[k]
                var inGap = false
                for (g0, g1) in gaps where t > g0 && t < g1 {
                    inGap = true
                    break
                }
                if inGap {
                    for key in dataKeys {
                        resampled[key]?[k] = Double.nan
                    }
                }
            }
        }

        let rowCount = binCount

        // Smooth columns: trailing rolling 30 s / 5 s with min_periods=1.
        for col in AKDConstants.smoothColumns {
            guard let values = resampled[col] else { continue }
            resampled["\(col)_smooth"] = AKDMath.rollingMean(
                values, window: AKDConstants.windowLong, minPeriods: 1, centered: false
            )
            resampled["\(col)_smooth_5s"] = AKDMath.rollingMean(
                values, window: AKDConstants.windowShort, minPeriods: 1, centered: false
            )
        }

        // CORE Heat Strain Index alias ("hsi"), matching thermal.calculate_heat_strain_index.
        if let hsi = validatedHSISeries(resampled) {
            resampled["hsi"] = hsi
        }

        return AKDProcessed(columns: resampled, n: rowCount)
    }

    static func applySmo2Ultra(_ processed: AKDProcessed) -> AKDProcessed {
        var out = processed
        guard let smo2 = out.columns["smo2"] else { return out }
        out.columns["smo2_smooth_ultra"] = AKDMath.rollingMean(
            smo2, window: 60, minPeriods: 1, centered: true
        )
        return out
    }

    // MARK: CORE Heat Strain Index summary (heat_strain.py)

    static let hsiAliasPriority = [
        "heat_strain_index", "heatstrainindex", "heat strain index", "hsi"
    ]

    static func findHSIColumn(_ columns: [String: [Double]]) -> String? {
        for alias in hsiAliasPriority {
            if columns[alias] != nil { return alias }
        }
        let lowerMap: [String: String] = Dictionary(
            columns.keys.map { ($0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for alias in hsiAliasPriority {
            if let match = lowerMap[alias.lowercased()] { return match }
        }
        return nil
    }

    /// Valid recorded HSI: values in [0, 10], everything else NaN; nil if no valid sample.
    static func validatedHSISeries(_ columns: [String: [Double]]) -> [Double]? {
        guard let hsiCol = findHSIColumn(columns), let values = columns[hsiCol] else { return nil }
        var out = [Double](repeating: Double.nan, count: values.count)
        var anyValid = false
        for i in 0..<values.count {
            let v = values[i]
            if v.isFinite && v >= 0.0 && v <= 10.0 {
                out[i] = v
                anyValid = true
            }
        }
        return anyValid ? out : nil
    }

    static func heatStrainSummary(_ columns: [String: [Double]]) -> AKDHeatStrainSummary? {
        guard let validated = validatedHSISeries(columns) else { return nil }
        var validPositions: [Int] = []
        var validValues: [Double] = []
        for (i, v) in validated.enumerated() where !v.isNaN {
            validPositions.append(i)
            validValues.append(v)
        }
        if validPositions.isEmpty { return nil }

        var weights: [Double]
        var interval = 1.0
        if let time = columns["time"], !time.isEmpty {
            var deltas: [Double] = []
            deltas.reserveCapacity(validPositions.count)
            if validPositions.count > 1 {
                for i in 1..<validPositions.count {
                    let a = validPositions[i - 1]
                    let b = validPositions[i]
                    var dt = (a < time.count && b < time.count) ? time[b] - time[a] : 0.0
                    if !dt.isFinite { dt = 0.0 }
                    if !(dt > 0 && dt <= AKDConstants.maxSampleGapSeconds) { dt = 0.0 }
                    deltas.append(dt)
                }
            }
            let positive = deltas.filter { $0 > 0 }
            interval = positive.isEmpty ? 1.0 : AKDMath.median(positive)
            weights = deltas
            weights.append(interval)
        } else {
            weights = [Double](repeating: 1.0, count: validPositions.count)
        }
        let totalSeconds = weights.reduce(0.0, +)
        if totalSeconds <= 0 { return nil }

        var zoneSeconds = [Double](repeating: 0.0, count: 4)
        var timeAbove1 = 0.0
        var timeHigh = 0.0
        for i in 0..<validValues.count {
            let v = validValues[i]
            let w = i < weights.count ? weights[i] : 0.0
            let zone: Int
            if v < 1.0 { zone = 0 }
            else if v < 3.0 { zone = 1 }
            else if v < 7.0 { zone = 2 }
            else { zone = 3 }
            zoneSeconds[zone] += w
            if v >= 1.0 { timeAbove1 += w }
            if v >= 7.0 { timeHigh += w }
        }
        let zonePct = zoneSeconds.map { AKDMath.pyRound($0 / totalSeconds * 100.0, 1) }
        return AKDHeatStrainSummary(
            peakHSI: AKDMath.pyRound(validValues.max() ?? 0.0, 1),
            meanHSI: AKDMath.pyRound(AKDMath.numpyMean(validValues), 1),
            totalSeconds: totalSeconds,
            sampleIntervalSec: interval,
            zoneSeconds: zoneSeconds,
            zonePct: zonePct,
            timeAbove1Seconds: timeAbove1,
            timeAbove1Pct: AKDMath.pyRound(timeAbove1 / totalSeconds * 100.0, 1),
            timeHighSeconds: timeHigh,
            timeHighPct: AKDMath.pyRound(timeHigh / totalSeconds * 100.0, 1)
        )
    }
}

extension AKDConstants {
    static let gapThresholdSecondsInt = 30
}

struct AKDHeatStrainSummary {
    var peakHSI: Double
    var meanHSI: Double
    var totalSeconds: Double
    var sampleIntervalSec: Double
    var zoneSeconds: [Double]
    var zonePct: [Double]
    var timeAbove1Seconds: Double
    var timeAbove1Pct: Double
    var timeHighSeconds: Double
    var timeHighPct: Double
}

// MARK: - Metrics (metrics.py + services/session_analysis.py)

struct AKDHeaderMetrics {
    var np: Double = 0.0
    var ifFactor: Double = 0.0
    var tss: Double = 0.0
    var workKj: Double = 0.0
}

struct AKDMetrics {
    var avgWatts: Double = 0.0
    var avgHR: Double = 0.0
    var avgCadence: Double = 0.0
    var avgVent: Double = 0.0
    var avgRR: Double = 0.0
    var powerHR: Double = 0.0
    var efFactor: Double = 0.0
    var workAboveCPKj: Double = 0.0
    var np: Double = 0.0
    var workKj: Double = 0.0
    var vlamaxEst: Double? = nil
    var vo2MaxEst: Double = 0.0
    var maxHSI: Double? = nil
}

enum AKDCalculations {

    static func meanOrZero(_ values: [Double]?) -> Double {
        guard let v = values, !v.isEmpty else { return 0.0 }
        let m = AKDMath.meanValid(v)
        return m.isNaN ? 0.0 : m
    }

    /// services/session_analysis.py::calculate_header_metrics
    static func headerMetrics(_ df: AKDProcessed, cp: Double) -> AKDHeaderMetrics {
        guard let watts = df.col("watts"), !watts.isEmpty, watts.count >= AKDConstants.minRecordsForRolling else {
            return AKDHeaderMetrics(np: 0, ifFactor: 0, tss: 0, workKj: 0)
        }
        let rolling = AKDMath.rollingMean(watts, window: 30, minPeriods: 1, centered: false)
        let pow4 = rolling.map { v -> Double in v.isNaN ? Double.nan : pow(v, 4.0) }
        // Python: rolling_pow4 is a pandas Series and np.mean(Series) dispatches
        // to Series.mean(skipna=True): NaNs from all-NaN rolling windows (gaps
        // > 30 s) are skipped, not propagated. Only an all-NaN mean falls back
        // to the skipna mean of watts.
        let avgPow4 = AKDMath.meanValid(pow4)
        var npVal: Double
        if avgPow4.isNaN {
            npVal = AKDMath.meanValid(watts)
        } else {
            npVal = pow(avgPow4, 0.25)
        }
        if npVal.isNaN { npVal = 0.0 }
        var ifVal = 0.0
        var tssVal = 0.0
        if cp > 0 {
            ifVal = npVal / cp
            let durationSec = Double(df.n)
            tssVal = (durationSec * npVal * ifVal) / (cp * 3600.0) * 100.0
        }
        let workKj = AKDMath.sumValid(watts) / 1000.0
        return AKDHeaderMetrics(np: npVal, ifFactor: ifVal, tss: tssVal, workKj: workKj)
    }

    /// modules/calculations/power.py::calculate_normalized_power
    static func normalizedPower(_ df: AKDProcessed) -> Double {
        guard let col = df.col("watts") ?? df.col("watts_smooth") else { return 0.0 }
        if col.isEmpty { return 0.0 }
        let rolling = AKDMath.rollingMean(col, window: 30, minPeriods: 1, centered: false)
        let pow4 = rolling.map { v -> Double in v.isNaN ? Double.nan : pow(v, 4.0) }
        let avgValid = AKDMath.meanValid(pow4)
        if avgValid.isNaN {
            let m = AKDMath.meanValid(col)
            return m.isNaN ? 0.0 : m
        }
        return pow(avgValid, 0.25)
    }

    /// modules/calculations/power.py::calculate_power_duration_curve
    static func powerDurationCurve(_ df: AKDProcessed, durations: [Int] = AKDConstants.defaultPDCDurations) -> [Int: Double?] {
        guard let watts = df.col("watts") else { return [:] }
        let n = watts.count
        let filled = watts.map { $0.isNaN ? 0.0 : $0 }
        var results: [Int: Double?] = [:]
        for duration in durations {
            if n < duration {
                results[duration] = nil
                continue
            }
            if let mmp = AKDMath.maxRollingMean(filled, window: duration, minPeriods: duration) {
                results[duration] = mmp
            } else {
                results[duration] = nil
            }
        }
        return results
    }

    /// modules/calculations/stamina.py::estimate_vlamax_from_pdc
    static func estimateVlamaxFromPDC(_ pdc: [Int: Double?], weight: Double) -> Double? {
        guard let p30 = pdc[30] ?? nil, let p300 = pdc[300] ?? nil else { return nil }
        if weight <= 0 { return nil }
        if p30 <= 0 || p300 <= 0 { return nil }
        let p30kg = p30 / weight
        let p300kg = p300 / weight
        let dropRatio = (p30kg - p300kg) / p30kg
        var est = 0.3 + (dropRatio - 0.20) * 2.5
        est = max(0.2, min(1.2, est))
        return AKDMath.pyRound(est, 2)
    }

    /// modules/calculations/metrics.py::calculate_metrics + extended metrics from services.
    static func calculateMetrics(_ df: AKDProcessed, cp: Double) -> AKDMetrics {
        var m = AKDMetrics()
        m.avgWatts = meanOrZero(df.col("watts"))
        m.avgHR = meanOrZero(df.col("heartrate"))
        m.avgCadence = meanOrZero(df.col("cadence"))
        m.avgVent = meanOrZero(df.col("tymeventilation"))
        m.avgRR = meanOrZero(df.col("tymebreathrate"))
        m.powerHR = m.avgHR > 0 ? m.avgWatts / m.avgHR : 0.0
        // Preliminary efficiency factor (overwritten by calculate_advanced_kpi in the pipeline).
        m.efFactor = m.avgHR > 0 ? (m.avgWatts * 1.05) / m.avgHR : 0.0

        if let watts = df.col("watts"), let t = df.col("time") {
            let w = Array(watts)
            if !w.isEmpty {
                var dt = [Double](repeating: 0.0, count: w.count)
                if w.count > 1 {
                    dt[0] = t.count > 1 ? t[1] - t[0] : 0.0
                    for i in 1..<w.count {
                        dt[i] = i < t.count ? t[i] - t[i - 1] : 0.0
                    }
                    if dt.count > 1 {
                        if dt[1] > 0 {
                            dt[0] = dt[1]
                        } else if dt.count > 2 {
                            dt[0] = AKDMath.median(Array(dt[1...]))
                        } else {
                            dt[0] = 1.0
                        }
                    }
                } else {
                    dt = [1.0]
                }
                // np.sum propagates NaN
                var energy = 0.0
                var hasNaN = false
                for i in 0..<w.count {
                    let diff = w[i] - cp
                    if diff.isNaN || dt[i].isNaN {
                        hasNaN = true
                        break
                    }
                    let excess = diff > 0 ? diff : 0.0
                    energy += excess * dt[i]
                }
                m.workAboveCPKj = hasNaN ? Double.nan : energy / 1000.0
            }
        }
        return m
    }

    /// modules/calculations/metrics.py::calculate_advanced_kpi
    static func advancedKPI(_ df: AKDProcessed) -> (decoupling: Double, efFactor: Double) {
        guard let ws = df.col("watts_smooth"), let hs = df.col("heartrate_smooth") else {
            return (0.0, 0.0)
        }
        let count = min(ws.count, hs.count)
        var active: [Int] = []
        for i in 0..<count where ws[i] > AKDConstants.minWattsDecoupling && hs[i] > AKDConstants.minHRDecoupling {
            active.append(i)
        }
        if active.count < AKDConstants.minSamplesActive { return (0.0, 0.0) }
        let mid = active.count / 2
        let first = Array(active[0..<mid])
        let second = Array(active[mid...])
        let hr1 = AKDMath.meanValid(first.map { hs[$0] })
        let hr2 = AKDMath.meanValid(second.map { hs[$0] })
        if hr1 == 0 || hr2 == 0 || hr1.isNaN || hr2.isNaN { return (0.0, 0.0) }
        let ef1 = AKDMath.meanValid(first.map { ws[$0] }) / hr1
        let ef2 = AKDMath.meanValid(second.map { ws[$0] }) / hr2
        if ef1 == 0 { return (0.0, 0.0) }
        let decoupling = ((ef1 - ef2) / ef1) * 100.0
        let ratios = active.map { ws[$0] / hs[$0] }
        let efFactor = AKDMath.meanValid(ratios)
        return (decoupling, efFactor.isNaN ? 0.0 : efFactor)
    }

    /// modules/calculations/metrics.py::calculate_z2_drift
    static func z2Drift(_ df: AKDProcessed, cp: Double) -> Double {
        guard let ws = df.col("watts_smooth"), let hs = df.col("heartrate_smooth") else { return 0.0 }
        let count = min(ws.count, hs.count)
        var rows: [Int] = []
        for i in 0..<count where ws[i] >= 0.55 * cp && ws[i] <= 0.75 * cp && hs[i] > 60 {
            rows.append(i)
        }
        if rows.count < AKDConstants.minSamplesZ2Drift { return 0.0 }
        let mid = rows.count / 2
        let first = Array(rows[0..<mid])
        let second = Array(rows[mid...])
        let hr1 = AKDMath.meanValid(first.map { hs[$0] })
        let hr2 = AKDMath.meanValid(second.map { hs[$0] })
        if hr1 == 0 || hr2 == 0 || hr1.isNaN || hr2.isNaN { return 0.0 }
        let ef1 = AKDMath.meanValid(first.map { ws[$0] }) / hr1
        let ef2 = AKDMath.meanValid(second.map { ws[$0] }) / hr2
        return ef1 != 0 ? ((ef1 - ef2) / ef1) * 100.0 : 0.0
    }

    /// modules/calculations/metrics.py::calculate_vo2max (Sitko et al. 2021)
    static func vo2maxSitko(mmp5min: Double?, weight: Double) -> Double {
        guard let mmp = mmp5min, !mmp.isNaN, weight > 0 else { return 0.0 }
        return 16.61 + 8.87 * (mmp / weight)
    }

    /// modules/calculations/metrics.py::calculate_trend (linear fit, evaluated at all x)
    static func trendLine(x: [Double], y: [Double]) -> [Double]? {
        let count = min(x.count, y.count)
        guard let fit = AKDMath.polyfit1(Array(x[0..<count]), Array(y[0..<count])) else { return nil }
        return (0..<count).map { fit.slope * x[$0] + fit.intercept }
    }

    /// services/session_analysis.py::calculate_extended_metrics (fields used by the UI)
    static func applyExtendedMetrics(
        _ metrics: inout AKDMetrics,
        df: AKDProcessed,
        weight: Double,
        efFactor: Double
    ) {
        if df.has("watts") {
            metrics.np = normalizedPower(df)

            if let t = df.col("time"), t.count > 1 {
                var diffs: [Double] = []
                diffs.reserveCapacity(t.count - 1)
                for i in 1..<t.count {
                    let d = t[i] - t[i - 1]
                    if !d.isNaN { diffs.append(d) }
                }
                let avgInterval: Double = diffs.isEmpty ? 1.0 : AKDMath.meanValid(diffs)
                let wSum = AKDMath.sumValid(df.col("watts") ?? [])
                metrics.workKj = wSum * (avgInterval.isNaN ? 1.0 : avgInterval) / 1000.0
            } else {
                metrics.workKj = AKDMath.sumValid(df.col("watts") ?? []) / 1000.0
            }

            let pdc = powerDurationCurve(df)
            metrics.vlamaxEst = estimateVlamaxFromPDC(pdc, weight: weight)

            let mmp5 = AKDMath.maxRollingMean(df.col("watts") ?? [], window: 300, minPeriods: 300)
            if let mmp = mmp5, mmp.isFinite, weight > 0 {
                let powerPerKg = mmp / weight
                let vo2Base = 10.8 * powerPerKg + 3.5
                if efFactor > 0 {
                    let geRatio = min(1.3, max(0.7, efFactor / 3.0))
                    let vo2Corrected = vo2Base / geRatio
                    metrics.vo2MaxEst = AKDMath.pyRound(vo2Corrected, 1)
                } else {
                    metrics.vo2MaxEst = AKDMath.pyRound(vo2Base, 1)
                }
            } else {
                metrics.vo2MaxEst = 0.0
            }
        }
        if let summary = AKDProcessing.heatStrainSummary(df.columns) {
            metrics.maxHSI = summary.peakHSI
        }
        metrics.efFactor = efFactor
    }
}

// MARK: - Session type classification (modules/domain/session_type.py)

enum AKDSessionType: Equatable {
    case rampTest
    case rampTestConditional
    case training
    case unknown

    var displayName: String {
        switch self {
        case .rampTest: return "Ramp Test"
        case .rampTestConditional: return "Ramp Test (warunkowo)"
        case .training: return "Training"
        case .unknown: return "Unknown"
        }
    }

    var emoji: String {
        switch self {
        case .rampTest: return "📈"
        case .rampTestConditional: return "⚠️"
        case .training: return "🚴"
        case .unknown: return "❓"
        }
    }
}

struct AKDRampClassification {
    var isRamp: Bool
    var confidence: Double
    var reason: String
    var criteriaMet: [String]
    var criteriaFailed: [String]
    var suggestedType: AKDSessionType?
}

enum AKDSessionClassifier {
    static let rampConfidenceThreshold = 0.75

    static func classifyRampTest(powerInput: [Double], stepDurationRange: (Int, Int) = (30, 60)) -> AKDRampClassification {
        let power = powerInput.filter { !$0.isNaN }
        let minDurationSec = 300
        if power.count < minDurationSec {
            return AKDRampClassification(
                isRamp: false,
                confidence: 0.0,
                reason: "Za mało danych (\(power.count)s < \(minDurationSec)s minimum)",
                criteriaMet: [],
                criteriaFailed: ["min_duration"],
                suggestedType: nil
            )
        }
        let powerArr = power
        var criteriaMet: [String] = []
        var criteriaFailed: [String] = []

        // Criterion 1: steps + monotonic increase
        let steps = detectPowerSteps(powerArr, durationRange: stepDurationRange)
        if steps.count < 3 {
            return AKDRampClassification(
                isRamp: false,
                confidence: 0.0,
                reason: "Wykryto tylko \(steps.count) kroków (minimum 3)",
                criteriaMet: [],
                criteriaFailed: ["min_steps"],
                suggestedType: nil
            )
        }
        let stepPowers = steps.map { $0.meanPower }
        var monotonicIncreases = 0
        if stepPowers.count > 1 {
            for i in 1..<stepPowers.count where stepPowers[i] > stepPowers[i - 1] {
                monotonicIncreases += 1
            }
        }
        let monotonicityRatio = stepPowers.count > 1
            ? Double(monotonicIncreases) / Double(stepPowers.count - 1)
            : 0.0
        if monotonicityRatio >= 0.8 {
            criteriaMet.append("monotonic_increase")
        } else {
            criteriaFailed.append("monotonic_increase")
        }

        // Criterion 2: constant step duration
        let stepDurations = steps.map { Double($0.duration) }
        let meanDuration = AKDMath.numpyMean(stepDurations)
        let durationStd = AKDMath.numpyStd(stepDurations)
        let durationCV = (meanDuration > 0 && !meanDuration.isNaN) ? durationStd / meanDuration : 1.0
        let minStep = Double(stepDurationRange.0)
        let maxStep = Double(stepDurationRange.1)
        let durationInRange = meanDuration >= minStep && meanDuration <= maxStep * 2.0
        if durationInRange && durationCV < 0.5 {
            criteriaMet.append("constant_step_duration")
        } else {
            criteriaFailed.append("constant_step_duration")
        }

        // Criterion 3: no recovery phases
        let recoveryPhases = detectRecoveryPhases(powerArr, thresholdPct: 0.20)
        if recoveryPhases == 0 {
            criteriaMet.append("no_recovery_phases")
        } else {
            criteriaFailed.append("no_recovery_phases")
        }

        // Criterion 4: exhaustion at end
        let exhaustion = detectExhaustionEnd(powerArr)
        if exhaustion {
            criteriaMet.append("exhaustion_end")
        } else {
            criteriaFailed.append("exhaustion_end")
        }

        let totalCriteria = 4
        let metCount = criteriaMet.count
        let confidence = Double(metCount) / Double(totalCriteria)
        var isRamp = confidence >= rampConfidenceThreshold
        let status: AKDSessionType
        let reason: String
        if metCount >= 3 {
            status = .rampTest
            reason = "Ramp Test wykryty (\(metCount)/\(totalCriteria) kryteriów)"
        } else if metCount == 2 && criteriaMet.contains("monotonic_increase") && criteriaMet.contains("no_recovery_phases") {
            status = .rampTestConditional
            reason = "Wykryto Ramp Test (warunkowo) - odchylenia w profilu (\(metCount)/\(totalCriteria))"
            isRamp = true
        } else {
            status = .training
            reason = "NIE jest Ramp Testem. Niespełnione: " + criteriaFailed.joined(separator: ", ")
        }
        return AKDRampClassification(
            isRamp: isRamp,
            confidence: confidence,
            reason: reason,
            criteriaMet: criteriaMet,
            criteriaFailed: criteriaFailed,
            suggestedType: status
        )
    }

    struct PowerStep {
        var start: Int
        var end: Int
        var meanPower: Double
        var duration: Int
    }

    static func detectPowerSteps(_ powerArr: [Double], durationRange: (Int, Int)) -> [PowerStep] {
        let n = powerArr.count
        let minDur = durationRange.0
        var window = min(30, n / 10)
        if window < 5 { window = 5 }
        // rolling(window, center=True).mean() with default min_periods=window, then bfill/ffill
        let rolled = AKDMath.rollingMean(powerArr, window: window, minPeriods: window, centered: true)
        let smoothed = AKDMath.backFillThenForwardFill(rolled)
        let gradient = AKDMath.gradient(smoothed)
        let stepThreshold = 0.5
        var stepStarts = [0]
        var inTransition = false
        if n > 1 {
            for i in 1..<n {
                if abs(gradient[i]) > stepThreshold && !inTransition {
                    inTransition = true
                } else if abs(gradient[i]) <= stepThreshold && inTransition {
                    inTransition = false
                    if i - stepStarts[stepStarts.count - 1] >= minDur {
                        stepStarts.append(i)
                    }
                }
            }
        }
        var steps: [PowerStep] = []
        for (idx, start) in stepStarts.enumerated() {
            let end = idx + 1 < stepStarts.count ? stepStarts[idx + 1] : n
            let duration = end - start
            if duration >= minDur && start < end {
                let meanPower = AKDMath.numpyMean(Array(powerArr[start..<end]))
                steps.append(PowerStep(start: start, end: end, meanPower: meanPower, duration: duration))
            }
        }
        return steps
    }

    static func detectRecoveryPhases(_ powerArr: [Double], thresholdPct: Double) -> Int {
        let window = 30
        let rolled = AKDMath.rollingMean(powerArr, window: window, minPeriods: window, centered: true)
        let smoothed = AKDMath.backFillThenForwardFill(rolled)
        let n = smoothed.count
        var recoveryCount = 0
        var i = 0
        while i < n - window {
            let current = smoothed[i]
            if current > 50 {
                var minFuture = Double.infinity
                var ok = true
                for k in i..<(i + window) {
                    let v = smoothed[k]
                    if v.isNaN { ok = false; break }
                    if v < minFuture { minFuture = v }
                }
                if ok && minFuture < current * (1.0 - thresholdPct) {
                    if i + 2 * window < n {
                        var sum = 0.0
                        var cnt = 0
                        for k in (i + window)..<(i + 2 * window) {
                            let v = smoothed[k]
                            if !v.isNaN {
                                sum += v
                                cnt += 1
                            }
                        }
                        if cnt > 0 && (sum / Double(cnt)) > minFuture * 1.1 {
                            recoveryCount += 1
                            i += 2 * window
                            continue
                        }
                    }
                }
            }
            i += 1
        }
        return recoveryCount
    }

    static func detectExhaustionEnd(_ powerArr: [Double]) -> Bool {
        let n = powerArr.count
        if n < 60 { return false }
        var endPortion = Int(Double(n) * 0.1)
        if endPortion < 30 { endPortion = 30 }
        var peakIdx = 0
        var peakPower = powerArr[0]
        for i in 1..<n where powerArr[i] > peakPower {
            peakPower = powerArr[i]
            peakIdx = i
        }
        if n - peakIdx < 10 { return false }
        let endMean = AKDMath.numpyMean(Array(powerArr[(n - endPortion)..<n]))
        let dropPct = peakPower > 0 ? (peakPower - endMean) / peakPower : 0.0
        return dropPct > 0.30
    }

    static func classifySessionType(_ frame: AKDInputFrame, filename: String) -> AKDSessionType {
        if frame.n == 0 { return .unknown }
        let filenameLower = filename.lowercased()
        if filenameLower.contains("ramp") { return .rampTest }
        if let power = frame.col("watts") {
            let valid = power.filter { !$0.isNaN }
            if valid.count >= 300 {
                let result = classifyRampTest(powerInput: valid)
                if result.isRamp, let suggested = result.suggestedType {
                    return suggested
                }
            }
        }
        if let power = frame.col("watts") {
            let valid = power.filter { !$0.isNaN }
            if !valid.isEmpty {
                let m = AKDMath.numpyMean(valid)
                if m > 0 { return .training }
            }
        }
        return .unknown
    }
}

// MARK: - Auto-save record (services/session_orchestrator.py::prepare_session_record + app.py)

enum AKDSessionAutosave {
    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", UInt32($0)) }.joined()
    }

    static func date(forFileName fileName: String) -> String {
        return HistoryImport.extractDateFromFilename(fileName)
            ?? HistoryDates.formatLocal(Date(), "yyyy-MM-dd")
    }

    static func mmp(_ watts: [Double]?, window: Int) -> Double? {
        guard let watts, watts.count >= window else { return nil }
        return AKDMath.maxRollingMean(watts, window: window, minPeriods: window)
    }

    static func averageRMSSD(_ df: AKDProcessed) -> Double? {
        guard let values = df.col("rmssd") ?? df.col("hrv"), !values.isEmpty else { return nil }
        let mean = AKDMath.meanValid(values)
        return mean.isNaN ? nil : mean
    }

    static func record(
        fileName: String,
        fileHash: String,
        pipeline: AKDPipelineResult,
        date: String? = nil
    ) -> HistorySessionRecord {
        let processed = pipeline.processed
        let watts = processed.col("watts")
        var maxHR = 0.0
        if let hr = processed.col("heartrate"), !hr.isEmpty {
            let value = AKDMath.maxValid(hr)
            if !value.isNaN { maxHR = value }
        }
        return HistorySessionRecord(
            date: date ?? AKDSessionAutosave.date(forFileName: fileName),
            filename: fileName,
            durationSec: processed.n,
            tss: pipeline.header.tss,
            np: pipeline.header.np,
            ifFactor: pipeline.header.ifFactor,
            avgWatts: pipeline.metrics.avgWatts,
            avgHr: pipeline.metrics.avgHR,
            maxHr: maxHR,
            workKj: pipeline.metrics.workKj,
            avgCadence: pipeline.metrics.avgCadence,
            mmp5s: mmp(watts, window: 5),
            mmp1m: mmp(watts, window: 60),
            mmp5m: mmp(watts, window: 300),
            mmp20m: mmp(watts, window: 1200),
            avgRmssd: averageRMSSD(processed),
            alertsCount: 0,
            extraMetrics: "{}",
            fileHash: fileHash
        )
    }
}

// MARK: - AI HR prediction (modules/ml_logic.py::predict_only on df_plot_resampled)

enum AKDAIPrediction {
    static func predict(resampled: AKDProcessed, modelURL: URL? = nil) -> [Double]? {
        let url = modelURL ?? HistoryPaths.modelURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let table = HistoryTable(columns: resampled.columns, count: resampled.n)
        return HistoryML.predictOnly(table: table, modelURL: url)
    }
}

// MARK: - Full session pipeline (services/session_orchestrator.py)

struct AKDPipelineResult {
    var rideName: String
    var hasRide: Bool
    var frame: AKDInputFrame
    var processed: AKDProcessed
    var resampled: AKDProcessed
    var physiologyRide: Ride
    var aiHR: [Double]?
    var header: AKDHeaderMetrics
    var metrics: AKDMetrics
    var decoupling: Double
    var driftZ2: Double
    var sessionType: AKDSessionType
    var rampClassification: AKDRampClassification?
    var heatStrain: AKDHeatStrainSummary?

    static let empty = AKDPipelineResult(
        rideName: "",
        hasRide: false,
        frame: AKDInputFrame(columns: [:], n: 0),
        processed: AKDProcessed.empty,
        resampled: AKDProcessed.empty,
        physiologyRide: Ride(columns: [:], name: ""),
        aiHR: nil,
        header: AKDHeaderMetrics(),
        metrics: AKDMetrics(),
        decoupling: 0.0,
        driftZ2: 0.0,
        sessionType: .unknown,
        rampClassification: nil,
        heatStrain: nil
    )
}

enum AKDPipeline {
    static func run(
        ride: Ride,
        hasRide: Bool,
        settings: Settings,
        modelURL: URL? = nil
    ) -> AKDPipelineResult {
        let frame = AKDFrameBuilder.frame(from: ride)
        let processedRaw = AKDProcessing.processData(frame)
        let header = AKDCalculations.headerMetrics(processedRaw, cp: settings.cp)

        var metrics = AKDCalculations.calculateMetrics(processedRaw, cp: settings.cp)
        let (decoupling, ef) = AKDCalculations.advancedKPI(processedRaw)
        let driftZ2 = AKDCalculations.z2Drift(processedRaw, cp: settings.cp)

        AKDCalculations.applyExtendedMetrics(&metrics, df: processedRaw, weight: settings.weight, efFactor: ef)
        let processed = AKDProcessing.applySmo2Ultra(processedRaw)
        var resampled = processed.n > AKDConstants.resampleThreshold
            ? processed.resampledByStride(AKDConstants.resampleStep)
            : processed
        let predicted = AKDAIPrediction.predict(resampled: resampled, modelURL: modelURL)
        let aiHR: [Double]? = (predicted?.count == resampled.n) ? predicted : nil
        if let aiHR { resampled.columns["ai_hr"] = aiHR }
        // Physiology consumes the already processed 1 s frame (df_plot): no second process_data.
        var physiologyRide = Ride(columns: processed.columns, name: ride.name)
        physiologyRide.isProcessed = true

        let sessionType = AKDSessionClassifier.classifySessionType(frame, filename: ride.name)
        var rampClassification: AKDRampClassification? = nil
        if let power = frame.col("watts") {
            let valid = power.filter { !$0.isNaN }
            if valid.count >= 300 {
                rampClassification = AKDSessionClassifier.classifyRampTest(powerInput: valid)
            }
        }
        let heatStrain = AKDProcessing.heatStrainSummary(processed.columns)

        return AKDPipelineResult(
            rideName: ride.name,
            hasRide: hasRide,
            frame: frame,
            processed: processed,
            resampled: resampled,
            physiologyRide: physiologyRide,
            aiHR: aiHR,
            header: header,
            metrics: metrics,
            decoupling: decoupling,
            driftZ2: driftZ2,
            sessionType: sessionType,
            rampClassification: rampClassification,
            heatStrain: heatStrain
        )
    }
}
