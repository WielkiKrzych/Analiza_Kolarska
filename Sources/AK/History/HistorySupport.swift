import Foundation
import Darwin

/// Default file-system locations for the History module.
///
/// The Swift app keeps its own copy of the data under Application Support so the
/// Python workspace database/notes/weights are never modified in place. On the
/// first run the tracked model/history files are copied read-only from the
/// repository into that data root (never overwriting existing files). Every
/// path can be overridden with an environment variable (used by tests and by
/// users who want to point the app at a copied data directory).
enum HistoryPaths {
    static let modelFileName = "cycling_brain_weights.npz"
    static let brainHistoryFileName = "brain_evolution_history.json"

    static func envURL(_ key: String) -> URL? {
        guard let raw = key.withCString({ getenv($0) }) else { return nil }
        let value = String(cString: raw)
        guard !value.isEmpty else { return nil }
        return URL(fileURLWithPath: value)
    }

    static var baseDir: URL {
        if let override = envURL("AK_BASE_DIR") { return override }
        let fm = FileManager.default
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return appSupport.appendingPathComponent("AnalizaKolarska", isDirectory: true)
        }
        return URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("AnalizaKolarska", isDirectory: true)
    }

    static var dbURL: URL {
        envURL("AK_DB_PATH") ?? baseDir
            .appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent("training_history.db")
    }

    static var notesDir: URL {
        envURL("AK_NOTES_DIR") ?? baseDir.appendingPathComponent("training_notes", isDirectory: true)
    }

    static var modelURL: URL {
        if let override = envURL("AK_MODEL_FILE") { return override }
        importDefaultsIfNeeded()
        return baseDir.appendingPathComponent(modelFileName)
    }

    static var brainHistoryURL: URL {
        if let override = envURL("AK_HISTORY_FILE") { return override }
        importDefaultsIfNeeded()
        return baseDir.appendingPathComponent(brainHistoryFileName)
    }

    /// First-run seed of the bundled-in-repo (but never bundled-in-app) model
    /// and brain history into the isolated data root. Environment overrides are
    /// explicit destinations and are never touched by the import.
    static func importDefaultsIfNeeded() {
        if envURL("AK_MODEL_FILE") == nil {
            importFromRepoIfNeeded(
                named: modelFileName,
                to: baseDir.appendingPathComponent(modelFileName)
            )
        }
        if envURL("AK_HISTORY_FILE") == nil {
            importFromRepoIfNeeded(
                named: brainHistoryFileName,
                to: baseDir.appendingPathComponent(brainHistoryFileName)
            )
        }
    }

    /// Copy `fileName` from the read-only repository source only when the
    /// destination is absent. Existing destination data is never overwritten.
    /// `AK_REPO_DIR` overrides the repository root; otherwise the repository is
    /// located by walking up from the working directory and executable/bundle
    /// locations. Returns true when a copy was created.
    @discardableResult
    static func importFromRepoIfNeeded(
        named fileName: String,
        to destination: URL,
        repoRoot: URL? = nil
    ) -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else { return false }
        guard let root = repositoryRoot(explicit: repoRoot) else { return false }
        let source = root.appendingPathComponent(fileName)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              source.standardizedFileURL.path != destination.standardizedFileURL.path else {
            return false
        }
        do {
            try fm.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // copyItem refuses to overwrite and only reads the repository file.
            try fm.copyItem(at: source, to: destination)
            return true
        } catch {
            return false
        }
    }

    private static func repositoryRoot(explicit: URL?) -> URL? {
        if let explicit { return explicit }
        if let override = envURL("AK_REPO_DIR") { return override }
        var starts: [URL] = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        ]
        if let executable = Bundle.main.executableURL {
            starts.append(executable.deletingLastPathComponent())
        }
        starts.append(Bundle.main.bundleURL)
        for start in starts {
            var directory = start.standardizedFileURL
            while true {
                if isRepositoryRoot(directory) { return directory }
                let parent = directory.deletingLastPathComponent()
                if parent.path == directory.path { break }
                directory = parent
            }
        }
        return nil
    }

    private static func isRepositoryRoot(_ directory: URL) -> Bool {
        let fm = FileManager.default
        let markers = [
            ".git",
            "Sources/AK/Desktop/DesktopApp.swift",
            modelFileName,
            brainHistoryFileName,
        ]
        return markers.contains {
            fm.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
    }

    static var backupsDir: URL {
        envURL("AK_BACKUPS_DIR") ?? baseDir.appendingPathComponent("backups", isDirectory: true)
    }

    static var intervalsCacheDir: URL {
        envURL("AK_CACHE_DIR") ?? baseDir
            .appendingPathComponent(".cache", isDirectory: true)
            .appendingPathComponent("intervals_icu", isDirectory: true)
    }

    static var trainingFolderURL: URL {
        envURL("AK_TRAINING_FOLDER") ?? baseDir.appendingPathComponent("treningi_csv", isDirectory: true)
    }

    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

/// Date parsing/formatting helpers shared by store, import, trends and API analyses.
enum HistoryDates {
    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static let isoCalendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Parse a calendar day from an ISO-like timestamp (`YYYY-MM-DD...`).
    static func parseDay(_ raw: String?) -> Date? {
        guard let raw = raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return nil }
        let head = String(trimmed.prefix(10))
        let parts = head.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = utcCalendar.date(from: comps) else { return nil }
        let back = utcCalendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        return date
    }

    static func startOfDayUTC(_ date: Date) -> Date {
        let comps = utcCalendar.dateComponents([.year, .month, .day], from: date)
        return utcCalendar.date(from: comps) ?? date
    }

    static func formatDay(_ date: Date) -> String {
        let comps = utcCalendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 0
        let m = comps.month ?? 0
        let d = comps.day ?? 0
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func addDays(_ date: Date, _ days: Int) -> Date? {
        utcCalendar.date(byAdding: .day, value: days, to: date)
    }

    /// ISO-8601 week number (pandas `dt.isocalendar().week`).
    static func isoWeek(_ date: Date) -> Int {
        isoCalendar.component(.weekOfYear, from: date)
    }

    /// End (Sunday) of the calendar week containing `date` — pandas `resample("W")`.
    static func weekEndingSunday(_ date: Date) -> Date {
        let day = startOfDayUTC(date)
        let weekday = utcCalendar.component(.weekday, from: day) // 1 = Sunday
        let delta = (8 - weekday) % 7
        return utcCalendar.date(byAdding: .day, value: delta, to: day) ?? day
    }

    static func monthKey(_ date: Date) -> String {
        let comps = utcCalendar.dateComponents([.year, .month], from: date)
        let y = comps.year ?? 0
        let m = comps.month ?? 0
        return String(format: "%04d-%02d", y, m)
    }

    static func formatter(_ format: String, timeZone: TimeZone = .current) -> DateFormatter {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = timeZone
        df.dateFormat = format
        return df
    }

    static func formatLocal(_ date: Date, _ format: String) -> String {
        formatter(format).string(from: date)
    }

    static func formatToday(_ format: String) -> String {
        formatLocal(Date(), format)
    }
}

/// Numeric helpers mirroring pandas/numpy/Python semantics used in the port.
enum HistoryMath {
    static func nanMean(_ values: [Double]) -> Double {
        var sum = 0.0
        var count = 0
        for value in values where !value.isNaN {
            sum += value
            count += 1
        }
        return count == 0 ? Double.nan : sum / Double(count)
    }

    static func nanMeanOrZero(_ values: [Double]) -> Double {
        let m = nanMean(values)
        return m.isNaN ? 0.0 : m
    }

    static func nanMax(_ values: [Double]) -> Double {
        var result = Double.nan
        for value in values where !value.isNaN {
            if result.isNaN || value > result { result = value }
        }
        return result
    }

    static func nanMin(_ values: [Double]) -> Double {
        var result = Double.nan
        for value in values where !value.isNaN {
            if result.isNaN || value < result { result = value }
        }
        return result
    }

    static func countValid(_ values: [Double]) -> Int {
        var count = 0
        for value in values where !value.isNaN { count += 1 }
        return count
    }

    /// pandas `rolling(window, min_periods:).mean()` (trailing window, skips NaN).
    static func rollingMean(_ values: [Double], window: Int, minPeriods: Int) -> [Double] {
        guard !values.isEmpty, window > 0 else { return [] }
        var result = Array(repeating: Double.nan, count: values.count)
        var sum = 0.0
        var valid = 0
        var queue: [Double] = []
        queue.reserveCapacity(window)
        for index in values.indices {
            let value = values[index]
            if !value.isNaN {
                sum += value
                valid += 1
            }
            queue.append(value)
            if queue.count > window {
                let removed = queue.removeFirst()
                if !removed.isNaN {
                    sum -= removed
                    valid -= 1
                }
            }
            if valid >= minPeriods && valid > 0 {
                result[index] = sum / Double(valid)
            }
        }
        return result
    }

    /// pandas `Series.interpolate(method="linear", limit=limit)`.
    static func linearInterpolateForwardLimited(_ values: [Double], limit: Int) -> [Double] {
        guard !values.isEmpty else { return [] }
        var result = Array(repeating: Double.nan, count: values.count)
        let validIndices = values.indices.filter { !values[$0].isNaN }
        guard !validIndices.isEmpty else { return result }
        for pairIndex in 0..<(validIndices.count - 1) {
            let left = validIndices[pairIndex]
            let right = validIndices[pairIndex + 1]
            result[left] = values[left]
            let gap = right - left - 1
            guard gap > 0 else { continue }
            let fillCount = min(gap, limit)
            if fillCount > 0 {
                let yLeft = values[left]
                let yRight = values[right]
                let span = Double(right - left)
                for step in 1...fillCount {
                    result[left + step] = yLeft + (yRight - yLeft) * (Double(step) / span)
                }
            }
        }
        if let last = validIndices.last {
            result[last] = values[last]
            let trailing = values.count - last - 1
            if trailing > 0 {
                let fillCount = min(trailing, limit)
                if fillCount > 0 {
                    for step in 1...fillCount {
                        result[last + step] = values[last]
                    }
                }
            }
        }
        return result
    }

    static func ffillAll(_ values: [Double]) -> [Double] {
        var result = values
        var last: Double?
        for i in result.indices {
            if result[i].isNaN {
                if let last { result[i] = last }
            } else {
                last = result[i]
            }
        }
        return result
    }

    static func bfillAll(_ values: [Double]) -> [Double] {
        var result = values
        var next: Double?
        for i in result.indices.reversed() {
            if result[i].isNaN {
                if let next { result[i] = next }
            } else {
                next = result[i]
            }
        }
        return result
    }

    static func ffillLimited(_ values: [Double], limit: Int) -> [Double] {
        var result = values
        var last: Double?
        var filled = 0
        for i in result.indices {
            let value = result[i]
            if value.isNaN {
                if let last, filled < limit {
                    result[i] = last
                    filled += 1
                }
            } else {
                last = value
                filled = 0
            }
        }
        return result
    }

    static func bfillLimited(_ values: [Double], limit: Int) -> [Double] {
        var result = values
        var next: Double?
        var filled = 0
        for i in result.indices.reversed() {
            let value = result[i]
            if value.isNaN {
                if let next, filled < limit {
                    result[i] = next
                    filled += 1
                }
            } else {
                next = value
                filled = 0
            }
        }
        return result
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return Double.nan }
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    }

    /// Least-squares line over finite pairs (`np.polyfit(..., 1)` / scipy linregress slope).
    static func linearRegression(_ x: [Double], _ y: [Double]) -> (slope: Double, intercept: Double)? {
        let count = min(x.count, y.count)
        var xs: [Double] = []
        var ys: [Double] = []
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        for i in 0..<count {
            let xv = x[i]
            let yv = y[i]
            if xv.isFinite && yv.isFinite {
                xs.append(xv)
                ys.append(yv)
            }
        }
        if xs.count < 2 { return nil }
        let meanX = xs.reduce(0.0, +) / Double(xs.count)
        let meanY = ys.reduce(0.0, +) / Double(ys.count)
        var sxx = 0.0
        var sxy = 0.0
        for i in 0..<xs.count {
            let dx = xs[i] - meanX
            sxx += dx * dx
            sxy += dx * (ys[i] - meanY)
        }
        if sxx == 0 { return nil }
        let slope = sxy / sxx
        let intercept = meanY - slope * meanX
        if !slope.isFinite || !intercept.isFinite { return nil }
        return (slope, intercept)
    }

    /// Pearson correlation over pairwise-complete finite observations.
    static func pearson(_ x: [Double], _ y: [Double]) -> Double? {
        let count = min(x.count, y.count)
        var xs: [Double] = []
        var ys: [Double] = []
        for i in 0..<count where x[i].isFinite && y[i].isFinite {
            xs.append(x[i])
            ys.append(y[i])
        }
        guard xs.count >= 2 else { return nil }
        let meanX = xs.reduce(0.0, +) / Double(xs.count)
        let meanY = ys.reduce(0.0, +) / Double(ys.count)
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for i in 0..<xs.count {
            let dx = xs[i] - meanX
            let dy = ys[i] - meanY
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }
        let denom = (sxx * syy).squareRoot()
        if denom == 0 || !denom.isFinite { return nil }
        let r = sxy / denom
        if !r.isFinite { return nil }
        return min(1.0, max(-1.0, r))
    }

    /// Python `round(value, digits)` (round-half-to-even on the binary value).
    static func pyRound(_ value: Double, _ digits: Int = 0) -> Double {
        if !value.isFinite { return value }
        let factor = pow(10.0, Double(digits))
        return (value * factor).rounded(.toNearestOrEven) / factor
    }

    static func formatFixed(_ value: Double, _ digits: Int) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value > 0 ? "inf" : "-inf" }
        return String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func formatSigned(_ value: Double, _ digits: Int) -> String {
        let text = formatFixed(value, digits)
        return value >= 0 ? "+" + text : text
    }

    /// numpy `np.nan_to_num` after float32 cast.
    static func sanitizeFloat(_ value: Double) -> Float {
        if value.isNaN { return 0.0 }
        if value.isInfinite {
            return value > 0 ? Float.greatestFiniteMagnitude : -Float.greatestFiniteMagnitude
        }
        let cast = Float(value)
        if cast.isInfinite {
            return value > 0 ? Float.greatestFiniteMagnitude : -Float.greatestFiniteMagnitude
        }
        return cast
    }
}

