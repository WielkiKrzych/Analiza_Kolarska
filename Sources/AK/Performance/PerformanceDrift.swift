import Foundation

// MARK: - Drift Maps (modules/physio_maps.py)

struct AKPerfDriftMetrics {
    var hrDriftSlope: Double?
    var hrDriftPValue: Double?
    var smo2Slope: Double?
    var smo2PValue: Double?
    var correlationPowerHR: Double?
    var correlationPowerSmo2: Double?
    var segmentDurationMin: Double
    var avgPower: Double

    func toJSONValue() -> AKPerfJSONValue {
        func rounded(_ value: Double?, _ digits: Int) -> AKPerfJSONValue {
            guard let v = value else { return .null }
            return .number(AKPerfMath.pyRound(v, digits))
        }
        return .object([
            ("hr_drift_slope_per_min", rounded(hrDriftSlope, 3)),
            ("hr_drift_pvalue", rounded(hrDriftPValue, 4)),
            ("smo2_slope_per_min", rounded(smo2Slope, 3)),
            ("smo2_pvalue", rounded(smo2PValue, 4)),
            ("correlation_power_hr", rounded(correlationPowerHR, 3)),
            ("correlation_power_smo2", rounded(correlationPowerSmo2, 3)),
            ("segment_duration_min", .number(AKPerfMath.pyRound(segmentDurationMin, 1))),
            ("avg_power_watts", .number(AKPerfMath.pyRound(avgPower, 0))),
        ])
    }
}

struct AKPerfPowerSegment {
    var startIndex: Int
    var endIndex: Int
    var avgPower: Double
    var duration: Int { endIndex - startIndex }
}

struct AKPerfTrendAtPower {
    var timeMin: [Double]
    var hrRaw: [Double]
    var hrSmooth: [Double]
    var hrTrend: [Double]
    var smo2Raw: [Double]?
    var smo2Smooth: [Double]?
    var smo2Trend: [Double]?
    var hrColumn: String
    var smo2Column: String?
    var metrics: AKPerfDriftMetrics
    var powerTarget: Double
    var tolerancePct: Double
}

struct AKPerfOverallDrift {
    var hrDriftSlope: Double?
    var smo2Slope: Double?
    var correlationPowerHR: Double?
    var correlationPowerSmo2: Double?

    func toJSONValue() -> AKPerfJSONValue {
        func value(_ v: Double?) -> AKPerfJSONValue {
            guard let v = v else { return .null }
            return .number(v)
        }
        return .object([
            ("hr_drift_slope", value(hrDriftSlope)),
            ("smo2_slope", value(smo2Slope)),
            ("correlation_power_hr", value(correlationPowerHR)),
            ("correlation_power_smo2", value(correlationPowerSmo2)),
        ])
    }
}

struct AKPerfScatterPoint {
    var x: Double
    var y: Double
    var colorValue: Double
}

struct AKPerfScatterData {
    var baseTitle: String
    var title: String
    var xLabel: String
    var yLabel: String
    var points: [AKPerfScatterPoint]
    var correlation: Double
    var slope: Double
    var intercept: Double
    var trendX: (Double, Double)
    var colorScale: String
    var reverseX: Bool = false
}

enum AKPerfDriftMaps {

    static let hrColumnsForScatter = ["heartrate", "hr", "heart_rate", "HeartRate"]
    static let hrColumnsForTrend = ["heartrate", "hr", "heart_rate"]
    static let smo2Columns = ["smo2", "SmO2", "muscle_oxygen"]

    static func firstColumn(in frame: AKPerfFrame, candidates: [String]) -> String? {
        for col in candidates where frame.has(col) { return col }
        return nil
    }

    /// Port of `scatter_power_hr`.
    static func scatterPowerHR(frame: AKPerfFrame, title: String = "Power vs HR") -> AKPerfScatterData? {
        guard frame.has("watts"), let hrCol = firstColumn(in: frame, candidates: hrColumnsForScatter) else {
            return nil
        }
        let watts = frame.values("watts")
        let hr = frame.values(hrCol)
        let n = min(watts.count, hr.count)
        var xs: [Double] = []
        var ys: [Double] = []
        var points: [AKPerfScatterPoint] = []
        for i in 0..<n where watts[i].isFinite && hr[i].isFinite {
            let timeMin = Double(points.count) / 60.0
            points.append(AKPerfScatterPoint(x: watts[i], y: hr[i], colorValue: timeMin))
            xs.append(watts[i])
            ys.append(hr[i])
        }
        if points.count < 10 { return nil }
        let corr = AKPerfMath.correlation(xs, ys)
        let reg = AKPerfMath.linearRegression(xs, ys)
        let xMin = xs.min() ?? 0
        let xMax = xs.max() ?? 0
        return AKPerfScatterData(
            baseTitle: title,
            title: "\(title) (r = \(AKPerfMath.formatFixed(corr, 2)))",
            xLabel: "Moc [W]",
            yLabel: "HR [bpm]",
            points: points,
            correlation: corr,
            slope: reg.slope,
            intercept: reg.intercept,
            trendX: (xMin, xMax),
            colorScale: "Viridis"
        )
    }

    /// Port of `scatter_power_smo2`.
    static func scatterPowerSmo2(frame: AKPerfFrame, title: String = "Power vs SmO₂") -> AKPerfScatterData? {
        guard frame.has("watts"), let smo2Col = firstColumn(in: frame, candidates: smo2Columns) else {
            return nil
        }
        let watts = frame.values("watts")
        let smo2 = frame.values(smo2Col)
        let n = min(watts.count, smo2.count)
        var xs: [Double] = []
        var ys: [Double] = []
        var points: [AKPerfScatterPoint] = []
        for i in 0..<n where watts[i].isFinite && smo2[i].isFinite {
            let timeMin = Double(points.count) / 60.0
            points.append(AKPerfScatterPoint(x: watts[i], y: smo2[i], colorValue: timeMin))
            xs.append(watts[i])
            ys.append(smo2[i])
        }
        if points.count < 10 { return nil }
        let corr = AKPerfMath.correlation(xs, ys)
        let reg = AKPerfMath.linearRegression(xs, ys)
        let xMin = xs.min() ?? 0
        let xMax = xs.max() ?? 0
        return AKPerfScatterData(
            baseTitle: title,
            title: "\(title) (r = \(AKPerfMath.formatFixed(corr, 2)))",
            xLabel: "Moc [W]",
            yLabel: "SmO₂ [%]",
            points: points,
            correlation: corr,
            slope: reg.slope,
            intercept: reg.intercept,
            trendX: (xMin, xMax),
            colorScale: "Plasma"
        )
    }

