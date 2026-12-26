import Foundation

/// Port of `modules/notes.py:TrainingNotes` (JSON files in `training_notes/`).
final class HistoryTrainingNotes {
    let notesDir: URL

    init(notesDir: URL? = nil) {
        // Directory is created lazily on first save so read-only views/tests
        // never touch the user's Application Support tree.
        self.notesDir = notesDir ?? HistoryPaths.notesDir
    }

    func getNotesFile(_ trainingFile: String) -> URL {
        let stem = URL(fileURLWithPath: trainingFile).deletingPathExtension().lastPathComponent
        let safeStem = stem
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
        return notesDir.appendingPathComponent("\(safeStem)_notes.json")
    }

    func loadNotes(_ trainingFile: String) -> [String: Any] {
        let file = getNotesFile(trainingFile)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return ["training_file": trainingFile, "notes": [[String: Any]]()]
        }
        do {
            let data = try Data(contentsOf: file)
            let object = try JSONSerialization.jsonObject(with: data, options: [])
            if let dict = object as? [String: Any], let notes = dict["notes"] as? [Any] {
                var normalized = dict
                normalized["notes"] = notes
                if normalized["training_file"] == nil {
                    normalized["training_file"] = trainingFile
                }
                return normalized
            }
        } catch {
            // Python logs a warning and returns the empty structure.
        }
        return ["training_file": trainingFile, "notes": [[String: Any]]()]
    }

    @discardableResult
    func saveNotes(_ trainingFile: String, notesData: [String: Any]) -> Bool {
        let file = getNotesFile(trainingFile)
        do {
            try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: notesData, options: [.prettyPrinted])
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func addNote(_ trainingFile: String, timeMinute: Double, metric: String, text: String) -> [String: Any] {
        var notesData = loadNotes(trainingFile)
        var notes = (notesData["notes"] as? [Any]) ?? []
        let timestamp = HistoryDates.formatToday("yyyy-MM-dd HH:mm:ss")
        let note: [String: Any] = [
            "time_minute": timeMinute,
            "metric": metric,
            "text": text,
            "timestamp": timestamp,
        ]
        notes.append(note)
        notesData["notes"] = notes
        notesData["training_file"] = notesData["training_file"] ?? trainingFile
        saveNotes(trainingFile, notesData: notesData)
        return note
    }

    func notesList(_ trainingFile: String) -> [[String: Any]] {
        let notesData = loadNotes(trainingFile)
        if let notes = notesData["notes"] as? [[String: Any]] {
            return notes
        }
        if let raw = notesData["notes"] as? [Any] {
            return raw.compactMap { $0 as? [String: Any] }
        }
        return []
    }

    func getNotesForMetric(_ trainingFile: String, metric: String) -> [[String: Any]] {
        let notes = notesList(trainingFile)
        return notes.filter { ($0["metric"] as? String) == metric }
    }

    @discardableResult
    func deleteNote(_ trainingFile: String, noteIndex: Int) -> Bool {
        var notesData = loadNotes(trainingFile)
        var notes = (notesData["notes"] as? [Any]) ?? []
        guard noteIndex >= 0, noteIndex < notes.count else { return false }
        notes.remove(at: noteIndex)
        notesData["notes"] = notes
        saveNotes(trainingFile, notesData: notesData)
        return true
    }
}
