import XCTest
import SQLite3
@testable import AK

final class HistorySessionStoreTests: XCTestCase {
    private func makeStore(_ dir: URL) throws -> HistorySessionStore {
        try HistorySessionStore(dbPath: dir.appendingPathComponent("sessions.db"))
    }

    private func makeLegacyStore(_ dir: URL) throws -> (HistorySessionStore, URL) {
        let dbURL = dir.appendingPathComponent("sessions.db")
        try HistoryTestSupport.makeLegacyDB(
            dbURL, rows: [(date: "2026-11-22", filename: "ride.csv", avgWatts: 200.0)]
        )
        return (try HistorySessionStore(dbPath: dbURL), dbURL)
    }

    func testSameNameDifferentHashIsNotOverwritten() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)

        let first = try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 250.0, fileHash: "aaa"
        ))
        let second = try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 300.0, fileHash: "bbb"
        ))

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try store.getSessionCount(), 2)
        let sessions = try store.getSessions(days: 3650)
        let byHash = Dictionary(uniqueKeysWithValues: sessions.map { ($0.fileHash, $0) })
        XCTAssertEqual(byHash["aaa"]?.avgWatts, 250.0)
        XCTAssertEqual(byHash["bbb"]?.avgWatts, 300.0)
    }

    func testSameHashUpdatesItsOwnRow() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 250.0, fileHash: "aaa"
        ))
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 310.0, fileHash: "aaa"
        ))

        XCTAssertEqual(try store.getSessionCount(), 1)
        let sessions = try store.getSessions(days: 3650)
        XCTAssertEqual(sessions[0].fileHash, "aaa")
        XCTAssertEqual(sessions[0].avgWatts, 310.0)
    }

    func testLegacyEmptyHashRowIsAdoptedByFirstHashedSave() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)

        try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 260.0, fileHash: "aaa"
        ))

        XCTAssertEqual(try store.getSessionCount(), 1)
        let session = try store.getSessions(days: 3650)[0]
        XCTAssertEqual(session.fileHash, "aaa")
        XCTAssertEqual(session.avgWatts, 260.0)
    }

    func testSameHashWithOtherImportDateDoesNotDuplicate() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 250.0, fileHash: "aaa"
        ))
        try store.addSession(HistorySessionRecord(
            date: "2026-11-23", filename: "renamed.csv", avgWatts: 270.0, fileHash: "aaa"
        ))

        XCTAssertEqual(try store.getSessionCount(), 1)
        let session = try store.getSessions(days: 3650)[0]
        XCTAssertEqual(session.date, "2026-11-22")
        XCTAssertEqual(session.filename, "renamed.csv")
        XCTAssertEqual(session.avgWatts, 270.0)
    }

    func testHashlessLegacyCallStillUpsertsByName() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)

        try store.addSession(HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", avgWatts: 260.0
        ))

        XCTAssertEqual(try store.getSessionCount(), 1)
        XCTAssertEqual(try store.getSessions(days: 3650)[0].avgWatts, 260.0)
    }

    func testAutosaveMergesExtraMetrics() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, _) = try makeLegacyStore(dir)
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22",
            filename: "ride.csv",
            extraMetrics: "{\"tte\": {\"90\": 600}, \"note\": 1}",
            fileHash: "aaa"
        ))
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22",
            filename: "ride.csv",
            avgWatts: 250.0,
            extraMetrics: "{}",
            fileHash: "aaa"
        ))
        try store.addSession(HistorySessionRecord(
            date: "2026-11-22",
            filename: "ride.csv",
            extraMetrics: "{\"new\": 2}",
            fileHash: "aaa"
        ))

        let merged = try store.getSessions(days: 3650)[0].extraMetrics
        let data = Data(merged.utf8)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        let dict = try XCTUnwrap(object as? [String: Any])
        let tte = try XCTUnwrap(dict["tte"] as? [String: Any])
        XCTAssertEqual(tte["90"] as? Int, 600)
        XCTAssertEqual(dict["note"] as? Int, 1)
        XCTAssertEqual(dict["new"] as? Int, 2)
    }

    func testLegacySchemaAddsFileHashDropsUniqueAndCreatesIndexes() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (store, dbURL) = try makeLegacyStore(dir)
        XCTAssertEqual(try store.getSessionCount(), 1)

        let conn = try HistorySQLiteConnection(path: dbURL.path)
        let info = try conn.prepare("PRAGMA table_info(sessions)")
        var columns: [String] = []
        while info.step() == SQLITE_ROW {
            if let name = info.text(1) { columns.append(name) }
        }
        XCTAssertTrue(columns.contains("file_hash"))

        let indexList = try conn.prepare("PRAGMA index_list(sessions)")
        var uniqueDateFilename = false
        while indexList.step() == SQLITE_ROW {
            let isUnique = indexList.int(2) != 0
            guard isUnique, let name = indexList.text(1) else { continue }
            let indexInfo = try conn.prepare("PRAGMA index_info(\"\(name)\")")
            var cols: [String] = []
            while indexInfo.step() == SQLITE_ROW {
                if let column = indexInfo.text(2) { cols.append(column) }
            }
            if cols == ["date", "filename"] { uniqueDateFilename = true }
        }
        XCTAssertFalse(uniqueDateFilename)

        let indexes = try conn.prepare(
            "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'sessions'"
        )
        var names: [String] = []
        while indexes.step() == SQLITE_ROW {
            if let name = indexes.text(0) { names.append(name) }
        }
        XCTAssertTrue(names.contains("idx_sessions_date"))
        XCTAssertTrue(names.contains("idx_sessions_date_filename"))
        XCTAssertTrue(names.contains("idx_sessions_date_file_hash"))
    }

    func testResumeAfterRenameWithEmptyDestination() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let dbURL = dir.appendingPathComponent("sessions.db")
        let conn = try HistorySQLiteConnection(path: dbURL.path)
        let legacy = HistoryTestSupport.legacySchema.replacingOccurrences(
            of: "CREATE TABLE sessions", with: "CREATE TABLE sessions_legacy"
        )
        try conn.exec(legacy)
        for row in [("2026-11-20", "first.csv", 210.0), ("2026-11-21", "second.csv", 220.0)] {
            let stmt = try conn.prepare(
                "INSERT INTO sessions_legacy (date, filename, avg_watts) VALUES (?, ?, ?)"
            )
            stmt.bind(1, row.0)
            stmt.bind(2, row.1)
            stmt.bind(3, row.2)
            stmt.step()
        }
        try HistorySessionStore.createTable(conn)

        let store = try HistorySessionStore(dbPath: dbURL)
        XCTAssertEqual(try store.getSessionCount(), 2)
        let sessions = try store.getSessions(days: 3650)
        let byName = Dictionary(uniqueKeysWithValues: sessions.map { ($0.filename, $0.avgWatts) })
        XCTAssertEqual(byName["first.csv"], 210.0)
        XCTAssertEqual(byName["second.csv"], 220.0)
        let leftovers = try HistoryTestSupport.countRows(
            dbURL, sql: "SELECT COUNT(*) FROM sqlite_master WHERE name = 'sessions_legacy'"
        )
        XCTAssertEqual(leftovers, 0)
    }

    func testResumeAfterRenameWithoutDestination() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let dbURL = dir.appendingPathComponent("sessions.db")
        let conn = try HistorySQLiteConnection(path: dbURL.path)
        let legacy = HistoryTestSupport.legacySchema.replacingOccurrences(
            of: "CREATE TABLE sessions", with: "CREATE TABLE sessions_legacy"
        )
        try conn.exec(legacy)
        for row in [("2026-11-20", "first.csv", 210.0), ("2026-11-21", "second.csv", 220.0)] {
            let stmt = try conn.prepare(
                "INSERT INTO sessions_legacy (date, filename, avg_watts) VALUES (?, ?, ?)"
            )
            stmt.bind(1, row.0)
            stmt.bind(2, row.1)
            stmt.bind(3, row.2)
            stmt.step()
        }

        let store = try HistorySessionStore(dbPath: dbURL)
        XCTAssertEqual(try store.getSessionCount(), 2)
    }

    func testGetSessionsFiltersByDaysOrderAndDelete() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let store = try makeStore(dir)
        let today = HistoryDates.startOfDayUTC(Date())
        let recent = HistoryDates.formatDay(HistoryDates.addDays(today, -3) ?? today)
        let older = HistoryDates.formatDay(HistoryDates.addDays(today, -10) ?? today)
        let ancient = "2000-01-01"
        try store.addSession(HistorySessionRecord(date: older, filename: "a.csv", fileHash: "a"))
        try store.addSession(HistorySessionRecord(date: recent, filename: "b.csv", fileHash: "b"))
        try store.addSession(HistorySessionRecord(date: ancient, filename: "c.csv", fileHash: "c"))

        let last7 = try store.getSessions(days: 7)
        XCTAssertEqual(last7.map(\.filename), ["b.csv"])
        let last30 = try store.getSessions(days: 30)
        XCTAssertEqual(last30.map(\.filename), ["b.csv", "a.csv"])

        let inserted = try XCTUnwrap(last30.first?.id)
        XCTAssertTrue(try store.deleteSession(id: inserted))
        XCTAssertFalse(try store.deleteSession(id: 999_999))
        XCTAssertEqual(try store.getSessions(days: 30).map(\.filename), ["a.csv"])
    }

    func testGetAllTSSGroupsByDateAndCounts() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let store = try makeStore(dir)
        let today = HistoryDates.startOfDayUTC(Date())
        let d1 = HistoryDates.formatDay(HistoryDates.addDays(today, -2) ?? today)
        let d2 = HistoryDates.formatDay(HistoryDates.addDays(today, -1) ?? today)
        try store.addSession(HistorySessionRecord(date: d1, filename: "a.csv", tss: 50, fileHash: "a"))
        try store.addSession(HistorySessionRecord(date: d1, filename: "b.csv", tss: 25, fileHash: "b"))
        try store.addSession(HistorySessionRecord(date: d2, filename: "c.csv", tss: 70, fileHash: "c"))

        let rows = try store.getAllTSS(days: 7)
        XCTAssertEqual(rows.map(\.date), [d1, d2])
        XCTAssertEqual(rows[0].tss, 75.0, accuracy: 1e-9)
        XCTAssertEqual(rows[1].tss, 70.0, accuracy: 1e-9)
        XCTAssertEqual(try store.getSessionCount(), 3)
    }

    func testOptionalFieldsRoundTrip() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let store = try makeStore(dir)
        let record = HistorySessionRecord(
            date: "2026-11-22", filename: "ride.csv", durationSec: 3600, tss: 80.5,
            np: 250.25, ifFactor: 0.89, avgWatts: 220.5, avgHr: 145.5, maxHr: 180.0,
            workKj: 800.0, avgCadence: 88.0, mmp5s: 900.0, mmp1m: 500.0,
            mmp5m: 320.0, mmp20m: 280.0, avgRmssd: 42.5, alertsCount: 2,
            extraMetrics: "{\"a\": 1}", fileHash: "hash"
        )
        try store.addSession(record)
        let loaded = try XCTUnwrap(try store.getSessions(days: 3650).first)
        XCTAssertEqual(loaded.durationSec, 3600)
        XCTAssertEqual(loaded.tss, 80.5)
        XCTAssertEqual(loaded.np, 250.25)
        XCTAssertEqual(loaded.ifFactor, 0.89)
        XCTAssertEqual(loaded.avgWatts, 220.5)
        XCTAssertEqual(loaded.avgHr, 145.5)
        XCTAssertEqual(loaded.maxHr, 180.0)
        XCTAssertEqual(loaded.workKj, 800.0)
        XCTAssertEqual(loaded.avgCadence, 88.0)
        XCTAssertEqual(loaded.mmp5s, 900.0)
        XCTAssertEqual(loaded.mmp1m, 500.0)
        XCTAssertEqual(loaded.mmp5m, 320.0)
        XCTAssertEqual(loaded.mmp20m, 280.0)
        XCTAssertEqual(loaded.avgRmssd, 42.5)
        XCTAssertEqual(loaded.alertsCount, 2)
        XCTAssertEqual(loaded.extraMetrics, "{\"a\": 1}")
        XCTAssertEqual(loaded.fileHash, "hash")
    }
}