    /// Port of `detect_constant_power_segments`.
    static func detectConstantPowerSegments(
        frame: AKPerfFrame, tolerancePct: Double = 5.0, minDurationSec: Int = 120
    ) -> [AKPerfPowerSegment] {
        guard frame.has("watts") else { return [] }
        let watts = frame.values("watts").map { $0.isNaN ? 0.0 : $0 }
        let n = watts.count
        if n < minDurationSec { return [] }
        var segments: [AKPerfPowerSegment] = []
        let windowSize = minDurationSec
        var i = 0
        while i < n - windowSize {
            let window = Array(watts[i..<(i + windowSize)])
            let medianPower = AKPerfMath.median(window)
            if medianPower < 50 {
                i += windowSize / 2
                continue
            }
            let lower = medianPower * (1.0 - tolerancePct / 100.0)
            let upper = medianPower * (1.0 + tolerancePct / 100.0)
            var allInRange = true
            for value in window where value < lower || value > upper {
                allInRange = false
                break
            }
            if allInRange {
                var endIdx = i + windowSize
                while endIdx < n {
                    if watts[endIdx] >= lower && watts[endIdx] <= upper {
                        endIdx += 1
                    } else {
                        break
                    }
                }
                let slice = Array(watts[i..<endIdx])
                let avgPower = slice.reduce(0.0, +) / Double(slice.count)
                segments.append(AKPerfPowerSegment(startIndex: i, endIndex: endIdx, avgPower: avgPower))
                i = endIdx
            } else {
                i += 1
            }
        }
        return segments
    }

    /// Port of `trend_at_constant_power` (figure data + DriftMetrics).
    static func trendAtConstantPower(
        frame: AKPerfFrame, powerTarget: Double, tolerancePct: Double = 5.0,
        minDurationSec: Int = 120
    ) -> AKPerfTrendAtPower? {
        guard frame.has("watts"), let hrCol = firstColumn(in: frame, candidates: hrColumnsForTrend) else {
            return nil
        }
        let lower = powerTarget * (1.0 - tolerancePct / 100.0)
        let upper = powerTarget * (1.0 + tolerancePct / 100.0)
        let watts = frame.values("watts")
        let hr = frame.values(hrCol)
        let n = min(watts.count, hr.count)
        var indices: [Int] = []
        for i in 0..<n where watts[i].isFinite && watts[i] >= lower && watts[i] <= upper {
            indices.append(i)
        }
        if indices.count < minDurationSec { return nil }
        let timeMin = (0..<indices.count).map { Double($0) / 60.0 }
        let segHr = indices.map { hr[$0] }
        let segWatts = indices.map { watts[$0] }
        let hrReg = AKPerfMath.linearRegression(timeMin, segHr)
        let hrTrend = timeMin.map { hrReg.slope * $0 + hrReg.intercept }
        let hrSmooth = AKPerfMath.trailingRollingMean(segHr, window: 30, minPeriods: 1)

        var smo2Col: String?
        for col in smo2Columns where frame.has(col) {
            smo2Col = col
            break
        }
        var smo2Raw: [Double]?
        var smo2Smooth: [Double]?
        var smo2Trend: [Double]?
        var smo2Slope: Double?
        var smo2P: Double?
        var corrPowerSmo2: Double?
        if let col = smo2Col {
            let smo2Vals = frame.values(col)
            let segSmo2 = indices.enumerated().map { pair -> Double in
                pair.element < smo2Vals.count ? smo2Vals[pair.element] : Double.nan
            }
            let finiteCount = segSmo2.filter { $0.isFinite }.count
            smo2Raw = segSmo2
            if finiteCount > 10 {
                var cleanX: [Double] = []
                var cleanY: [Double] = []
                for k in 0..<segSmo2.count where segSmo2[k].isFinite {
                    cleanX.append(timeMin[k])
                    cleanY.append(segSmo2[k])
                }
                let reg = AKPerfMath.linearRegression(cleanX, cleanY)
                smo2Slope = reg.slope
                smo2P = reg.pValue
                smo2Smooth = AKPerfMath.trailingRollingMean(segSmo2, window: 30, minPeriods: 1)
                smo2Trend = timeMin.map { reg.slope * $0 + reg.intercept }
                let corr = AKPerfMath.correlation(frame.values("watts"), smo2Vals)
                corrPowerSmo2 = corr.isFinite ? corr : nil
            }
        }
        let corrPowerHR: Double?
        if let hrCol2 = firstColumn(in: frame, candidates: hrColumnsForTrend) {
            let corr = AKPerfMath.correlation(frame.values("watts"), frame.values(hrCol2))
            corrPowerHR = corr.isFinite ? corr : nil
        } else {
            corrPowerHR = nil
        }
        let metrics = AKPerfDriftMetrics(
            hrDriftSlope: hrReg.slope,
            hrDriftPValue: hrReg.pValue,
            smo2Slope: smo2Slope,
            smo2PValue: smo2P,
            correlationPowerHR: corrPowerHR,
            correlationPowerSmo2: corrPowerSmo2,
            segmentDurationMin: Double(indices.count) / 60.0,
            avgPower: AKPerfMath.nanMean(segWatts)
        )
        return AKPerfTrendAtPower(
            timeMin: timeMin,
            hrRaw: segHr,
            hrSmooth: hrSmooth,
            hrTrend: hrTrend,
            smo2Raw: smo2Raw,
            smo2Smooth: smo2Smooth,
            smo2Trend: smo2Trend,
            hrColumn: hrCol,
            smo2Column: smo2Col,
            metrics: metrics,
            powerTarget: powerTarget,
            tolerancePct: tolerancePct
        )
    }

