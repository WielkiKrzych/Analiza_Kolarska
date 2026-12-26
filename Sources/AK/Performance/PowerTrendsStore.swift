import Foundation
import Darwin
#if canImport(SQLite3)
import SQLite3
#endif

struct AKPerfTrendSession {
    var date: String
    var mmp5s: Double?
    var mmp1m: Double?
    var mmp5m: Double?
    var mmp20m: Double?
}

enum AKPerfStoreError: Error {
    case sqliteUnavailable
    case databaseNotFound
    case openFailed
    case queryFailed
}

/// Read-only access to the Python session store table (`sessions`) for the Power Trends tab.
/// The History module owns the store; this reader only queries the agreed schema
/// (date, mmp_5s, mmp_1m, mmp_5m, mmp_20m) from the same path the History store
/// writes (`HistoryPaths.dbURL`: `AK_DB_PATH`, or `<AK_BASE_DIR>/data/training_history.db`).
enum AKPerfPowerTrendsStore {

    private static func envString(_ key: String) -> String? {
        guard let raw = key.withCString({ getenv($0) }) else { return nil }
        let value = String(cString: raw)
        return value.isEmpty ? nil : value
    }

    /// Mirrors `HistoryPaths.dbURL` so Power Trends reads the database History writes.
    static func defaultDatabasePath() -> String {
        if let override = envString("AK_DB_PATH") {
            return URL(fileURLWithPath: override).path
        }
        let baseDir: URL
        if let override = envString("AK_BASE_DIR") {
            baseDir = URL(fileURLWithPath: override, isDirectory: true)
        } else if let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first {
            baseDir = appSupport.appendingPathComponent("AnalizaKolarska", isDirectory: true)
        } else {
            baseDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("AnalizaKolarska", isDirectory: true)
        }
        return baseDir
            .appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent("training_history.db")
            .path
    }

    static func candidatePaths() -> [String] {
        return [defaultDatabasePath()]
    }

    static func resolveDatabasePath(explicitPath: String? = nil) -> String? {
        var candidates: [String] = []
        if let explicitPath = explicitPath, !explicitPath.isEmpty {
            candidates.append(explicitPath)
        }
        candidates.append(contentsOf: candidatePaths())
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return path
        }
        return nil
    }

    static func loadSessions(days: Int, explicitPath: String? = nil) throws -> [AKPerfTrendSession] {
        #if canImport(SQLite3)
        guard let path = resolveDatabasePath(explicitPath: explicitPath) else {
            throw AKPerfStoreError.databaseNotFound
        }
        var db: OpaquePointer?
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            if db != nil { sqlite3_close(db) }
            throw AKPerfStoreError.openFailed
        }
        defer { sqlite3_close(db) }
        let safeDays = max(0, days)
        let sql = """
        SELECT date, mmp_5s, mmp_1m, mmp_5m, mmp_20m
        FROM sessions
        WHERE date >= date('now', '-\(safeDays) days')
        ORDER BY date DESC
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            throw AKPerfStoreError.queryFailed
        }
        defer { sqlite3_finalize(stmt) }
        var sessions: [AKPerfTrendSession] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let date = columnString(stmt, 0) ?? ""
            func optionalDouble(_ index: Int32) -> Double? {
                if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
                return sqlite3_column_double(stmt, index)
            }
            sessions.append(AKPerfTrendSession(
                date: date,
                mmp5s: optionalDouble(1),
                mmp1m: optionalDouble(2),
                mmp5m: optionalDouble(3),
                mmp20m: optionalDouble(4)
            ))
        }
        return sessions
        #else
        _ = days
        _ = explicitPath
        throw AKPerfStoreError.sqliteUnavailable
        #endif
    }

    #if canImport(SQLite3)
    private static func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }
    #endif
}
