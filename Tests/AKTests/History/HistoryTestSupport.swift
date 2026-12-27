import XCTest
import SQLite3
@testable import AK

enum HistoryTestSupport {
    static func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ak-history-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let legacySchema = """
    CREATE TABLE sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        filename TEXT NOT NULL,
        duration_sec INTEGER DEFAULT 0,
        tss REAL DEFAULT 0,
        np REAL DEFAULT 0,
        if_factor REAL DEFAULT 0,
        avg_watts REAL DEFAULT 0,
        avg_hr REAL DEFAULT 0,
        max_hr REAL DEFAULT 0,
        work_kj REAL DEFAULT 0,
        avg_cadence REAL DEFAULT 0,
        mmp_5s REAL,
        mmp_1m REAL,
        mmp_5m REAL,
        mmp_20m REAL,
        avg_rmssd REAL,
        alerts_count INTEGER DEFAULT 0,
        extra_metrics TEXT DEFAULT '{}',
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        UNIQUE(date, filename)
    )
    """

    static func makeLegacyDB(_ url: URL, rows: [(date: String, filename: String, avgWatts: Double)]) throws {
        let conn = try HistorySQLiteConnection(path: url.path)
        try conn.exec(legacySchema)
        for row in rows {
            let stmt = try conn.prepare(
                "INSERT INTO sessions (date, filename, avg_watts) VALUES (?, ?, ?)"
            )
            stmt.bind(1, row.date)
            stmt.bind(2, row.filename)
            stmt.bind(3, row.avgWatts)
            stmt.step()
        }
    }

    static func countRows(_ url: URL, sql: String) throws -> Int {
        let conn = try HistorySQLiteConnection(path: url.path)
        let stmt = try conn.prepare(sql)
        if stmt.step() == SQLITE_ROW {
            return stmt.int(0)
        }
        return -1
    }
}