    /// Port of `calculate_drift_metrics` (overall session JSON metrics).
    static func calculateDriftMetrics(frame: AKPerfFrame) -> AKPerfOverallDrift {
        var result = AKPerfOverallDrift(
            hrDriftSlope: nil, smo2Slope: nil,
            correlationPowerHR: nil, correlationPowerSmo2: nil
        )
        guard frame.has("watts"),
              let hrCol = firstColumn(in: frame, candidates: ["heartrate", "hr", "heart_rate", "HeartRate"])
        else { return result }
        let corrHR = AKPerfMath.correlation(frame.values("watts"), frame.values(hrCol))
        if corrHR.isFinite { result.correlationPowerHR = AKPerfMath.pyRound(corrHR, 3) }
        for col in smo2Columns where frame.has(col) {
            let corr = AKPerfMath.correlation(frame.values("watts"), frame.values(col))
            if corr.isFinite { result.correlationPowerSmo2 = AKPerfMath.pyRound(corr, 3) }
            break
        }
        let segments = detectConstantPowerSegments(frame: frame, tolerancePct: 10, minDurationSec: 300)
        if !segments.isEmpty {
            var longest = segments[0]
            for seg in segments.dropFirst() where seg.duration > longest.duration {
                longest = seg
            }
            let start = longest.startIndex
            let end = longest.endIndex
            let hr = frame.values(hrCol)
            let segEnd = min(end, hr.count)
            if start < segEnd && segEnd - start > 30 {
                let segLength = segEnd - start
                let timeMin = (0..<segLength).map { Double($0) / 60.0 }
                let segHr = (start..<segEnd).map { hr[$0] }
                let reg = AKPerfMath.linearRegression(timeMin, segHr)
                if reg.slope.isFinite { result.hrDriftSlope = AKPerfMath.pyRound(reg.slope, 3) }
            }
            for col in smo2Columns {
                guard frame.has(col) else { continue }
                let arr = frame.values(col)
                let smo2End = min(end, arr.count)
                if start >= smo2End { continue }
                let slice = (start..<smo2End).map { arr[$0] }
                let finiteCount = slice.filter { $0.isFinite }.count
                if finiteCount > 30 {
                    var cleanX: [Double] = []
                    var cleanY: [Double] = []
                    for k in 0..<slice.count where slice[k].isFinite {
                        cleanX.append(Double(k) / 60.0)
                        cleanY.append(slice[k])
                    }
                    let reg = AKPerfMath.linearRegression(cleanX, cleanY)
                    if reg.slope.isFinite { result.smo2Slope = AKPerfMath.pyRound(reg.slope, 3) }
                    break
                }
            }
        }
        return result
    }
}

// MARK: - Training Distribution

struct AKPerfZoneCount {
    var name: String
    var seconds: Int
}

struct AKPerfModalityZones {
    var zones: [AKPerfZoneCount] = []
    var totalSeconds: Int?
    var cpUsed: Double?
    var hrMaxUsed: Double?
    var hrRestUsed: Double?
    var smo2Min: Double?
    var smo2Max: Double?
    var isEmpty: Bool { zones.isEmpty }
}

struct AKPerfPrimaryZone {
    var zone: String
    var timeSeconds: Int
    var percentage: Double
}

struct AKPerfIntensityDistribution {
    var easyPercent: Double
    var moderatePercent: Double
    var hardPercent: Double
}

struct AKPerfTrainingSummary {
    var totalWorkoutTimeMin: Double = 0
    var primaryZones: [String: AKPerfPrimaryZone] = [:]
    var zoneBalanceScore: Double = 0
    var intensityDistribution: AKPerfIntensityDistribution?
    var recommendations: [String] = []
}

struct AKPerfTrainingDistribution {
    var power = AKPerfModalityZones()
    var heartRate = AKPerfModalityZones()
    var smO2 = AKPerfModalityZones()
    var summary = AKPerfTrainingSummary()
}

enum AKPerfTrainingDistributionCalculator {

    static let powerZones: [(String, Double, Double)] = AKPerfPowerAnalytics.defaultPowerZones

    static let hrReserveZones: [(String, Double, Double)] = [
        ("Z1 Very Light", 0.0, 30.0),
        ("Z2 Light", 30.0, 40.0),
        ("Z3 Moderate", 40.0, 60.0),
        ("Z4 Hard", 60.0, 80.0),
        ("Z5 Very Hard", 80.0, 100.0),
    ]

    static let hrMaxZones: [(String, Double, Double)] = [
        ("Z1 Very Light", 0.0, 50.0),
        ("Z2 Light", 50.0, 60.0),
        ("Z3 Moderate", 60.0, 70.0),
        ("Z4 Hard", 70.0, 80.0),
        ("Z5 Very Hard", 80.0, 90.0),
        ("Z6 Maximum", 90.0, 100.0),
    ]

    static let smo2Zones: [(String, Double, Double)] = [
        ("Very High", 80.0, 100.0),
        ("High", 60.0, 80.0),
        ("Moderate", 40.0, 60.0),
        ("Low", 20.0, 40.0),
        ("Very Low", 0.0, 20.0),
    ]

