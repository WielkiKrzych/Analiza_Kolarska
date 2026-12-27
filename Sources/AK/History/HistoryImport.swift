import Foundation

struct HistoryAvailableFile {
    var name: String
    var size: Int64
    var date: String
    var path: String
}

/// Port of `modules/history_import.py` — batch import of CSV files into the
/// SQLite history database.
enum HistoryImport {
    static func extractDateFromFilename(_ filename: String) -> String? {
        if let groups = firstMatch("(\\d{4})-(\\d{2})-(\\d{2})", filename) {
            return "\(groups[1])-\(groups[2])-\(groups[3])"
        }
        if let groups = firstMatch("(\\d{2})\\.(\\d{2})\\.(\\d{4})", filename) {
            return "\(groups[3])-\(groups[2])-\(groups[1])"
        }
        if let groups = firstMatch("(\\d{4})(\\d{2})(\\d{2})", filename) {
            if let year = Int(groups[1]), year >= 2020 && year <= 2030 {
                return "\(groups[1])-\(groups[2])-\(groups[3])"
            }
        }
        return nil
    }

    private static func firstMatch(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for index in 0..<match.numberOfRanges {
            let r = match.range(at: index)
            if r.location == NSNotFound {
                groups.append("")
            } else {
                groups.append(ns.substring(with: r))
            }
        }
        return groups
    }

    static func importRide(
        _ ride: Ride, filename: String, date: String, cp: Double, store: HistorySessionStore
    ) -> (Bool, String) {
        let raw = HistoryRideAdapter.rawColumns(from: ride)
        let rowCount = raw.values.map(\.count).max() ?? 0
        if raw.isEmpty || rowCount == 0 {
            return (false, "Pusty plik: \(filename)")
        }
        if let validationError = HistoryProcessing.validateRaw(raw) {
            return (false, "Błąd walidacji (\(filename)): \(validationError)")
        }

        let df = HistoryProcessing.processData(raw)
        let metrics = HistoryProcessing.calculateMetrics(df, cp: cp)

        let npVal: Double
        let ifFactor: Double
        let tss: Double
        if df.has("watts") && df.count >= 30 {
            npVal = HistoryProcessing.normalizedPower(df.values("watts"))
            if cp > 0 {
                ifFactor = npVal / cp
                tss = (Double(df.count) * npVal * ifFactor) / (cp * 3600.0) * 100.0
            } else {
                ifFactor = 0.0
                tss = 0.0
            }
        } else {
            npVal = metrics.avgWatts
            ifFactor = 0.0
            tss = 0.0
        }

        let watts = df.values("watts")
        let hr = df.values("heartrate")
        let maxHr = hr.isEmpty ? 0.0 : HistoryMath.nanMax(hr)
        let workKj: Double
        if !watts.isEmpty {
            var sum = 0.0
            for value in watts where !value.isNaN { sum += value }
            workKj = sum / 1000.0
        } else {
            workKj = 0.0
        }
        let mmp5s = df.has("watts") ? HistoryProcessing.maxRollingMean(watts, window: 5) : nil
        let mmp1m = df.has("watts") ? HistoryProcessing.maxRollingMean(watts, window: 60) : nil
        let mmp5m = (df.has("watts") && df.count >= 300)
            ? HistoryProcessing.maxRollingMean(watts, window: 300) : nil
        let mmp20m = (df.has("watts") && df.count >= 1200)
            ? HistoryProcessing.maxRollingMean(watts, window: 1200) : nil

        let record = HistorySessionRecord(
            date: date,
            filename: filename,
            durationSec: df.count,
            tss: tss,
            np: npVal,
            ifFactor: ifFactor,
            avgWatts: metrics.avgWatts,
            avgHr: metrics.avgHr,
            maxHr: maxHr,
            workKj: workKj,
            avgCadence: metrics.avgCadence,
            mmp5s: mmp5s,
            mmp1m: mmp1m,
            mmp5m: mmp5m,
            mmp20m: mmp20m
        )
        do {
            try store.addSession(record)
        } catch {
            return (false, "❌ \(filename): \(error.localizedDescription)")
        }
        return (
            true,
            "✅ \(filename): TSS=\(HistoryMath.formatFixed(tss, 0)), NP=\(HistoryMath.formatFixed(npVal, 0))W"
        )
    }

