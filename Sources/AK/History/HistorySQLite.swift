import Foundation
import SQLite3

private let historySQLiteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum HistoryStoreError: Error, LocalizedError {
    case sqlite(String)

    var errorDescription: String? {
        switch self {
        case .sqlite(let message): return message
        }
    }
}

final class HistorySQLiteConnection {
    private var db: OpaquePointer?

    init(path: String) throws {
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) != SQLITE_OK {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let db { sqlite3_close(db) }
            throw HistoryStoreError.sqlite(message)
        }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    func exec(_ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorPointer) != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? "exec failed"
            if let errorPointer { sqlite3_free(errorPointer) }
            throw HistoryStoreError.sqlite(message)
        }
    }

    func prepare(_ sql: String) throws -> HistorySQLiteStatement {
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "prepare failed"
            throw HistoryStoreError.sqlite(message)
        }
        guard let statement else {
            throw HistoryStoreError.sqlite("empty statement")
        }
        return HistorySQLiteStatement(statement: statement)
    }

    var lastInsertRowID: Int64 {
        sqlite3_last_insert_rowid(db)
    }

    var changes: Int32 {
        sqlite3_changes(db)
    }
}

final class HistorySQLiteStatement {
    private let statement: OpaquePointer

    init(statement: OpaquePointer) {
        self.statement = statement
    }

    deinit {
        sqlite3_finalize(statement)
    }

    func bind(_ index: Int32, _ value: String) {
        sqlite3_bind_text(statement, index, value, -1, historySQLiteTransient)
    }

    func bind(_ index: Int32, _ value: Double) {
        sqlite3_bind_double(statement, index, value)
    }

    func bind(_ index: Int32, _ value: Int) {
        sqlite3_bind_int64(statement, index, Int64(value))
    }

    func bind(_ index: Int32, _ value: Int64) {
        sqlite3_bind_int64(statement, index, value)
    }

    func bindNull(_ index: Int32) {
        sqlite3_bind_null(statement, index)
    }

    func bindOptional(_ index: Int32, _ value: Double?) {
        if let value, !value.isNaN {
            bind(index, value)
        } else {
            bindNull(index)
        }
    }

    @discardableResult
    func step() -> Int32 {
        sqlite3_step(statement)
    }

    func isNull(_ column: Int32) -> Bool {
        sqlite3_column_type(statement, column) == SQLITE_NULL
    }

    func text(_ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: pointer)
    }

    func double(_ column: Int32) -> Double {
        sqlite3_column_double(statement, column)
    }

    func int64(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement, column)
    }

    func int(_ column: Int32) -> Int {
        Int(sqlite3_column_int64(statement, column))
    }
}

/// Port of `modules/db/session_store.py`.
///
/// Schema, migrations (file_hash addition, legacy UNIQUE(date, filename) table
/// rebuild, interrupted-migration resume), upsert identity by content hash and
/// extra_metrics merge are kept byte-compatible with the Python SQLite database.
struct HistorySessionRecord {
    var id: Int64?
    var date: String
    var filename: String
    var durationSec: Int
    var tss: Double
    var np: Double
    var ifFactor: Double
    var avgWatts: Double
    var avgHr: Double
    var maxHr: Double
    var workKj: Double
    var avgCadence: Double
    var mmp5s: Double?
    var mmp1m: Double?
    var mmp5m: Double?
    var mmp20m: Double?
    var avgRmssd: Double?
    var alertsCount: Int
    var extraMetrics: String
    var fileHash: String