    static let zoneColors: [String: String] = [
        "Z1 Very Light": "#E8F4FD",
        "Z1 Recovery": "#E8F4FD",
        "Z2 Light": "#BBDEFB",
        "Z2 Endurance": "#BBDEFB",
        "Z3 Moderate": "#90CAF9",
        "Z3 Tempo": "#90CAF9",
        "Z4 Hard": "#64B5F6",
        "Z4 Threshold": "#64B5F6",
        "Z5 VO2max": "#42A5F5",
        "Z5 Very Hard": "#42A5F5",
        "Z6 Anaerobic": "#2196F3",
        "Z6 Maximum": "#2196F3",
        "Very High": "#C8E6C9",
        "High": "#A5D6A7",
        "Moderate": "#81C784",
        "Low": "#66BB6A",
        "Very Low": "#43A047",
    ]

    static func calculateHrZonesTime(
        frame: AKPerfFrame, hrMax: Double, hrRest: Double? = nil,
        zonesDict: [(String, Double, Double)]? = nil
    ) -> [AKPerfZoneCount] {
        guard frame.has("hr"), hrMax > 0 else { return [] }
        let hr = frame.values("hr")
        var hrValues: [Double] = []
        let zones: [(String, Double, Double)]
        if let rest = hrRest, hrMax > rest {
            let hrr = hrMax - rest
            hrValues = hr.map { raw in
                let value = ((raw - rest) / hrr) * 100.0
                return value.isNaN ? 0.0 : value
            }
            zones = zonesDict ?? hrReserveZones
        } else {
            hrValues = hr.map { raw in
                let value = (raw / hrMax) * 100.0
                return value.isNaN ? 0.0 : value
            }
            zones = zonesDict ?? hrMaxZones
        }
        var results: [AKPerfZoneCount] = []
        for (name, low, high) in zones {
            var count = 0
            for v in hrValues where v >= low && v < high { count += 1 }
            results.append(AKPerfZoneCount(name: name, seconds: count))
        }
        return results
    }

    static func calculateSmo2ZonesTime(
        frame: AKPerfFrame, smo2Min: Double, smo2Max: Double,
        zonesDict: [(String, Double, Double)]? = nil
    ) -> [AKPerfZoneCount] {
        guard frame.has("smo2"), smo2Max > smo2Min else { return [] }
        let smo2 = frame.values("smo2")
        let range = smo2Max - smo2Min
        let normalized: [Double]
        if range > 0 {
            normalized = smo2.map { raw in
                let value = ((raw - smo2Min) / range) * 100.0
                return value.isNaN ? 0.0 : value
            }
        } else {
            normalized = smo2.map { _ in 0.0 }
        }
        let zones = zonesDict ?? smo2Zones
        var results: [AKPerfZoneCount] = []
        for (name, low, high) in zones {
            var count = 0
            for v in normalized where v >= low && v < high { count += 1 }
            results.append(AKPerfZoneCount(name: name, seconds: count))
        }
        return results
    }

    /// Port of `calculate_training_distribution`. Expects columns 'watts', 'hr', 'smo2'.
    static func calculateTrainingDistribution(
        frame: AKPerfFrame, cp: Double, hrMax: Double? = nil, hrRest: Double? = nil,
        smo2Min: Double? = nil, smo2Max: Double? = nil,
        zonesDict: [(String, Double, Double)]? = nil
    ) -> AKPerfTrainingDistribution {
        var results = AKPerfTrainingDistribution()

        if frame.has("watts") && cp > 0 {
            let zones = AKPerfPowerAnalytics.powerZonesTime(frame: frame, cp: cp, zones: zonesDict)
                .map { AKPerfZoneCount(name: $0.name, seconds: $0.seconds) }
            results.power = AKPerfModalityZones(
                zones: zones, totalSeconds: frame.count, cpUsed: cp,
                hrMaxUsed: nil, hrRestUsed: nil, smo2Min: nil, smo2Max: nil
            )
        }
        if frame.has("hr"), let maxHR = hrMax, maxHR > 0 {
            let zones = calculateHrZonesTime(frame: frame, hrMax: maxHR, hrRest: hrRest, zonesDict: zonesDict)
            results.heartRate = AKPerfModalityZones(
                zones: zones, totalSeconds: frame.count, cpUsed: nil,
                hrMaxUsed: maxHR, hrRestUsed: hrRest, smo2Min: nil, smo2Max: nil
            )
        }
        if frame.has("smo2"), let minS = smo2Min, let maxS = smo2Max, maxS > minS {
            let zones = calculateSmo2ZonesTime(frame: frame, smo2Min: minS, smo2Max: maxS, zonesDict: zonesDict)
            results.smO2 = AKPerfModalityZones(
                zones: zones, totalSeconds: frame.count, cpUsed: nil,
                hrMaxUsed: nil, hrRestUsed: nil, smo2Min: minS, smo2Max: maxS
            )
        }
        results.summary = calculateTrainingSummary(results)
        return results
    }

