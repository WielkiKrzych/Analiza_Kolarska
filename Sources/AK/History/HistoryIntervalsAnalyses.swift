import Foundation

// MARK: - Result models

struct HistoryCorrelationItem: Identifiable {
    let id: String
    let name: String
    let value: Double
}

struct HistorySleepComparison {
    let badAvgIf: Double
    let badCount: Int
    let goodAvgIf: Double
    let goodCount: Int
    let ifDropPct: Double
}

struct HistoryWellnessRow: Identifiable {
    let id: Int
    let activityDate: Date
    let activityDateText: String
    let activityName: String
    let type: String
    let trainingLoad: Double?
    let intensity: Double?
    let movingTime: Double?
    let distance: Double?
    let sleepSecs: Double?
    let sleepHours: Double?
    let sleepQuality: Double?
    let restingHr: Double?
    let hrv: Double?
    let weight: Double?
    let fatigue: Double?
    let soreness: Double?
    let stress: Double?
    let mood: Double?
    let motivation: Double?
}

struct HistoryWeeklyWellness: Identifiable {
    let id: Int
    let week: Int
    let avgIf: Double?
    let avgTss: Double?
    let avgSleep: Double?
    let count: Int
}

struct HistoryWellnessResult {
    var error: String?
    var hasData = false
    var correlations: [HistoryCorrelationItem] = []
    var sleepComparison: HistorySleepComparison?
    var weekly: [HistoryWeeklyWellness] = []
    var rows: [HistoryWellnessRow] = []
}

struct HistoryCurvePoint: Identifiable {
    let id: String
    let duration: Int
    let value: Double
    let date: Date?
    let dateText: String
    let month: String
}

struct HistoryPowerProgressionResult {
    var error: String?
    var hasData = false
    var power: [HistoryCurvePoint] = []
    var pace: [HistoryCurvePoint] = []
}

struct HistoryComplianceRow: Identifiable {
    let id: Int
    let planDateText: String
    let planName: String
    let planType: String
    let planTss: Double
    let planDuration: Double
    let actualDateText: String
    let actualTss: Double
    let actualDuration: Double
    let actualIf: Double?
    let complianceTss: Double
}

struct HistoryMissedRow: Identifiable {
    let id: Int
    let planDateText: String
    let planName: String
    let planType: String
    let planTss: Double
}

struct HistoryWeeklyCompliance: Identifiable {
    let id: Int
    let week: Int
    let completed: Int
    let avgCompliance: Double
}

struct HistoryComplianceResult {
    var error: String?
    var hasData = false
    var rows: [HistoryComplianceRow] = []
    var missed: [HistoryMissedRow] = []
    var weekly: [HistoryWeeklyCompliance] = []
    var totalPlanned = 0
    var totalCompleted = 0
    var totalMissed = 0
    var overallPct = 0.0
}

struct HistoryIntervalRecord: Identifiable {
    let id: Int
    let activityId: String
    let date: Date?
    let dateText: String
    let avgWatts: Double
    let avgHr: Double
    let duration: Double
    let type: String
}

struct HistoryIntervalPattern: Identifiable {
    let id: String
    let key: String
    let records: [HistoryIntervalRecord]
}

struct HistoryIntervalProgressionResult {
    var error: String?
    var hasData = false
    var patterns: [HistoryIntervalPattern] = []
    var topPatterns: [String] = []
}

struct HistoryFitnessPoint: Identifiable {
    let id: Int
    let date: Date?
    let dateText: String
    let ctl: Double
    let atl: Double
    let tsb: Double
}

struct HistoryTaperMetrics {
    let ctlTrend: Double
    let tsbTrend: Double
    let score: Int
    let quality: String
}

struct HistoryRaceReadinessResult {
    var error: String?
    var hasData = false
    var ctl = 0.0
    var atl = 0.0
    var tsb = 0.0
    var daysToRace = 0
    var raceName = "1/2 IM Bydgoszcz"
    var fitness: [HistoryFitnessPoint] = []
    var taper: HistoryTaperMetrics?
}

struct HistoryHeatRecord: Identifiable {
    let id: String
    let dateText: String
    let type: String
    let temperature: Double
    let tss: Double
    let intensity: Double
    let hrAvg: Double
}

struct HistoryTempStat: Identifiable {
    let id: String
    let range: String
    let count: Int
    let avgIntensity: Double
    let avgTss: Double
    let avgHr: Double
}

