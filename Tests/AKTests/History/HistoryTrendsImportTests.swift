import XCTest
@testable import AK

final class HistoryImportTests: XCTestCase {
    private func constantRide(rows: Int = 600, power: Double = 200.0, name: String = "Ride 01.02.2026.csv") -> Ride {
        Ride(columns: [
            "time": (0..<rows).map { Double($0) },
            "power": Array(repeating: power, count: rows),
            "hr": Array(repeating: 140.0, count: rows),
            "cadence": Array(repeating: 90.0, count: rows),
        ], name: name)
    }

    func testExtractDateFromFilenameFormats() {
        XCTAssertEqual(HistoryImport.extractDateFromFilename("2024-12-28_trening.csv"), "2024-12-28")
        XCTAssertEqual(HistoryImport.extractDateFromFilename("trening_28.12.2024.csv"), "2024-12-28")
        XCTAssertEqual(HistoryImport.extractDateFromFilename("20241228.csv"), "2024-12-28")
        XCTAssertEqual(HistoryImport.extractDateFromFilename("session_20241228_120000.csv"), "2024-12-28")
        XCTAssertEqual(HistoryImport.extractDateFromFilename("RampTest 27.02.2026.csv"), "2026-02-27")
        XCTAssertEqual(HistoryImport.extractDateFromFilename("2025-11-03_endurance.csv"), "2025-11-03")
        XCTAssertNil(HistoryImport.extractDateFromFilename("trening.csv"))
        XCTAssertNil(HistoryImport.extractDateFromFilename("20191228.csv"))
    }

    func testImportRideComputesRecordFields() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let store = try HistorySessionStore(dbPath: dir.appendingPathComponent("s.db"))
        let (success, message) = HistoryImport.importRide(
            constantRide(), filename: "Ride 01.02.2026.csv", date: "2026-02-01", cp: 280, store: store
        )
        XCTAssertTrue(success)
        XCTAssertTrue(message.hasPrefix("✅ Ride 01.02.2026.csv: TSS="))
        XCTAssertTrue(message.hasSuffix("NP=200W"))

        let sessions = try store.getSessions(days: 3650)
        XCTAssertEqual(sessions.count, 1)
        let record = sessions[0]
        XCTAssertEqual(record.durationSec, 600)
        XCTAssertEqual(record.avgWatts, 200.0, accuracy: 1e-9)
        XCTAssertEqual(record.avgHr, 140.0, accuracy: 1e-9)
        XCTAssertEqual(record.maxHr, 140.0, accuracy: 1e-9)
        XCTAssertEqual(record.avgCadence, 90.0, accuracy: 1e-9)
        XCTAssertEqual(record.np, 200.0, accuracy: 1e-9)
        XCTAssertEqual(record.ifFactor, 200.0 / 280.0, accuracy: 1e-9)
        let expectedTSS = (600.0 * 200.0 * (200.0 / 280.0)) / (280.0 * 3600.0) * 100.0
        XCTAssertEqual(record.tss, expectedTSS, accuracy: 1e-9)
        XCTAssertEqual(record.workKj, 120.0, accuracy: 1e-9)
        XCTAssertEqual(record.mmp5s ?? 0, 200.0, accuracy: 1e-9)
        XCTAssertEqual(record.mmp1m ?? 0, 200.0, accuracy: 1e-9)
        XCTAssertEqual(record.mmp5m ?? 0, 200.0, accuracy: 1e-9)
        XCTAssertNil(record.mmp20m)