    static func calculateTrainingSummary(_ data: AKPerfTrainingDistribution) -> AKPerfTrainingSummary {
        var summary = AKPerfTrainingSummary()
        var totalSeconds = 0
        if let t = data.power.totalSeconds { totalSeconds = t }
        else if let t = data.heartRate.totalSeconds { totalSeconds = t }
        else if let t = data.smO2.totalSeconds { totalSeconds = t }

        if totalSeconds > 0 {
            summary.totalWorkoutTimeMin = AKPerfMath.pyRound(Double(totalSeconds) / 60.0, 1)
        }

        func primary(for modality: String, zones: [AKPerfZoneCount]) {
            guard !zones.isEmpty else { return }
            var best = zones[0]
            for zone in zones.dropFirst() where zone.seconds > best.seconds {
                best = zone
            }
            let pct = totalSeconds > 0
                ? AKPerfMath.pyRound(Double(best.seconds) / Double(totalSeconds) * 100.0, 1)
                : 0.0
            summary.primaryZones[modality] = AKPerfPrimaryZone(
                zone: best.name, timeSeconds: best.seconds, percentage: pct
            )
        }
        primary(for: "power", zones: data.power.zones)
        primary(for: "heart_rate", zones: data.heartRate.zones)
        primary(for: "smO2", zones: data.smO2.zones)

        if !data.power.zones.isEmpty, totalSeconds > 0 {
            var easy = 0, moderate = 0, hard = 0
            for zone in data.power.zones {
                let name = zone.name
                if name.contains("Z1") || name.contains("Z2") || name.contains("Recovery") || name.contains("Endurance") {
                    easy += zone.seconds
                }
                if name.contains("Z3") || name.contains("Z4") || name.contains("Tempo") || name.contains("Threshold") {
                    moderate += zone.seconds
                }
                if name.contains("Z5") || name.contains("Z6") || name.contains("VO2") || name.contains("Anaerobic") {
                    hard += zone.seconds
                }
            }
            summary.intensityDistribution = AKPerfIntensityDistribution(
                easyPercent: AKPerfMath.pyRound(Double(easy) / Double(totalSeconds) * 100.0, 1),
                moderatePercent: AKPerfMath.pyRound(Double(moderate) / Double(totalSeconds) * 100.0, 1),
                hardPercent: AKPerfMath.pyRound(Double(hard) / Double(totalSeconds) * 100.0, 1)
            )
        }

        if !data.power.zones.isEmpty, totalSeconds > 0 {
            let values = data.power.zones.map { Double($0.seconds) }
            if values.count > 1 {
                let mean = values.reduce(0.0, +) / Double(values.count)
                if mean > 0 {
                    let std = AKPerfMath.nanStd(values, ddof: 0)
                    let cv = std / mean
                    summary.zoneBalanceScore = max(0.0, min(100.0, 100.0 * (1.0 - cv)))
                }
            }
        }

        summary.recommendations = generateTrainingRecommendations(summary)
        return summary
    }

    /// Port of `generate_training_recommendations`.
    static func generateTrainingRecommendations(_ summary: AKPerfTrainingSummary) -> [String] {
        var recommendations: [String] = []
        let totalTime = summary.totalWorkoutTimeMin
        let intensity = summary.intensityDistribution
        let easyPct = intensity?.easyPercent ?? 0
        let moderatePct = intensity?.moderatePercent ?? 0
        _ = moderatePct
        let hardPct = intensity?.hardPercent ?? 0
        let zoneBalance = summary.zoneBalanceScore
        if totalTime == 0 {
            return ["⚠️ Za mało danych do analizy rozkładu treningowego."]
        }
        if easyPct < 70 && totalTime > 60 {
            recommendations.append("🔄 Rozważ zwiększenie części łatwej (Z1-Z2) z \(AKPerfMath.formatFixed(easyPct, 1))% do 70-80% dla lepszej regeneracji i adaptacji tlenowej.")
        } else if easyPct > 85 {
            recommendations.append("⚡ Część łatwa stanowi \(AKPerfMath.formatFixed(easyPct, 1))% treningu. Rozważ dodanie większej ilości pracy w Z3-Z4 dla zwiększenia progu mleczanowego.")
        }
        if hardPct > 20 && totalTime > 90 {
            recommendations.append("💪 Intensywna część (Z5-Z6) wynosi \(AKPerfMath.formatFixed(hardPct, 1))%. Upewnij się, że masz odpowiednią regenerację między ciężkimi odcinkami.")
        }
        if zoneBalance < 30 {
            recommendations.append("🎯 Bardzo nierównomierny rozkład stref (score: \(AKPerfMath.formatFixed(zoneBalance, 0))/100). Trening jest silnie spolaryzowany. Dobrze dla przygotowań wyścigowych, ale może prowadzić do przetrenowania przy długotrwałym stosowaniu.")
        } else if zoneBalance > 70 {
            recommendations.append("⚖️ Bardzo równomierny rozkład stref (score: \(AKPerfMath.formatFixed(zoneBalance, 0))/100). Idealny dla okresu podstawowego i regeneracji aktywnej.")
        }
        if let primaryPower = summary.primaryZones["power"] {
            let zoneName = primaryPower.zone
            let zonePct = primaryPower.percentage
            if (zoneName.contains("Z1") || zoneName.contains("Recovery")) && zonePct > 50 {
                recommendations.append("🚴‍♂️ Głównie strefa regeneracyjna (\(AKPerfMath.formatFixed(zonePct, 1))%). Rozważ włączenie interwałów tempa lub podbiegów dla bodźca treningowego.")
            } else if (zoneName.contains("Z5") || zoneName.contains("Anaerobic") || zoneName.contains("VO2")) && zonePct > 40 {
                recommendations.append("🔥 Dominuje strefa beztlenowa (\(AKPerfMath.formatFixed(zonePct, 1))%). Taki rozkład jest typowy dla wyścigów krytycznych lub sprintów. Uważaj na akumulację zmęczenia.")
            }
        }
        if totalTime < 30 {
            recommendations.append("⏱️ Krótkie treningi (<30min): Skup się na jakości i intensywności. Rozważ pracę nad techniką i neuromuskularną koordynacją.")
        } else if totalTime > 120 {
            recommendations.append("⏳ Długie treningi (>2h): Zwróć uwagę na nawodnienie, odżywianie i utrzymanie koncentracji. Rozważ podział na sekcje z różnymi celami treningowymi.")
        }
        if recommendations.isEmpty {
            recommendations.append("✅ Rozkład treningowy wygląda zrównoważony i odpowiedni do celów treningowych. Kontynuuj obecny plan i monitoruj postępy.")
        }
        return recommendations
    }
}

// MARK: - Biomech tab calculations

struct AKPerfTorqueSmO2Bins {
    var bins: [Double]
    var means: [Double]
    var upper: [Double]
    var lower: [Double]
    var stds: [Double]
    var counts: [Int]
}

struct AKPerfPulsePowerData {
    var hasColumns: Bool
    var hasData: Bool
    var avgPulsePower: Double = .nan
    var totalDrop: Double = .nan
    var timeMin: [Double] = []
    var pulsePower: [Double] = []
    var ppSmooth: [Double] = []
    var wattsSmooth: [Double] = []
    var trend: [Double]?
    var slope: Double = .nan
}

