import Foundation

// MARK: - Power Duration Curve, FRI, match burns, power zones

struct AKPerfPDC {
    var values: [Int: Double]
    var durations: [Int]

    subscript(duration: Int) -> Double? {
        guard let value = values[duration], value.isFinite else { return nil }
        return value
    }

    static let defaultDurations: [Int] = [1, 5, 10, 15, 30, 60, 120, 300, 600, 1200, 2400, 3600]
}

enum AKPerfPowerAnalytics {

    /// Port of `calculate_power_duration_curve`.
    static func powerDurationCurve(frame: AKPerfFrame, durations: [Int]? = nil) -> AKPerfPDC {
        guard frame.has("watts") else {
            return AKPerfPDC(values: [:], durations: [])
        }
        let list = durations ?? AKPerfPDC.defaultDurations
        let raw = frame.values("watts")
        let watts: [Double] = raw.map { $0.isNaN ? 0.0 : $0 }
        let n = watts.count
        var results: [Int: Double] = [:]
        for duration in list {
            if duration <= 0 || n < duration {
                results[duration] = Double.nan
                continue
            }
            let rolling = AKPerfMath.rollingMean(watts, window: duration, minPeriods: duration)
            let mmp = AKPerfMath.nanMax(rolling)
            results[duration] = mmp
        }
        return AKPerfPDC(values: results, durations: list)
    }

    /// Port of `calculate_fatigue_resistance_index`.
    static func fatigueResistanceIndex(mmp5min: Double?, mmp20min: Double?) -> Double {
        guard let m5 = mmp5min, let m20 = mmp20min else { return 0.0 }
        if m5 <= 0 { return 0.0 }
        return m20 / m5
    }

    /// Port of `count_match_burns`.
    static func countMatchBurns(wBalance: [Double], wPrimeCapacity: Double, thresholdPct: Double = 0.3) -> Int {
        if wBalance.isEmpty || wPrimeCapacity <= 0 { return 0 }
        let threshold = wPrimeCapacity * thresholdPct
        var burns = 0
        var belowThreshold = false
        for value in wBalance {
            if value < threshold && !belowThreshold {
                burns += 1
                belowThreshold = true
            } else if value >= threshold * 1.5 {
                belowThreshold = false
            }
        }
        return burns
    }

    struct ZoneTime {
        var name: String
        var seconds: Int
    }

    static let defaultPowerZones: [(String, Double, Double)] = [
        ("Z1 Recovery", 0.0, 0.55),
        ("Z2 Endurance", 0.55, 0.75),
        ("Z3 Tempo", 0.75, 0.90),
        ("Z4 Threshold", 0.90, 1.05),
        ("Z5 VO2max", 1.05, 1.20),
        ("Z6 Anaerobic", 1.20, 10.0),
    ]

    /// Port of `calculate_power_zones_time`.
    static func powerZonesTime(frame: AKPerfFrame, cp: Double, zones: [(String, Double, Double)]? = nil) -> [ZoneTime] {
        guard frame.has("watts"), cp > 0 else { return [] }
        let defs = zones ?? defaultPowerZones
        let watts = frame.values("watts").map { $0.isNaN ? 0.0 : $0 }
        var results: [ZoneTime] = []
        for (name, lowPct, highPct) in defs {
            let low = cp * lowPct
            let high = cp * highPct
            var count = 0
            for w in watts where w >= low && w < high {
                count += 1
            }
            results.append(ZoneTime(name: name, seconds: count))
        }
        return results
    }

    /// Port of `get_fri_interpretation`.
    static func friInterpretation(fri: Double, sessionDurationMin: Double = 60) -> String {
        let warning = sessionDurationMin < 60 ? " ⚠️ (FRI wymaga min. 60 min sesji!)" : ""
        if fri >= 0.95 { return "🟢 Wyjątkowa wytrzymałość (diesel)" + warning }
        if fri >= 0.90 { return "🟢 Poziom Pro - świetna wytrzymałość" + warning }
        if fri >= 0.85 { return "🟡 Dobrze wytrenowany amator" + warning }
        if fri >= 0.80 { return "🟠 Przeciętny poziom" + warning }
        return "🔴 Profil sprinterski (niska wytrzymałość)" + warning
    }

