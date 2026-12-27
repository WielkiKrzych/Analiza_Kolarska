import XCTest
@testable import AK

private final class HistoryFakeIntervalsProvider: HistoryIntervalsDataProvider {
    var wellness: [[String: Any]] = []
    var activities: [[String: Any]] = []
    var details: [String: [String: Any]] = [:]
    var powerCurves: Any = [String: Any]()
    var paceCurves: Any = [String: Any]()
    var events: [[String: Any]] = []
    var fitness: [String: Any] = [:]
    var thrownError: Error?

    private func check() throws {
        if let thrownError { throw thrownError }
    }

    func getWellness(daysBack: Int) throws -> [[String: Any]] {
        _ = daysBack
        try check()
        return wellness
    }

    func getActivities(daysBack: Int) throws -> [[String: Any]] {
        _ = daysBack
        try check()
        return activities
    }

    func getActivityDetails(activityId: String) throws -> [String: Any] {
        try check()
        return details[activityId] ?? [:]
    }

    func getPowerCurves(sport: String, daysBack: Int) throws -> Any {
        _ = sport
        _ = daysBack
        try check()
        return powerCurves
    }

    func getPaceCurves(sport: String, daysBack: Int) throws -> Any {
        _ = sport
        _ = daysBack
        try check()
        return paceCurves
    }

    func getCalendarEvents(daysAhead: Int, daysBack: Int) throws -> [[String: Any]] {
        _ = daysAhead
        _ = daysBack
        try check()
        return events
    }

    func getFitness() throws -> [String: Any] {
        try check()
        return fitness
    }

    func getAthleteProfile() throws -> [String: Any] {
        try check()
        return [:]
    }
}

private struct HistoryTestAPIError: Error, LocalizedError {
    var errorDescription: String? { "Symulowany błąd API" }
}

private final class HistoryFakeTransport: HistoryHTTPTransport {
    var responses: [(status: Int, data: Data, headers: [String: String])]
    var requests: [URLRequest] = []

    init(responses: [(status: Int, data: Data, headers: [String: String])]) {
        self.responses = responses
    }

    func perform(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let next: (status: Int, data: Data, headers: [String: String])
        if responses.isEmpty {
            next = (200, Data("{}".utf8), [:])
        } else {
            next = responses.removeFirst()
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: next.status, httpVersion: nil, headerFields: next.headers
        )!
        return (next.data, response)
    }
}

