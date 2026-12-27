import XCTest
import Foundation
@testable import AK

final class DesktopIntegrationTests: XCTestCase {

    private func makeTempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-integration-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func constantCSV(rows: Int = 120) -> String {
        var csv = "time,watts,heartrate,cadence\n"
        for i in 0..<rows {
            csv += "\(i),200,140,90\n"
        }
        return csv
    }

    private func constantRide(rows: Int = 120) -> Ride {
        let time = (0..<rows).map { Double($0) }
        return Ride(columns: [
            "time": time,
            "power": Array(repeating: 200.0, count: rows),
            "hr": Array(repeating: 140.0, count: rows),
            "cadence": Array(repeating: 90.0, count: rows)
        ], name: "const.csv")
    }

    private func settings() -> Settings {
        var s = Settings()
        s.cp = 280.0
        s.wPrime = 20000.0
        s.weight = 75.0
        return s
    }

    // MARK: - Auto-save to local History DB

    func testMD5HexMatchesPythonHashlib() {
        XCTAssertEqual(AKDSessionAutosave.md5Hex(Data("abc".utf8)), "900150983cd24fb0d6963f7d28e17f72")
    }

    func testAutoSaveWritesSessionRecordAfterImport() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("2026-12-01_ride.csv")
        let csv = constantCSV()
        try csv.write(to: url, atomically: true, encoding: .utf8)
        let data = try Data(contentsOf: url)
        let store = try HistorySessionStore(dbPath: dir.appendingPathComponent("sessions.db"))
        let model = AKDSessionModel(
            historyStore: store,
            modelURL: dir.appendingPathComponent("missing.npz")
        )
        model.settings.ftp = 280.0
        model.settings.cp = 280.0

        model.load(url: url)

