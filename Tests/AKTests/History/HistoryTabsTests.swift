import XCTest
import SwiftUI
@testable import AK

final class HistoryTabsTests: XCTestCase {
    func testHistoryTabsAreUniqueAndExposeHistoryFeatures() {
        // Python baseline keeps only AI Coach in the tab registry; other History
        // screens were trimmed from the Python app and must not be exposed.
        XCTAssertEqual(History.tabs, ["ai_coach"])
        XCTAssertEqual(Set(History.tabs).count, History.tabs.count)
        // Season power trends are owned by Performance (no duplicate tab key).
        XCTAssertFalse(History.tabs.contains("power_trends"))
        for removed in ["history", "notes", "intervals_icu", "social"] {
            XCTAssertFalse(History.tabs.contains(removed))
        }
    }

    func testHistoryViewsRenderWithEmptyRide() {
        var settings = Settings()
        settings.cp = 280
        settings.ftp = 275
        settings.weight = 75
        let empty = Ride(columns: [:], name: "")
        // All retained views stay callable even when they are no longer exposed
        // in the baseline sidebar contract.
        let callableTabs = History.tabs + ["history", "notes", "intervals_icu", "social", "power_trends"]
        for tab in callableTabs {
            let view = History.view(tab, ride: empty, settings: settings, onLoad: { _ in })
            _ = view
        }
        _ = History.view("does_not_exist", ride: empty, settings: settings, onLoad: { _ in })
    }

    func testEmptyRideHasColumnAccessSemantics() {
        let empty = Ride(columns: [:], name: "")
        XCTAssertEqual(empty["time"], [])
        XCTAssertTrue(HistoryRideAdapter.rawColumns(from: empty).isEmpty)
        let table = HistoryProcessing.processedDisplay(from: empty)
        XCTAssertEqual(table.count, 0)
        XCTAssertNil(HistoryML.predictOnly(table: table, modelURL: URL(fileURLWithPath: "/nonexistent/model.npz")))
    }
}
