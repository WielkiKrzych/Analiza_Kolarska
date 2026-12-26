import Foundation

/// Column-oriented session data used by the Performance module.
/// Keys follow the Python reference column names (time, time_min, watts, heartrate, ...).
struct AKPerfFrame {
    var columns: [String: [Double]]
    var count: Int

    init(columns: [String: [Double]], count: Int) {
        self.columns = columns
        self.count = count
    }

    func has(_ key: String) -> Bool {
        return columns[key] != nil
    }

    func values(_ key: String) -> [Double] {
        return columns[key] ?? []
    }

    func value(_ key: String, at index: Int) -> Double {
        guard let arr = columns[key], index >= 0, index < arr.count else { return Double.nan }
        return arr[index]
    }

    var keys: [String] {
        return columns.keys.sorted()
    }

    mutating func set(_ key: String, _ values: [Double]) {
        columns[key] = values
    }

    static let nonInterpolatedColumns: Set<String> = ["heat_strain_index"]
    static let smoothColumns: [String] = [
        "watts", "heartrate", "cadence", "smo2", "torque", "core_temperature",
        "skin_temperature", "velocity_smooth", "tymebreathrate", "tymeventilation", "thb",
    ]
}

/// Raw columns converted from the shared `Ride` contract.
/// Contract keys: time (seconds), power, hr, cadence, smo2, ve, temp, rest lowercase.
struct AKPerfRawData {
    var columns: [String: [Double]]
    var order: [String]
    var count: Int

    init(ride: Ride) {
        var raw: [String: [Double]] = [:]
        for (key, value) in ride.columns {
            let normalized = key.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            raw[normalized] = value
        }

        var mapped: [String: [Double]] = [:]
        for (key, value) in raw {
            switch key {
            case "power", "hr", "ve":
                continue
            default:
                mapped[key] = value
            }
        }
        if let watts = raw["watts"] ?? raw["power"] {
            mapped["watts"] = watts
        }
        if let heartrate = raw["heartrate"] ?? raw["hr"] {
            mapped["heartrate"] = heartrate
        }
        if let ve = raw["tymeventilation"] ?? raw["ve"] {
            mapped["tymeventilation"] = ve
        }

        let maxCount = mapped.values.map { $0.count }.max() ?? 0
        let n = maxCount
        if !mapped.keys.contains("time") {
            mapped["time"] = (0..<n).map { Double($0) }
        }
        // Pad columns to a common length with NaN (Ride contract allows missing samples).
        for (key, arr) in mapped where arr.count < n {
            mapped[key] = arr + Array(repeating: Double.nan, count: n - arr.count)
        }
        self.columns = mapped
        self.order = mapped.keys.sorted()
        self.count = n
    }

    init(ride: Ride, preserveCanonicalTime: Bool) {
        self.init(ride: ride)
        _ = preserveCanonicalTime
    }

    func values(_ key: String) -> [Double] {
        return columns[key] ?? []
    }
}

enum AKPerfProcessor {

