import Foundation
import CryptoKit

struct HistoryPercentileRanking {
    let metric: String
    let value: Double
    let percentile: Double
    let category: String
    let sampleSize: Int
}

struct HistoryAnonymizedProfile {
    let anonymousId: String
    let ageBracket: String
    let weightBracket: String
    let gender: String
    let ftpWkg: Double
    let vo2maxEstimate: Double
    let mmp5sWkg: Double
    let mmp1mWkg: Double
    let mmp5mWkg: Double
    let mmp20mWkg: Double
}

/// Port of `modules/social/comparison.py:DataAnonymizer`.
final class HistoryDataAnonymizer {
    let salt: String

    static let ageBrackets: [(Double, Double)] = [
        (18, 25), (25, 30), (30, 35), (35, 40), (40, 45),
        (45, 50), (50, 55), (55, 60), (60, 100),
    ]

    static let weightBrackets: [(Double, Double)] = [
        (45, 50), (50, 55), (55, 60), (60, 65), (65, 70),
        (70, 75), (75, 80), (80, 85), (85, 90), (90, 100),
    ]

    init(salt: String = "tri_dashboard_2024") {
        self.salt = salt
    }

    func createAnonymousId(_ identifier: String) -> String {
        let salted = "\(salt):\(identifier)"
        let digest = SHA256.hash(data: Data(salted.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(16))
    }

    func getBracket(_ value: Double, _ brackets: [(Double, Double)]) -> String {
        for (low, high) in brackets where value >= low && value < high {
            return "\(HistoryMath.formatFixed(low, 0))-\(HistoryMath.formatFixed(high, 0))"
        }
        return "unknown"
    }

    func anonymizeSession(
        table: HistoryTable,
        metrics: [String: Double],
        age: Int,
        weight: Double,
        gender: String
    ) -> [String: Any] {
        let safeWeight = weight <= 0 ? 70.0 : weight
        let avgWatts = metrics["avg_watts"] ?? 0.0
        let npVal = metrics["np"] ?? avgWatts

        var result: [String: Any] = [:]
        if table.has("watts") {
            let watts = table.values("watts")
            let windows: [(Int, String)] = [(5, "5s"), (60, "1m"), (300, "5m"), (1200, "20m")]
            for (window, label) in windows where watts.count >= window {
                if let mmp = HistoryProcessing.maxRollingMean(watts, window: window), !mmp.isNaN {
                    result["mmp_\(label)_wkg"] = mmp / safeWeight
                }
            }
        }

        var zoneDist: [String: Double] = [:]
        if table.has("Zone") {
            let zones = table.values("Zone")
            var counts: [Double: Int] = [:]
            var total = 0
            for value in zones where !value.isNaN {
                counts[value, default: 0] += 1
                total += 1
            }
            if total > 0 {
                for (zone, count) in counts {
                    let label: String
                    if zone.rounded() == zone {
                        label = String(Int(zone))
                    } else {
                        label = String(zone)
                    }
                    zoneDist[label] = Double(count) / Double(total)
                }
            }
        }

        result["age_bracket"] = getBracket(Double(age), HistoryDataAnonymizer.ageBrackets)
        result["weight_bracket"] = getBracket(safeWeight, HistoryDataAnonymizer.weightBrackets)
        result["gender"] = gender
        result["ftp_wkg"] = npVal / safeWeight
        result["duration_min"] = Double(table.count / 60)
        result["tss"] = metrics["tss"] ?? 0.0
        result["zone_distribution"] = zoneDist
        return result
    }

    func anonymizeProfile(
        userId: String,
        age: Int,
        weight: Double,
        gender: String,
        ftp: Double,
        mmpData: [String: Double]
    ) -> HistoryAnonymizedProfile {
        let safeWeight = weight > 0 ? weight : 0.0
        return HistoryAnonymizedProfile(
            anonymousId: createAnonymousId(userId),
            ageBracket: getBracket(Double(age), HistoryDataAnonymizer.ageBrackets),
            weightBracket: getBracket(weight, HistoryDataAnonymizer.weightBrackets),
            gender: gender,
            ftpWkg: safeWeight > 0 ? ftp / safeWeight : 0.0,
            vo2maxEstimate: mmpData["vo2max"] ?? 0.0,
            mmp5sWkg: safeWeight > 0 ? (mmpData["5s"] ?? 0.0) / safeWeight : 0.0,
            mmp1mWkg: safeWeight > 0 ? (mmpData["1m"] ?? 0.0) / safeWeight : 0.0,
            mmp5mWkg: safeWeight > 0 ? (mmpData["5m"] ?? 0.0) / safeWeight : 0.0,
            mmp20mWkg: safeWeight > 0 ? (mmpData["20m"] ?? 0.0) / safeWeight : 0.0
        )
    }
}

/// Port of `modules/social/comparison.py:ComparisonService`.
final class HistoryComparisonService {
    let anonymizer: HistoryDataAnonymizer