    init(
        id: Int64? = nil,
        date: String = "",
        filename: String = "",
        durationSec: Int = 0,
        tss: Double = 0.0,
        np: Double = 0.0,
        ifFactor: Double = 0.0,
        avgWatts: Double = 0.0,
        avgHr: Double = 0.0,
        maxHr: Double = 0.0,
        workKj: Double = 0.0,
        avgCadence: Double = 0.0,
        mmp5s: Double? = nil,
        mmp1m: Double? = nil,
        mmp5m: Double? = nil,
        mmp20m: Double? = nil,
        avgRmssd: Double? = nil,
        alertsCount: Int = 0,
        extraMetrics: String = "{}",
        fileHash: String = ""
    ) {
        self.id = id
        self.date = date
        self.filename = filename
        self.durationSec = durationSec
        self.tss = tss
        self.np = np
        self.ifFactor = ifFactor
        self.avgWatts = avgWatts
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.workKj = workKj
        self.avgCadence = avgCadence
        self.mmp5s = mmp5s
        self.mmp1m = mmp1m
        self.mmp5m = mmp5m
        self.mmp20m = mmp20m
        self.avgRmssd = avgRmssd
        self.alertsCount = alertsCount
        self.extraMetrics = extraMetrics
        self.fileHash = fileHash
    }
}

final class HistorySessionStore {
    static let metricColumns: [String] = [
        "duration_sec", "tss", "np", "if_factor", "avg_watts", "avg_hr", "max_hr",
        "work_kj", "avg_cadence", "mmp_5s", "mmp_1m", "mmp_5m", "mmp_20m",
        "avg_rmssd", "alerts_count", "extra_metrics",
    ]

    static let sessionColumns: [String] = [
        "id", "date", "filename",
    ] + metricColumns + ["created_at", "file_hash"]

    static let updateMetricsSQL = metricColumns.map { "\($0) = ?" }.joined(separator: ", ")
    static let insertColumnsSQL = (["date", "filename"] + metricColumns + ["file_hash"]).joined(separator: ", ")
    static let insertPlaceholdersSQL = Array(repeating: "?", count: metricColumns.count + 3).joined(separator: ", ")

    let dbPath: URL

    init(dbPath: URL? = nil) throws {
        let url = dbPath ?? HistoryPaths.dbURL
        self.dbPath = url
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try initializeSchema()
    }

    private func open() throws -> HistorySQLiteConnection {
        try HistorySQLiteConnection(path: dbPath.path)
    }

    private func tableExists(_ conn: HistorySQLiteConnection, _ name: String) throws -> Bool {
        let stmt = try conn.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?")
        stmt.bind(1, name)
        return stmt.step() == SQLITE_ROW
    }

    private func tableColumns(_ conn: HistorySQLiteConnection, _ table: String) throws -> [String] {
        let stmt = try conn.prepare("PRAGMA table_info(\(table))")
        var columns: [String] = []
        while stmt.step() == SQLITE_ROW {
            if let name = stmt.text(1) { columns.append(name) }
        }
        return columns
    }

    private func initializeSchema() throws {
        let conn = try open()
        try conn.exec("BEGIN IMMEDIATE")
        do {
            try resumeInterruptedMigration(conn)
            try HistorySessionStore.createTable(conn)

            let columns = try tableColumns(conn, "sessions")
            if !columns.contains("file_hash") {
                try conn.exec("ALTER TABLE sessions ADD COLUMN file_hash TEXT DEFAULT ''")
            }
            if try HistorySessionStore.hasUniqueDateFilename(conn) {
                try HistorySessionStore.dropUniqueDateFilename(conn)
            }
            try HistorySessionStore.createIndexes(conn)
            try conn.exec("COMMIT")
        } catch {
            _ = try? conn.exec("ROLLBACK")
            throw error
        }
    }

    private func resumeInterruptedMigration(_ conn: HistorySQLiteConnection) throws {
        if (try tableExists(conn, "sessions_legacy")) == false { return }
        try HistorySessionStore.createTable(conn)
        let legacyColumns = Set(try tableColumns(conn, "sessions_legacy"))
        let destColumns = HistorySessionStore.sessionColumns.filter {
            legacyColumns.contains($0) || $0 == "file_hash"
        }
        func selectExpr(_ column: String) -> String {
            if legacyColumns.contains(column) {
                return column == "file_hash" ? "COALESCE(file_hash, '')" : column
            }
            return column == "file_hash" ? "''" : "NULL"
        }
        let sql = "INSERT OR IGNORE INTO sessions (\(destColumns.joined(separator: ", "))) "
            + "SELECT \(destColumns.map(selectExpr).joined(separator: ", ")) FROM sessions_legacy"
        try conn.exec(sql)
        try conn.exec("DROP TABLE sessions_legacy")
    }