    /// Port of `estimate_tte`. Invalid inputs yield NaN (Python raises ValueError);
    /// target <= CP yields +infinity; W' == 0 yields 0.
    static func estimateTTE(targetPower: Double, cp: Double, wPrime: Double) -> Double {
        if targetPower <= 0 || cp < 0 || wPrime < 0 { return Double.nan }
        if targetPower <= cp { return Double.infinity }
        if wPrime <= 0 { return 0.0 }
        return wPrime / (targetPower - cp)
    }

    /// Port of `calculate_pulse_power_stats` (average W/bpm and trend drop %).
    static func pulsePowerStats(
        frame: AKPerfFrame, minWatts: Double = 50.0, minHR: Double = 90.0,
        minSamplesTrend: Int = 100
    ) -> (avg: Double, dropPct: Double, count: Int) {
        let wKey = frame.has("watts_smooth") ? "watts_smooth" : "watts"
        let hrKey = frame.has("heartrate_smooth") ? "heartrate_smooth" : "heartrate"
        guard frame.has(wKey), frame.has(hrKey) else { return (0.0, 0.0, 0) }
        let w = frame.values(wKey)
        let hr = frame.values(hrKey)
        let n = min(w.count, hr.count)
        let time = frame.values("time")
        var xs: [Double] = []
        var ys: [Double] = []
        for i in 0..<n where w[i].isFinite && hr[i].isFinite && w[i] > minWatts && hr[i] > minHR {
            xs.append(i < time.count ? time[i] : Double(i))
            ys.append(w[i] / hr[i])
        }
        if xs.isEmpty { return (0.0, 0.0, 0) }
        let avg = AKPerfMath.nanMean(ys)
        var dropPct = 0.0
        if xs.count > minSamplesTrend {
            let reg = AKPerfMath.linearRegression(xs, ys)
            if let firstX = xs.first, let lastX = xs.last {
                let startVal = reg.intercept + reg.slope * firstX
                let endVal = reg.intercept + reg.slope * lastX
                if startVal != 0 {
                    dropPct = (endVal - startVal) / startVal * 100.0
                }
            }
        }
        return (avg, dropPct, xs.count)
    }

    static func estimateTTERange(pdc: AKPerfPDC, cp: Double, wPrime: Double) -> [Double: Double] {
        var results: [Double: Double] = [:]
        for duration in pdc.durations {
            guard let power = pdc[duration], power > 0 else { continue }
            results[power] = estimateTTE(targetPower: power, cp: cp, wPrime: wPrime)
        }
        return results
    }

    /// Port of `classify_phenotype`.
    static func classifyPhenotype(pdc: AKPerfPDC, weight: Double) -> String {
        guard !pdc.values.isEmpty, weight > 0 else { return "unknown" }
        let p5s = pdc[5]
        let p1min = pdc[60]
        let p5min = pdc[300]
        let p20min = pdc[1200]
        if p5s == nil && p1min == nil && p5min == nil && p20min == nil { return "unknown" }
        let p5sKg = (p5s ?? 0) / weight
        let p1minKg = (p1min ?? 0) / weight
        let p5minKg = (p5min ?? 0) / weight
        let p20minKg = (p20min ?? 0) / weight
        var scores: [String: Int] = ["sprinter": 0, "pursuiter": 0, "all_rounder": 0,
                                     "time_trialist": 0, "climber": 0]
        if p5sKg >= 18 { scores["sprinter", default: 0] += 3 }
        else if p5sKg >= 15 { scores["sprinter", default: 0] += 2 }
        else if p5sKg >= 12 { scores["sprinter", default: 0] += 1 }
        if p1minKg >= 8 { scores["pursuiter", default: 0] += 2 }
        if p5minKg >= 6 { scores["pursuiter", default: 0] += 2 }
        if p20minKg >= 5 { scores["time_trialist", default: 0] += 2 }
        if let p5 = p5min, let p20 = p20min, p5 > 0, p20 / p5 >= 0.90 {
            scores["time_trialist", default: 0] += 2
        }
        if p20minKg >= 5.5 && weight < 70 { scores["climber", default: 0] += 3 }
        else if p20minKg >= 5 && weight < 75 { scores["climber", default: 0] += 2 }
        if p5sKg >= 12 && p5minKg >= 5 && p20minKg >= 4 {
            let arr = [p5sKg / 20.0, p1minKg / 10.0, p5minKg / 7.0, p20minKg / 5.5]
            let variance = AKPerfMath.nanStd(arr, ddof: 0)
            if variance < 0.15 { scores["all_rounder", default: 0] += 3 }
        }
        let order = ["sprinter", "pursuiter", "all_rounder", "time_trialist", "climber"]
        var bestKey = order[0]
        var bestScore = scores[bestKey] ?? 0
        for key in order.dropFirst() {
            if (scores[key] ?? 0) > bestScore {
                bestKey = key
                bestScore = scores[key] ?? 0
            }
        }
        if bestScore == 0 { return "all_rounder" }
        return bestKey
    }

