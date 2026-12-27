import XCTest
import Foundation
import SwiftUI
@testable import AK

@MainActor
final class PhysiologyEntryTests: XCTestCase {

    func testTabsListedAndUnique() {
        let tabs = Physiology.tabs
        XCTAssertFalse(tabs.isEmpty)
        XCTAssertEqual(Set(tabs).count, tabs.count)
        XCTAssertTrue(tabs.contains(where: { $0.lowercased().contains("smo2") }))
    }

    func testEveryTabBuildsAViewForEmptyAndLoadedRide() {
        let emptyRide = Ride(columns: [:], name: "empty")
        let loadedRide = Ride(columns: [
            "time": [0, 1, 2, 3, 4],
            "power": [100, 200, 300, 400, 500],
            "hr": [120, 130, 140, 150, 160],
            "cadence": [90, 90, 90, 90, 90],
            "smo2": [70, 68, 66, 64, 62],
            "ve": [30, 35, 40, 45, 50],
            "temp": [20, 20, 20, 20, 20]
        ], name: "loaded")
        let settings = Settings()
        for tab in Physiology.tabs {
            let v1 = Physiology.view(tab, ride: emptyRide, settings: settings, onLoad: { _ in })
            _ = v1
            let v2 = Physiology.view(tab, ride: loadedRide, settings: settings, onLoad: { _ in })
            _ = v2
        }
        let fallback = Physiology.view("nieznana-zakladka", ride: loadedRide, settings: settings, onLoad: { _ in })
        _ = fallback
    }
}