    static func createTable(_ conn: HistorySQLiteConnection) throws {
        try conn.exec("""
            CREATE TABLE IF NOT EXISTS sessions (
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
                file_hash TEXT DEFAULT ''
            )
            """)
    }

    static func hasUniqueDateFilename(_ conn: HistorySQLiteConnection) throws -> Bool {
        let stmt = try conn.prepare("PRAGMA index_list(sessions)")
        var uniqueIndexes: [String] = []
        while stmt.step() == SQLITE_ROW {
            if stmt.int(2) == 0 { continue }
            if let name = stmt.text(1) { uniqueIndexes.append(name) }
        }
        for name in uniqueIndexes {
            let info = try conn.prepare("PRAGMA index_info(\"\(name)\")")
            var cols: [String] = []
            while info.step() == SQLITE_ROW {
                if let colName = info.text(2) { cols.append(colName) }
            }
            if cols == ["date", "filename"] { return true }
        }
        return false
    }

    static func dropUniqueDateFilename(_ conn: HistorySQLiteConnection) throws {
        let oldColumns = try tableInfoColumns(conn, "sessions")
        let copyColumns = oldColumns.filter { $0 != "created_at" }
        let selectColumns = copyColumns.map { column -> String in
            column == "file_hash" ? "COALESCE(\(column), '')" : column
        }
        try conn.exec("ALTER TABLE sessions RENAME TO sessions_legacy")
        try createTable(conn)
        let dest = copyColumns + ["created_at"]
        let sql = "INSERT INTO sessions (\(dest.joined(separator: ", "))) "
            + "SELECT \(selectColumns.joined(separator: ", ")), created_at FROM sessions_legacy"
        try conn.exec(sql)
        try conn.exec("DROP TABLE sessions_legacy")
    }

    private static func tableInfoColumns(
        _ conn: HistorySQLiteConnection, _ table: String
    ) throws -> [String] {
        let stmt = try conn.prepare("PRAGMA table_info(\(table))")
        var columns: [String] = []
        while stmt.step() == SQLITE_ROW {
            if let name = stmt.text(1) { columns.append(name) }
        }
        return columns
    }

    static func createIndexes(_ conn: HistorySQLiteConnection) throws {
        try conn.exec("""
            CREATE INDEX IF NOT EXISTS idx_sessions_date
            ON sessions(date DESC)
            """)
        try conn.exec("""
            CREATE INDEX IF NOT EXISTS idx_sessions_date_filename
            ON sessions(date, filename)
            """)
        try conn.exec("""
            CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_date_file_hash
            ON sessions(date, file_hash) WHERE file_hash != ''
            """)
    }