    /// Port of `modules/calculations/data_processing.py::process_data`.
    static func process(_ ride: Ride) -> AKPerfFrame {
        let raw = AKPerfRawData(ride: ride)
        let n = raw.count

        // 1. Ensure time, drop NaN time rows, sort by time.
        var time = raw.columns["time"] ?? (0..<n).map { Double($0) }
        if time.count < n { time += Array(repeating: Double.nan, count: n - time.count) }
        var order: [Int] = []
        for i in 0..<n where time[i].isFinite { order.append(i) }
        if order.isEmpty {
            var emptyCols: [String: [Double]] = [:]
            for key in raw.columns.keys { emptyCols[key] = [] }
            return AKPerfFrame(columns: emptyCols, count: 0)
        }
        order.sort { lhs, rhs in
            if time[lhs] == time[rhs] { return lhs < rhs }
            return time[lhs] < time[rhs]
        }
        let sortedTime = order.map { time[$0] }
        var sorted: [String: [Double]] = [:]
        for (key, arr) in raw.columns {
            var out = [Double]()
            out.reserveCapacity(order.count)
            for idx in order { out.append(idx < arr.count ? arr[idx] : Double.nan) }
            sorted[key] = out
        }
        sorted["time"] = sortedTime

        // 2. Detect recording gaps (> 30 s) before resampling.
        var gaps: [(Double, Double)] = []
        if sortedTime.count > 1 {
            for i in 1..<sortedTime.count {
                let diff = sortedTime[i] - sortedTime[i - 1]
                if diff.isFinite && diff > 30.0 {
                    gaps.append((sortedTime[i - 1], sortedTime[i]))
                }
            }
        }

        // 3. Pre-resample linear interpolation (limit=30), ffill/bfill for numeric columns.
        for key in Array(sorted.keys) where !AKPerfFrame.nonInterpolatedColumns.contains(key) {
            guard var values = sorted[key] else { continue }
            values = AKPerfMath.interpolateLinearForwardLimit(values, limit: 30)
            values = AKPerfMath.ffillLimit(values, limit: values.count)
            values = AKPerfMath.bfillLimit(values, limit: values.count)
            sorted[key] = values
        }

        // 4. Resample to 1 second bins anchored at the first timestamp (pandas TimedeltaIndex.resample("1s")).
        let nsPerSecond: Int64 = 1_000_000_000
        let firstTime = sortedTime[0]
        let lastTime = sortedTime[sortedTime.count - 1]
        let startNs = Int64((firstTime * 1_000_000_000.0).rounded())
        let endNs = Int64((lastTime * 1_000_000_000.0).rounded())
        let binCount = max(1, Int((endNs - startNs) / nsPerSecond) + 1)

        var resampled: [String: [Double]] = [:]
        for (key, arr) in sorted {
            var sums = Array(repeating: 0.0, count: binCount)
            var counts = Array(repeating: 0, count: binCount)
            for i in 0..<arr.count {
                let t = sortedTime[i]
                if !t.isFinite { continue }
                let tNs = Int64((t * 1_000_000_000.0).rounded())
                let bin = Int((tNs - startNs) / nsPerSecond)
                if bin < 0 || bin >= binCount { continue }
                let v = arr[i]
                if v.isFinite {
                    sums[bin] += v
                    counts[bin] += 1
                }
            }
            var means = Array(repeating: Double.nan, count: binCount)
            for b in 0..<binCount where counts[b] > 0 {
                means[b] = sums[b] / Double(counts[b])
            }
            resampled[key] = means
        }

        // 5. Interpolate small gaps in resampled data, mask recording pauses later.
        for key in Array(resampled.keys) where !AKPerfFrame.nonInterpolatedColumns.contains(key) {
            guard var values = resampled[key] else { continue }
            values = AKPerfMath.interpolateLinearForwardLimit(values, limit: 30)
            values = AKPerfMath.ffillLimit(values, limit: 5)
            values = AKPerfMath.bfillLimit(values, limit: 5)
            resampled[key] = values
        }

        // 6. Time columns from the resampled index.
        let resampledTime: [Double] = (0..<binCount).map { b in
            Double(startNs + Int64(b) * nsPerSecond) / 1_000_000_000.0
        }
        resampled["time"] = resampledTime
        resampled["time_min"] = resampledTime.map { $0 / 60.0 }

        // 7. Restore NaN inside detected recording pauses.
        if !gaps.isEmpty {
            for key in Array(resampled.keys) where key != "time" && key != "time_min" {
                guard var values = resampled[key] else { continue }
                for i in 0..<min(values.count, resampledTime.count) {
                    let t = resampledTime[i]
                    for gap in gaps where t > gap.0 && t < gap.1 {
                        values[i] = Double.nan
                        break
                    }
                }
                resampled[key] = values
            }
        }

        // 8. Smoothed series.
        for col in AKPerfFrame.smoothColumns {
            guard let base = resampled[col] else { continue }
            resampled["\(col)_smooth"] = AKPerfMath.trailingRollingMean(base, window: 30, minPeriods: 1)
            resampled["\(col)_smooth_5s"] = AKPerfMath.trailingRollingMean(base, window: 5, minPeriods: 1)
        }

        return AKPerfFrame(columns: resampled, count: binCount)
    }