struct AKPerfGrossEfficiencyData {
    var hasColumns: Bool
    var hasData: Bool
    var avgGE: Double = .nan
    var hasTrend: Bool = false
    var totalDriftGE: Double = .nan
    var timeMin: [Double] = []
    var ge: [Double] = []
    var watts: [Double] = []
    var trendTime: [Double] = []
    var trendGE: [Double] = []
}

enum AKPerfGrossEfficiencyFilter {
    case biomech
    case broad
}

enum AKPerfBiomechCalculator {

    /// Port of torque vs SmO2 binning from `modules/ui/biomech.py`.
    static func torqueSmO2Bins(frame: AKPerfFrame) -> AKPerfTorqueSmO2Bins? {
        guard frame.has("torque"), frame.has("smo2") else { return nil }
        let torque = frame.values("torque")
        let smo2 = frame.values("smo2")
        let n = min(torque.count, smo2.count)
        var grouped: [Int: [Double]] = [:]
        for i in 0..<n {
            let t = torque[i]
            if !t.isFinite { continue }
            let bin = Int((t / 2.0).rounded(.down)) * 2
            grouped[bin, default: []].append(i < smo2.count ? smo2[i] : Double.nan)
        }
        var bins: [Double] = []
        var means: [Double] = []
        var stds: [Double] = []
        var counts: [Int] = []
        var upper: [Double] = []
        var lower: [Double] = []
        for key in grouped.keys.sorted() {
            let values = grouped[key] ?? []
            let finite = values.filter { $0.isFinite }
            let count = finite.count
            if count <= 10 { continue }
            let mean = finite.reduce(0.0, +) / Double(count)
            let variance = AKPerfMath.nanVariance(finite, ddof: 1)
            let std = variance.isNaN ? Double.nan : sqrt(max(0.0, variance))
            bins.append(Double(key))
            means.append(mean)
            stds.append(std)
            counts.append(count)
            upper.append(mean + std)
            lower.append(mean - std)
        }
        return AKPerfTorqueSmO2Bins(
            bins: bins, means: means, upper: upper, lower: lower, stds: stds, counts: counts
        )
    }

    /// Port of Pulse Power section of `modules/ui/biomech.py`.
    static func pulsePower(frame: AKPerfFrame) -> AKPerfPulsePowerData {
        guard frame.has("watts_smooth"), frame.has("heartrate_smooth") else {
            return AKPerfPulsePowerData(hasColumns: false, hasData: false)
        }
        let w = frame.values("watts_smooth")
        let hr = frame.values("heartrate_smooth")
        let time = frame.values("time_min")
        let n = min(w.count, hr.count)
        var x: [Double] = []
        var y: [Double] = []
        var watts: [Double] = []
        for i in 0..<n where w[i].isFinite && hr[i].isFinite && w[i] > 50 && hr[i] > 90 {
            x.append(i < time.count ? time[i] : Double(i))
            y.append(w[i] / hr[i])
            watts.append(w[i])
        }
        if x.isEmpty {
            return AKPerfPulsePowerData(hasColumns: true, hasData: false)
        }
        let ppSmooth = AKPerfMath.centeredRollingMean(y, window: 12, minPeriods: 12)
        var validX: [Double] = []
        var validY: [Double] = []
        for i in 0..<x.count where x[i].isFinite && y[i].isFinite {
            validX.append(x[i])
            validY.append(y[i])
        }
        var trend: [Double]?
        var totalDrop = 0.0
        var slope = 0.0
        if validX.count > 100 {
            let reg = AKPerfMath.linearRegression(validX, validY)
            slope = reg.slope
            let line = x.map { reg.intercept + reg.slope * $0 }
            if let first = line.first, let last = line.last {
                totalDrop = (last - first) / first * 100.0
            }
            trend = line
        }
        return AKPerfPulsePowerData(
            hasColumns: true,
            hasData: true,
            avgPulsePower: AKPerfMath.nanMean(y),
            totalDrop: totalDrop,
            timeMin: x,
            pulsePower: y,
            ppSmooth: ppSmooth,
            wattsSmooth: watts,
            trend: trend,
            slope: slope
        )
    }

    /// Port of Gross Efficiency section of `modules/ui/biomech.py`.
    /// `.biomech` keeps the UI mask (`watts > 100`, `5 < GE < 30`, `HR > 110`);
    /// `.broad` matches the parity/intervals mask (`watts > 40`, `5 < GE < 35`).
    static func grossEfficiency(
        frame: AKPerfFrame, weight: Double, age: Double, isMale: Bool,
        filter: AKPerfGrossEfficiencyFilter = .biomech
    ) -> AKPerfGrossEfficiencyData {
        guard frame.has("watts_smooth"), frame.has("heartrate_smooth") else {
            return AKPerfGrossEfficiencyData(hasColumns: false, hasData: false)
        }
        let w = frame.values("watts_smooth")
        let hr = frame.values("heartrate_smooth")
        let time = frame.values("time_min")
        let n = min(w.count, hr.count)
        let genderFactor = isMale ? -55.0969 : -20.4022
        var ge = Array(repeating: Double.nan, count: n)
        var hasData = false
        for i in 0..<n {
            let hrV = hr[i]
            let wV = w[i]
            let ee = genderFactor + 0.6309 * hrV + 0.1988 * weight + 0.2017 * age
            var pMetabolic = (ee * 1000.0) / 60.0
            if pMetabolic == 0 { pMetabolic = Double.nan }
            let geRaw = (wV / pMetabolic) * 100.0
            let mask: Bool
            switch filter {
            case .biomech:
                mask = wV.isFinite && wV > 100 && geRaw.isFinite && geRaw > 5 && geRaw < 30 && hrV.isFinite && hrV > 110
            case .broad:
                mask = wV.isFinite && wV > 40 && geRaw.isFinite && geRaw > 5 && geRaw < 35
            }
            if mask {
                ge[i] = geRaw
                hasData = true
            }
        }
        if !hasData {
            return AKPerfGrossEfficiencyData(hasColumns: true, hasData: false)
        }
        let avgGE = AKPerfMath.nanMean(ge)
        var validIndices: [Int] = []
        for i in 0..<n where ge[i].isFinite { validIndices.append(i) }
        var hasTrend = false
        var totalDrift = 0.0
        var trendTime: [Double] = []
        var trendGE: [Double] = []
        if validIndices.count > 100 {
            let vx = validIndices.map { $0 < time.count ? time[$0] : Double($0) }
            let vy = validIndices.map { ge[$0] }
            let reg = AKPerfMath.linearRegression(vx, vy)
            if let first = vx.first, let last = vx.last {
                totalDrift = reg.slope * (last - first)
                hasTrend = true
                trendTime = vx
                trendGE = vx.map { reg.intercept + reg.slope * $0 }
            }
        }
        return AKPerfGrossEfficiencyData(
            hasColumns: true,
            hasData: true,
            avgGE: avgGE,
            hasTrend: hasTrend,
            totalDriftGE: totalDrift,
            timeMin: (0..<n).map { i in i < time.count ? time[i] : Double(i) },
            ge: ge,
            watts: (0..<n).map { i in i < w.count ? w[i] : Double.nan },
            trendTime: trendTime,
            trendGE: trendGE
        )
    }
}

