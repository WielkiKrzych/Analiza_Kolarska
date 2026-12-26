import Foundation

struct HistoryBackupInfo {
    var path: URL
    var sizeBytes: Int
    var fileCount: Int
    var createdAt: Date
    var included: [String]
    var skipped: [String]

    var sizeMB: Double {
        Double(sizeBytes) / (1024.0 * 1024.0)
    }
}

/// Port of `modules/backup.py` — packs the local data directories into a
/// timestamped ZIP copy without touching source code or existing backups.
enum HistoryBackup {
    static let dataTargets: [String] = [
        "reports",
        "data",
        "training_notes",
        "methodology",
        "cycling_brain_weights.npz",
        "brain_evolution_history.json",
    ]

    static let junkNames: Set<String> = [".DS_Store", "Thumbs.db"]

    private static func resolved(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    private static func isInside(_ file: URL, directory: URL) -> Bool {
        let dirPath = resolved(directory).path
        let filePath = resolved(file).path
        if filePath == dirPath { return true }
        let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"
        return filePath.hasPrefix(prefix)
    }

    /// Like Python `_iter_files`, dotfiles other than known junk are included;
    /// explicit recursive walk (`.skipsHiddenFiles` would drop `.env`).
    private static func collectFilesIncludingHidden(under root: URL) -> [URL] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else { return [] }
        if !isDir.boolValue {
            return junkNames.contains(root.lastPathComponent) ? [] : [root]
        }
        var files: [URL] = []
        func walk(_ dir: URL) {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            ) else { return }
            for entry in entries.sorted(by: { $0.path < $1.path }) {
                if junkNames.contains(entry.lastPathComponent) { continue }
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey])
                if values?.isDirectory == true {
                    walk(entry)
                } else {
                    files.append(entry)
                }
            }
        }
        walk(root)
        return files
    }

    private static func relativePath(of file: URL, under root: URL) -> String? {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath == rootPath { return file.lastPathComponent }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard filePath.hasPrefix(prefix) else { return nil }
        return String(filePath.dropFirst(prefix.count))
    }

    static func createBackup(
        destDir: URL? = nil,
        includeEnv: Bool = false,
        baseDir: URL? = nil,
        targets: [String]? = nil
    ) throws -> HistoryBackupInfo {
        let root = (baseDir ?? HistoryPaths.baseDir).standardizedFileURL
        let dest = (destDir ?? root.appendingPathComponent("backups", isDirectory: true)).standardizedFileURL
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

        let now = Date()
        let stamp = HistoryDates.formatLocal(now, "yyyyMMdd_HHmmss")
        var zipName = "analiza_kolarska_backup_\(stamp).zip"
        var suffix = 2
        while FileManager.default.fileExists(atPath: dest.appendingPathComponent(zipName).path) {
            zipName = "analiza_kolarska_backup_\(stamp)_\(suffix).zip"
            suffix += 1
        }
        let zipURL = dest.appendingPathComponent(zipName)

        var targetNames = targets ?? dataTargets
        if includeEnv { targetNames.append(".env") }

        var entries: [HistoryZipEntry] = []
        var included: [String] = []
        var skipped: [String] = []
        var fileCount = 0

        for name in targetNames {
            let source = root.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: source.path) {
                skipped.append(name)
                continue
            }
            var wroteAny = false
            for file in collectFilesIncludingHidden(under: source) {
                if isInside(file, directory: dest) { continue }
                guard let relative = relativePath(of: file, under: root) else { continue }
                do {
                    let data = try Data(contentsOf: file)
                    entries.append(HistoryZipEntry(name: relative, data: data))
                    fileCount += 1
                    wroteAny = true
                } catch {
                    continue
                }
            }
            if wroteAny {
                included.append(name)
            } else {
                skipped.append(name)
            }
        }

        let archive = try HistoryZIP.write(entries: entries)
        try archive.write(to: zipURL, options: .atomic)
        return HistoryBackupInfo(
            path: zipURL,
            sizeBytes: archive.count,
            fileCount: fileCount,
            createdAt: now,
            included: included,
            skipped: skipped
        )
    }

    static func listBackups(destDir: URL? = nil) -> [URL] {
        let dest = destDir ?? HistoryPaths.backupsDir
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dest, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: []
        ) else { return [] }
        let filtered = contents.filter { url in
            let name = url.lastPathComponent
            guard name.hasPrefix("analiza_kolarska_backup_"), name.hasSuffix(".zip") else { return false }
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            return isFile
        }
        return filtered.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            if lDate == rDate { return lhs.lastPathComponent > rhs.lastPathComponent }
            return lDate > rDate
        }
    }

    static func pruneBackups(keep: Int = 10, destDir: URL? = nil) -> [URL] {
        let keepCount = max(keep, 0)
        let backups = listBackups(destDir: destDir)
        guard backups.count > keepCount else { return [] }
        var removed: [URL] = []
        for old in backups[keepCount...] {
            do {
                try FileManager.default.removeItem(at: old)
                removed.append(old)
            } catch {
                continue
            }
        }
        return removed
    }

    static func latestBackup(destDir: URL? = nil) -> URL? {
        listBackups(destDir: destDir).first
    }
}