    static func phenotypeDescription(_ phenotype: String) -> (emoji: String, name: String, description: String) {
        switch phenotype {
        case "sprinter":
            return ("⚡", "Sprinter", "Eksplozywna moc krótkiego trwania. Świetny w sprintach i atakach.")
        case "pursuiter":
            return ("🎯", "Pursuiter / Puncheur", "Silny w wysiłkach 1-5 min. Dominuje na krótkich podbiegach.")
        case "all_rounder":
            return ("🔄", "All-Rounder", "Zbalansowany profil. Można dostosować do różnych ról w zespole.")
        case "time_trialist":
            return ("🚀", "Time Trialist", "Wysoka moc progowa i FRI. Dominuje w jeździe na czas.")
        case "climber":
            return ("⛰️", "Climber", "Wysoka moc względna (W/kg). Błyszczy na długich podbiegach.")
        default:
            return ("❓", "Nieznany", "Za mało danych do klasyfikacji.")
        }
    }
}

// MARK: - W' recovery score (modules/calculations/w_prime.py)

enum AKPerfWPrimeRecovery {

    /// Port of `calculate_recovery_score`.
    static func recoveryScore(
        wBalEnd: Double, wPrimeCapacity: Double, timeSinceEffortSec: Int = 0,
        tauSeconds: Double = 400.0, timeBonusMax: Double = 30.0
    ) -> Double {
        if wPrimeCapacity <= 0 { return 0.0 }
        let wPct = (wBalEnd / wPrimeCapacity) * 100.0
        var timeBonus = 0.0
        if timeSinceEffortSec > 0 {
            let recoveryFactor = 1.0 - exp(-Double(timeSinceEffortSec) / tauSeconds)
            timeBonus = recoveryFactor * timeBonusMax
        }
        let score = min(100.0, wPct + timeBonus)
        return AKPerfMath.pyRound(max(0.0, score), 0)
    }

    /// Port of `get_recovery_recommendation`.
    static func recoveryRecommendation(_ score: Double) -> (zone: String, description: String) {
        if score >= 90 {
            return ("🟢 Pełna gotowość", "Możesz wykonać dowolny trening, włącznie z VO2max i sprintami.")
        } else if score >= 70 {
            return ("🟢 Dobra gotowość", "Trening progowy lub Sweet Spot OK. Unikaj maksymalnych wysiłków.")
        } else if score >= 50 {
            return ("🟡 Częściowe odzyskanie", "Zalecana strefa Z2/Z3. Skup się na objętości, nie intensywności.")
        } else if score >= 30 {
            return ("🟠 Zmęczenie", "Tylko łatwa jazda regeneracyjna (Z1). Odpoczywaj.")
        }
        return ("🔴 Wyczerpanie", "Dzień wolny lub bardzo łatwa aktywność. Priorytet: regeneracja.")
    }

    /// Port of `estimate_w_prime_reconstitution`.
    static func estimateReconstitution(
        depletedPct: Double, recoveryTimeSec: Int, tau: Double = 400.0
    ) -> Double {
        let remainingPct = 100.0 - depletedPct
        let recoveryFactor = 1.0 - exp(-Double(recoveryTimeSec) / tau)
        let recovered = depletedPct * recoveryFactor
        return AKPerfMath.pyRound(remainingPct + recovered, 1)
    }
}

// MARK: - Durability

struct AKPerfDurabilityResult {
    var isAvailable: Bool
    var index: Double
    var earlyAvg: Double
    var lateAvg: Double

    static let unavailable = AKPerfDurabilityResult(isAvailable: false, index: .nan, earlyAvg: .nan, lateAvg: .nan)
}

enum AKPerfDurability {

