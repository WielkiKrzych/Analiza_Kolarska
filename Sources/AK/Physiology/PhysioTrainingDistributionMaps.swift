import Foundation

public struct PhysioTrainingSummary {
    public var totalWorkoutTimeMin: Double = 0
    public var primaryZone: [String: [String: Any]] = [:]
    public var zoneBalanceScore: Double = 0
    public var intensityDistribution: [String: Double] = [:]
    public var recommendations: [String] = []
    public init() {}
}

public struct PhysioTrainingDistributionResult {
    public var powerZones: [String: Int] = [:]
    public var powerTotalSeconds: Int? = nil
    public var powerCPUsed: Double? = nil
    public var heartRateZones: [String: Int] = [:]
    public var hrTotalSeconds: Int? = nil
    public var hrMaxUsed: Double? = nil
    public var hrRestUsed: Double? = nil
    public var smo2Zones: [String: Int] = [:]
    public var smo2TotalSeconds: Int? = nil
    public var smo2RangeUsed: (Double, Double)? = nil
    public var summary = PhysioTrainingSummary()
}

public enum PhysioTrainingDistribution {

    public static let defaultPowerZones: [(String, Double, Double)] = [
        ("Z1 Recovery", 0, 0.55),
        ("Z2 Endurance", 0.55, 0.75),
        ("Z3 Tempo", 0.75, 0.90),
        ("Z4 Threshold", 0.90, 1.05),
        ("Z5 VO2max", 1.05, 1.20),
        ("Z6 Anaerobic", 1.20, 10.0)
    ]

    public static func calculatePowerZonesTime(_ frame: PhysioFrame, cp: Double, zones: [String: (Double, Double)]? = nil) -> [String: Int] {
        guard let watts = frame.col("watts"), cp > 0 else { return [:] }
        let values = watts.map { $0.isNaN ? 0.0 : $0 }
        let zoneList: [(String, Double, Double)]
        if let z = zones {
            zoneList = z.keys.sorted().map { ($0, z[$0]!.0, z[$0]!.1) }
        } else {
            zoneList = defaultPowerZones
        }
        var results: [String: Int] = [:]
        for (name, lowPct, highPct) in zoneList {
            let lowWatts = cp * lowPct
            let highWatts = cp * highPct
            let count = values.filter { $0 >= lowWatts && $0 < highWatts }.count
            results[name] = count
        }
        return results
    }

    public static func calculateHRZonesTime(
        _ frame: PhysioFrame,
        hrMax: Double,
        hrRest: Double? = nil,
        zones: [String: (Double, Double)]? = nil
    ) -> [String: Int] {
        guard let hr = frame.col("hr"), hrMax > 0 else { return [:] }
        var hrValues: [Double]
        let zonesList: [(String, Double, Double)]
        if let rest = hrRest, hrMax > rest {
            let hrr = hrMax - rest
            hrValues = hr.map { v in
                if v.isNaN { return 0.0 }
                return ((v - rest) / hrr) * 100.0
            }
            if let z = zones {
                zonesList = z.keys.sorted().map { ($0, z[$0]!.0, z[$0]!.1) }
            } else {
                zonesList = [
                    ("Z1 Very Light", 0, 30),
                    ("Z2 Light", 30, 40),
                    ("Z3 Moderate", 40, 60),
                    ("Z4 Hard", 60, 80),
                    ("Z5 Very Hard", 80, 100)
                ]
            }
        } else {
            hrValues = hr.map { v in
                if v.isNaN { return 0.0 }
                return (v / hrMax) * 100.0
            }
            if let z = zones {
                zonesList = z.keys.sorted().map { ($0, z[$0]!.0, z[$0]!.1) }
            } else {
                zonesList = [
                    ("Z1 Very Light", 0, 50),
                    ("Z2 Light", 50, 60),
                    ("Z3 Moderate", 60, 70),
                    ("Z4 Hard", 70, 80),
                    ("Z5 Very Hard", 80, 90),
                    ("Z6 Maximum", 90, 100)
                ]
            }
        }
        var results: [String: Int] = [:]
        for (name, lowPct, highPct) in zonesList {
            results[name] = hrValues.filter { $0 >= lowPct && $0 < highPct }.count
        }
        return results
    }