        XCTAssertTrue(model.hasRide)
        XCTAssertFalse(model.statusIsError)
        let sessions = try store.getSessions(days: 3650)
        XCTAssertEqual(sessions.count, 1)
        guard let session = sessions.first else { return }
        XCTAssertEqual(session.date, "2026-12-01")
        XCTAssertEqual(session.filename, "2026-12-01_ride.csv")
        XCTAssertEqual(session.fileHash, AKDSessionAutosave.md5Hex(data))
        XCTAssertEqual(session.durationSec, 120)
        XCTAssertEqual(session.np, 200.0, accuracy: 1e-6)
        XCTAssertEqual(session.ifFactor, 200.0 / 280.0, accuracy: 1e-6)
        let expectedTSS = (120.0 * 200.0 * (200.0 / 280.0)) / (280.0 * 3600.0) * 100.0
        XCTAssertEqual(session.tss, expectedTSS, accuracy: 1e-6)
        XCTAssertEqual(session.avgWatts, 200.0, accuracy: 1e-6)
        XCTAssertEqual(session.avgHr, 140.0, accuracy: 1e-6)
        XCTAssertEqual(session.maxHr, 140.0, accuracy: 1e-6)
        XCTAssertEqual(session.workKj, 24.0, accuracy: 1e-6)
        XCTAssertEqual(session.avgCadence, 90.0, accuracy: 1e-6)
        XCTAssertEqual(session.mmp5s ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertEqual(session.mmp1m ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertNil(session.mmp5m)
        XCTAssertNil(session.mmp20m)
        XCTAssertNil(session.avgRmssd)

        // Same file hash + changed CP updates the same row, like app.py autosave_key.
        model.settings.cp = 200.0
        _ = model.pipeline
        let updated = try store.getSessions(days: 3650)
        XCTAssertEqual(updated.count, 1)
        XCTAssertEqual(updated.first?.ifFactor ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertEqual(updated.first?.fileHash, AKDSessionAutosave.md5Hex(data))

        // A ride loaded through onLoad has no file hash and is not auto-saved.
        model.setRide(Ride(columns: [
            "time": [0.0, 1.0],
            "power": [100.0, 100.0]
        ], name: "next.csv"))
        _ = model.pipeline
        XCTAssertEqual(try store.getSessionCount(), 1)
    }

    func testAutoSaveRecordMappingMatchesPrepareSessionRecord() {
        let n = 120
        var columns: [String: [Double]] = [
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 150.0, count: n),
            "cadence": Array(repeating: 90.0, count: n)
        ]
        columns["hrv"] = Array(repeating: 60.0, count: n)
        let ride = Ride(columns: columns, name: "ride.csv")
        let pipeline = AKDPipeline.run(
            ride: ride, hasRide: true, settings: settings(),
            modelURL: URL(fileURLWithPath: "/nonexistent/model.npz")
        )

        let record = AKDSessionAutosave.record(
            fileName: "trening_28.12.2024.csv",
            fileHash: "hash123",
            pipeline: pipeline
        )
        XCTAssertEqual(record.date, "2024-12-28")
        XCTAssertEqual(record.filename, "trening_28.12.2024.csv")
        XCTAssertEqual(record.fileHash, "hash123")
        XCTAssertEqual(record.durationSec, 120)
        XCTAssertEqual(record.maxHr, 150.0, accuracy: 1e-6)
        XCTAssertEqual(record.avgRmssd ?? -1, 60.0, accuracy: 1e-6)
        XCTAssertEqual(record.alertsCount, 0)
        XCTAssertEqual(record.extraMetrics, "{}")
        XCTAssertEqual(record.mmp5s ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertEqual(record.mmp1m ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertNil(record.mmp5m)
        XCTAssertNil(record.mmp20m)

        let today = AKDSessionAutosave.record(
            fileName: "const.csv", fileHash: "hash456", pipeline: pipeline
        )
        XCTAssertEqual(today.date, HistoryDates.formatToday("yyyy-MM-dd"))
    }

    func testAutoSaveFailureDoesNotBreakImport() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("ride.csv")
        try constantCSV().write(to: url, atomically: true, encoding: .utf8)
        let dbURL = dir.appendingPathComponent("broken.db")
        let store = try HistorySessionStore(dbPath: dbURL)
        // Replacing the DB file with a directory makes open/addSession fail.
        try FileManager.default.removeItem(at: dbURL)
        try FileManager.default.createDirectory(at: dbURL, withIntermediateDirectories: true)
        let model = AKDSessionModel(
            historyStore: store,
            modelURL: dir.appendingPathComponent("missing.npz")
        )

        model.load(url: url)

        XCTAssertTrue(model.hasRide)
        XCTAssertEqual(model.ride.name, "ride.csv")
        XCTAssertFalse(model.statusIsError)
        XCTAssertEqual(model.pipeline.processed.n, 120)
    }

    // MARK: - AI HR prediction from local weights

    func testAIPredictionUsesLocalWeightsWhenTheyExist() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let modelURL = dir.appendingPathComponent("weights.npz")
        try HistoryML.saveModel(HistoryPhysioNet.random(seed: 12345), filepath: modelURL.path)
        let ride = constantRide()
        let s = settings()

        let pipeline = AKDPipeline.run(
            ride: ride, hasRide: true, settings: s, modelURL: modelURL
        )
        guard let aiHR = pipeline.aiHR else {
            XCTFail("Expected AI HR prediction with local weights")
            return
        }
        XCTAssertEqual(aiHR.count, pipeline.resampled.n)
        let table = HistoryTable(columns: pipeline.resampled.columns, count: pipeline.resampled.n)
        guard let expected = HistoryML.predictOnly(table: table, modelURL: modelURL) else {
            XCTFail("Expected HistoryML.predictOnly to succeed")
            return
        }
        XCTAssertEqual(expected.count, aiHR.count)
        for i in 0..<aiHR.count {
            XCTAssertEqual(aiHR[i], expected[i], accuracy: 1e-9)
        }
        guard let column = pipeline.resampled.col("ai_hr") else {
            XCTFail("Expected ai_hr column on the resampled frame")
            return
        }
        XCTAssertEqual(column.count, aiHR.count)

        let withoutModel = AKDPipeline.run(
            ride: ride, hasRide: true, settings: s,
            modelURL: dir.appendingPathComponent("missing.npz")
        )
        XCTAssertNil(withoutModel.aiHR)
        XCTAssertNil(withoutModel.resampled.col("ai_hr"))
    }

    // MARK: - Physiology input data

    func testPhysiologyDataUsesPythonResamplingWithoutReprocessing() {
        let n = 10
        let time = (0..<n).map { Double($0) * 2.0 }
        let power = (0..<n).map { 100.0 + 10.0 * Double($0) }
        let hr = (0..<n).map { 120.0 + 2.0 * Double($0) }
        let smo2 = (0..<n).map { 70.0 - Double($0) }
        let ride = Ride(columns: [
            "time": time,
            "power": power,
            "hr": hr,
            "smo2": smo2
        ], name: "2s.csv")
        let pipeline = AKDPipeline.run(
            ride: ride, hasRide: true, settings: settings(),
            modelURL: URL(fileURLWithPath: "/nonexistent/model.npz")
        )
        let prepared = pipeline.physiologyRide

        // process_data resamples 2 s input to 1 s bins: time 0...18 (19 rows).
        XCTAssertEqual(pipeline.processed.n, 19)
        XCTAssertEqual(prepared.name, "2s.csv")
        XCTAssertEqual(prepared.columns["time"]?.count, 19)
        XCTAssertEqual(prepared.columns["time"]?[1] ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertNotNil(prepared.columns["smo2_smooth_ultra"])

        let frame = PhysioFrame(ride: prepared).standardized()
        let processedWatts = pipeline.processed.col("watts") ?? []
        let frameWatts = frame.colOrEmpty("watts")
        XCTAssertEqual(frameWatts.count, processedWatts.count)
        for i in 0..<min(frameWatts.count, processedWatts.count) {
            XCTAssertEqual(frameWatts[i], processedWatts[i], accuracy: 1e-9)
        }
        let frameSmooth = frame.columns["watts_smooth"] ?? []
        let processedSmooth = pipeline.processed.col("watts_smooth") ?? []
        XCTAssertEqual(frameSmooth.count, processedSmooth.count)
        for i in 0..<min(frameSmooth.count, processedSmooth.count) {
            XCTAssertEqual(frameSmooth[i], processedSmooth[i], accuracy: 1e-9)
        }
        let frameSmooth5 = frame.columns["watts_smooth_5s"] ?? []
        let processedSmooth5 = pipeline.processed.col("watts_smooth_5s") ?? []
        XCTAssertEqual(frameSmooth5.count, processedSmooth5.count)
        for i in 0..<min(frameSmooth5.count, processedSmooth5.count) {
            XCTAssertEqual(frameSmooth5[i], processedSmooth5[i], accuracy: 1e-9)
        }
        let frameUltra = frame.columns["smo2_smooth_ultra"] ?? []
        let processedUltra = pipeline.processed.col("smo2_smooth_ultra") ?? []
        XCTAssertEqual(frameUltra.count, processedUltra.count)
        for i in 0..<min(frameUltra.count, processedUltra.count) {
            XCTAssertEqual(frameUltra[i], processedUltra[i], accuracy: 1e-9)
        }

        // Raw data would only have 10 rows; it must not be re-smoothed.
        let rawStandardized = PhysioFrame(ride: ride).standardized()
        XCTAssertEqual(rawStandardized.rowCount, n)
        XCTAssertEqual((rawStandardized.columns["watts_smooth"] ?? []).count, n)
    }

    func testPhysiologyHRVTabKeepsRawRideLikePython() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ride = Ride(columns: [
            "time": [0.0, 2.0, 4.0, 6.0, 8.0],
            "power": [100.0, 110.0, 120.0, 130.0, 140.0],
            "hr": [120.0, 121.0, 122.0, 123.0, 124.0],
            "hrv": [40.0, 50.0, 60.0, 70.0, 80.0]
        ], name: "hrv.csv")
        let model = AKDSessionModel(modelURL: dir.appendingPathComponent("missing.npz"))
        model.setRide(ride)

        let raw = model.rideForPhysiologyTab("💓 HRV")
        XCTAssertEqual(raw.columns["time"]?.count, 5)
        XCTAssertEqual(raw.columns["hrv"]?[0] ?? -1, 40.0, accuracy: 1e-9)
        let prepared = model.rideForPhysiologyTab("🩸 SmO2")
        XCTAssertEqual(prepared.columns["time"]?.count, 9)
    }

    // MARK: - Sidebar catalog

    func testSidebarHasNoDuplicateOrMissingTabs() {
        let sections = AKDTabCatalog.sidebarSections()
        let items = sections.flatMap { $0.items }
        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
        XCTAssertTrue(items.allSatisfy { !$0.label.isEmpty })

        let moduleItems = items.filter { $0.id.hasPrefix("perf:") || $0.id.hasPrefix("phys:") }
        let routedKeys = moduleItems.map {
            AKDTabCatalog.canonicalKey(String($0.id.dropFirst(5)))
        }
        XCTAssertEqual(Set(routedKeys).count, routedKeys.count)
        let expectedKeys = Set((Performance.tabs + Physiology.tabs).map {
            AKDTabCatalog.canonicalKey($0)
        })
        XCTAssertEqual(Set(routedKeys), expectedKeys)

        for raw in Performance.tabs {
            let key = AKDTabCatalog.canonicalKey(raw)
            XCTAssertTrue(
                moduleItems.contains { AKDTabCatalog.canonicalKey(String($0.id.dropFirst(5))) == key },
                "Missing Performance tab \(raw)"
            )
        }
        for raw in Physiology.tabs {
            let key = AKDTabCatalog.canonicalKey(raw)
            XCTAssertTrue(
                moduleItems.contains { AKDTabCatalog.canonicalKey(String($0.id.dropFirst(5))) == key },
                "Missing Physiology tab \(raw)"
            )
        }
        for tab in History.tabs {
            XCTAssertEqual(items.filter { $0.id == "hist:\(tab)" }.count, 1, "History tab \(tab)")
        }
        for key in ["hrv", "aerobic_efficiency", "hemo"] {
            let count = moduleItems.filter {
                AKDTabCatalog.canonicalKey(String($0.id.dropFirst(5))) == key
            }.count
            XCTAssertEqual(count, 1, "Duplicate screen \(key)")
        }
        XCTAssertEqual(
            sections.map(\.title),
            ["📊 Overview", "⚡ Performance", "🧠 Intelligence", "🫀 Physiology"]
        )
        XCTAssertEqual(
            sections.first(where: { $0.title.contains("Intelligence") })?.items.map(\.label) ?? [],
            ["🍎 Nutrition", "📊 Training Distribution", "🔁 Intervals", "🍎 Fueling", "🤖 AI Coach"]
        )
        XCTAssertEqual(
            sections.first(where: { $0.title.contains("Physiology") })?.items.map(\.label) ?? [],
            ["💓 HRV", "🩸 SmO2", "🫁 Ventilation", "🌡️ Thermal", "🔥 Heat Strain", "♻️ Aerobic Efficiency"]
        )
        // Baseline never exposes the trimmed History tabs or threshold detector tab.
        XCTAssertFalse(items.contains { $0.label.contains("Testy i progi") })
        XCTAssertFalse(items.contains { $0.id.hasPrefix("hist:") && $0.id != "hist:ai_coach" })
        XCTAssertEqual(items.filter { $0.id == "report" || $0.id == "summary" }.count, 2)
    }
}