    static func mergeExtraMetrics(oldJSON: String?, newJSON: String?) -> String {
        func load(_ raw: String?) -> [String: Any] {
            guard let raw, let data = raw.data(using: .utf8) else { return [:] }
            guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
                  let dict = object as? [String: Any] else { return [:] }
            return dict
        }
        var merged = load(oldJSON)
        for (key, value) in load(newJSON) {
            merged[key] = value
        }
        guard let data = try? JSONSerialization.data(withJSONObject: merged, options: []),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private func findRow(
        _ conn: HistorySQLiteConnection, where clause: String, params: [String]
    ) throws -> (Int64, String?)? {
        let sql = "SELECT id, extra_metrics FROM sessions WHERE \(clause) ORDER BY id DESC LIMIT 1"
        let stmt = try conn.prepare(sql)
        for (index, param) in params.enumerated() {
            stmt.bind(Int32(index + 1), param)
        }
        if stmt.step() != SQLITE_ROW { return nil }
        let id = stmt.int64(0)
        let extra = stmt.isNull(1) ? nil : stmt.text(1)
        return (id, extra)
    }

    private func bindMetrics(
        _ stmt: HistorySQLiteStatement, startingAt start: Int32,
        record: HistorySessionRecord, extraOverride: String?
    ) -> Int32 {
        var index = start
        func bindDoubleValue(_ value: Double) {
            stmt.bind(index, value)
            index += 1
        }
        func bindIntValue(_ value: Int) {
            stmt.bind(index, value)
            index += 1
        }
        bindIntValue(record.durationSec)
        bindDoubleValue(record.tss)
        bindDoubleValue(record.np)
        bindDoubleValue(record.ifFactor)
        bindDoubleValue(record.avgWatts)
        bindDoubleValue(record.avgHr)
        bindDoubleValue(record.maxHr)
        bindDoubleValue(record.workKj)
        bindDoubleValue(record.avgCadence)
        stmt.bindOptional(index, record.mmp5s); index += 1
        stmt.bindOptional(index, record.mmp1m); index += 1
        stmt.bindOptional(index, record.mmp5m); index += 1
        stmt.bindOptional(index, record.mmp20m); index += 1
        stmt.bindOptional(index, record.avgRmssd); index += 1
        bindIntValue(record.alertsCount)
        stmt.bind(index, extraOverride ?? record.extraMetrics)
        index += 1
        return index
    }

    /// Add or update a session record. Returns the row id.
    @discardableResult
    func addSession(_ record: HistorySessionRecord) throws -> Int64 {
        let conn = try open()
        try conn.exec("BEGIN IMMEDIATE")
        do {
            var sessionID: Int64?
            var oldExtra: String?

            if !record.fileHash.isEmpty {
                if let found = try findRow(conn, where: "file_hash = ?", params: [record.fileHash]) {
                    sessionID = found.0
                    oldExtra = found.1
                    if let sessionID {
                        let merged = HistorySessionStore.mergeExtraMetrics(oldJSON: oldExtra, newJSON: record.extraMetrics)
                        let sql = "UPDATE sessions SET filename = ?, \(HistorySessionStore.updateMetricsSQL) WHERE id = ?"
                        let stmt = try conn.prepare(sql)
                        stmt.bind(1, record.filename)
                        let next = bindMetrics(stmt, startingAt: 2, record: record, extraOverride: merged)
                        stmt.bind(next, sessionID)
                        stmt.step()
                    }
                } else if let found = try findRow(
                    conn, where: "date = ? AND filename = ? AND COALESCE(file_hash, '') = ''",
                    params: [record.date, record.filename]
                ) {
                    sessionID = found.0
                    oldExtra = found.1
                    if let sessionID {
                        let merged = HistorySessionStore.mergeExtraMetrics(oldJSON: oldExtra, newJSON: record.extraMetrics)
                        let sql = "UPDATE sessions SET file_hash = ?, \(HistorySessionStore.updateMetricsSQL) WHERE id = ?"
                        let stmt = try conn.prepare(sql)
                        stmt.bind(1, record.fileHash)
                        let next = bindMetrics(stmt, startingAt: 2, record: record, extraOverride: merged)
                        stmt.bind(next, sessionID)
                        stmt.step()
                    }
                }
            } else if let found = try findRow(
                conn, where: "date = ? AND filename = ? AND COALESCE(file_hash, '') = ''",
                params: [record.date, record.filename]
            ) {
                sessionID = found.0
                oldExtra = found.1
                if let sessionID {
                    let merged = HistorySessionStore.mergeExtraMetrics(oldJSON: oldExtra, newJSON: record.extraMetrics)
                    let sql = "UPDATE sessions SET \(HistorySessionStore.updateMetricsSQL) WHERE id = ?"
                    let stmt = try conn.prepare(sql)
                    let next = bindMetrics(stmt, startingAt: 1, record: record, extraOverride: merged)
                    stmt.bind(next, sessionID)
                    stmt.step()
                }
            }

            if sessionID == nil {
                let sql = "INSERT INTO sessions (\(HistorySessionStore.insertColumnsSQL)) VALUES (\(HistorySessionStore.insertPlaceholdersSQL))"
                let stmt = try conn.prepare(sql)
                stmt.bind(1, record.date)
                stmt.bind(2, record.filename)
                _ = bindMetrics(stmt, startingAt: 3, record: record, extraOverride: nil)
                stmt.bind(19, record.fileHash)
                stmt.step()
                sessionID = conn.lastInsertRowID
            }
            try conn.exec("COMMIT")
            return sessionID ?? 0
        } catch {
            _ = try? conn.exec("ROLLBACK")
            throw error
        }
    }

    func getSessions(days: Int = 90) throws -> [HistorySessionRecord] {
        let conn = try open()
        let sql = """
            SELECT id, date, filename, duration_sec, tss, np, if_factor,
                   avg_watts, avg_hr, max_hr, work_kj, avg_cadence,
                   mmp_5s, mmp_1m, mmp_5m, mmp_20m, avg_rmssd,
                   alerts_count, extra_metrics, file_hash
            FROM sessions
            WHERE date >= date('now', ?)
            ORDER BY date DESC
            """
        let stmt = try conn.prepare(sql)
        stmt.bind(1, "-\(days) days")
        var records: [HistorySessionRecord] = []
        while stmt.step() == SQLITE_ROW {
            func optDouble(_ index: Int32) -> Double? {
                stmt.isNull(index) ? nil : stmt.double(index)
            }
            let record = HistorySessionRecord(
                id: stmt.int64(0),
                date: stmt.text(1) ?? "",
                filename: stmt.text(2) ?? "",
                durationSec: stmt.isNull(3) ? 0 : stmt.int(3),
                tss: stmt.isNull(4) ? 0.0 : stmt.double(4),
                np: stmt.isNull(5) ? 0.0 : stmt.double(5),
                ifFactor: stmt.isNull(6) ? 0.0 : stmt.double(6),
                avgWatts: stmt.isNull(7) ? 0.0 : stmt.double(7),
                avgHr: stmt.isNull(8) ? 0.0 : stmt.double(8),
                maxHr: stmt.isNull(9) ? 0.0 : stmt.double(9),
                workKj: stmt.isNull(10) ? 0.0 : stmt.double(10),
                avgCadence: stmt.isNull(11) ? 0.0 : stmt.double(11),
                mmp5s: optDouble(12),
                mmp1m: optDouble(13),
                mmp5m: optDouble(14),
                mmp20m: optDouble(15),
                avgRmssd: optDouble(16),
                alertsCount: stmt.isNull(17) ? 0 : stmt.int(17),
                extraMetrics: stmt.isNull(18) ? "{}" : (stmt.text(18) ?? "{}"),
                fileHash: stmt.isNull(19) ? "" : (stmt.text(19) ?? "")
            )
            records.append(record)
        }
        return records
    }

    func getAllTSS(days: Int = 90) throws -> [(date: String, tss: Double)] {
        let conn = try open()
        let sql = """
            SELECT date, SUM(tss) as daily_tss
            FROM sessions
            WHERE date >= date('now', ?)
            GROUP BY date
            ORDER BY date ASC
            """
        let stmt = try conn.prepare(sql)
        stmt.bind(1, "-\(days) days")
        var rows: [(date: String, tss: Double)] = []
        while stmt.step() == SQLITE_ROW {
            rows.append((stmt.text(0) ?? "", stmt.isNull(1) ? 0.0 : stmt.double(1)))
        }
        return rows
    }

    func getSessionCount() throws -> Int {
        let conn = try open()
        let stmt = try conn.prepare("SELECT COUNT(*) FROM sessions")
        if stmt.step() == SQLITE_ROW {
            return stmt.int(0)
        }
        return 0
    }

    @discardableResult
    func deleteSession(id: Int64) throws -> Bool {
        let conn = try open()
        let stmt = try conn.prepare("DELETE FROM sessions WHERE id = ?")
        stmt.bind(1, id)
        let stepResult = stmt.step()
        let changed = conn.changes > 0
        if stepResult == SQLITE_DONE || stepResult == SQLITE_ROW {
            return changed
        }
        throw HistoryStoreError.sqlite("delete failed")
    }
}