    public static func calculateSmO2ZonesTime(
        _ frame: PhysioFrame,
        smo2Min: Double,
        smo2Max: Double,
        zones: [String: (Double, Double)]? = nil
    ) -> [String: Int] {
        guard let smo2 = frame.col("smo2"), smo2Max > smo2Min else { return [:] }
        let range = smo2Max - smo2Min
        let normalized: [Double] = smo2.map { v in
            if v.isNaN { return 0.0 }
            return ((v - smo2Min) / range) * 100.0
        }
        let zonesList: [(String, Double, Double)]
        if let z = zones {
            zonesList = z.keys.sorted().map { ($0, z[$0]!.0, z[$0]!.1) }
        } else {
            zonesList = [
                ("Very High", 80, 100),
                ("High", 60, 80),
                ("Moderate", 40, 60),
                ("Low", 20, 40),
                ("Very Low", 0, 20)
            ]
        }
        var results: [String: Int] = [:]
        for (name, lowPct, highPct) in zonesList {
            results[name] = normalized.filter { $0 >= lowPct && $0 < highPct }.count
        }
        return results
    }

    static func orderedZoneKeys(_ dict: [String: Int], defaultOrder: [String]) -> [String] {
        var keys: [String] = []
        for k in defaultOrder where dict[k] != nil { keys.append(k) }
        for k in dict.keys.sorted() where !keys.contains(k) { keys.append(k) }
        return keys
    }

    static func calculateSummary(_ result: PhysioTrainingDistributionResult) -> PhysioTrainingSummary {
        var summary = PhysioTrainingSummary()
        var totalSeconds = 0
        if let p = result.powerTotalSeconds {
            totalSeconds = p
        } else if let h = result.hrTotalSeconds {
            totalSeconds = h
        } else if let s = result.smo2TotalSeconds {
            totalSeconds = s
        }
        if totalSeconds > 0 {
            summary.totalWorkoutTimeMin = PhysioMath.pyRound(Double(totalSeconds) / 60.0, 1)
        }
        if !result.powerZones.isEmpty {
            let keys = orderedZoneKeys(result.powerZones, defaultOrder: defaultPowerZones.map { $0.0 })
            var bestKey = keys[0]
            var bestVal = result.powerZones[bestKey] ?? 0
            for k in keys.dropFirst() {
                let v = result.powerZones[k] ?? 0
                if v > bestVal { bestVal = v; bestKey = k }
            }
            let pct = totalSeconds > 0 ? PhysioMath.pyRound(Double(bestVal) / Double(totalSeconds) * 100.0, 1) : 0.0
            let entry: [String: Any] = ["zone": bestKey, "time_seconds": bestVal, "percentage": pct]
            summary.primaryZone["power"] = entry
        }
        if !result.heartRateZones.isEmpty {
            let keys = orderedZoneKeys(result.heartRateZones, defaultOrder: [
                "Z1 Very Light", "Z2 Light", "Z3 Moderate", "Z4 Hard", "Z5 Very Hard", "Z6 Maximum"
            ])
            var bestKey = keys[0]
            var bestVal = result.heartRateZones[bestKey] ?? 0
            for k in keys.dropFirst() {
                let v = result.heartRateZones[k] ?? 0
                if v > bestVal { bestVal = v; bestKey = k }
            }
            let pct = totalSeconds > 0 ? PhysioMath.pyRound(Double(bestVal) / Double(totalSeconds) * 100.0, 1) : 0.0
            let entry: [String: Any] = ["zone": bestKey, "time_seconds": bestVal, "percentage": pct]
            summary.primaryZone["heart_rate"] = entry
        }
        if !result.smo2Zones.isEmpty {
            let keys = orderedZoneKeys(result.smo2Zones, defaultOrder: ["Very High", "High", "Moderate", "Low", "Very Low"])
            var bestKey = keys[0]
            var bestVal = result.smo2Zones[bestKey] ?? 0
            for k in keys.dropFirst() {
                let v = result.smo2Zones[k] ?? 0
                if v > bestVal { bestVal = v; bestKey = k }
            }
            let pct = totalSeconds > 0 ? PhysioMath.pyRound(Double(bestVal) / Double(totalSeconds) * 100.0, 1) : 0.0
            let entry: [String: Any] = ["zone": bestKey, "time_seconds": bestVal, "percentage": pct]
            summary.primaryZone["smO2"] = entry
        }
        if !result.powerZones.isEmpty && totalSeconds > 0 {
            var easy = 0
            var moderate = 0
            var hard = 0
            for (k, v) in result.powerZones {
                if k.contains("Z1") || k.contains("Z2") || k.contains("Recovery") || k.contains("Endurance") {
                    easy += v
                }
                if k.contains("Z3") || k.contains("Z4") || k.contains("Tempo") || k.contains("Threshold") {
                    moderate += v
                }
                if k.contains("Z5") || k.contains("Z6") || k.contains("VO2") || k.contains("Anaerobic") {
                    hard += v
                }
            }
            summary.intensityDistribution["easy_percent"] = PhysioMath.pyRound(Double(easy) / Double(totalSeconds) * 100.0, 1)
            summary.intensityDistribution["moderate_percent"] = PhysioMath.pyRound(Double(moderate) / Double(totalSeconds) * 100.0, 1)
            summary.intensityDistribution["hard_percent"] = PhysioMath.pyRound(Double(hard) / Double(totalSeconds) * 100.0, 1)
        }
        if !result.powerZones.isEmpty && totalSeconds > 0 {
            let zoneTimes = result.powerZones.values.map { Double($0) }
            if zoneTimes.count > 1 {
                let meanTime = PhysioMath.npMean(zoneTimes)
                if meanTime > 0 {
                    let stdTime = PhysioMath.npStd(zoneTimes)
                    let cv = stdTime / meanTime
                    summary.zoneBalanceScore = max(0, min(100, 100.0 * (1.0 - cv)))
                }
            }
        }
        summary.recommendations = generateTrainingRecommendations(summary)
        return summary
    }