    static let ftpPercentilesMale: [Double: Double] = [
        2.0: 10, 2.5: 25, 3.0: 40, 3.5: 55, 4.0: 70,
        4.5: 82, 5.0: 90, 5.5: 95, 6.0: 98, 6.5: 99,
    ]

    static let ftpPercentilesFemale: [Double: Double] = [
        1.5: 10, 2.0: 25, 2.5: 40, 3.0: 55, 3.5: 70,
        4.0: 85, 4.5: 93, 5.0: 97, 5.5: 99,
    ]

    static let vo2maxPercentiles: [String: [String: [(Double, Double)]]] = [
        "M": [
            "20-29": [(25, 10), (35, 25), (42, 50), (48, 75), (55, 90)],
            "30-39": [(23, 10), (32, 25), (39, 50), (45, 75), (52, 90)],
            "40-49": [(20, 10), (28, 25), (35, 50), (42, 75), (48, 90)],
            "50-59": [(18, 10), (25, 25), (32, 50), (38, 75), (44, 90)],
        ],
        "F": [
            "20-29": [(20, 10), (28, 25), (35, 50), (42, 75), (48, 90)],
            "30-39": [(18, 10), (26, 25), (32, 50), (38, 75), (44, 90)],
            "40-49": [(16, 10), (24, 25), (30, 50), (35, 75), (40, 90)],
            "50-59": [(14, 10), (22, 25), (28, 50), (32, 75), (37, 90)],
        ],
    ]

    static let cyclingCategories: [(Double, String)] = [
        (7.0, "World Tour Pro"),
        (5.8, "Cat 1 / Elite"),
        (5.0, "Cat 2"),
        (4.2, "Cat 3"),
        (3.5, "Cat 4"),
        (3.0, "Cat 5"),
        (2.5, "Recreational"),
        (0.0, "Beginner"),
    ]

    init(anonymizer: HistoryDataAnonymizer = HistoryDataAnonymizer()) {
        self.anonymizer = anonymizer
    }

    private func cyclingCategory(_ ftpWkg: Double) -> String {
        for (threshold, category) in HistoryComparisonService.cyclingCategories where ftpWkg >= threshold {
            return category
        }
        return "Beginner"
    }

    private func fitnessLevel(_ percentile: Double) -> String {
        if percentile >= 90 { return "Elite" }
        if percentile >= 75 { return "Excellent" }
        if percentile >= 50 { return "Good" }
        if percentile >= 25 { return "Average" }
        return "Below Average"
    }

    func getFtpPercentile(ftpWkg: Double, gender: String = "M") -> HistoryPercentileRanking {
        let percentiles = gender == "M"
            ? HistoryComparisonService.ftpPercentilesMale
            : HistoryComparisonService.ftpPercentilesFemale
        var lastPct = 0.0
        for wkg in percentiles.keys.sorted() {
            let pct = percentiles[wkg] ?? 0.0
            if ftpWkg < wkg {
                let ratio = ftpWkg / wkg
                return HistoryPercentileRanking(
                    metric: "FTP/kg",
                    value: ftpWkg,
                    percentile: lastPct + (pct - lastPct) * ratio,
                    category: cyclingCategory(ftpWkg),
                    sampleSize: 10000
                )
            }
            lastPct = pct
        }
        return HistoryPercentileRanking(
            metric: "FTP/kg",
            value: ftpWkg,
            percentile: 99.0,
            category: cyclingCategory(ftpWkg),
            sampleSize: 10000
        )
    }