    /// Port of `modules/calculations/durability.py::calculate_durability_index`.
    static func calculateDurabilityIndex(
        frame: AKPerfFrame, minDurationMin: Int = 20, method: String = "half"
    ) -> AKPerfDurabilityResult {
        guard frame.has("watts") else { return .unavailable }
        let watts = frame.values("watts")
        if watts.count < minDurationMin * 60 { return .unavailable }
        let n = watts.count
        let early: [Double]
        let late: [Double]
        switch method {
        case "thirds":
            let third = n / 3
            early = Array(watts[..<third])
            late = third > 0 ? Array(watts[(n - third)...]) : []
        case "quarter":
            let quarter = n / 4
            early = Array(watts[..<quarter])
            late = quarter > 0 ? Array(watts[(n - quarter)...]) : []
        default:
            let midpoint = n / 2
            early = Array(watts[..<midpoint])
            late = Array(watts[midpoint...])
        }
        let earlyAvg = AKPerfMath.nanMean(early)
        let lateAvg = AKPerfMath.nanMean(late)
        if earlyAvg <= 0 { return .unavailable }
        let durability = (lateAvg / earlyAvg) * 100.0
        return AKPerfDurabilityResult(
            isAvailable: true,
            index: AKPerfMath.pyRound(durability, 1),
            earlyAvg: AKPerfMath.pyRound(earlyAvg, 0),
            lateAvg: AKPerfMath.pyRound(lateAvg, 0)
        )
    }

    /// Port of `get_durability_interpretation` (detailed ladder).
    static func interpretation(_ di: Double?) -> String {
        guard let di = di, !di.isNaN else { return "❓ Brak danych do analizy wytrzymałościowej" }
        if di >= 98 {
            return "🟢 Fenomenalna wytrzymałość - poziom elity światowej klasy. Utrzymujesz moc praktycznie bez spadku mimo zmęczenia. To rzadka cecha występuje u <1% wytrenowanych zawodników."
        } else if di >= 95 {
            return "🟢 Wyjątkowa wytrzymałość - charakterystyczna dla zawodowców WTour/Ironman pros. Minimalny spadek mocy wskazuje na doskonałą gospodarkę energetyczną i wysoki udział metabolizmu tlenowego nawet w stanie zmęczenia."
        } else if di >= 92 {
            return "🟢 Bardzo dobra wytrzymałość - poziom elity krajowej/continental. Utrzymujesz >92% mocy w drugiej połowie, co wskazuje na dobrą adaptację do długotrwałego wysiłku i niski koszt termiczny."
        } else if di >= 90 {
            return "🟡 Dobra wytrzymałość - poziom wytrenowanego amatora zaawansowanego. Utrzymujesz 90-95% mocy, co jest dobrym wynikiem, ale jest przestrzeń do poprawy w zakresie opóźnienia zmęczenia periferyjnego."
        } else if di >= 87 {
            return "🟠 Średnia wytrzymałość - typowa dla dobrze wytrenowanych amatorów. Spadek 87-90% sugeruje umiarkowane gromadzenie się metabolitów i/lub wzrost kosztu termicznego podczas długiego wysiłku."
        } else if di >= 83 {
            return "🟠 Umiarkowana wytrzymałość - wymaga pracy nad wytrzymałościową podstawą. Spadek 83-87% wskazuje na potrzebę zwiększenia objętości treningowej w strefie Z2 oraz pracy nad efektywnością ekonomiczną jazdy."
        } else if di >= 80 {
            return "🟠 Niska wytrzymałość - priorytet treningowy. Spadek poniżej 80% wymaga interwencji: więcej długich wyjazdów w Z2, praca nad techniką jazdy oraz strategią nawadniania i chłodzenia."
        }
        return "🔴 Bardzo słaba wytrzymałość - wymaga kompleksowej pracy podstawowej. Spadek poniżej 80% sugeruje znaczne gromadzenie się zmęczenia periferyjnego, niską ujemność tlenową lub problemy z regulacją temperatury ciała. Zalecany blok podstawowy 8-12 tygodni z naciskiem na Z2 i technikę."
    }
}

// MARK: - Stamina, VLamax, aerobic contribution

enum AKPerfStamina {