        // Re-import without hash updates the same date+filename row.
        _ = HistoryImport.importRide(
            constantRide(), filename: "Ride 01.02.2026.csv", date: "2026-02-01", cp: 280, store: store
        )
        XCTAssertEqual(try store.getSessionCount(), 1)
    }

    func testImportValidationAndEmptyRide() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let store = try HistorySessionStore(dbPath: dir.appendingPathComponent("s.db"))
        let tooHard = constantRide(rows: 20, power: 4000)
        let (ok, message) = HistoryImport.importRide(
            tooHard, filename: "bad.csv", date: "2026-01-01", cp: 280, store: store
        )
        XCTAssertFalse(ok)
        XCTAssertEqual(
            message,
            "Błąd walidacji (bad.csv): Błędy walidacji danych:\nMoc maksymalna (4000 W) przekracza limit (3000 W). Sprawdź jednostki."
        )

        let empty = Ride(columns: [:], name: "empty.csv")
        let (emptyOK, emptyMessage) = HistoryImport.importRide(
            empty, filename: "empty.csv", date: "2026-01-01", cp: 280, store: store
        )
        XCTAssertFalse(emptyOK)
        XCTAssertEqual(emptyMessage, "Pusty plik: empty.csv")
        XCTAssertEqual(try store.getSessionCount(), 0)
    }

    func testImportSingleFileCSVAndFolder() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let folder = dir.appendingPathComponent("treningi_csv", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var csv = "time,power,hr,cadence\n"
        for i in 0..<30 {
            csv += "\(i),\(200 + i),140,90\n"
        }
        let goodFile = folder.appendingPathComponent("2026-03-05_ride.csv")
        try Data(csv.utf8).write(to: goodFile)
        let emptyFile = folder.appendingPathComponent("pusty.csv")
        try Data("time,power\n".utf8).write(to: emptyFile)

        let store = try HistorySessionStore(dbPath: dir.appendingPathComponent("s.db"))
        let (ok, message) = HistoryImport.importSingleFile(goodFile, cp: 280, store: store)
        XCTAssertTrue(ok, message)
        let sessions = try store.getSessions(days: 3650)
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].date, "2026-03-05")
        XCTAssertEqual(sessions[0].filename, "2026-03-05_ride.csv")
        XCTAssertGreaterThan(sessions[0].durationSec, 0)

        let available = HistoryImport.getAvailableFiles(folderPath: folder)
        XCTAssertEqual(Set(available.map(\.name)), Set(["2026-03-05_ride.csv", "pusty.csv"]))

        var progressCalls = 0
        let progressLog = HistoryImport.importTrainingFolder(
            folderPath: folder, cp: 280, store: store,
            progress: { _, _, _ in progressCalls += 1 }
        )
        XCTAssertEqual(progressLog.0, 1)
        XCTAssertEqual(progressLog.1, 1)
        XCTAssertEqual(progressLog.2.count, 2)
        XCTAssertEqual(progressCalls, 2)
        XCTAssertEqual(try store.getSessionCount(), 1)

        let missing = HistoryImport.importTrainingFolder(
            folderPath: dir.appendingPathComponent("no_such_folder"), cp: 280
        )
        XCTAssertEqual(missing.0, 0)
        XCTAssertEqual(missing.2.first ?? "", "Folder nie istnieje: \(dir.appendingPathComponent("no_such_folder").path)")
    }

    func testImportFolderProgressCallbackAndEmptyFolder() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let folder = dir.appendingPathComponent("empty_folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = HistoryImport.importTrainingFolder(folderPath: folder, cp: 280)
        XCTAssertEqual(result.0, 0)
        XCTAssertEqual(result.1, 0)
        XCTAssertEqual(result.2, ["Brak plików CSV w folderze"])
    }
}

final class HistoryTrendsTests: XCTestCase {
    private func record(
        _ date: String,
        tss: Double = 0,
        np: Double = 0,
        avgWatts: Double = 0,
        durationSec: Int = 0,
        mmp5s: Double? = nil,
        mmp1m: Double? = nil,
        mmp5m: Double? = nil,
        mmp20m: Double? = nil,
        avgRmssd: Double? = nil
    ) -> HistorySessionRecord {
        HistorySessionRecord(
            id: nil, date: date, filename: "\(date).csv", durationSec: durationSec,
            tss: tss, np: np, ifFactor: 0, avgWatts: avgWatts, avgHr: 0, maxHr: 0,
            workKj: 0, avgCadence: 0, mmp5s: mmp5s, mmp1m: mmp1m, mmp5m: mmp5m,
            mmp20m: mmp20m, avgRmssd: avgRmssd, alertsCount: 0,
            extraMetrics: "{}", fileHash: ""
        )
    }

    func testPowerTrendsLatestBestAndOrdering() {
        let sessions = [
            record("2026-03-11"),
            record("2026-01-10", mmp5s: 700, mmp1m: 400, mmp5m: 300, mmp20m: 250),
            record("2026-03-10", mmp5s: 800, mmp5m: 320),
            record("2026-02-10", mmp5s: 650, mmp1m: 420, mmp20m: 270),
        ]
        let data = HistoryTrends.powerTrends(sessions: sessions)
        XCTAssertFalse(data.isEmpty)
        let metrics = Dictionary(uniqueKeysWithValues: data.metrics.map { ($0.field, $0) })
        XCTAssertEqual(metrics["mmp_5s"]?.latest, 800)
        XCTAssertEqual(metrics["mmp_5s"]?.best, 800)
        XCTAssertEqual(metrics["mmp_1m"]?.latest, 420)
        XCTAssertEqual(metrics["mmp_1m"]?.best, 420)
        XCTAssertEqual(metrics["mmp_5m"]?.latest, 320)
        XCTAssertEqual(metrics["mmp_5m"]?.best, 320)
        XCTAssertEqual(metrics["mmp_20m"]?.latest, 270)
        XCTAssertEqual(metrics["mmp_20m"]?.best, 270)
        XCTAssertEqual(data.points.count, 9)

        let fiveMin = data.points.filter { $0.series == "5 min (VO₂max)" }
        XCTAssertEqual(fiveMin.map(\.value), [300, 320])
        XCTAssertEqual(fiveMin[0].date, HistoryDates.parseDay("2026-01-10"))
        XCTAssertEqual(fiveMin[1].date, HistoryDates.parseDay("2026-03-10"))

        let empty = HistoryTrends.powerTrends(sessions: [record("2026-01-10")])
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(empty.metrics.count, 4)
        XCTAssertNil(empty.metrics[0].latest)
    }

