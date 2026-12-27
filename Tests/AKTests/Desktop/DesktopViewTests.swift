import XCTest
import Foundation
import SwiftUI
import AppKit
@testable import AK

@MainActor
final class DesktopViewTests: XCTestCase {

    private func settings() -> Settings {
        var s = Settings()
        s.cp = 280.0
        s.wPrime = 20000.0
        s.weight = 75.0
        s.extra["vt1_watts"] = 220.0
        s.extra["vt2_watts"] = 290.0
        s.extra["vt1_vent"] = 50.0
        s.extra["vt2_vent"] = 80.0
        return s
    }

    private func constantRide() -> Ride {
        let n = 600
        return Ride(columns: [
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 140.0, count: n),
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": Array(repeating: 60.0, count: n),
            "thb": Array(repeating: 12.0, count: n),
            "ve": Array(repeating: 50.0, count: n),
            "tymebreathrate": Array(repeating: 25.0, count: n)
        ], name: "const.csv")
    }

    func testReportViewBuildsWithData() {
        let s = settings()
        let pipeline = AKDPipeline.run(ride: constantRide(), hasRide: true, settings: s)
        let report = AKDReportBuilder.build(pipeline: pipeline, settings: s)

        let view = NSHostingView(rootView: AKDReportTabView(data: report))
        view.frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
        view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(view.fittingSize.width, 0)
        XCTAssertGreaterThan(view.fittingSize.height, 0)
        if let chart = report.mainChart {
            let chartView = NSHostingView(rootView: AKDLineChartView(spec: chart, height: 300))
            chartView.frame = NSRect(x: 0, y: 0, width: 800, height: 360)
            chartView.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(chartView.fittingSize.height, 0)
        } else {
            XCTFail("Expected main chart spec")
        }
    }

    func testSummaryViewBuildsWithData() {
        let s = settings()
        let ride = constantRide()
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: s)
        let summary = AKDSummaryBuilder.build(pipeline: pipeline, settings: s)

        let view = NSHostingView(rootView: AKDSummaryTabView(
            data: summary, pipeline: pipeline, settings: s, fileName: ride.name
        ))
        view.frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
        view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(view.fittingSize.width, 0)
        XCTAssertGreaterThan(view.fittingSize.height, 0)
    }

    func testHistogramAndZoneBarsBuild() {
        let bins = [AKDHRBin(bpm: 120, seconds: 10), AKDHRBin(bpm: 121, seconds: 30)]
        let hist = NSHostingView(rootView: AKDHistogramView(bins: bins))
        hist.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
        hist.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hist.fittingSize.height, 0)

        let zones = [AKDZoneShare(label: "Z1", pct: 100.0, colorHex: "#808080")]
        let bars = NSHostingView(rootView: AKDZoneBarsView(zones: zones))
        bars.frame = NSRect(x: 0, y: 0, width: 400, height: 60)
        bars.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(bars.fittingSize.width, 0)
    }

    func testSessionModelLoadsCSVAndIntegratesPipeline() throws {
        let n = 120
        var csv = "time,watts,heartrate,cadence\n"
        for i in 0..<n {
            csv += "\(i),200,140,90\n"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-\(UUID().uuidString).csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try HistorySessionStore(dbPath: tempDir.appendingPathComponent("sessions.db"))
        let model = AKDSessionModel(
            historyStore: store,
            modelURL: tempDir.appendingPathComponent("missing.npz")
        )
        XCTAssertFalse(model.hasRide)
        model.load(url: url)
        XCTAssertTrue(model.hasRide)
        XCTAssertEqual(model.ride.name, url.lastPathComponent)
        XCTAssertEqual(model.selection, "report")
        XCTAssertFalse(model.statusIsError)
        XCTAssertEqual(model.pipeline.header.np, 200.0, accuracy: 1e-6)

        // Settings change invalidates cached computations (CP affects header TSS).
        model.settings.cp = 200.0
        XCTAssertEqual(model.pipeline.header.np, 200.0, accuracy: 1e-6)
        XCTAssertEqual(model.pipeline.header.ifFactor, 1.0, accuracy: 1e-6)

        // onLoad callback from tabs replaces the active ride.
        let next = Ride(columns: [
            "time": [0.0, 1.0, 2.0],
            "power": [100.0, 100.0, 100.0]
        ], name: "next.csv")
        model.setRide(next)
        XCTAssertEqual(model.ride.name, "next.csv")
        XCTAssertEqual(model.reportData.avgWatts, 100.0, accuracy: 1e-6)
    }

    func testSessionModelRejectsInvalidCSV() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-validation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try HistorySessionStore(dbPath: tempDir.appendingPathComponent("sessions.db"))
        let model = AKDSessionModel(
            historyStore: store,
            modelURL: tempDir.appendingPathComponent("missing.npz")
        )

        var noPower = "time,heartrate\n"
        for i in 0..<20 { noPower += "\(i),140\n" }
        var tooShort = "time,watts\n"
        for i in 0..<5 { tooShort += "\(i),200\n" }
        var tooHigh = "time,watts\n"
        for i in 0..<20 { tooHigh += "\(i),\(i == 7 ? 3500 : 200)\n" }

        let cases: [(name: String, csv: String, expected: String)] = [
            ("no_power.csv", noPower, "kolumnę mocy"),
            ("short.csv", tooShort, "Za mało danych"),
            ("too_high.csv", tooHigh, "Moc maksymalna")
        ]
        for item in cases {
            let url = tempDir.appendingPathComponent(item.name)
            try item.csv.write(to: url, atomically: true, encoding: .utf8)
            model.load(url: url)
            XCTAssertFalse(model.hasRide, item.name)
            XCTAssertTrue(model.statusIsError, item.name)
            XCTAssertTrue(model.statusMessage?.hasPrefix("Błąd analizy: ") ?? false, item.name)
            XCTAssertTrue(model.statusMessage?.contains(item.expected) ?? false, "\(item.name): \(model.statusMessage ?? "")")
        }
        XCTAssertEqual(try store.getSessionCount(), 0)
    }
}