    public static func calculateTrainingDistribution(
        _ frame: PhysioFrame,
        cp: Double,
        hrMax: Double? = nil,
        hrRest: Double? = nil,
        smo2Min: Double? = nil,
        smo2Max: Double? = nil,
        zonesDict: [String: (Double, Double)]? = nil
    ) -> PhysioTrainingDistributionResult {
        var result = PhysioTrainingDistributionResult()
        if frame.col("watts") != nil && cp > 0 {
            result.powerZones = calculatePowerZonesTime(frame, cp: cp, zones: zonesDict)
            result.powerTotalSeconds = frame.rowCount
            result.powerCPUsed = cp
        }
        if frame.col("hr") != nil, let hm = hrMax, hm > 0 {
            result.heartRateZones = calculateHRZonesTime(frame, hrMax: hm, hrRest: hrRest, zones: zonesDict)
            result.hrTotalSeconds = frame.rowCount
            result.hrMaxUsed = hm
            if let rest = hrRest { result.hrRestUsed = rest }
        }
        if frame.col("smo2") != nil, let smin = smo2Min, let smax = smo2Max, smax > smin {
            result.smo2Zones = calculateSmO2ZonesTime(frame, smo2Min: smin, smo2Max: smax, zones: zonesDict)
            result.smo2TotalSeconds = frame.rowCount
            result.smo2RangeUsed = (smin, smax)
        }
        result.summary = calculateSummary(result)
        return result
    }