    static func importSingleFile(
        _ filepath: URL, cp: Double = 280, store: HistorySessionStore? = nil
    ) -> (Bool, String) {
        let filename = filepath.lastPathComponent
        let sessionStore: HistorySessionStore
        if let store {
            sessionStore = store
        } else {
            do {
                sessionStore = try HistorySessionStore()
            } catch {
                return (false, "❌ \(filename): \(error.localizedDescription)")
            }
        }
        do {
            let ride = try RideImporter.load(filepath)
            let raw = HistoryRideAdapter.rawColumns(from: ride)
            let rowCount = raw.values.map(\.count).max() ?? 0
            if raw.isEmpty || rowCount == 0 {
                return (false, "Pusty plik: \(filename)")
            }
            let date: String
            if let extracted = extractDateFromFilename(filename) {
                date = extracted
            } else {
                let attributes = try FileManager.default.attributesOfItem(atPath: filepath.path)
                let modified = (attributes[.modificationDate] as? Date) ?? Date()
                date = HistoryDates.formatLocal(modified, "yyyy-MM-dd")
            }
            return importRide(ride, filename: filename, date: date, cp: cp, store: sessionStore)
        } catch {
            return (false, "❌ \(filename): \(error.localizedDescription)")
        }
    }

    private static func csvFiles(in folder: URL) -> [URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: []
        ) else { return [] }
        let filtered = contents.filter { url in
            let ext = url.pathExtension
            return ext == "csv" || ext == "CSV"
        }
        return Array(Set(filtered)).sorted { $0.path < $1.path }
    }

    static func importTrainingFolder(
        folderPath: URL? = nil,
        cp: Double = 280,
        store explicitStore: HistorySessionStore? = nil,
        progress: ((Int, Int, String) -> Void)? = nil
    ) -> (Int, Int, [String]) {
        let folder = folderPath ?? HistoryPaths.trainingFolderURL
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir) {
            return (0, 0, ["Folder nie istnieje: \(folder.path)"])
        }
        let files = csvFiles(in: folder)
        if files.isEmpty {
            return (0, 0, ["Brak plików CSV w folderze"])
        }
        let store: HistorySessionStore
        if let explicitStore {
            store = explicitStore
        } else {
            do {
                store = try HistorySessionStore()
            } catch {
                return (0, files.count, ["❌ \(error.localizedDescription)"])
            }
        }
        var successCount = 0
        var failCount = 0
        var messages: [String] = []
        for (index, filepath) in files.enumerated() {
            let (success, message) = importSingleFile(filepath, cp: cp, store: store)
            if success {
                successCount += 1
            } else {
                failCount += 1
            }
            messages.append(message)
            progress?(index + 1, files.count, message)
        }
        return (successCount, failCount, messages)
    }

    static func getAvailableFiles(folderPath: URL? = nil) -> [HistoryAvailableFile] {
        let folder = folderPath ?? HistoryPaths.trainingFolderURL
        let files = csvFiles(in: folder)
        var result: [HistoryAvailableFile] = []
        for file in files {
            let date: String
            if let extracted = extractDateFromFilename(file.lastPathComponent) {
                date = extracted
            } else {
                let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
                let modified = (attributes?[.modificationDate] as? Date) ?? Date()
                date = HistoryDates.formatLocal(modified, "yyyy-MM-dd")
            }
            var size: Int64 = 0
            if let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
               let number = attributes[.size] as? NSNumber {
                size = number.int64Value
            }
            result.append(HistoryAvailableFile(
                name: file.lastPathComponent,
                size: size,
                date: date,
                path: file.path
            ))
        }
        return result.sorted { lhs, rhs in
            if lhs.date == rhs.date { return lhs.name < rhs.name }
            return lhs.date > rhs.date
        }
    }
}
