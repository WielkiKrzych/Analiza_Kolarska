import XCTest
import Darwin
@testable import AK

final class HistoryPathsImportTests: XCTestCase {
    private func currentEnv(_ key: String) -> String? {
        key.withCString { name in
            guard let raw = getenv(name) else { return nil }
            return String(cString: raw)
        }
    }

    private func setEnv(_ key: String, _ value: String?) {
        if let value {
            key.withCString { name in
                value.withCString { val in _ = setenv(name, val, 1) }
            }
        } else {
            key.withCString { name in _ = unsetenv(name) }
        }
    }

    private func withEnvironment(_ values: [String: String?], _ body: () throws -> Void) rethrows {
        let saved = values.keys.map { ($0, currentEnv($0)) }
        defer {
            for (key, value) in saved { setEnv(key, value) }
        }
        for (key, value) in values { setEnv(key, value) }
        try body()
    }

    private func makeRepo(_ root: URL, modelBytes: Data, historyBytes: Data) throws -> (URL, URL) {
        let repo = root.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let model = repo.appendingPathComponent(HistoryPaths.modelFileName)
        let history = repo.appendingPathComponent(HistoryPaths.brainHistoryFileName)
        try modelBytes.write(to: model)
        try historyBytes.write(to: history)
        return (model, history)
    }

    func testImportCopiesReadOnlySourceOnceAndNeverOverwrites() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let sourceData = Data("model-from-repo".utf8)
        let changedData = Data("changed-in-repo".utf8)
        let (modelSource, _) = try makeRepo(
            dir, modelBytes: sourceData, historyBytes: Data("history-from-repo".utf8)
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o444], ofItemAtPath: modelSource.path
        )
        let destination = dir
            .appendingPathComponent("base", isDirectory: true)
            .appendingPathComponent(HistoryPaths.modelFileName)

        XCTAssertTrue(HistoryPaths.importFromRepoIfNeeded(
            named: HistoryPaths.modelFileName,
            to: destination,
            repoRoot: modelSource.deletingLastPathComponent()
        ))
        XCTAssertEqual(try Data(contentsOf: destination), sourceData)
        let sourceAttrs = try FileManager.default.attributesOfItem(atPath: modelSource.path)
        XCTAssertEqual(
            ((sourceAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0) & 0o777, 0o444
        )

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644], ofItemAtPath: modelSource.path
        )
        try changedData.write(to: modelSource)
        XCTAssertFalse(HistoryPaths.importFromRepoIfNeeded(
            named: HistoryPaths.modelFileName,
            to: destination,
            repoRoot: modelSource.deletingLastPathComponent()
        ))
        XCTAssertEqual(try Data(contentsOf: destination), sourceData)
        XCTAssertEqual(try Data(contentsOf: modelSource), changedData)
    }

    func testExistingDestinationIsNeverOverwritten() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let (_, historySource) = try makeRepo(
            dir, modelBytes: Data("m".utf8), historyBytes: Data("repo-history".utf8)
        )
        let destination = dir.appendingPathComponent("existing-history.json")
        let sentinel = Data("user-history".utf8)
        try sentinel.write(to: destination)

        XCTAssertFalse(HistoryPaths.importFromRepoIfNeeded(
            named: HistoryPaths.brainHistoryFileName,
            to: destination,
            repoRoot: historySource.deletingLastPathComponent()
        ))
        XCTAssertEqual(try Data(contentsOf: destination), sentinel)
        XCTAssertEqual(try Data(contentsOf: historySource), Data("repo-history".utf8))
    }

    func testMissingRepositoryFileLeavesDestinationAbsent() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let repo = dir.appendingPathComponent("empty-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let destination = dir
            .appendingPathComponent("base", isDirectory: true)
            .appendingPathComponent(HistoryPaths.modelFileName)

        XCTAssertFalse(HistoryPaths.importFromRepoIfNeeded(
            named: HistoryPaths.modelFileName, to: destination, repoRoot: repo
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: destination.deletingLastPathComponent().path
        ))
    }

    func testDefaultPathsImportModelAndHistoryAndEnablePrediction() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let repo = dir.appendingPathComponent("repo", isDirectory: true)
        let base = dir.appendingPathComponent("base", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let modelSource = repo.appendingPathComponent(HistoryPaths.modelFileName)
        try HistoryML.saveModel(HistoryPhysioNet.random(seed: 123), filepath: modelSource.path)
        let historySource = repo.appendingPathComponent(HistoryPaths.brainHistoryFileName)
        let historyJSON = "[{\"timestamp\": 1, \"date\": \"2026-01-01 00:00\", \"hr_base\": 150.5, \"hr_thresh\": null}]"
        try Data(historyJSON.utf8).write(to: historySource)

        withEnvironment([
            "AK_BASE_DIR": base.path,
            "AK_REPO_DIR": repo.path,
            "AK_MODEL_FILE": nil,
            "AK_HISTORY_FILE": nil,
        ]) {
            let modelURL = HistoryPaths.modelURL
            let historyURL = HistoryPaths.brainHistoryURL
            XCTAssertEqual(modelURL.path, base.appendingPathComponent(HistoryPaths.modelFileName).path)
            XCTAssertEqual(
                historyURL.path,
                base.appendingPathComponent(HistoryPaths.brainHistoryFileName).path
            )
            XCTAssertTrue(FileManager.default.fileExists(atPath: modelURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: historyURL.path))
            // Both default files are seeded on the first path access.
            let history = HistoryML.loadHistory()
            XCTAssertEqual(history.count, 1)
            XCTAssertEqual(history.first?.hrBase ?? 0, 150.5, accuracy: 1e-9)
            XCTAssertNil(history.first?.hrThresh)

            let table = HistoryTable(columns: [
                "watts_smooth": [250.0, 250.0],
                "cadence_smooth": [80.0, 80.0],
                "time_min": [0.0, 1.0],
            ], count: 2)
            let prediction = HistoryML.predictOnly(table: table)
            XCTAssertEqual(prediction?.count ?? -1, 2)
            XCTAssertTrue((prediction ?? []).allSatisfy { $0.isFinite })
        }
    }

    func testExplicitEnvOverridesSkipRepositoryImport() throws {
        let dir = HistoryTestSupport.tempDirectory()
        let repo = dir.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try Data("model".utf8).write(to: repo.appendingPathComponent(HistoryPaths.modelFileName))
        try Data("history".utf8).write(to: repo.appendingPathComponent(HistoryPaths.brainHistoryFileName))
        let base = dir.appendingPathComponent("base", isDirectory: true)
        let customModel = dir.appendingPathComponent("custom-model.npz")
        let customHistory = dir.appendingPathComponent("custom-history.json")

        withEnvironment([
            "AK_BASE_DIR": base.path,
            "AK_REPO_DIR": repo.path,
            "AK_MODEL_FILE": customModel.path,
            "AK_HISTORY_FILE": customHistory.path,
        ]) {
            XCTAssertEqual(HistoryPaths.modelURL.path, customModel.path)
            XCTAssertEqual(HistoryPaths.brainHistoryURL.path, customHistory.path)
            XCTAssertFalse(FileManager.default.fileExists(atPath: customModel.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: customHistory.path))
            XCTAssertFalse(FileManager.default.fileExists(
                atPath: base.appendingPathComponent(HistoryPaths.modelFileName).path
            ))
            XCTAssertFalse(FileManager.default.fileExists(
                atPath: base.appendingPathComponent(HistoryPaths.brainHistoryFileName).path
            ))
        }
    }
}