// MARK: - HRV / DFA Alpha-1 (modules/calculations/hrv.py)

struct AKPerfHRVRow {
    var time: Double
    var alpha1: Double
    var rmssd: Double
    var sdnn: Double
    var meanRR: Double
    var watts: Double = 0
    var hr: Double = 0
}

struct AKPerfHRVResult {
    var rows: [AKPerfHRVRow]
    var error: String?
}

struct AKPerfPoincareData {
    var rrN: [Double]
    var rrN1: [Double]
    var sd1: Double
    var sd2: Double
    var ratio: Double
    var minRR: Double
    var maxRR: Double
}

enum AKPerfHRV {

    static let searchTerms = ["rr", "rr_interval", "hrv", "ibi", "r-r", "rr_ms"]

    static func findRRColumn(order: [String]) -> String? {
        for col in order {
            let lower = col.lowercased().trimmingCharacters(in: .whitespaces)
            if searchTerms.contains(lower) { return col }
        }
        for col in order {
            let lower = col.lowercased()
            if searchTerms.contains(where: { lower.contains($0) }) { return col }
        }
        return nil
    }

    static func cleanRRValue(_ value: Double) -> Double {
        if !value.isFinite { return Double.nan }
        if value >= 300 && value <= 2000 { return value }
        if value >= 0.3 && value <= 2.0 { return value * 1000.0 }
        if value >= 300000 && value <= 2000000 { return value / 1000.0 }
        return Double.nan
    }

    static func calcAlpha1(_ rrValues: [Double]) -> Double {
        if rrValues.count < 20 { return Double.nan }
        let scales = (4...16).map { Double($0) }
        let meanRR = rrValues.reduce(0.0, +) / Double(rrValues.count)
        var y = Array(repeating: 0.0, count: rrValues.count)
        var running = 0.0
        for i in 0..<rrValues.count {
            running += rrValues[i] - meanRR
            y[i] = running
        }
        var fluctuations = Array(repeating: 0.0, count: scales.count)
        for (idx, nDouble) in scales.enumerated() {
            let n = Int(nDouble)
            let numWindows = y.count / n
            if numWindows == 0 { continue }
            let xIndices = (0..<n).map { Double($0) }
            let xMean = Double(n - 1) / 2.0
            var xVar = 0.0
            for x in xIndices {
                let d = x - xMean
                xVar += d * d
            }
            var rmsSum = 0.0
            for i in 0..<numWindows {
                let start = i * n
                let seg = Array(y[start..<(start + n)])
                let segMean = seg.reduce(0.0, +) / Double(n)
                var cov = 0.0
                for k in 0..<n { cov += (xIndices[k] - xMean) * (seg[k] - segMean) }
                let slope = xVar != 0 ? cov / xVar : 0.0
                let intercept = segMean - slope * xMean
                var rss = 0.0
                for k in 0..<n {
                    let fit = slope * xIndices[k] + intercept
                    let d = seg[k] - fit
                    rss += d * d
                }
                rmsSum += rss
            }
            fluctuations[idx] = sqrt(rmsSum / Double(numWindows * n))
        }
        var logScales: [Double] = []
        var logFlucts: [Double] = []
        for i in 0..<scales.count {
            let lf = log(fluctuations[i])
            let ls = log(scales[i])
            if lf.isFinite && ls.isFinite {
                logScales.append(ls)
                logFlucts.append(lf)
            }
        }
        if logScales.count < 4 { return Double.nan }
        let lsMean = logScales.reduce(0.0, +) / Double(logScales.count)
        let lfMean = logFlucts.reduce(0.0, +) / Double(logFlucts.count)
        var num = 0.0
        var den = 0.0
        for i in 0..<logScales.count {
            let dl = logScales[i] - lsMean
            num += dl * (logFlucts[i] - lfMean)
            den += dl * dl
        }
        return den != 0 ? num / den : Double.nan
    }