    static func calculateStaminaScore(
        vo2max: Double, fri: Double, wPrime: Double, cp: Double, weight: Double
    ) -> Double {
        if vo2max < 0 || fri < 0 || wPrime < 0 || cp <= 0 || weight <= 0 { return 0.0 }
        let vo2Normalized = min(100.0, max(0.0, (vo2max - 30.0) / (90.0 - 30.0) * 100.0))
        let friNormalized = min(100.0, max(0.0, (fri - 0.70) / (1.00 - 0.70) * 100.0))
        let cpKg = cp / weight
        let cpNormalized = min(100.0, max(0.0, (cpKg - 2.0) / (7.0 - 2.0) * 100.0))
        let score = vo2Normalized * 0.4 + friNormalized * 0.3 + cpNormalized * 0.3
        return AKPerfMath.pyRound(score, 1)
    }

    static func estimateVlamaxFromPDC(pdc: AKPerfPDC, weight: Double) -> Double? {
        guard let p30 = pdc[30], let p300 = pdc[300] else { return nil }
        if weight <= 0 { return nil }
        if p30 <= 0 || p300 <= 0 { return nil }
        let p30Kg = p30 / weight
        let p300Kg = p300 / weight
        let dropRatio = (p30Kg - p300Kg) / p30Kg
        var estimate = 0.3 + (dropRatio - 0.20) * 2.5
        estimate = max(0.2, min(1.2, estimate))
        return AKPerfMath.pyRound(estimate, 2)
    }

    static func staminaInterpretation(_ score: Double) -> String {
        if score >= 80 { return "🏆 Poziom World Tour" }
        if score >= 65 { return "🥇 Elitarny amator / Continental" }
        if score >= 50 { return "🥈 Wytrenowany kolarz klubowy" }
        if score >= 35 { return "🥉 Średni poziom amatorski" }
        return "🔰 Początkujący / rozwojowy"
    }

    static func vlamaxInterpretation(_ vlamax: Double) -> String {
        let disclaimer = " (±30% niepewność - testy lab. wymagane)"
        if vlamax >= 0.9 { return "⚡ Sprinter - wysoka glikoliza (pracuj nad wytrzymałością)" + disclaimer }
        if vlamax >= 0.7 { return "🔥 Puncheur - zbalansowany profil" + disclaimer }
        if vlamax >= 0.5 { return "🚴 All-rounder - dobra baza tlenowa" + disclaimer }
        if vlamax >= 0.35 { return "⛰️ Climber/TT - niska glikoliza (pracuj nad sprintami)" + disclaimer }
        return "🐢 Diesel - bardzo niska glikoliza" + disclaimer
    }

    static func aerobicContribution(pdc: AKPerfPDC, vo2max: Double, weight: Double) -> [Int: Double] {
        if pdc.values.isEmpty || vo2max <= 0 || weight <= 0 { return [:] }
        let pAeroMax = (vo2max - 7.0) * weight / 10.8
        var results: [Int: Double] = [:]
        for duration in pdc.durations {
            guard let power = pdc[duration], power > 0 else { continue }
            let timeFactor: Double
            if duration <= 10 { timeFactor = 0.3 }
            else if duration <= 60 { timeFactor = 0.5 }
            else if duration <= 300 { timeFactor = 0.7 }
            else if duration <= 1200 { timeFactor = 0.85 }
            else { timeFactor = 0.95 }
            let powerFactor = min(1.0, pAeroMax / power)
            let aerobicPct = timeFactor * powerFactor * 100.0
            results[duration] = AKPerfMath.pyRound(min(100.0, max(0.0, aerobicPct)), 1)
        }
        return results
    }
}

// MARK: - TTE (modules/tte.py)

struct AKPerfTTEResult {
    var sessionId: String
    var tteSeconds: Int
    var targetPct: Double
    var ftp: Double
    var tolerancePct: Double
    var targetPowerMin: Double
    var targetPowerMax: Double
    var timestamp: String

    var formatted: String { AKPerfTTE.formatTTE(tteSeconds) }
}

struct AKPerfTTERollingStats {
    var median: Double
    var mean: Double
    var max: Double
    var min: Double
    var count: Int
}

struct AKPerfTTERecord {
    var date: String
    var tteSeconds: Int
}

enum AKPerfTTE {

    /// Port of `compute_tte`.
    static func computeTTE(powerSeries: [Double], targetPct: Double, ftp: Double, tolPct: Double = 5.0) -> Int {
        if powerSeries.isEmpty { return 0 }
        let targetPower = ftp * (targetPct / 100.0)
        let powerMin = targetPower * (1.0 - tolPct / 100.0)
        let powerMax = targetPower * (1.0 + tolPct / 100.0)
        var maxDuration = 0
        var current = 0
        for raw in powerSeries {
            let p = raw.isNaN ? 0.0 : raw
            if p >= powerMin && p <= powerMax {
                current += 1
                if current > maxDuration { maxDuration = current }
            } else {
                current = 0
            }
        }
        return maxDuration
    }

