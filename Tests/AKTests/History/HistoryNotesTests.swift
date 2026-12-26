import XCTest
@testable import AK

final class HistoryNotesTests: XCTestCase {
    func testAddLoadDeleteNotesRoundTrip() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let notes = HistoryTrainingNotes(notesDir: dir)
        let added = notes.addNote("RampTest 27.02.2026.csv", timeMinute: 12.5, metric: "smo2", text: "Zażółć gęślą jaźń")
        XCTAssertEqual(added["metric"] as? String, "smo2")
        XCTAssertEqual(added["text"] as? String, "Zażółć gęślą jaźń")
        XCTAssertEqual(added["time_minute"] as? Double, 12.5)

        let loaded = notes.loadNotes("RampTest 27.02.2026.csv")
        XCTAssertEqual(loaded["training_file"] as? String, "RampTest 27.02.2026.csv")
        let list = notes.notesList("RampTest 27.02.2026.csv")
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0]["metric"] as? String, "smo2")

        let timestamp = try XCTUnwrap(list[0]["timestamp"] as? String)
        let regex = try NSRegularExpression(pattern: "^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$")
        let range = NSRange(location: 0, length: (timestamp as NSString).length)
        XCTAssertNotNil(regex.firstMatch(in: timestamp, options: [], range: range))

        XCTAssertTrue(notes.deleteNote("RampTest 27.02.2026.csv", noteIndex: 0))
        XCTAssertTrue(notes.notesList("RampTest 27.02.2026.csv").isEmpty)
        XCTAssertFalse(notes.deleteNote("RampTest 27.02.2026.csv", noteIndex: 0))
    }

    func testNotesFileSanitizesTraversal() {
        let dir = HistoryTestSupport.tempDirectory()
        let notes = HistoryTrainingNotes(notesDir: dir)
        let file = notes.getNotesFile("../../etc/evil.csv")
        XCTAssertEqual(file.lastPathComponent, "evil_notes.json")
        XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL.path, dir.standardizedFileURL.path)

        let weird = notes.getNotesFile("a..b\\c.csv")
        XCTAssertEqual(weird.lastPathComponent, "a_b_c_notes.json")
    }

    func testReadsPythonFormattedNotesJSON() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let notes = HistoryTrainingNotes(notesDir: dir)
        let file = notes.getNotesFile("ride.csv")
        let pythonJSON = """
        {
          "training_file": "ride.csv",
          "notes": [
            {
              "time_minute": 5.5,
              "metric": "ventilation",
              "text": "Wdycham",
              "timestamp": "2026-01-02 03:04:05"
            }
          ]
        }
        """
        try Data(pythonJSON.utf8).write(to: file)
        let loaded = notes.loadNotes("ride.csv")
        XCTAssertEqual(notes.notesList("ride.csv").count, 1)
        XCTAssertEqual(loaded["training_file"] as? String, "ride.csv")
        XCTAssertEqual(notes.getNotesForMetric("ride.csv", metric: "ventilation").count, 1)
        XCTAssertTrue(notes.getNotesForMetric("ride.csv", metric: "smo2").isEmpty)
    }

    func testCorruptJSONFallsBackToEmptyStructure() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let notes = HistoryTrainingNotes(notesDir: dir)
        let file = notes.getNotesFile("broken.csv")
        try Data("{not json".utf8).write(to: file)
        let loaded = notes.loadNotes("broken.csv")
        XCTAssertEqual(loaded["training_file"] as? String, "broken.csv")
        XCTAssertTrue(notes.notesList("broken.csv").isEmpty)
    }

    func testSaveNotesReturnsTrueAndCreatesDirectory() {
        let dir = HistoryTestSupport.tempDirectory().appendingPathComponent("nested/notes", isDirectory: true)
        let notes = HistoryTrainingNotes(notesDir: dir)
        let saved = notes.saveNotes("x.csv", notesData: ["training_file": "x.csv", "notes": [Any]()])
        XCTAssertTrue(saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.getNotesFile("x.csv").path))
    }
}