final class HistoryIntervalsTests: XCTestCase {
    func testDurationToSecondsParser() {
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds(300), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds(300.9), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("300"), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("300s"), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("5m"), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("1h"), 3600)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("2d"), 172800)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("5:00"), 300)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds("1:02:03"), 3723)
        XCTAssertEqual(HistoryIntervalsAnalyses.durationToSeconds(" 5 M "), 300)
        XCTAssertNil(HistoryIntervalsAnalyses.durationToSeconds(nil))
        XCTAssertNil(HistoryIntervalsAnalyses.durationToSeconds(""))
        XCTAssertNil(HistoryIntervalsAnalyses.durationToSeconds("abc"))
        XCTAssertNil(HistoryIntervalsAnalyses.durationToSeconds(NSNull()))
    }

    func testParseCurveProgressionListAndDictForms() throws {
        let list: [[String: Any]] = [
            ["secs": [5, 300, 60], "values": [500.0, 350.0, 400.0], "start_date_local": "2026-01-15T10:00:00"],
            ["secs": ["5m"], "values": [340.0], "start_date_local": "2026-02-10T10:00:00"],
        ]
        let points = try XCTUnwrap(HistoryIntervalsAnalyses.parseCurveProgression(list, metric: "power"))
        XCTAssertEqual(points.count, 4)
        XCTAssertEqual(points.map(\.month), ["2026-01", "2026-01", "2026-01", "2026-02"])
        let monthly = HistoryIntervalsAnalyses.monthlySeries(points: points, duration: 300)
        XCTAssertEqual(monthly.months, ["2026-01", "2026-02"])
        XCTAssertEqual(monthly.values, [350.0, 340.0])
        let five = HistoryIntervalsAnalyses.monthlySeries(points: points, duration: 5)
        XCTAssertEqual(five.months, ["2026-01"])
        XCTAssertEqual(five.values, [500.0])

        let dict: [String: Any] = [
            "2026-03-01": ["5m": 320.0, "1m": "300"] as [String: Any],
        ]
        let dictPoints = try XCTUnwrap(HistoryIntervalsAnalyses.parseCurveProgression(dict, metric: "pace"))
        XCTAssertEqual(dictPoints.count, 2)
        let p300 = try XCTUnwrap(dictPoints.first { $0.duration == 300 })
        XCTAssertEqual(p300.value, 320.0)
        XCTAssertEqual(p300.month, "2026-03")
        let p60 = try XCTUnwrap(dictPoints.first { $0.duration == 60 })
        XCTAssertEqual(p60.value, 300.0)

        let oldForm: [[String: Any]] = [
            ["duration": "5m", "watts": 310.0, "date": "2026-01-02T00:00:00"],
        ]
        let oldPoints = try XCTUnwrap(HistoryIntervalsAnalyses.parseCurveProgression(oldForm, metric: "power"))
        XCTAssertEqual(oldPoints.count, 1)
        XCTAssertEqual(oldPoints[0].duration, 300)
        XCTAssertEqual(oldPoints[0].value, 310.0)

        XCTAssertNil(HistoryIntervalsAnalyses.parseCurveProgression([String: Any](), metric: "power"))
        XCTAssertNil(HistoryIntervalsAnalyses.parseCurveProgression("nonsense", metric: "power"))
    }

    func testPowerProgressionComputeAndScore() throws {
        let provider = HistoryFakeIntervalsProvider()
        let curves: [[String: Any]] = [
            ["secs": [300, 60], "values": [300.0, 350.0], "start_date_local": "2026-01-10T10:00:00"],
            ["secs": [300, 60], "values": [330.0, 360.0], "start_date_local": "2026-02-10T10:00:00"],
        ]
        provider.powerCurves = curves
        provider.paceCurves = [String: Any]()
        let result = HistoryIntervalsAnalyses.powerProgression(provider: provider)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.power.count, 4)
        XCTAssertTrue(result.pace.isEmpty)

        let score = try XCTUnwrap(HistoryIntervalsAnalyses.progressionScore(power: result.power))
        let meanImprovement = (10.0 + ((360.0 - 350.0) / 350.0 * 100.0)) / 2.0
        XCTAssertEqual(score.delta, meanImprovement, accuracy: 1e-9)
        XCTAssertEqual(score.score, min(100.0, max(0.0, meanImprovement * 5.0 + 50.0)), accuracy: 1e-9)

        let empty = HistoryIntervalsAnalyses.powerProgression(provider: HistoryFakeIntervalsProvider())
        XCTAssertEqual(empty.error, "Brak danych krzywych mocy i tempa")
        XCTAssertFalse(empty.hasData)

        let failing = HistoryFakeIntervalsProvider()
        failing.thrownError = HistoryTestAPIError()
        let failed = HistoryIntervalsAnalyses.powerProgression(provider: failing)
        XCTAssertEqual(failed.error, "Symulowany błąd API")
    }

    func testComplianceMatchingAndWeeklyAggregation() throws {
        let provider = HistoryFakeIntervalsProvider()
        provider.events = [
            ["category": "WORKOUT", "date": "2026-01-10", "type": "Ride", "name": "A",
             "icu_training_load": 100.0, "moving_time": 3600.0],
            ["category": "WORKOUT", "date": "2026-01-12", "type": "Run", "name": "B",
             "icu_training_load": 50.0],
            ["category": "NOTE", "date": "2026-01-13", "name": "note"],
        ]
        provider.activities = [
            ["id": "a1", "date": "2026-01-11", "type": "Ride", "icu_training_load": 80.0,
             "moving_time": 3500.0, "icu_intensity": 0.9],
            ["id": "a2", "date": "2026-01-12", "type": "VirtualRide", "icu_training_load": 60.0],
        ]
        let result = HistoryIntervalsAnalyses.compliance(provider: provider)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.totalPlanned, 2)
        XCTAssertEqual(result.totalCompleted, 1)
        XCTAssertEqual(result.totalMissed, 1)
        XCTAssertEqual(result.overallPct, 50.0)
        XCTAssertEqual(result.rows.count, 1)
        let row = result.rows[0]
        XCTAssertEqual(row.planName, "A")
        XCTAssertEqual(row.planDateText, "2026-01-10")
        XCTAssertEqual(row.actualDateText, "2026-01-11")
        XCTAssertEqual(row.planTss, 100.0)
        XCTAssertEqual(row.planDuration, 3600.0)
        XCTAssertEqual(row.actualTss, 80.0)
        XCTAssertEqual(row.actualDuration, 3500.0)
        XCTAssertEqual(row.actualIf ?? 0, 0.9)
        XCTAssertEqual(row.complianceTss, 80.0)
        XCTAssertEqual(result.missed.count, 1)
        XCTAssertEqual(result.missed[0].planName, "B")
        XCTAssertEqual(result.weekly.count, 1)
        XCTAssertEqual(result.weekly[0].week, HistoryDates.isoWeek(HistoryDates.parseDay("2026-01-10")!))
        XCTAssertEqual(result.weekly[0].completed, 1)
        XCTAssertEqual(result.weekly[0].avgCompliance, 80.0)

        // Compliance is capped at 100%.
        let over = HistoryFakeIntervalsProvider()
        over.events = [["category": "WORKOUT", "date": "2026-01-10", "type": "Ride", "name": "A",
                        "icu_training_load": 50.0]]
        over.activities = [["date": "2026-01-10", "type": "Ride", "icu_training_load": 80.0]]
        let overResult = HistoryIntervalsAnalyses.compliance(provider: over)
        XCTAssertEqual(overResult.rows.first?.complianceTss, 100.0)

        let noEvents = HistoryFakeIntervalsProvider()
        noEvents.activities = over.activities
        XCTAssertEqual(
            HistoryIntervalsAnalyses.compliance(provider: noEvents).error,
            "Brak zaplanowanych treningów w kalendarzu"
        )
        let noActivities = HistoryFakeIntervalsProvider()
        noActivities.events = over.events
        XCTAssertEqual(
            HistoryIntervalsAnalyses.compliance(provider: noActivities).error,
            "Brak wykonanych aktywności"
        )
        let onlyNotes = HistoryFakeIntervalsProvider()
        onlyNotes.events = [["category": "NOTE", "date": "2026-01-10", "name": "n"]]
        onlyNotes.activities = over.activities
        XCTAssertEqual(
            HistoryIntervalsAnalyses.compliance(provider: onlyNotes).error,
            "Brak zaplanowanych WORKOUTÓW w kalendarzu"
        )
    }

    func testIntervalProgressionPatterns() throws {
        let provider = HistoryFakeIntervalsProvider()
        provider.activities = [
            ["id": 1, "date": "2026-01-10", "type": "Ride"],
            ["id": "r2", "date": "2026-01-17", "type": "VirtualRide"],
            ["id": 3, "date": "2026-01-24", "type": "Ride"],
        ]
        let intervals1: [[String: Any]] = [
            ["type": "WORK", "average_watts": 280.0, "moving_time": 300.0, "average_heartrate": 150.0],
            ["type": "ACTIVE", "average_watts": 278.0, "moving_time": 298.0, "average_heartrate": 145.0],
            ["type": "WORK", "average_watts": 100.0, "moving_time": 300.0],
        ]
        let intervals2: [[String: Any]] = [
            ["type": "WORK", "average_watts": 285.0, "moving_time": 305.0, "average_heartrate": 152.0],
        ]
        let intervals3: [[String: Any]] = [
            ["type": "WORK", "average_watts": 290.0, "moving_time": 300.0, "average_heartrate": 148.0],
        ]
        provider.details = [
            "1": ["icu_intervals": intervals1],
            "r2": ["icu_intervals": intervals2],
            "3": ["icu_intervals": intervals3],
        ]
        let result = HistoryIntervalsAnalyses.intervalProgression(provider: provider)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.topPatterns.first, "300s@280w")
        XCTAssertEqual(result.patterns.count, 1)
        let pattern = result.patterns[0]
        XCTAssertEqual(pattern.key, "300s@280w")
        XCTAssertEqual(pattern.records.count, 3)
        XCTAssertEqual(pattern.records.map(\.avgWatts), [280.0, 278.0, 285.0])
        XCTAssertEqual(pattern.records.map(\.activityId), ["1", "1", "r2"])
        XCTAssertEqual(pattern.records[0].date, HistoryDates.parseDay("2026-01-10"))
        XCTAssertEqual(pattern.records[2].date, HistoryDates.parseDay("2026-01-17"))
        XCTAssertNil(HistoryIntervalsAnalyses.intervalProgressDelta(pattern.records))

        XCTAssertEqual(
            HistoryIntervalsAnalyses.intervalPatternLabel("300s@280w"),
            "Interwały 5min @ ~280w"
        )
        XCTAssertEqual(
            HistoryIntervalsAnalyses.intervalPatternLabel("45s@200w"),
            "Interwały 45s @ ~200w"
        )
        let four = [
            HistoryIntervalRecord(id: 0, activityId: "a", date: nil, dateText: "", avgWatts: 100, avgHr: 0, duration: 30, type: "WORK"),
            HistoryIntervalRecord(id: 1, activityId: "b", date: nil, dateText: "", avgWatts: 200, avgHr: 0, duration: 30, type: "WORK"),
            HistoryIntervalRecord(id: 2, activityId: "c", date: nil, dateText: "", avgWatts: 300, avgHr: 0, duration: 30, type: "WORK"),
            HistoryIntervalRecord(id: 3, activityId: "d", date: nil, dateText: "", avgWatts: 400, avgHr: 0, duration: 30, type: "WORK"),
        ]
        let delta = try XCTUnwrap(HistoryIntervalsAnalyses.intervalProgressDelta(four))
        XCTAssertEqual(delta.lastHalfMean, 350.0)
        XCTAssertEqual(delta.delta, 200.0)

        let empty = HistoryIntervalsAnalyses.intervalProgression(provider: HistoryFakeIntervalsProvider())
        XCTAssertEqual(empty.error, "Brak aktywności")
        let runsOnly = HistoryFakeIntervalsProvider()
        runsOnly.activities = [["id": 1, "date": "2026-01-10", "type": "Run"]]
        XCTAssertEqual(
            HistoryIntervalsAnalyses.intervalProgression(provider: runsOnly).error,
            "Brak aktywności rowerowych"
        )
    }

    func testRaceReadinessCountdownAndTaperScore() throws {
        let provider = HistoryFakeIntervalsProvider()
        provider.fitness = ["ctl": 60.46, "atl": 55.24, "tsb": 5.3]
        let beforeRace = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: 12))!
        let result = HistoryIntervalsAnalyses.raceReadiness(provider: provider, now: beforeRace)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.daysToRace, 10)
        XCTAssertEqual(result.ctl, 60.5, accuracy: 1e-9)
        XCTAssertEqual(result.atl, 55.2, accuracy: 1e-9)
        XCTAssertEqual(result.tsb, 5.3, accuracy: 1e-9)
        XCTAssertEqual(result.raceName, "1/2 IM Bydgoszcz")
        XCTAssertNil(result.taper)

        let afterRace = Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 1, hour: 12))!
        XCTAssertEqual(
            HistoryIntervalsAnalyses.raceReadiness(provider: provider, now: afterRace).daysToRace, 0
        )

        let taperProvider = HistoryFakeIntervalsProvider()
        taperProvider.fitness = ["ctl": 60.0, "atl": 55.0, "tsb": 5.3]
        var activities: [[String: Any]] = []
        for i in 0...20 {
            let f = 50.0 - 4.0 * Double(i) / 20.0
            let g = 2.0 * f - 45.0
            activities.append([
                "date": String(format: "2026-01-%02d", i + 1),
                "icu_fitness": f,
                "icu_fatigue": g,
            ])
        }
        taperProvider.activities = activities
        let taperResult = HistoryIntervalsAnalyses.raceReadiness(provider: taperProvider, now: beforeRace)
        XCTAssertEqual(taperResult.fitness.count, 21)
        let taper = try XCTUnwrap(taperResult.taper)
        XCTAssertEqual(taper.score, 100)
        XCTAssertEqual(taper.quality, "✅ Idealny")
        XCTAssertEqual(taper.ctlTrend, -4.0, accuracy: 1e-9)
        XCTAssertEqual(taper.tsbTrend, 4.0, accuracy: 1e-9)

        XCTAssertEqual(HistoryIntervalsAnalyses.taperScore(ctlTrend: 6, tsbTrend: -4, currentTsb: 20).score, 5)
        XCTAssertEqual(HistoryIntervalsAnalyses.taperScore(ctlTrend: 6, tsbTrend: -4, currentTsb: 20).quality, "🔴 Słaby")
        XCTAssertEqual(HistoryIntervalsAnalyses.taperScore(ctlTrend: -2, tsbTrend: 0, currentTsb: 6).score, 70)
        XCTAssertEqual(HistoryIntervalsAnalyses.taperScore(ctlTrend: -2, tsbTrend: 0, currentTsb: 6).quality, "⚠️ OK")
    }

    func testHeatAdaptationBinsFallbackAndThreshold() throws {
        let provider = HistoryFakeIntervalsProvider()
        provider.activities = [
            ["id": "a", "date": "2026-01-01", "type": "Ride", "icu_temperature": 10.0,
             "icu_intensity": 0.8, "icu_training_load": 50.0, "icu_avg_heartrate": 140.0],
            ["id": "b", "date": "2026-01-02", "type": "Ride",
             "icu_intensity": 0.72, "icu_training_load": 40.0, "icu_avg_heartrate": 150.0],
            ["id": "c", "date": "2026-01-03", "type": "Ride", "icu_temperature": 0.0, "temp": 18.0,
             "icu_intensity": 0.85, "icu_training_load": 60.0, "icu_avg_heartrate": 142.0],
        ]
        provider.details = ["b": ["icu_temperature": 22.0]]
        let result = HistoryIntervalsAnalyses.heatAdaptation(provider: provider)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.records.count, 3)
        XCTAssertEqual(result.records.map(\.temperature), [10.0, 22.0, 18.0])
        XCTAssertEqual(result.stats.count, 5)
        XCTAssertEqual(result.stats[0].range, "<15°C")
        XCTAssertEqual(result.stats[0].count, 1)
        XCTAssertEqual(result.stats[0].avgIntensity, 0.8, accuracy: 1e-9)
        XCTAssertEqual(result.stats[0].avgHr, 140.0)
        XCTAssertEqual(result.stats[1].range, "15-20°C")
        XCTAssertEqual(result.stats[1].count, 1)
        XCTAssertEqual(result.stats[1].avgIntensity, 0.85, accuracy: 1e-9)
        XCTAssertEqual(result.stats[2].range, "20-25°C")
        XCTAssertEqual(result.stats[2].count, 1)
        XCTAssertEqual(result.stats[2].avgIntensity, 0.72, accuracy: 1e-9)
        XCTAssertEqual(result.stats[3].count, 0)
        XCTAssertEqual(result.stats[4].count, 0)
        XCTAssertEqual(result.heatThreshold, "20-25°C")

        let noTemp = HistoryFakeIntervalsProvider()
        noTemp.activities = [["id": "x", "date": "2026-01-01", "type": "Ride"]]
        XCTAssertEqual(
            HistoryIntervalsAnalyses.heatAdaptation(provider: noTemp).error,
            "Brak danych temperatury w aktywnościach. Sprawdź czy pogoda jest włączona w Intervals.icu."
        )
        XCTAssertEqual(
            HistoryIntervalsAnalyses.heatAdaptation(provider: HistoryFakeIntervalsProvider()).error,
            "Brak aktywności"
        )
    }

    func testWellnessPerformanceCorrelationsAndSleepComparison() throws {
        let provider = HistoryFakeIntervalsProvider()
        let intensities = [0.80, 0.85, 0.70, 0.90, 0.75, 0.88]
        let loads = [50.0, 60.0, 40.0, 70.0, 45.0, 65.0]
        let hours = [5.0, 7.5, 8.0, 6.0, 7.0, 9.0]
        let sleepQuality = [3.0, 4.0, 2.0, 5.0, 3.5, 4.5]
        let restingHR = [50.0, 48.0, 55.0, 46.0, 52.0, 47.0]
        let hrv = [40.0, 45.0, 35.0, 50.0, 38.0, 48.0]
        let fatigue = [2.0, 1.0, 4.0, 0.5, 3.0, 1.5]
        let soreness = [3.0, 2.0, 5.0, 1.0, 4.0, 2.5]
        let motivation = [4.0, 5.0, 2.0, 4.5, 3.0, 5.0]
        var activities: [[String: Any]] = []
        var wellness: [[String: Any]] = []
        for i in 0..<6 {
            activities.append([
                "name": "Ride \(i)",
                "type": "Ride",
                "date": String(format: "2026-01-%02d", 10 + i),
                "icu_intensity": intensities[i],
                "icu_training_load": loads[i],
                "moving_time": 3600.0,
                "distance": 30000.0,
            ])
            wellness.append([
                "id": String(format: "2026-01-%02d", 9 + i),
                "date": String(format: "2026-01-%02d", 9 + i),
                "sleepSecs": hours[i] * 3600.0,
                "sleepQuality": sleepQuality[i],
                "restingHR": restingHR[i],
                "hrv": hrv[i],
                "weight": 75.0,
                "fatigue": fatigue[i],
                "soreness": soreness[i],
                "stress": 1.0,
                "mood": 5.0,
                "motivation": motivation[i],
            ])
        }
        provider.activities = activities
        provider.wellness = wellness
        let result = HistoryIntervalsAnalyses.wellnessPerformance(provider: provider)
        XCTAssertNil(result.error)
        XCTAssertTrue(result.hasData)
        XCTAssertEqual(result.rows.count, 6)
        XCTAssertEqual(result.correlations.count, 9)
        let names = Set(result.correlations.map(\.name))
        XCTAssertTrue(names.contains("sleep_hours_vs_IF"))
        XCTAssertTrue(names.contains("sleep_quality_vs_IF"))
        XCTAssertTrue(names.contains("resting_hr_vs_IF"))
        XCTAssertTrue(names.contains("hrv_vs_IF"))
        XCTAssertTrue(names.contains("fatigue_vs_IF"))
        XCTAssertTrue(names.contains("soreness_vs_IF"))
        XCTAssertTrue(names.contains("sleep_hours_vs_TSS"))
        XCTAssertTrue(names.contains("fatigue_vs_TSS"))
        XCTAssertTrue(names.contains("motivation_vs_TSS"))

        let sleepCorr = try XCTUnwrap(result.correlations.first { $0.name == "sleep_hours_vs_IF" })
        let meanX = hours.reduce(0, +) / 6.0
        let meanY = intensities.reduce(0, +) / 6.0
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for i in 0..<6 {
            let dx = hours[i] - meanX
            let dy = intensities[i] - meanY
            sxy += dx * dy
            sxx += dx * dx
            syy += dy * dy
        }
        let expectedCorr = HistoryMath.pyRound(sxy / (sxx * syy).squareRoot(), 3)
        XCTAssertEqual(sleepCorr.value, expectedCorr, accuracy: 1e-9)

        let sleep = try XCTUnwrap(result.sleepComparison)
        XCTAssertEqual(sleep.badCount, 1)
        XCTAssertEqual(sleep.goodCount, 3)
        XCTAssertEqual(sleep.badAvgIf, 0.8, accuracy: 1e-9)
        let goodAvg = (0.85 + 0.70 + 0.88) / 3.0
        XCTAssertEqual(sleep.goodAvgIf, HistoryMath.pyRound(goodAvg, 3), accuracy: 1e-9)
        XCTAssertEqual(sleep.ifDropPct, HistoryMath.pyRound((1.0 - 0.8 / goodAvg) * 100.0, 1), accuracy: 1e-9)

        XCTAssertEqual(result.weekly.map(\.week), [2, 3])
        XCTAssertEqual(result.weekly.map(\.count), [2, 4])
        XCTAssertEqual(result.weekly[0].avgSleep ?? 0, 6.25, accuracy: 1e-9)
        XCTAssertEqual(result.weekly[1].avgSleep ?? 0, 7.5, accuracy: 1e-9)
        XCTAssertEqual(result.weekly[0].avgIf ?? 0, 0.825, accuracy: 1e-9)
        XCTAssertEqual(result.weekly[1].avgIf ?? 0, 0.8075, accuracy: 1e-9)

        let empty = HistoryIntervalsAnalyses.wellnessPerformance(provider: HistoryFakeIntervalsProvider())
        XCTAssertEqual(empty.error, "Brak danych wellness lub aktywności")
        let noDate = HistoryFakeIntervalsProvider()
        noDate.activities = [["name": "x"]]
        noDate.wellness = [["date": "2026-01-01"]]
        XCTAssertEqual(
            HistoryIntervalsAnalyses.wellnessPerformance(provider: noDate).error,
            "Brak kolumny date w aktywnościach"
        )
        let noWellnessDate = HistoryFakeIntervalsProvider()
        noWellnessDate.activities = [["date": "2026-01-02"]]
        noWellnessDate.wellness = [["name": "x"]]
        XCTAssertEqual(
            HistoryIntervalsAnalyses.wellnessPerformance(provider: noWellnessDate).error,
            "Brak kolumny date w wellness"
        )
        let noMatch = HistoryFakeIntervalsProvider()
        noMatch.activities = [["date": "2026-01-10"]]
        noMatch.wellness = [["date": "2026-01-05"]]
        XCTAssertEqual(
            HistoryIntervalsAnalyses.wellnessPerformance(provider: noMatch).error,
            "Brak dopasowanych danych wellness↔trening"
        )
    }

    func testClientRequestConstructionCachingAndRetry() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let wellnessJSON = Data("""
        [{"id": "2026-01-05", "hrv": 42, "sleepSecs": 25200}]
        """.utf8)
        let transport = HistoryFakeTransport(responses: [
            (status: 200, data: wellnessJSON, headers: [:]),
        ])
        var sleeps: [TimeInterval] = []
        let client = HistoryIntervalsClient(
            apiKey: "secret",
            athleteID: "123",
            cacheDir: dir,
            transport: transport,
            cacheTTLShort: 300,
            cacheTTLLong: 3600,
            sleepFn: { sleeps.append($0) }
        )
        let wellness = try client.getWellness(daysBack: 7)
        XCTAssertEqual(wellness.count, 1)
        XCTAssertEqual(wellness[0]["date"] as? String, "2026-01-05")
        XCTAssertEqual(transport.requests.count, 1)
        let request = transport.requests[0]
        XCTAssertEqual(request.url?.path, "/api/v1/athlete/123/wellness")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Mozilla/5.0 TriDashboard/1.0")
        let expectedAuth = "Basic " + Data("API_KEY:secret".utf8).base64EncodedString()
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), expectedAuth)
        let query = request.url?.query ?? ""
        XCTAssertTrue(query.contains("oldest="))
        XCTAssertTrue(query.contains("newest="))

        // Second call served from the file cache.
        let cached = try client.getWellness(daysBack: 7)
        XCTAssertEqual(cached.count, 1)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertTrue(sleeps.isEmpty)

        // Bypassing cache hits the transport again.
        client.bypassCache = true
        _ = try client.getWellness(daysBack: 7)
        XCTAssertEqual(transport.requests.count, 2)

        // 429 honours Retry-After, then succeeds.
        let retryTransport = HistoryFakeTransport(responses: [
            (status: 429, data: Data(), headers: ["Retry-After": "2"]),
            (status: 200, data: Data("{\"ctl\": 50}".utf8), headers: [:]),
        ])
        var retrySleeps: [TimeInterval] = []
        let retryClient = HistoryIntervalsClient(
            apiKey: "k", athleteID: "1",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: retryTransport, sleepFn: { retrySleeps.append($0) }
        )
        let fitness = try retryClient.getFitness()
        XCTAssertEqual((fitness["ctl"] as? NSNumber)?.intValue, 50)
        XCTAssertEqual(retryTransport.requests.count, 2)
        XCTAssertEqual(retrySleeps, [2.0])

        // 404 degrades to empty without retrying.
        let notFoundTransport = HistoryFakeTransport(responses: [
            (status: 404, data: Data(), headers: [:]),
        ])
        let notFoundClient = HistoryIntervalsClient(
            apiKey: "k", athleteID: "1",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: notFoundTransport, sleepFn: { _ in }
        )
        XCTAssertTrue(try notFoundClient.getWellness().isEmpty)
        XCTAssertEqual(notFoundTransport.requests.count, 1)

        // 5xx retries three times with exponential backoff.
        let failTransport = HistoryFakeTransport(responses: [
            (status: 500, data: Data(), headers: [:]),
            (status: 503, data: Data(), headers: [:]),
            (status: 500, data: Data(), headers: [:]),
        ])
        var backoff: [TimeInterval] = []
        let failClient = HistoryIntervalsClient(
            apiKey: "k", athleteID: "1",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: failTransport, sleepFn: { backoff.append($0) }
        )
        XCTAssertTrue(try failClient.getWellness().isEmpty)
        XCTAssertEqual(failTransport.requests.count, 3)
        XCTAssertEqual(backoff, [1.0, 2.0])

        // 401 surfaces an authentication error immediately.
        let authTransport = HistoryFakeTransport(responses: [
            (status: 401, data: Data(), headers: [:]),
        ])
        let authClient = HistoryIntervalsClient(
            apiKey: "bad", athleteID: "1",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: authTransport, sleepFn: { _ in }
        )
        XCTAssertThrowsError(try authClient.getWellness()) { error in
            XCTAssertTrue(error.localizedDescription.contains("401"))
        }
        XCTAssertEqual(authTransport.requests.count, 1)

        // Missing API key.
        let noKeyClient = HistoryIntervalsClient(
            apiKey: "", athleteID: "1",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: authTransport, sleepFn: { _ in }
        )
        XCTAssertThrowsError(try noKeyClient.getWellness()) { error in
            XCTAssertTrue(error.localizedDescription.contains("Brak klucza API Intervals.icu"))
        }
    }

    func testClientActivitiesAndDetailsPayloadMapping() throws {
        let activitiesJSON = Data("""
        [{"id": "i1", "start_date_local": "2026-01-05T08:00:00", "type": "Ride"}]
        """.utf8)
        let detailsJSON = Data("""
        {"icu_intervals": [{"type": "WORK", "average_watts": 250}]}
        """.utf8)
        let transport = HistoryFakeTransport(responses: [
            (status: 200, data: activitiesJSON, headers: [:]),
            (status: 200, data: detailsJSON, headers: [:]),
        ])
        let client = HistoryIntervalsClient(
            apiKey: "k", athleteID: "9",
            cacheDir: HistoryTestSupport.tempDirectory(),
            transport: transport, sleepFn: { _ in }
        )
        let activities = try client.getActivities(daysBack: 3)
        XCTAssertEqual(activities.count, 1)
        XCTAssertEqual(activities[0]["date"] as? String, "2026-01-05")
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/athlete/9/activities")
        let details = try client.getActivityDetails(activityId: "i1")
        XCTAssertEqual(transport.requests[1].url?.path, "/api/v1/activity/i1")
        XCTAssertTrue((transport.requests[1].url?.query ?? "").contains("intervals=true"))
        let intervals = try XCTUnwrap(details["icu_intervals"] as? [[String: Any]])
        XCTAssertEqual(intervals.count, 1)
    }
}