    /// Port of `compute_tte_result`.
    static func computeTTEResult(
        powerSeries: [Double], targetPct: Double, ftp: Double, tolPct: Double = 5.0,
        sessionId: String? = nil
    ) -> AKPerfTTEResult {
        let seconds = computeTTE(powerSeries: powerSeries, targetPct: targetPct, ftp: ftp, tolPct: tolPct)
        let targetPower = ftp * (targetPct / 100.0)
        let powerMin = targetPower * (1.0 - tolPct / 100.0)
        let powerMax = targetPower * (1.0 + tolPct / 100.0)
        let now = Date()
        let idFormatter = DateFormatter()
        idFormatter.locale = Locale(identifier: "en_US_POSIX")
        idFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let isoFormatter = DateFormatter()
        isoFormatter.locale = Locale(identifier: "en_US_POSIX")
        isoFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        return AKPerfTTEResult(
            sessionId: sessionId ?? idFormatter.string(from: now),
            tteSeconds: seconds,
            targetPct: targetPct,
            ftp: ftp,
            tolerancePct: tolPct,
            targetPowerMin: powerMin,
            targetPowerMax: powerMax,
            timestamp: isoFormatter.string(from: now)
        )
    }

    /// Port of `rolling_tte`.
    static func rollingTTE(
        history: [AKPerfTTERecord], windowDays: Int = 30, now: Date = Date()
    ) -> AKPerfTTERollingStats {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()
        isoNoFrac.formatOptions = [.withInternetDateTime]
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let cutoff = Calendar.current.date(byAdding: .day, value: -windowDays, to: now) ?? now
        var filtered: [Double] = []
        for entry in history {
            let parsed = iso.date(from: entry.date)
                ?? isoNoFrac.date(from: entry.date)
                ?? fallback.date(from: entry.date)
            guard let date = parsed else { continue }
            if date >= cutoff && entry.tteSeconds > 0 {
                filtered.append(Double(entry.tteSeconds))
            }
        }
        if filtered.isEmpty {
            return AKPerfTTERollingStats(median: 0, mean: 0, max: 0, min: 0, count: 0)
        }
        let sorted = filtered.sorted()
        let median: Double
        if sorted.count % 2 == 1 {
            median = sorted[sorted.count / 2]
        } else {
            median = (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        }
        let mean = sorted.reduce(0.0, +) / Double(sorted.count)
        return AKPerfTTERollingStats(
            median: median, mean: mean, max: sorted.last ?? 0, min: sorted.first ?? 0,
            count: sorted.count
        )
    }

    /// Port of `format_tte`.
    static func formatTTE(_ seconds: Int) -> String {
        if seconds <= 0 { return "00:00" }
        let mins = seconds / 60
        let secs = seconds % 60
        return "\(AKPerfMath.formatIntWidth(mins, 2)):\(AKPerfMath.formatIntWidth(secs, 2))"
    }

    /// Port of `export_tte_json` (json.dumps(indent=2), insertion order preserved).
    static func exportJSON(_ result: AKPerfTTEResult) -> String {
        let minPower = AKPerfMath.pyRound(result.targetPowerMin, 0)
        let maxPower = AKPerfMath.pyRound(result.targetPowerMax, 0)
        let object: AKPerfJSONValue = .object([
            ("session_id", .string(result.sessionId)),
            ("tte_seconds", .int(result.tteSeconds)),
            ("tte_formatted", .string(formatTTE(result.tteSeconds))),
            ("target_pct", .number(result.targetPct)),
            ("ftp", .number(result.ftp)),
            ("tolerance_pct", .number(result.tolerancePct)),
            ("target_power_range", .object([
                ("min", .number(minPower)),
                ("max", .number(maxPower)),
            ])),
            ("timestamp", .string(result.timestamp)),
        ])
        return AKPerfJSON.pretty(object)
    }
}

// MARK: - Aerobic efficiency (modules/calculations/aerobic_efficiency.py)

struct AKPerfSessionEfficiency {
    var date: String
    var overallEf: Double
    var zone1Ef: Double
    var zone2Ef: Double
    var zone3Ef: Double
    var zone4Ef: Double
    var zone5Ef: Double
    var efStart: Double
    var efEnd: Double
    var efDeltaPct: Double