/// Column-oriented table keyed by the Python reference column names
/// (`watts`, `heartrate`, `watts_smooth`, `time_min`, ...).
struct HistoryTable {
    var columns: [String: [Double]]
    var count: Int

    init(columns: [String: [Double]] = [:], count: Int? = nil) {
        self.columns = columns
        self.count = count ?? (columns.values.map(\.count).max() ?? 0)
    }

    func has(_ key: String) -> Bool {
        columns[key] != nil
    }

    func values(_ key: String) -> [Double] {
        columns[key] ?? []
    }

    func value(_ key: String, at index: Int) -> Double {
        guard let arr = columns[key], index >= 0, index < arr.count else { return Double.nan }
        return arr[index]
    }

    mutating func set(_ key: String, _ values: [Double]) {
        columns[key] = values
    }
}

/// Defensive JSON helpers for Intervals.icu payloads and brain history.
enum HistoryJSON {
    static func double(_ value: Any?) -> Double? {
        guard let value = value else { return nil }
        if value is NSNull { return nil }
        if value is Bool { return nil }
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.lowercased() == "none" || trimmed.lowercased() == "null" {
                return nil
            }
            return Double(trimmed)
        }
        return nil
    }

    static func string(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if value is NSNull { return nil }
        if let s = value as? String { return s }
        if let n = value as? NSNumber {
            if value is Bool { return n.boolValue ? "True" : "False" }
            return n.stringValue
        }
        return nil
    }

    static func idString(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if value is NSNull { return nil }
        if let s = value as? String { return s.isEmpty ? nil : s }
        if let n = value as? NSNumber {
            if value is Bool { return nil }
            let d = n.doubleValue
            if d.rounded() == d { return String(Int64(d)) }
            return n.stringValue
        }
        return nil
    }

    static func dict(_ value: Any?) -> [String: Any] {
        if let d = value as? [String: Any] { return d }
        return [:]
    }

    static func records(_ value: Any?) -> [[String: Any]] {
        guard let value = value else { return [] }
        if let arr = value as? [[String: Any]] { return arr }
        if let arr = value as? [Any] {
            var out: [[String: Any]] = []
            for item in arr {
                if let dict = item as? [String: Any] { out.append(dict) }
            }
            return out
        }
        if let dict = value as? [String: Any] {
            return dict.isEmpty ? [] : [dict]
        }
        return []
    }

    static func isEmptyJSON(_ value: Any?) -> Bool {
        guard let value = value else { return true }
        if value is NSNull { return true }
        if let arr = value as? [Any] { return arr.isEmpty }
        if let dict = value as? [String: Any] { return dict.isEmpty }
        if let s = value as? String { return s.isEmpty }
        return false
    }

    static func number(_ record: [String: Any], _ key: String) -> Double? {
        double(record[key])
    }

    static func text(_ record: [String: Any], _ key: String) -> String {
        string(record[key]) ?? ""
    }
}