    func getVo2maxPercentile(vo2max: Double, age: Int, gender: String = "M") -> HistoryPercentileRanking {
        var ageBracket = "20-29"
        for bracket in ["20-29", "30-39", "40-49", "50-59"] {
            let parts = bracket.split(separator: "-").compactMap { Int($0) }
            if parts.count == 2, age >= parts[0], age <= parts[1] {
                ageBracket = bracket
                break
            }
        }
        let genderData = HistoryComparisonService.vo2maxPercentiles[gender]
            ?? HistoryComparisonService.vo2maxPercentiles["M"]!
        let brackets = genderData[ageBracket] ?? genderData["30-39"]!
        var lastPct = 0.0
        for (threshold, pct) in brackets {
            if vo2max < threshold {
                return HistoryPercentileRanking(
                    metric: "VO2max",
                    value: vo2max,
                    percentile: lastPct + (pct - lastPct) * (vo2max / threshold),
                    category: fitnessLevel(pct),
                    sampleSize: 5000
                )
            }
            lastPct = pct
        }
        return HistoryPercentileRanking(
            metric: "VO2max",
            value: vo2max,
            percentile: 95.0,
            category: "Elite",
            sampleSize: 5000
        )
    }

    func getSummaryRankings(
        ftp: Double, weight: Double, vo2max: Double, age: Int, gender: String
    ) -> [HistoryPercentileRanking] {
        var rankings: [HistoryPercentileRanking] = []
        if weight > 0 {
            rankings.append(getFtpPercentile(ftpWkg: ftp / weight, gender: gender))
        }
        if vo2max > 0 {
            rankings.append(getVo2maxPercentile(vo2max: vo2max, age: age, gender: gender))
        }
        return rankings
    }
}

/// Port of `modules/social/reference_data.py`.
enum HistoryReferenceData {
    static let maleCPWkg: [String: [(Double, Double)]] = [
        "20-29": [(5, 2.8), (10, 3.2), (25, 3.8), (50, 4.5), (75, 5.2), (90, 5.8), (95, 6.3)],
        "30-39": [(5, 2.6), (10, 3.0), (25, 3.5), (50, 4.2), (75, 4.9), (90, 5.5), (95, 6.0)],
        "40-49": [(5, 2.4), (10, 2.8), (25, 3.2), (50, 3.9), (75, 4.5), (90, 5.1), (95, 5.6)],
        "50-59": [(5, 2.2), (10, 2.5), (25, 3.0), (50, 3.5), (75, 4.1), (90, 4.6), (95, 5.1)],
    ]

    static let femaleCPWkg: [String: [(Double, Double)]] = [
        "20-29": [(5, 2.2), (10, 2.6), (25, 3.1), (50, 3.7), (75, 4.3), (90, 4.8), (95, 5.3)],
        "30-39": [(5, 2.1), (10, 2.4), (25, 2.9), (50, 3.5), (75, 4.0), (90, 4.5), (95, 5.0)],
        "40-49": [(5, 1.9), (10, 2.2), (25, 2.7), (50, 3.2), (75, 3.7), (90, 4.2), (95, 4.7)],
        "50-59": [(5, 1.7), (10, 2.0), (25, 2.4), (50, 2.9), (75, 3.4), (90, 3.8), (95, 4.3)],
    ]

    static let maleVo2max: [String: [(Double, Double)]] = [
        "20-29": [(5, 33), (10, 37), (25, 42), (50, 48), (75, 54), (90, 59), (95, 63)],
        "30-39": [(5, 31), (10, 35), (25, 40), (50, 45), (75, 51), (90, 56), (95, 60)],
        "40-49": [(5, 29), (10, 33), (25, 37), (50, 42), (75, 48), (90, 53), (95, 57)],
        "50-59": [(5, 26), (10, 30), (25, 34), (50, 39), (75, 44), (90, 49), (95, 53)],
    ]