    /// Port of `calculate_dynamic_dfa_v2`.
    static func calculateDynamicDFA(
        raw: AKPerfRawData, windowSec: Int = 300, stepSec: Int = 30, minSamplesHRV: Int = 100
    ) -> AKPerfHRVResult {
        guard let rrCol = findRRColumn(order: raw.order) else {
            return AKPerfHRVResult(
                rows: [],
                error: "Missing R-R/HRV data column. Available: \(raw.order)"
            )
        }
        let times = raw.values("time")
        let rr = raw.values(rrCol)
        let n = min(times.count, rr.count)
        var timeValues: [Double] = []
        var rrValues: [Double] = []
        for i in 0..<n where times[i].isFinite && rr[i].isFinite {
            let cleaned = cleanRRValue(rr[i])
            if cleaned.isFinite && cleaned > 0 {
                timeValues.append(times[i])
                rrValues.append(cleaned)
            }
        }
        if rrValues.count < minSamplesHRV {
            return AKPerfHRVResult(
                rows: [],
                error: "Za mało danych R-R (\(rrValues.count) < \(minSamplesHRV))"
            )
        }
        let q1 = AKPerfMath.quantile(rrValues, 0.25)
        let q3 = AKPerfMath.quantile(rrValues, 0.75)
        let iqr = q3 - q1
        let lowerBound = q1 - 1.5 * iqr
        let upperBound = q3 + 1.5 * iqr
        let low = max(300.0, lowerBound)
        let high = min(2000.0, upperBound)
        var filteredTimes: [Double] = []
        var filteredRR: [Double] = []
        for i in 0..<rrValues.count where rrValues[i] >= low && rrValues[i] <= high {
            filteredTimes.append(timeValues[i])
            filteredRR.append(rrValues[i])
        }
        if filteredRR.count < minSamplesHRV {
            return AKPerfHRVResult(
                rows: [],
                error: "Za mało danych R-R po usunięciu artefaktów (\(filteredRR.count) < \(minSamplesHRV))"
            )
        }
        var meanVal = filteredRR.reduce(0.0, +) / Double(filteredRR.count)
        if meanVal < 2.0 {
            for i in 0..<filteredRR.count { filteredRR[i] *= 1000.0 }
            meanVal *= 1000.0
        } else if meanVal > 2000.0 {
            for i in 0..<filteredRR.count { filteredRR[i] /= 1000.0 }
            meanVal /= 1000.0
        }
        _ = meanVal
        guard let startT = filteredTimes.first, let endT = filteredTimes.last else {
            return AKPerfHRVResult(rows: [], error: "Brak wyników (zbyt mało danych w oknach?)")
        }
        var rows: [AKPerfHRVRow] = []
        var currT = startT + Double(windowSec)
        var leftIdx = 0
        var rightIdx = 0
        let count = filteredTimes.count
        while currT < endT {
            while rightIdx < count && filteredTimes[rightIdx] <= currT { rightIdx += 1 }
            let winStart = currT - Double(windowSec)
            while leftIdx < rightIdx && filteredTimes[leftIdx] < winStart { leftIdx += 1 }
            let windowLen = rightIdx - leftIdx
            if windowLen >= 30 {
                let windowRR = Array(filteredRR[leftIdx..<rightIdx])
                let q25 = AKPerfMath.percentile(windowRR, 25)
                let q75 = AKPerfMath.percentile(windowRR, 75)
                let wIqr = q75 - q25
                let lowW = q25 - 1.5 * wIqr
                let highW = q75 + 1.5 * wIqr
                let cleanRR = windowRR.filter { $0.isFinite && $0 > lowW && $0 < highW }
                if cleanRR.count >= 20 {
                    var diffSq = 0.0
                    for k in 0..<(cleanRR.count - 1) {
                        let d = cleanRR[k + 1] - cleanRR[k]
                        diffSq += d * d
                    }
                    let rmssd = sqrt(diffSq / Double(cleanRR.count - 1))
                    let sdnn = AKPerfMath.nanStd(cleanRR, ddof: 0)
                    let meanRR = cleanRR.reduce(0.0, +) / Double(cleanRR.count)
                    var alpha1 = calcAlpha1(cleanRR)
                    if !alpha1.isNaN {
                        alpha1 = max(0.2, min(1.8, alpha1))
                        rows.append(AKPerfHRVRow(
                            time: currT, alpha1: alpha1, rmssd: rmssd, sdnn: sdnn, meanRR: meanRR
                        ))
                    }
                }
            }
            currT += Double(stepSec)
        }
        if rows.isEmpty {
            return AKPerfHRVResult(rows: [], error: "Brak wyników (zbyt mało danych w oknach?)")
        }
        return AKPerfHRVResult(rows: rows, error: nil)
    }

    /// Port of Poincaré RR geometry from `modules/ui/hrv.py`.
    static func poincareData(raw: AKPerfRawData) -> AKPerfPoincareData? {
        guard let rrCol = raw.order.first(where: { col in
            let lower = col.lowercased()
            return ["rr", "hrv", "ibi", "r-r"].contains(where: { lower.contains($0) })
        }) else {
            return nil
        }
        var series = raw.values(rrCol).filter { $0.isFinite }
        guard !series.isEmpty else { return nil }
        let mean = series.reduce(0.0, +) / Double(series.count)
        if mean < 2.0 {
            series = series.map { $0 * 1000.0 }
        }
        series = series.filter { $0 > 300 && $0 < 2000 }
        if series.count <= 10 { return nil }
        let rrN = Array(series.dropLast())
        let rrN1 = Array(series.dropFirst())
        let diffRR = zip(rrN1, rrN).map { pair in pair.0 - pair.1 }
        let sd1 = AKPerfMath.nanStd(diffRR, ddof: 0) / sqrt(2.0)
        let stdRaw = AKPerfMath.nanStd(series, ddof: 0)
        let stdDiff = AKPerfMath.nanStd(diffRR, ddof: 0)
        let sd2Squared = 2.0 * stdRaw * stdRaw - 0.5 * stdDiff * stdDiff
        let sd2 = sd2Squared >= 0 ? sqrt(sd2Squared) : Double.nan
        let ratio = sd1 > 0 ? sd2 / sd1 : 0.0
        return AKPerfPoincareData(
            rrN: rrN, rrN1: rrN1, sd1: sd1, sd2: sd2, ratio: ratio,
            minRR: series.min() ?? 0, maxRR: series.max() ?? 0
        )
    }
}