    static let zero = AKPerfSessionEfficiency(
        date: "", overallEf: 0, zone1Ef: 0, zone2Ef: 0, zone3Ef: 0, zone4Ef: 0, zone5Ef: 0,
        efStart: 0, efEnd: 0, efDeltaPct: 0
    )
}

struct AKPerfEfficiencyTrend {
    var sessions: [AKPerfSessionEfficiency]
    var overallTrendSlope: Double
    var overallTrendR: Double
    var direction: String
    var zoneTrends: [String: Double]
}

enum AKPerfAerobicEfficiency {

    /// Port of `calculate_session_efficiency`.
    static func calculateSessionEfficiency(
        power: [Double], hr: [Double], time: [Double], cp: Double
    ) -> AKPerfSessionEfficiency {
        let n = min(power.count, hr.count)
        var ef = Array(repeating: Double.nan, count: n)
        for i in 0..<n {
            if hr[i].isFinite && power[i].isFinite {
                ef[i] = hr[i] > 50.0 ? power[i] / hr[i] : Double.nan
            }
        }
        var valid = Array(repeating: false, count: n)
        var validEf: [Double] = []
        for i in 0..<n {
            let ok = ef[i].isFinite && power[i].isFinite && power[i] > 0 && hr[i] > 50
            valid[i] = ok
            if ok { validEf.append(ef[i]) }
        }
        if validEf.count < 10 { return .zero }
        let overallEf = AKPerfMath.nanMean(validEf)

        let bounds: [(String, Double, Double)] = [
            ("zone1", 0.0, 0.55),
            ("zone2", 0.55, 0.75),
            ("zone3", 0.75, 0.90),
            ("zone4", 0.90, 1.05),
            ("zone5", 1.05, 999.0),
        ]
        var zoneValues: [String: Double] = [:]
        for (name, lo, hi) in bounds {
            let loVal = cp * lo
            let hiVal = cp * hi
            var masked: [Double] = []
            for i in 0..<n where valid[i] && power[i] >= loVal && power[i] < hiVal {
                masked.append(ef[i])
            }
            zoneValues[name] = masked.count > 5 ? AKPerfMath.nanMean(masked) : 0.0
        }

        let nValid = validEf.count
        let quarter = max(nValid / 4, 1)
        let efStart = AKPerfMath.nanMean(Array(validEf.prefix(quarter)))
        let efEnd = AKPerfMath.nanMean(Array(validEf.suffix(quarter)))
        let delta: Double
        if efStart > 0 {
            delta = ((efEnd - efStart) / max(efStart, 0.01)) * 100.0
        } else {
            delta = 0.0
        }
        _ = time
        return AKPerfSessionEfficiency(
            date: "",
            overallEf: overallEf,
            zone1Ef: zoneValues["zone1"] ?? 0,
            zone2Ef: zoneValues["zone2"] ?? 0,
            zone3Ef: zoneValues["zone3"] ?? 0,
            zone4Ef: zoneValues["zone4"] ?? 0,
            zone5Ef: zoneValues["zone5"] ?? 0,
            efStart: efStart,
            efEnd: efEnd,
            efDeltaPct: delta
        )
    }