    /// Port of `calculate_w_prime_balance` (Skiba exponential recovery model).
    static func wPrimeBalance(watts: [Double], time: [Double], cp: Double, wPrimeCap: Double) -> [Double] {
        let n = min(watts.count, time.count)
        guard n > 0 else { return [] }
        var balance = Array(repeating: Double.nan, count: n)
        var current = wPrimeCap
        var previousTime = time[0]
        let tauBase = wPrimeCap / cp * 300.0
        for i in 0..<n {
            var dt = 1.0
            if i > 0 {
                dt = time[i] - previousTime
                if dt <= 0 { dt = 1.0 }
                previousTime = time[i]
            }
            let wattsAtTime = watts[i]
            let powerDiff = cp - wattsAtTime
            let delta: Double
            // Numba fastmath on arm64 evaluates `power_diff > 0` as false for
            // NaN, so a NaN sample takes the linear branch and makes `curr_w`
            // NaN; the boundary check `curr_w < 0` is true for NaN there, so
            // every NaN sample resets the balance to 0.0.
            if powerDiff > 0 {
                let tau = tauBase * (cp / max(wattsAtTime, 1.0))
                let recoveryRate = (wPrimeCap - current) / tau
                delta = recoveryRate * dt
            } else {
                delta = powerDiff * dt
            }
            current += delta
            if current > wPrimeCap {
                current = wPrimeCap
            } else if current < 0 || current.isNaN {
                current = 0.0
            }
            balance[i] = current
        }
        return balance
    }

    /// Port of `calculate_w_prime_biexp` (Caen et al. 2021).
    static func wPrimeBiexp(
        watts: [Double], time: [Double], cp: Double, wPrimeCap: Double, sport: Int = 0
    ) -> [Double] {
        let params: (Double, Double, Double)
        switch sport {
        case 1: params = (30.0, 300.0, 0.70)
        case 2: params = (20.0, 200.0, 0.75)
        default: params = (50.0, 400.0, 0.65)
        }
        let (tauF, tauS, aF) = params
        let aS = 1.0 - aF
        let n = min(watts.count, time.count)
        guard n > 0 else { return [] }
        var balance = Array(repeating: Double.nan, count: n)
        var current = wPrimeCap
        var previousTime = time[0]
        for i in 0..<n {
            var dt = 1.0
            if i > 0 {
                dt = time[i] - previousTime
                if dt <= 0 { dt = 1.0 }
                previousTime = time[i]
            }
            let powerDiff = cp - watts[i]
            if powerDiff > 0 {
                let deficit = wPrimeCap - current
                let recoveryFactor = aF * exp(-dt / tauF) + aS * exp(-dt / tauS)
                current = wPrimeCap - deficit * recoveryFactor
            } else {
                current += powerDiff * dt
            }
            if current > wPrimeCap {
                current = wPrimeCap
            } else if current < 0 {
                current = 0.0
            }
            balance[i] = current
        }
        return balance
    }

    static func addDerivedColumns(
        plot: AKPerfFrame, settings: Settings
    ) -> (plot: AKPerfFrame, resampled: AKPerfFrame) {
        var frame = plot
        let n = frame.count
        if frame.has("watts") {
            let watts = frame.values("watts")
            let time = frame.values("time")
            if watts.count == n && time.count == n {
                frame.set("w_prime_balance",
                          wPrimeBalance(watts: watts, time: time, cp: settings.cp, wPrimeCap: settings.wPrime))
            } else {
                frame.set("w_prime_balance", Array(repeating: Double.nan, count: n))
            }
        } else {
            frame.set("w_prime_balance", Array(repeating: Double.nan, count: n))
        }

        if frame.has("smo2") {
            let smo2 = frame.values("smo2")
            frame.set("smo2_smooth_ultra",
                      AKPerfMath.centeredRollingMean(smo2, window: 60, minPeriods: 1))
        }

        let resampled: AKPerfFrame
        if n > 10000 {
            var cols: [String: [Double]] = [:]
            for (key, arr) in frame.columns {
                var subset: [Double] = []
                subset.reserveCapacity((arr.count + 4) / 5)
                var i = 0
                while i < arr.count {
                    subset.append(arr[i])
                    i += 5
                }
                cols[key] = subset
            }
            resampled = AKPerfFrame(columns: cols, count: (n + 4) / 5)
        } else {
            resampled = frame
        }
        return (frame, resampled)
    }
}