struct HistoryHeatResult {
    var error: String?
    var hasData = false
    var records: [HistoryHeatRecord] = []
    var stats: [HistoryTempStat] = []
    var heatThreshold: String?
}

/// Ports of the six Intervals.icu analyses removed from the Python app
/// (`modules/intervals_icu/*.py`). All functions are pure over a data provider
/// so they can be tested without network access.
enum HistoryIntervalsAnalyses {
    static let keyDurations: [Int] = [5, 30, 60, 300, 600, 1200, 2400, 3600]
    static let durationLabels: [Int: String] = [
        5: "5s", 30: "30s", 60: "1min", 300: "5min", 600: "10min", 1200: "20min", 3600: "1h",
    ]
    static let tempBins: [(Double, Double, String)] = [
        (-100, 15, "<15°C"),
        (15, 20, "15-20°C"),
        (20, 25, "20-25°C"),
        (25, 30, "25-30°C"),
        (30, 100, ">30°C"),
    ]

    // MARK: - Shared helpers

    /// `_duration_to_seconds` from power_progression.py.
    static func durationToSeconds(_ raw: Any?) -> Int? {
        guard let raw else { return nil }
        if raw is NSNull { return nil }
        if raw is Bool { return nil }
        if let number = raw as? NSNumber {
            let d = number.doubleValue
            if !d.isFinite { return nil }
            return Int(d)
        }
        guard let str = raw as? String else { return nil }
        let s = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return nil }
        if s.contains(":") {
            let parts = s.split(separator: ":", omittingEmptySubsequences: false)
            var total = 0
            for part in parts {
                guard let value = Int(part) else { return nil }
                total = total * 60 + value
            }
            return total
        }
        guard let regex = try? NSRegularExpression(pattern: "^(\\d+(?:\\.\\d+)?)\\s*([smhd]?)$") else {
            return nil
        }
        let ns = s as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: s, options: [], range: range),
              match.numberOfRanges == 3 else { return nil }
        let numberText = ns.substring(with: match.range(at: 1))
        let unit = ns.substring(with: match.range(at: 2))
        guard let number = Double(numberText) else { return nil }
        let multiplier: Double
        switch unit {
        case "m": multiplier = 60
        case "h": multiplier = 3600
        case "d": multiplier = 86400
        default: multiplier = 1
        }
        let value = number * multiplier
        if !value.isFinite { return nil }
        return Int(value)
    }

    /// `_parse_curve_progression` from power_progression.py.
    static func parseCurveProgression(_ curveData: Any, metric: String) -> [HistoryCurvePoint]? {
        var records: [(duration: Int, value: Double, dateText: String)] = []
        if let list = curveData as? [Any] {
            for item in list {
                guard let entry = item as? [String: Any] else { continue }
                if let secsList = entry["secs"] as? [Any] {
                    let valsAny = entry["values"] ?? entry["watts"] ?? entry["y"] ?? entry["pace"]
                    let vals = (valsAny as? [Any]) ?? []
                    let grpAny = entry["start_date_local"] ?? entry["name"] ?? entry["id"]
                    let grp = HistoryJSON.string(grpAny) ?? ""
                    for (s, v) in zip(secsList, vals) {
                        guard let sec = durationToSeconds(s), let val = HistoryJSON.double(v) else {
                            continue
                        }
                        records.append((sec, val, grp))
                    }
                } else {
                    let durAny = entry["duration"] ?? entry["secs"]
                    let valAny = entry["value"] ?? entry["watts"] ?? entry["pace"]
                    let dateAny = entry["date"] ?? entry["start_date"]
                    guard let sec = durationToSeconds(durAny), let val = HistoryJSON.double(valAny) else {
                        continue
                    }
                    records.append((sec, val, HistoryJSON.string(dateAny) ?? ""))
                }
            }
        } else if let dict = curveData as? [String: Any] {
            for dateStr in dict.keys.sorted() {
                guard let points = dict[dateStr] as? [String: Any] else { continue }
                for (durKey, valAny) in points {
                    guard let sec = durationToSeconds(durKey), let val = HistoryJSON.double(valAny) else {
                        continue
                    }
                    records.append((sec, val, dateStr))
                }
            }
        } else {
            return nil
        }
        if records.isEmpty { return nil }

        var points: [HistoryCurvePoint] = []
        for (index, item) in records.enumerated() {
            let date = HistoryDates.parseDay(item.dateText)
            let month = date.map { HistoryDates.monthKey($0) } ?? "NaT"
            points.append(HistoryCurvePoint(
                id: "\(metric)-\(index)",
                duration: item.duration,
                value: item.value,
                date: date,
                dateText: item.dateText,
                month: month
            ))
        }
        points.sort { lhs, rhs in
            switch (lhs.date, rhs.date) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return false
            }
        }
        return points
    }

    // MARK: - #1 Wellness → Performance

    static func wellnessPerformance(
        provider: HistoryIntervalsDataProvider
    ) -> HistoryWellnessResult {
        var result = HistoryWellnessResult()
        let wellness: [[String: Any]]
        let activities: [[String: Any]]
        do {
            wellness = try provider.getWellness(daysBack: 90)
            activities = try provider.getActivities(daysBack: 90)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        if wellness.isEmpty || activities.isEmpty {
            result.error = "Brak danych wellness lub aktywności"
            return result
        }
        if !activities.contains(where: { $0["date"] != nil }) {
            result.error = "Brak kolumny date w aktywnościach"
            return result
        }
        if !wellness.contains(where: { $0["date"] != nil }) {
            result.error = "Brak kolumny date w wellness"
            return result
        }

        var wellnessByDay: [Date: [String: Any]] = [:]
        for entry in wellness {
            guard let day = HistoryDates.parseDay(HistoryJSON.string(entry["date"])) else { continue }
            if wellnessByDay[day] == nil { wellnessByDay[day] = entry }
        }

        var rows: [HistoryWellnessRow] = []
        for act in activities {
            guard let actDate = HistoryDates.parseDay(HistoryJSON.string(act["date"])) else { continue }
            guard let prevDate = HistoryDates.addDays(actDate, -1),
                  let w = wellnessByDay[prevDate] else { continue }
            let sleepSecs = HistoryJSON.number(w, "sleepSecs")
            rows.append(HistoryWellnessRow(
                id: rows.count,
                activityDate: actDate,
                activityDateText: HistoryDates.formatDay(actDate),
                activityName: HistoryJSON.text(act, "name"),
                type: HistoryJSON.text(act, "type"),
                trainingLoad: HistoryJSON.number(act, "icu_training_load"),
                intensity: HistoryJSON.number(act, "icu_intensity"),
                movingTime: HistoryJSON.number(act, "moving_time"),
                distance: HistoryJSON.number(act, "distance"),
                sleepSecs: sleepSecs,
                sleepHours: sleepSecs.map { $0 / 3600.0 },
                sleepQuality: HistoryJSON.number(w, "sleepQuality"),
                restingHr: HistoryJSON.number(w, "restingHR"),
                hrv: HistoryJSON.number(w, "hrv"),
                weight: HistoryJSON.number(w, "weight"),
                fatigue: HistoryJSON.number(w, "fatigue"),
                soreness: HistoryJSON.number(w, "soreness"),
                stress: HistoryJSON.number(w, "stress"),
                mood: HistoryJSON.number(w, "mood"),
                motivation: HistoryJSON.number(w, "motivation")
            ))
        }
        if rows.isEmpty {
            result.error = "Brak dopasowanych danych wellness↔trening"
            return result
        }

        let hasIF = rows.contains { $0.intensity != nil }
        let hasTSS = rows.contains { $0.trainingLoad != nil }
        let intensityValues = rows.map { $0.intensity ?? Double.nan }

        func addCorrelation(name: String, values: [Double], target: [Double]) {
            guard HistoryMath.countValid(values) >= 5 else { return }
            if let r = HistoryMath.pearson(values, target) {
                result.correlations.append(HistoryCorrelationItem(
                    id: name, name: name, value: HistoryMath.pyRound(r, 3)
                ))
            }
        }

        if hasIF {
            addCorrelation(name: "sleep_hours_vs_IF", values: rows.map { $0.sleepHours ?? .nan }, target: intensityValues)
            addCorrelation(name: "sleep_quality_vs_IF", values: rows.map { $0.sleepQuality ?? .nan }, target: intensityValues)
            addCorrelation(name: "resting_hr_vs_IF", values: rows.map { $0.restingHr ?? .nan }, target: intensityValues)
            addCorrelation(name: "hrv_vs_IF", values: rows.map { $0.hrv ?? .nan }, target: intensityValues)
            addCorrelation(name: "fatigue_vs_IF", values: rows.map { $0.fatigue ?? .nan }, target: intensityValues)
            addCorrelation(name: "soreness_vs_IF", values: rows.map { $0.soreness ?? .nan }, target: intensityValues)
        }
        if hasTSS {
            let loadTarget = rows.map { $0.trainingLoad ?? .nan }
            addCorrelation(name: "sleep_hours_vs_TSS", values: rows.map { $0.sleepHours ?? .nan }, target: loadTarget)
            addCorrelation(name: "fatigue_vs_TSS", values: rows.map { $0.fatigue ?? .nan }, target: loadTarget)
            addCorrelation(name: "motivation_vs_TSS", values: rows.map { $0.motivation ?? .nan }, target: loadTarget)
        }

        if hasIF {
            let bad = rows.filter { ($0.sleepHours ?? Double.nan) < 6.0 }
            let good = rows.filter { ($0.sleepHours ?? Double.nan) > 7.0 }
            if !bad.isEmpty && !good.isEmpty {
                let badMeanRaw = HistoryMath.nanMean(bad.map { $0.intensity ?? .nan })
                let goodMeanRaw = HistoryMath.nanMean(good.map { $0.intensity ?? .nan })
                let badMean = badMeanRaw.isNaN ? 0.0 : badMeanRaw
                let goodMean = goodMeanRaw.isNaN ? 0.0 : goodMeanRaw
                let drop = goodMean > 0 ? (1.0 - badMean / goodMean) * 100.0 : 0.0
                result.sleepComparison = HistorySleepComparison(
                    badAvgIf: HistoryMath.pyRound(badMean, 3),
                    badCount: bad.count,
                    goodAvgIf: HistoryMath.pyRound(goodMean, 3),
                    goodCount: good.count,
                    ifDropPct: HistoryMath.pyRound(drop, 1)
                )
            }
        }

        var weekOrder: [Int] = []
        var groups: [Int: [HistoryWellnessRow]] = [:]
        for row in rows {
            let week = HistoryDates.isoWeek(row.activityDate)
            if groups[week] == nil {
                weekOrder.append(week)
                groups[week] = []
            }
            groups[week]?.append(row)
        }
        weekOrder.sort()
        for week in weekOrder {
            let group = groups[week] ?? []
            let avgIf = HistoryMath.nanMean(group.map { $0.intensity ?? .nan })
            let avgTss = HistoryMath.nanMean(group.map { $0.trainingLoad ?? .nan })
            let avgSleep = HistoryMath.nanMean(group.map { $0.sleepHours ?? .nan })
            result.weekly.append(HistoryWeeklyWellness(
                id: week,
                week: week,
                avgIf: avgIf.isNaN ? nil : avgIf,
                avgTss: avgTss.isNaN ? nil : avgTss,
                avgSleep: avgSleep.isNaN ? nil : avgSleep,
                count: group.count
            ))
        }

        result.rows = rows
        result.hasData = true
        return result
    }

    // MARK: - #2 Power / Pace curve progression

    static func powerProgression(
        provider: HistoryIntervalsDataProvider
    ) -> HistoryPowerProgressionResult {
        var result = HistoryPowerProgressionResult()
        let powerData: Any
        let paceData: Any
        do {
            powerData = try provider.getPowerCurves(sport: "Ride", daysBack: 180)
            paceData = try provider.getPaceCurves(sport: "Run", daysBack: 180)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        if HistoryJSON.isEmptyJSON(powerData) && HistoryJSON.isEmptyJSON(paceData) {
            result.error = "Brak danych krzywych mocy i tempa"
            return result
        }
        let power = parseCurveProgression(powerData, metric: "power") ?? []
        let pace = parseCurveProgression(paceData, metric: "pace") ?? []
        result.power = power
        result.pace = pace
        result.hasData = !(power.isEmpty && pace.isEmpty)
        return result
    }

    static func monthlySeries(
        points: [HistoryCurvePoint], duration: Int
    ) -> (months: [String], values: [Double]) {
        let filtered = points.filter { $0.duration == duration }
        if filtered.isEmpty { return ([], []) }
        var monthOrder: [String] = []
        var maxByMonth: [String: Double] = [:]
        for point in filtered {
            if maxByMonth[point.month] == nil { monthOrder.append(point.month) }
            let existing = maxByMonth[point.month] ?? -Double.greatestFiniteMagnitude
            maxByMonth[point.month] = max(existing, point.value)
        }
        return (monthOrder, monthOrder.map { maxByMonth[$0] ?? 0.0 })
    }

    static func progressionScore(power: [HistoryCurvePoint]) -> (score: Double, delta: Double)? {
        let sortedMonths = Array(Set(power.map { $0.month })).sorted()
        guard sortedMonths.count >= 2 else { return nil }
        let firstMonth = sortedMonths[0]
        let lastMonth = sortedMonths[sortedMonths.count - 1]
        var improvements: [Double] = []
        for duration in keyDurations {
            let firstVals = power.filter { $0.month == firstMonth && $0.duration == duration }.map { $0.value }
            let lastVals = power.filter { $0.month == lastMonth && $0.duration == duration }.map { $0.value }
            guard let old = firstVals.max(), let new = lastVals.max() else { continue }
            if old > 0 {
                improvements.append((new - old) / old * 100.0)
            }
        }
        if improvements.isEmpty { return nil }
        let mean = improvements.reduce(0.0, +) / Double(improvements.count)
        let score = min(100.0, max(0.0, mean * 5.0 + 50.0))
        return (score, mean)
    }

    // MARK: - #3 Workout compliance

    static func compliance(
        provider: HistoryIntervalsDataProvider
    ) -> HistoryComplianceResult {
        var result = HistoryComplianceResult()
        let events: [[String: Any]]
        let activities: [[String: Any]]
        do {
            events = try provider.getCalendarEvents(daysAhead: 0, daysBack: 30)
            activities = try provider.getActivities(daysBack: 30)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        if events.isEmpty {
            result.error = "Brak zaplanowanych treningów w kalendarzu"
            return result
        }
        if activities.isEmpty {
            result.error = "Brak wykonanych aktywności"
            return result
        }
        let planned: [[String: Any]]
        if events.contains(where: { $0["category"] != nil }) {
            planned = events.filter { HistoryJSON.string($0["category"]) == "WORKOUT" }
        } else {
            planned = events
        }
        if planned.isEmpty {
            result.error = "Brak zaplanowanych WORKOUTÓW w kalendarzu"
            return result
        }
        let activityTypesPresent = activities.contains { $0["type"] != nil }

        for plan in planned {
            let planDate = HistoryDates.parseDay(HistoryJSON.string(plan["date"]))
            let planType = HistoryJSON.text(plan, "type")
            let planName = HistoryJSON.text(plan, "name")
            let planTss = HistoryJSON.number(plan, "icu_training_load") ?? 0.0
            let planDuration = HistoryJSON.number(plan, "moving_time") ?? 0.0
            var matchedActivity: [String: Any]?
            if let planDate {
                var candidates: [[String: Any]] = []
                let low = HistoryDates.addDays(planDate, -1)
                let high = HistoryDates.addDays(planDate, 1)
                for act in activities {
                    guard let actDate = HistoryDates.parseDay(HistoryJSON.string(act["date"])) else { continue }
                    if let low, let high, actDate >= low && actDate <= high {
                        candidates.append(act)
                    }
                }
                if !planType.isEmpty && activityTypesPresent {
                    candidates = candidates.filter { HistoryJSON.string($0["type"]) == planType }
                }
                matchedActivity = candidates.first
            }
            if let actual = matchedActivity {
                let actualTss = HistoryJSON.number(actual, "icu_training_load") ?? 0.0
                let complianceTss: Double
                if planTss > 0 {
                    complianceTss = min(100.0, HistoryMath.pyRound(actualTss / planTss * 100.0, 1))
                } else {
                    complianceTss = 100.0
                }
                result.rows.append(HistoryComplianceRow(
                    id: result.rows.count,
                    planDateText: planDate.map { HistoryDates.formatDay($0) } ?? HistoryJSON.text(plan, "date"),
                    planName: planName,
                    planType: planType,
                    planTss: planTss,
                    planDuration: planDuration,
                    actualDateText: HistoryJSON.text(actual, "date"),
                    actualTss: actualTss,
                    actualDuration: HistoryJSON.number(actual, "moving_time") ?? 0.0,
                    actualIf: HistoryJSON.number(actual, "icu_intensity"),
                    complianceTss: complianceTss
                ))
            } else {
                result.missed.append(HistoryMissedRow(
                    id: result.missed.count,
                    planDateText: planDate.map { HistoryDates.formatDay($0) } ?? HistoryJSON.text(plan, "date"),
                    planName: planName,
                    planType: planType,
                    planTss: planTss
                ))
            }
        }

        // Weekly compliance grouped by ISO week of plan date.
        var weekOrder: [Int] = []
        var groups: [Int: [Double]] = [:]
        for row in result.rows {
            guard let date = HistoryDates.parseDay(row.planDateText) else { continue }
            let week = HistoryDates.isoWeek(date)
            if groups[week] == nil {
                weekOrder.append(week)
                groups[week] = []
            }
            groups[week]?.append(row.complianceTss)
        }
        weekOrder.sort()
        for week in weekOrder {
            let values = groups[week] ?? []
            let avg = values.isEmpty ? 0.0 : values.reduce(0.0, +) / Double(values.count)
            result.weekly.append(HistoryWeeklyCompliance(
                id: week, week: week, completed: values.count, avgCompliance: avg
            ))
        }

        result.totalPlanned = planned.count
        result.totalCompleted = result.rows.count
        result.totalMissed = result.missed.count
        result.overallPct = planned.isEmpty
            ? 0.0
            : HistoryMath.pyRound(Double(result.totalCompleted) / Double(planned.count) * 100.0, 1)
        result.hasData = true
        return result
    }

    // MARK: - #4 Interval progression

    static func intervalProgression(
        provider: HistoryIntervalsDataProvider
    ) -> HistoryIntervalProgressionResult {
        var result = HistoryIntervalProgressionResult()
        let activities: [[String: Any]]
        do {
            activities = try provider.getActivities(daysBack: 90)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        if activities.isEmpty {
            result.error = "Brak aktywności"
            return result
        }
        let rides = activities.filter { item in
            let type = HistoryJSON.string(item["type"]) ?? ""
            return type == "Ride" || type == "VirtualRide"
        }
        if rides.isEmpty {
            result.error = "Brak aktywności rowerowych"
            return result
        }

        var patterns: [String: [HistoryIntervalRecord]] = [:]
        var order: [String] = []
        for ride in rides {
            guard let activityID = HistoryJSON.idString(ride["id"]) else { continue }
            let details = (try? provider.getActivityDetails(activityId: activityID)) ?? [:]
            let intervalsAny = details["icu_intervals"] as? [Any] ?? []
            for item in intervalsAny {
                guard let interval = item as? [String: Any] else { continue }
                let type = HistoryJSON.string(interval["type"]) ?? ""
                if type != "WORK" && type != "ACTIVE" { continue }
                let avgW = HistoryJSON.number(interval, "average_watts") ?? 0.0
                let dur = HistoryJSON.number(interval, "moving_time") ?? 0.0
                let avgHr = HistoryJSON.number(interval, "average_heartrate") ?? 0.0
                if avgW > 50.0 && dur > 10.0 {
                    let durKey = HistoryMath.pyRound(dur / 30.0) * 30.0
                    let wattKey = HistoryMath.pyRound(avgW / 10.0) * 10.0
                    let key = "\(Int(durKey))s@\(Int(wattKey))w"
                    if patterns[key] == nil {
                        order.append(key)
                        patterns[key] = []
                    }
                    let dateText = HistoryJSON.text(ride, "date")
                    var list = patterns[key] ?? []
                    let record = HistoryIntervalRecord(
                        id: list.count,
                        activityId: activityID,
                        date: HistoryDates.parseDay(dateText),
                        dateText: dateText,
                        avgWatts: avgW,
                        avgHr: avgHr,
                        duration: dur,
                        type: type
                    )
                    list.append(record)
                    patterns[key] = list
                }
            }
        }

        let counts = patterns.mapValues { $0.count }
        var orderIndex: [String: Int] = [:]
        for (index, key) in order.enumerated() { orderIndex[key] = index }
        let sortedKeys = order.sorted { lhs, rhs in
            let lc = counts[lhs] ?? 0
            let rc = counts[rhs] ?? 0
            if lc != rc { return lc > rc }
            return (orderIndex[lhs] ?? 0) < (orderIndex[rhs] ?? 0)
        }
        let topPatterns = Array(sortedKeys.prefix(3))
        result.topPatterns = topPatterns
        for key in topPatterns {
            guard let records = patterns[key], records.count >= 3 else { continue }
            let sorted = records.enumerated().sorted { lhs, rhs in
                switch (lhs.element.date, rhs.element.date) {
                case let (l?, r?):
                    return l == r ? lhs.offset < rhs.offset : l < r
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.offset < rhs.offset
                }
            }.map { $0.element }
            var reindexed: [HistoryIntervalRecord] = []
            for (index, rec) in sorted.enumerated() {
                reindexed.append(HistoryIntervalRecord(
                    id: index,
                    activityId: rec.activityId,
                    date: rec.date,
                    dateText: rec.dateText,
                    avgWatts: rec.avgWatts,
                    avgHr: rec.avgHr,
                    duration: rec.duration,
                    type: rec.type
                ))
            }
            result.patterns.append(HistoryIntervalPattern(id: key, key: key, records: reindexed))
        }
        result.hasData = !result.patterns.isEmpty
        return result
    }

    static func intervalPatternLabel(_ key: String) -> String {
        let parts = key.split(separator: "@")
        if parts.count == 2 {
            let durPart = String(parts[0])
            if durPart.hasSuffix("s"), let secs = Int(durPart.dropLast()) {
                let durText = secs >= 60 ? "\(secs / 60)min" : "\(secs)s"
                return "Interwały \(durText) @ ~\(parts[1])"
            }
        }
        return key
    }

    static func intervalProgressDelta(
        _ records: [HistoryIntervalRecord]
    ) -> (lastHalfMean: Double, delta: Double)? {
        guard records.count >= 4 else { return nil }
        let half = records.count / 2
        let firstHalf = Array(records.prefix(half))
        let lastHalf = Array(records.suffix(half))
        let firstMean = firstHalf.map { $0.avgWatts }.reduce(0.0, +) / Double(firstHalf.count)
        let lastMean = lastHalf.map { $0.avgWatts }.reduce(0.0, +) / Double(lastHalf.count)
        return (lastMean, lastMean - firstMean)
    }

    // MARK: - #5 Race readiness

    static func taperScore(
        ctlTrend: Double, tsbTrend: Double, currentTsb: Double
    ) -> (score: Int, quality: String) {
        var score = 50
        if ctlTrend < -2 {
            score += 20
        } else if ctlTrend < 0 {
            score += 10
        } else if ctlTrend > 5 {
            score -= 20
        }
        if tsbTrend > 3 {
            score += 20
        } else if tsbTrend > 0 {
            score += 10
        } else if tsbTrend < -3 {
            score -= 20
        }
        if currentTsb >= 5 && currentTsb <= 15 {
            score += 10
        } else if currentTsb > 15 {
            score -= 5
        } else if currentTsb < -10 {
            score -= 15
        }
        score = max(0, min(100, score))
        let quality: String
        if score >= 80 {
            quality = "✅ Idealny"
        } else if score >= 50 {
            quality = "⚠️ OK"
        } else {
            quality = "🔴 Słaby"
        }
        return (score, quality)
    }

    static func raceReadiness(
        provider: HistoryIntervalsDataProvider, now: Date = Date()
    ) -> HistoryRaceReadinessResult {
        var result = HistoryRaceReadinessResult()
        let fitness: [String: Any]
        let activities: [[String: Any]]
        do {
            fitness = try provider.getFitness()
            activities = try provider.getActivities(daysBack: 90)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 7
        comps.day = 12
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        let raceDate = Calendar.current.date(from: comps) ?? Date()
        let delta = raceDate.timeIntervalSince(now)
        let daysToRace = delta > 0 ? Int(delta / 86400.0) : 0

        let ctl = HistoryJSON.number(fitness, "ctl") ?? 0.0
        let atl = HistoryJSON.number(fitness, "atl") ?? 0.0
        let tsb = HistoryJSON.number(fitness, "tsb") ?? 0.0

        var points: [HistoryFitnessPoint] = []
        for act in activities {
            guard let dateText = HistoryJSON.string(act["date"]), !dateText.isEmpty else { continue }
            guard let rawFitness = act["icu_fitness"], let rawFatigue = act["icu_fatigue"] else {
                continue
            }
            guard let f = HistoryJSON.double(rawFitness), let g = HistoryJSON.double(rawFatigue) else {
                continue
            }
            if f == 0 || g == 0 { continue }
            points.append(HistoryFitnessPoint(
                id: points.count,
                date: HistoryDates.parseDay(dateText),
                dateText: dateText,
                ctl: f,
                atl: g,
                tsb: f - g
            ))
        }

        var taper: HistoryTaperMetrics?
        if points.count >= 14 {
            let recent = Array(points.suffix(21))
            if recent.count >= 7, let first = recent.first, let last = recent.last {
                let ctlTrend = last.ctl - first.ctl
                let tsbTrend = last.tsb - first.tsb
                let quality = taperScore(ctlTrend: ctlTrend, tsbTrend: tsbTrend, currentTsb: tsb)
                taper = HistoryTaperMetrics(
                    ctlTrend: HistoryMath.pyRound(ctlTrend, 1),
                    tsbTrend: HistoryMath.pyRound(tsbTrend, 1),
                    score: quality.score,
                    quality: quality.quality
                )
            }
        }

        result.hasData = true
        result.ctl = HistoryMath.pyRound(ctl, 1)
        result.atl = HistoryMath.pyRound(atl, 1)
        result.tsb = HistoryMath.pyRound(tsb, 1)
        result.daysToRace = daysToRace
        result.raceName = "1/2 IM Bydgoszcz"
        result.fitness = points
        result.taper = taper
        return result
    }

    // MARK: - #6 Heat adaptation

    private static func heatTemperature(_ record: [String: Any]) -> Double? {
        if let value = HistoryJSON.number(record, "icu_temperature"), value != 0 { return value }
        if let value = HistoryJSON.number(record, "temp"), value != 0 { return value }
        return nil
    }

    static func heatAdaptation(
        provider: HistoryIntervalsDataProvider
    ) -> HistoryHeatResult {
        var result = HistoryHeatResult()
        let activities: [[String: Any]]
        do {
            activities = try provider.getActivities(daysBack: 90)
        } catch {
            result.error = error.localizedDescription
            return result
        }
        if activities.isEmpty {
            result.error = "Brak aktywności"
            return result
        }

        var records: [HistoryHeatRecord] = []
        for act in activities {
            guard let activityID = HistoryJSON.idString(act["id"]) else { continue }
            var temperature = heatTemperature(act)
            if temperature == nil {
                if let details = try? provider.getActivityDetails(activityId: activityID) {
                    temperature = heatTemperature(details)
                } else {
                    continue
                }
            }
            guard let temp = temperature else { continue }
            let tss = HistoryJSON.number(act, "icu_training_load") ?? 0.0
            let intensity = HistoryJSON.number(act, "icu_intensity") ?? 0.0
            let hrAvg = HistoryJSON.number(act, "icu_avg_heartrate")
                ?? HistoryJSON.number(act, "average_heartrate")
                ?? 0.0
            records.append(HistoryHeatRecord(
                id: activityID,
                dateText: HistoryJSON.text(act, "date"),
                type: HistoryJSON.text(act, "type"),
                temperature: temp,
                tss: tss,
                intensity: intensity,
                hrAvg: hrAvg
            ))
        }
        if records.isEmpty {
            result.error = "Brak danych temperatury w aktywnościach. Sprawdź czy pogoda jest włączona w Intervals.icu."
            return result
        }

        var stats: [HistoryTempStat] = []
        for (low, high, label) in tempBins {
            let subset = records.filter { $0.temperature >= low && $0.temperature < high }
            if subset.isEmpty {
                stats.append(HistoryTempStat(
                    id: label, range: label, count: 0, avgIntensity: 0, avgTss: 0, avgHr: 0
                ))
            } else {
                let count = Double(subset.count)
                let avgIntensity = subset.map { $0.intensity }.reduce(0.0, +) / count
                let avgTss = subset.map { $0.tss }.reduce(0.0, +) / count
                let avgHr = subset.map { $0.hrAvg }.reduce(0.0, +) / count
                stats.append(HistoryTempStat(
                    id: label,
                    range: label,
                    count: subset.count,
                    avgIntensity: HistoryMath.pyRound(avgIntensity, 3),
                    avgTss: HistoryMath.pyRound(avgTss, 1),
                    avgHr: HistoryMath.pyRound(avgHr, 1)
                ))
            }
        }

        var heatThreshold: String?
        var baselineIf: Double?
        for stat in stats where stat.count > 0 {
            if baselineIf == nil {
                baselineIf = stat.avgIntensity
            } else if let baseline = baselineIf, baseline > 0, heatThreshold == nil {
                let drop = (baseline - stat.avgIntensity) / baseline
                if drop > 0.05 {
                    heatThreshold = stat.range
                }
            }
        }

        result.records = records
        result.stats = stats
        result.heatThreshold = heatThreshold
        result.hasData = true
        return result
    }
}