    /// Port of `calculate_efficiency_trend`.
    static func calculateEfficiencyTrend(sessions: [AKPerfSessionEfficiency]) -> AKPerfEfficiencyTrend {
        if sessions.count < 2 {
            return AKPerfEfficiencyTrend(
                sessions: sessions, overallTrendSlope: 0, overallTrendR: 0,
                direction: "insufficient_data", zoneTrends: [:]
            )
        }
        let n = sessions.count
        let x = (0..<n).map { Double($0) }
        let efVals = sessions.map { $0.overallEf }
        let sx = x.reduce(0, +)
        let sy = efVals.reduce(0, +)
        var sxx = 0.0
        for i in 0..<n { sxx += x[i] * x[i] }
        var sxy = 0.0
        for i in 0..<n { sxy += x[i] * efVals[i] }
        let denom = Double(n) * sxx - sx * sx
        var slope = 0.0
        var r = 0.0
        if abs(denom) < 1e-12 {
            slope = 0.0
            r = 0.0
        } else {
            slope = (Double(n) * sxy - sx * sy) / denom
            let meanY = sy / Double(n)
            let intercept = (sy - slope * sx) / Double(n)
            var ssRes = 0.0
            for i in 0..<n {
                let predicted = slope * x[i] + intercept
                let diff = efVals[i] - predicted
                ssRes += diff * diff
            }
            var ssTot = 0.0
            for v in efVals {
                let d = v - meanY
                ssTot += d * d
            }
            r = sqrt(max(0.0, 1.0 - ssRes / max(ssTot, 1e-12)))
        }
        let direction: String
        if slope > 0.001 { direction = "improving" }
        else if slope < -0.001 { direction = "declining" }
        else { direction = "stable" }
        var zoneTrends: [String: Double] = [:]
        let zoneKeys: [(String, (AKPerfSessionEfficiency) -> Double)] = [
            ("zone1", { $0.zone1Ef }),
            ("zone2", { $0.zone2Ef }),
            ("zone3", { $0.zone3Ef }),
            ("zone4", { $0.zone4Ef }),
            ("zone5", { $0.zone5Ef }),
        ]
        for (name, getter) in zoneKeys {
            let vals = sessions.map(getter)
            if vals.contains(where: { $0 > 0 }) {
                zoneTrends[name] = (vals.last ?? 0) - (vals.first ?? 0)
            }
        }
        return AKPerfEfficiencyTrend(
            sessions: sessions, overallTrendSlope: slope, overallTrendR: r,
            direction: direction, zoneTrends: zoneTrends
        )
    }

    static func interpretTrend(_ direction: String) -> String {
        switch direction {
        case "improving": return "📈 Poprawa — EF rośnie, organizm staje się bardziej wydajny"
        case "declining": return "📉 Spadek — EF maleje, możliwe zmęczenie lub przeładowanie"
        case "stable": return "➡️ Stabilny — EF utrzymuje się na stałym poziomie"
        case "insufficient_data": return "❓ Za mało danych do oceny trendu"
        default: return "❓ Nieznany"
        }
    }
}

// MARK: - CP model tab (linear work-time regression)

struct AKPerfCPModel {
    enum Status {
        case tooLittleData
        case tooFewDurations
        case ok
    }
    var status: Status
    var modeledCP: Double = .nan
    var modeledWPrime: Double = .nan
    var rSquared: Double = .nan
    var actualPoints: [(x: Double, y: Double)] = []
    var theoryPoints: [(x: Double, y: Double)] = []

    static func fit(frame: AKPerfFrame, cp: Double, wPrime: Double) -> AKPerfCPModel {
        _ = cp
        _ = wPrime
        guard frame.has("watts"), frame.count > 1200 else {
            return AKPerfCPModel(status: .tooLittleData)
        }
        let watts = frame.values("watts")
        let durations = [180, 300, 600, 900, 1200]
        let validDurations = durations.filter { $0 < watts.count }
        guard validDurations.count >= 3 else {
            return AKPerfCPModel(status: .tooFewDurations)
        }
        var xs: [Double] = []
        var ys: [Double] = []
        for d in validDurations {
            let rolling = AKPerfMath.rollingMean(watts, window: d, minPeriods: d)
            let p = AKPerfMath.nanMax(rolling)
            if p.isFinite {
                xs.append(Double(d))
                ys.append(p * Double(d))
            }
        }
        guard xs.count >= 3 else {
            return AKPerfCPModel(status: .tooFewDurations)
        }
        let reg = AKPerfMath.linearRegression(xs, ys)
        let r2 = reg.r * reg.r
        var actual: [(x: Double, y: Double)] = []
        var theory: [(x: Double, y: Double)] = []
        for t in stride(from: 60, to: 1800, by: 60) {
            theory.append((x: Double(t) / 60.0, y: reg.slope + reg.intercept / Double(t)))
            if t < watts.count {
                let rolling = AKPerfMath.rollingMean(watts, window: t, minPeriods: t)
                let val = AKPerfMath.nanMax(rolling)
                actual.append((x: Double(t) / 60.0, y: val))
            }
        }
        return AKPerfCPModel(
            status: .ok, modeledCP: reg.slope, modeledWPrime: reg.intercept,
            rSquared: r2, actualPoints: actual, theoryPoints: theory
        )
    }
}