    func testHistoricalTrendsWeeklyAggregationAndSummary() {
        let sessions = [
            record("2026-01-05", tss: 60, np: 200, avgWatts: 190, durationSec: 3600, mmp5m: 300, mmp20m: 250, avgRmssd: 50),
            record("2026-01-07", tss: 40, np: 220, avgWatts: 210, durationSec: 1800, mmp5m: 310, mmp20m: 260, avgRmssd: 60),
            record("2026-01-20", tss: 50, np: 230, avgWatts: 220, durationSec: 1800, mmp5m: 320, mmp20m: 270),
            record("2026-01-21", tss: 30, np: 210, avgWatts: 200, durationSec: 1800, avgRmssd: 80),
        ]
        let data = HistoryTrends.historicalTrends(sessions: sessions, days: 28)
        XCTAssertEqual(data.weekly.count, 3)
        XCTAssertEqual(data.weekly[0].weekEnd, HistoryDates.parseDay("2026-01-11"))
        XCTAssertEqual(data.weekly[0].tss, 100, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[0].avgNP ?? 0, 210, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[0].avgWatts ?? 0, 200, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[0].durationMin, 90, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[1].weekEnd, HistoryDates.parseDay("2026-01-18"))
        XCTAssertEqual(data.weekly[1].tss, 0)
        XCTAssertNil(data.weekly[1].avgNP)
        XCTAssertEqual(data.weekly[2].weekEnd, HistoryDates.parseDay("2026-01-25"))
        XCTAssertEqual(data.weekly[2].tss, 80, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[2].avgNP ?? 0, 220, accuracy: 1e-9)

        XCTAssertEqual(data.trendSlope ?? 0, 5.0, accuracy: 1e-9)
        XCTAssertEqual(data.weekly[0].trendNP ?? 0, 138.3333333333, accuracy: 1e-6)
        XCTAssertEqual(data.weekly[1].trendNP ?? 0, 143.3333333333, accuracy: 1e-6)
        XCTAssertEqual(data.weekly[2].trendNP ?? 0, 148.3333333333, accuracy: 1e-6)

        XCTAssertTrue(data.hasMmp5m)
        XCTAssertTrue(data.hasMmp20m)
        XCTAssertEqual(data.mmp5m.map(\.value), [300, 310, 320])
        XCTAssertEqual(data.mmp20m.map(\.value), [250, 260, 270])

        XCTAssertTrue(data.hasHrv)
        let rawHrv = data.hrv.filter { $0.series == "RMSSD" }
        XCTAssertEqual(rawHrv.map(\.value), [50, 60, 80])
        let rolling = data.hrv.filter { $0.series == "7-day Avg" }
        XCTAssertEqual(rolling.count, 4)
        XCTAssertEqual(rolling[0].value, 50, accuracy: 1e-9)
        XCTAssertEqual(rolling[1].value, 55, accuracy: 1e-9)
        XCTAssertEqual(rolling[2].value, 55, accuracy: 1e-9)
        XCTAssertEqual(rolling[3].value, 190.0 / 3.0, accuracy: 1e-9)

        XCTAssertEqual(data.totalSessions, 4)
        XCTAssertEqual(data.totalTSS, 180, accuracy: 1e-9)
        XCTAssertEqual(data.totalHours, 2.5, accuracy: 1e-9)
        XCTAssertEqual(data.avgWeeklyTSS, 45, accuracy: 1e-9)
    }

    func testHistoricalTrendsNeedsMoreThanTwoPoints() {
        let sessions = [
            record("2026-01-05", mmp5m: 300, avgRmssd: 50),
            record("2026-01-06", mmp5m: 310, avgRmssd: 60),
        ]
        let data = HistoryTrends.historicalTrends(sessions: sessions, days: 7)
        XCTAssertFalse(data.hasMmp5m)
        XCTAssertFalse(data.hasMmp20m)
        XCTAssertFalse(data.hasHrv)
        XCTAssertNil(data.trendSlope)
    }

    func testDateParsingAndWeekEndingSunday() {
        XCTAssertEqual(HistoryDates.parseDay("2026-01-05"), HistoryDates.parseDay("2026-01-05T10:00:00"))
        XCTAssertNil(HistoryDates.parseDay("2026-02-30"))
        XCTAssertNil(HistoryDates.parseDay("nie-data"))
        XCTAssertEqual(HistoryDates.formatDay(HistoryDates.parseDay("2026-12-26")!), "2026-12-26")
        // 2026-01-05 is a Monday, 2026-01-11 a Sunday.
        XCTAssertEqual(
            HistoryDates.formatDay(HistoryDates.weekEndingSunday(HistoryDates.parseDay("2026-01-05")!)),
            "2026-01-11"
        )
        XCTAssertEqual(
            HistoryDates.formatDay(HistoryDates.weekEndingSunday(HistoryDates.parseDay("2026-01-11")!)),
            "2026-01-11"
        )
        XCTAssertEqual(HistoryDates.isoWeek(HistoryDates.parseDay("2026-01-05")!), 2)
        XCTAssertEqual(HistoryDates.formatDay(HistoryDates.addDays(HistoryDates.parseDay("2026-01-05")!, 10)!), "2026-01-15")
    }
}