    static let femaleVo2max: [String: [(Double, Double)]] = [
        "20-29": [(5, 28), (10, 32), (25, 37), (50, 42), (75, 48), (90, 53), (95, 57)],
        "30-39": [(5, 26), (10, 30), (25, 34), (50, 39), (75, 44), (90, 49), (95, 53)],
        "40-49": [(5, 24), (10, 28), (25, 32), (50, 37), (75, 42), (90, 47), (95, 51)],
        "50-59": [(5, 22), (10, 25), (25, 29), (50, 34), (75, 39), (90, 43), (95, 47)],
    ]

    static let maleWPrimeJkg: [String: [(Double, Double)]] = [
        "20-29": [(5, 120), (10, 150), (25, 190), (50, 240), (75, 290), (90, 340), (95, 370)],
        "30-39": [(5, 110), (10, 140), (25, 180), (50, 225), (75, 275), (90, 320), (95, 350)],
        "40-49": [(5, 100), (10, 130), (25, 165), (50, 210), (75, 255), (90, 300), (95, 330)],
        "50-59": [(5, 90), (10, 115), (25, 150), (50, 190), (75, 235), (90, 275), (95, 305)],
    ]

    static let femaleWPrimeJkg: [String: [(Double, Double)]] = [
        "20-29": [(5, 95), (10, 120), (25, 155), (50, 200), (75, 245), (90, 285), (95, 315)],
        "30-39": [(5, 85), (10, 110), (25, 145), (50, 185), (75, 230), (90, 270), (95, 300)],
        "40-49": [(5, 75), (10, 100), (25, 130), (50, 170), (75, 210), (90, 250), (95, 280)],
        "50-59": [(5, 65), (10, 85), (25, 115), (50, 150), (75, 190), (90, 225), (95, 255)],
    ]

    static func getAgeBracket(age: Int) -> String {
        if age < 30 { return "20-29" }
        if age < 40 { return "30-39" }
        if age < 50 { return "40-49" }
        return "50-59"
    }

    static func getReferenceTable(metric: String, gender: String, age: Int) -> [(Double, Double)] {
        let bracket = getAgeBracket(age: age)
        let upper = gender.uppercased()
        let isMale = upper == "M" || upper == "MALE" || upper == "TRUE"
        let table: [String: [(Double, Double)]]
        switch metric {
        case "cp_wkg": table = isMale ? maleCPWkg : femaleCPWkg
        case "vo2max": table = isMale ? maleVo2max : femaleVo2max
        case "wprime_jkg": table = isMale ? maleWPrimeJkg : femaleWPrimeJkg
        default: table = [:]
        }
        return table[bracket] ?? table["30-39"] ?? []
    }

    static func interpolatePercentile(value: Double, refTable: [(Double, Double)]) -> Double {
        if refTable.isEmpty { return 50.0 }
        let sorted = refTable.sorted { $0.1 < $1.1 }
        if let first = sorted.first, value <= first.1 {
            return max(1.0, first.0)
        }
        if let last = sorted.last, value >= last.1 {
            return min(99.0, last.0)
        }
        for i in 0..<(sorted.count - 1) {
            let (p1, v1) = sorted[i]
            let (p2, v2) = sorted[i + 1]
            if v1 <= value && value <= v2 {
                let t = v2 != v1 ? (value - v1) / (v2 - v1) : 0.5
                return p1 + t * (p2 - p1)
            }
        }
        return 50.0
    }

    static func classifyPercentile(_ percentile: Double) -> String {
        if percentile >= 95 { return "Elita" }
        if percentile >= 90 { return "Wybitny" }
        if percentile >= 75 { return "Bardzo dobry" }
        if percentile >= 50 { return "Powyżej średniej" }
        if percentile >= 25 { return "Poniżej średniej" }
        return "Wymaga poprawy"
    }
}