    public static func generateTrainingRecommendations(_ summary: PhysioTrainingSummary) -> [String] {
        var recommendations: [String] = []
        let totalTime = summary.totalWorkoutTimeMin
        let intensityDist = summary.intensityDistribution
        let zoneBalance = summary.zoneBalanceScore
        if totalTime == 0 {
            return ["⚠️ Za mało danych do analizy rozkładu treningowego."]
        }
        let easyPct = intensityDist["easy_percent"] ?? 0
        let hardPct = intensityDist["hard_percent"] ?? 0
        if easyPct < 70 && totalTime > 60 {
            recommendations.append(String(
                format: "🔄 Rozważ zwiększenie części łatwej (Z1-Z2) z %.1f%% do 70-80%% dla lepszej regeneracji i adaptacji tlenowej.",
                easyPct
            ))
        } else if easyPct > 85 {
            recommendations.append(String(
                format: "⚡ Część łatwa stanowi %.1f%% treningu. Rozważ dodanie większej ilości pracy w Z3-Z4 dla zwiększenia progu mleczanowego.",
                easyPct
            ))
        }
        if hardPct > 20 && totalTime > 90 {
            recommendations.append(String(
                format: "💪 Intensywna część (Z5-Z6) wynosi %.1f%%. Upewnij się, że masz odpowiednią regenerację między ciężkimi odcinkami.",
                hardPct
            ))
        }
        if zoneBalance < 30 {
            recommendations.append(String(
                format: "🎯 Bardzo nierównomierny rozkład stref (score: %.0f/100). Trening jest silnie spolaryzowany. Dobrze dla przygotowań wyścigowych, ale może prowadzić do przetrenowania przy długotrwałym stosowaniu.",
                zoneBalance
            ))
        } else if zoneBalance > 70 {
            recommendations.append(String(
                format: "⚖️ Bardzo równomierny rozkład stref (score: %.0f/100). Idealny dla okresu podstawowego i regeneracji aktywnej.",
                zoneBalance
            ))
        }
        if let primaryPower = summary.primaryZone["power"],
           let zoneName = primaryPower["zone"] as? String,
           let zonePct = primaryPower["percentage"] as? Double {
            if zoneName.contains("Z1") || zoneName.contains("Recovery") {
                if zonePct > 50 {
                    recommendations.append(String(
                        format: "🚴‍♂️ Głównie strefa regeneracyjna (%.1f%%). Rozważ włączenie interwałów tempa lub podbiegów dla bodźca treningowego.",
                        zonePct
                    ))
                }
            } else if zoneName.contains("Z5") || zoneName.contains("Anaerobic") || zoneName.contains("VO2") {
                if zonePct > 40 {
                    recommendations.append(String(
                        format: "🔥 Dominuje strefa beztlenowa (%.1f%%). Taki rozkład jest typowy dla wyścigów krytycznych lub sprintów. Uważaj na akumulację zmęczenia.",
                        zonePct
                    ))
                }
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

    public static func getZoneColorMapping() -> [String: String] {
        return [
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
            "Very Low": "#43A047"
        ]
    }
}

public struct PhysioOverallDriftMetrics {
    public var hrDriftSlope: Double? = nil
    public var smo2Slope: Double? = nil
    public var correlationPowerHR: Double? = nil
    public var correlationPowerSmo2: Double? = nil
}

public struct PhysioDriftAnalysis {
    public var metrics: PhysioDriftMetrics
    public var timeMin: [Double]
    public var hrSmooth: [Double]
    public var hrTrend: [Double]
    public var smo2Smooth: [Double]?
    public var smo2Trend: [Double]?
    public var smo2ColumnName: String?
}

public enum PhysioMaps {

    public static func detectConstantPowerSegments(
        _ frame: PhysioFrame,
        tolerancePct: Double = 5.0,
        minDurationSec: Int = 120
    ) -> [(Int, Int, Double)] {
        guard let wattsRaw = frame.col("watts") else { return [] }
        let watts = wattsRaw.map { $0.isNaN ? 0.0 : $0 }
        let n = watts.count
        if n < minDurationSec { return [] }
        var segments: [(Int, Int, Double)] = []
        let windowSize = minDurationSec
        var i = 0
        while i < n - windowSize {
            let window = Array(watts[i..<(i + windowSize)])
            let medianPower = PhysioMath.median(window)
            if medianPower < 50 {
                i += windowSize / 2
                continue
            }
            let lower = medianPower * (1.0 - tolerancePct / 100.0)
            let upper = medianPower * (1.0 + tolerancePct / 100.0)
            if window.allSatisfy({ $0 >= lower && $0 <= upper }) {
                var endIdx = i + windowSize
                while endIdx < n {
                    if watts[endIdx] >= lower && watts[endIdx] <= upper {
                        endIdx += 1
                    } else {
                        break
                    }
                }
                let avgPower = PhysioMath.npMean(Array(watts[i..<endIdx]))
                segments.append((i, endIdx, avgPower))
                i = endIdx
            } else {
                i += 1
            }
        }
        return segments
    }

    static func corr(_ x: [Double], _ y: [Double]) -> Double? {
        let n = min(x.count, y.count)
        if n == 0 { return nil }
        let r = PhysioMath.pearson(Array(x.prefix(n)), Array(y.prefix(n)))
        if r.isNaN { return nil }
        return PhysioMath.pyRound(r, 3)
    }

    public static func calculateDriftMetrics(_ frame: PhysioFrame) -> PhysioOverallDriftMetrics {
        var result = PhysioOverallDriftMetrics()
        let hrCol = ["heartrate", "hr", "heart_rate", "HeartRate"].first { frame.col($0) != nil }
        guard let watts = frame.col("watts"), let hrName = hrCol, let hr = frame.col(hrName) else {
            return result
        }
        result.correlationPowerHR = corr(watts, hr)
        if let smo2 = frame.col("smo2") {
            result.correlationPowerSmo2 = corr(watts, smo2)
        }
        let segments = detectConstantPowerSegments(frame, tolerancePct: 10, minDurationSec: 300)
        if !segments.isEmpty {
            var longest = segments[0]
            for s in segments.dropFirst() {
                if (s.1 - s.0) > (longest.1 - longest.0) {
                    longest = s
                }
            }
            let segment = PhysioStepDetection.subsetFrame(frame, indices: Array(longest.0..<longest.1))
            let count = segment.rowCount
            let timeMin = (0..<count).map { Double($0) / 60.0 }
            if count > 30 {
                let segHR = segment.colOrEmpty(hrName)
                if let lr = try? PhysioMath.linregress(timeMin, segHR) {
                    result.hrDriftSlope = PhysioMath.pyRound(lr.slope, 3)
                }
            }
            if let smo2 = segment.col("smo2") {
                let validCount = smo2.filter { !$0.isNaN }.count
                if validCount > 30 {
                    var tv: [Double] = []
                    var sv: [Double] = []
                    for i in 0..<min(count, smo2.count) where !smo2[i].isNaN {
                        tv.append(timeMin[i])
                        sv.append(smo2[i])
                    }
                    if let lr = try? PhysioMath.linregress(tv, sv) {
                        result.smo2Slope = PhysioMath.pyRound(lr.slope, 3)
                    }
                }
            }
        }
        return result
    }

    public static func trendAtConstantPower(
        _ frame: PhysioFrame,
        powerTarget: Double,
        tolerancePct: Double = 5.0,
        minDurationSec: Int = 120
    ) -> PhysioDriftAnalysis? {
        let hrColName = ["heartrate", "hr", "heart_rate"].first { frame.col($0) != nil }
        guard let watts = frame.col("watts"), let hrName = hrColName, let hrAll = frame.col(hrName) else {
            return nil
        }
        let lower = powerTarget * (1.0 - tolerancePct / 100.0)
        let upper = powerTarget * (1.0 + tolerancePct / 100.0)
        var idx: [Int] = []
        for i in 0..<frame.rowCount where i < watts.count && watts[i] >= lower && watts[i] <= upper {
            idx.append(i)
        }
        if idx.count < minDurationSec { return nil }
        let segment = PhysioStepDetection.subsetFrame(frame, indices: idx)
        let count = segment.rowCount
        let timeMin = (0..<count).map { Double($0) / 60.0 }
        let segHR = segment.colOrEmpty(hrName)
        guard let hrLR = try? PhysioMath.linregress(timeMin, segHR) else { return nil }
        let hrSmooth = PhysioMath.rollingMean(segHR, window: 30, minPeriods: 1)
        let hrTrend = timeMin.map { hrLR.slope * $0 + hrLR.intercept }
        let smo2ColName = ["smo2", "SmO2", "muscle_oxygen"].first { segment.col($0) != nil }
        var smo2Slope: Double? = nil
        var smo2P: Double? = nil
        var smo2Intercept: Double? = nil
        var corrPowerSmo2: Double? = nil
        var smo2Smooth: [Double]? = nil
        var smo2Trend: [Double]? = nil
        var usedSmo2Col: String? = nil
        if let sName = smo2ColName, let smo2 = segment.col(sName) {
            let validCount = smo2.filter { !$0.isNaN }.count
            if validCount > 10 {
                var tv: [Double] = []
                var sv: [Double] = []
                for i in 0..<min(count, smo2.count) where !smo2[i].isNaN {
                    tv.append(timeMin[i])
                    sv.append(smo2[i])
                }
                if let lr = try? PhysioMath.linregress(tv, sv) {
                    smo2Slope = lr.slope
                    smo2P = lr.p
                    smo2Intercept = lr.intercept
                }
                if let fullSmo2 = frame.col(sName) {
                    let r = PhysioMath.pearson(watts, fullSmo2)
                    corrPowerSmo2 = r.isNaN ? nil : r
                }
                smo2Smooth = PhysioMath.rollingMean(smo2, window: 30, minPeriods: 1)
                if let sSlope = smo2Slope, let sInt = smo2Intercept {
                    smo2Trend = timeMin.map { sSlope * $0 + sInt }
                }
                usedSmo2Col = sName
            }
        }
        let rawCorrHR = PhysioMath.pearson(watts, hrAll)
        let corrPowerHR: Double? = rawCorrHR.isNaN ? nil : rawCorrHR
        let segPower = segment.colOrEmpty("watts")
        let metrics = PhysioDriftMetrics(
            hrDriftSlope: hrLR.slope,
            hrDriftPvalue: hrLR.p,
            smo2Slope: smo2Slope,
            smo2Pvalue: smo2P,
            correlationPowerHR: corrPowerHR,
            correlationPowerSmo2: corrPowerSmo2,
            segmentDurationMin: Double(count) / 60.0,
            avgPower: PhysioMath.npMean(segPower)
        )
        return PhysioDriftAnalysis(
            metrics: metrics,
            timeMin: timeMin,
            hrSmooth: hrSmooth,
            hrTrend: hrTrend,
            smo2Smooth: smo2Smooth,
            smo2Trend: smo2Trend,
            smo2ColumnName: usedSmo2Col
        )
    }
}