// MARK: - Session-level metrics used by Performance tabs

struct AKPerfSessionMetrics {
    var decouplingPercent: Double
    var efFactor: Double
    var vo2MaxEst: Double

    init(frame: AKPerfFrame, weight: Double) {
        let (decoupling, ef) = AKPerfSessionMetrics.advancedKPI(frame)
        self.decouplingPercent = decoupling
        self.efFactor = ef
        self.vo2MaxEst = AKPerfSessionMetrics.vo2MaxEstimate(frame, weight: weight, efFactor: ef)
    }

    /// Port of `calculate_advanced_kpi` (decoupling %, efficiency factor).
    static func advancedKPI(_ frame: AKPerfFrame) -> (Double, Double) {
        guard frame.has("watts_smooth"), frame.has("heartrate_smooth") else { return (0.0, 0.0) }
        let w = frame.values("watts_smooth")
        let hr = frame.values("heartrate_smooth")
        let n = min(w.count, hr.count)
        var activeIndices: [Int] = []
        for i in 0..<n where w[i].isFinite && hr[i].isFinite && w[i] > 50.0 && hr[i] > 60.0 {
            activeIndices.append(i)
        }
        if activeIndices.count < 60 { return (0.0, 0.0) }
        let mid = activeIndices.count / 2
        let first = Array(activeIndices[..<mid])
        let second = Array(activeIndices[mid...])
        let hr1 = AKPerfMath.nanMean(first.map { hr[$0] })
        let hr2 = AKPerfMath.nanMean(second.map { hr[$0] })
        if hr1 == 0 || hr2 == 0 { return (0.0, 0.0) }
        let ef1 = AKPerfMath.nanMean(first.map { w[$0] }) / hr1
        let ef2 = AKPerfMath.nanMean(second.map { w[$0] }) / hr2
        if ef1 == 0 { return (0.0, 0.0) }
        let ratios = activeIndices.map { w[$0] / hr[$0] }
        return (((ef1 - ef2) / ef1) * 100.0, AKPerfMath.nanMean(ratios))
    }

    /// `calculate_extended_metrics` VO2max estimate (GE-corrected ACSM formula).
    static func vo2MaxEstimate(_ frame: AKPerfFrame, weight: Double, efFactor: Double) -> Double {
        guard frame.has("watts"), weight > 0 else { return 0.0 }
        let watts = frame.values("watts")
        let rolling = AKPerfMath.rollingMean(watts, window: 300, minPeriods: 300)
        let mmp = AKPerfMath.nanMax(rolling)
        guard mmp.isFinite else { return 0.0 }
        let powerPerKg = mmp / weight
        let vo2Base = 10.8 * powerPerKg + 3.5
        if efFactor > 0 {
            let geRatio = min(1.3, max(0.7, efFactor / 3.0))
            return AKPerfMath.pyRound(vo2Base / geRatio, 1)
        }
        return AKPerfMath.pyRound(vo2Base, 1)
    }

    /// Header NP/IF/TSS used by the TTE/power context where needed.
    static func normalizedPower(_ watts: [Double], window: Int = 30) -> Double {
        let rolling = AKPerfMath.trailingRollingMean(watts, window: window, minPeriods: 1)
        let fourth = rolling.map { $0.isFinite ? pow($0, 4) : Double.nan }
        let mean = AKPerfMath.nanMean(fourth)
        if mean.isNaN {
            let fallback = AKPerfMath.nanMean(watts)
            return fallback.isNaN ? 0.0 : fallback
        }
        return pow(mean, 0.25)
    }
}
