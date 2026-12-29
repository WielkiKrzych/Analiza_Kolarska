import XCTest
import Foundation
import SwiftUI
import AppKit
@testable import AK

@MainActor
final class DesktopInitialStateTests: XCTestCase {

    private func attachToOffscreenWindow(_ view: NSView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1200, height: 2500),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        view.frame = NSRect(x: 0, y: 0, width: 1200, height: 2500)
        return window
    }

    private func settle(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
    }

    private static func textFieldValues(in view: NSView) -> [String] {
        var result: [String] = []
        if let field = view as? NSTextField {
            result.append(field.stringValue)
        }
        for subview in view.subviews {
            result.append(contentsOf: textFieldValues(in: subview))
        }
        return result
    }

    private func hostedTexts<Content: View>(_ root: Content) -> [String] {
        let hosting = NSHostingView(rootView: root)
        let window = attachToOffscreenWindow(hosting)
        settle(hosting)
        let values = Self.textFieldValues(in: hosting)
        window.contentView = nil
        return values
    }

    private func heartRateRide(seconds: Int, name: String) -> Ride {
        return Ride(columns: [
            "time": (0..<seconds).map { Double($0) },
            "power": Array(repeating: 200.0, count: seconds),
            "hr": Array(repeating: 140.0, count: seconds)
        ], name: name)
    }

    func testHeartRateTabStartsWithFullRange() {
        let ride = heartRateRide(seconds: 600, name: "hr.csv")
        let texts = hostedTexts(AKPerfHeartRateTabView(ride: ride, settings: Settings()))
        XCTAssertTrue(texts.contains { $0.contains("00:00:00") }, "Brak startu 00:00:00 w polach: \(texts)")
        XCTAssertTrue(texts.contains { $0.contains("00:09:59") }, "Brak konca 00:09:59 w polach: \(texts)")
    }

    func testThermalTabStartsWithDecayFromRide() {
        let n = 600
        var temp: [Double] = []
        var hr: [Double] = []
        for i in 0..<n {
            let frac = Double(i) / Double(n - 1)
            temp.append(37.5 + 2.0 * frac)
            hr.append(140.0 + 15.0 * frac)
        }
        let ride = Ride(columns: [
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": hr,
            "core_temperature": temp
        ], name: "thermal.csv")

        let frame = PhysioFrame.processed(ride: ride).standardized()
        let decay = PhysioThermal.calculateThermalDecay(frame)
        XCTAssertTrue(decay.isSignificant, "Syntetyczny przejazd ma dawać istotny spadek")
        XCTAssertNotEqual(decay.decayPctPerC, -3.0)

        let expected = decay.decayPctPerC.formatted(.number)
        let texts = hostedTexts(PhysioThermalTabView(ride: ride, settings: Settings()))
        XCTAssertTrue(texts.contains(expected), "Oczekiwano wartosci \(expected) w polach: \(texts)")
    }

    func testNewRideResetsHeartRateRange() {
        let shortRide = heartRateRide(seconds: 600, name: "a.csv")
        let longRide = heartRateRide(seconds: 1200, name: "b.csv")

        let hosting = NSHostingView(rootView: AKPerfHeartRateTabView(ride: shortRide, settings: Settings()).id("a"))
        let window = attachToOffscreenWindow(hosting)
        settle(hosting)
        let first = Self.textFieldValues(in: hosting)
        XCTAssertTrue(first.contains { $0.contains("00:09:59") }, "Brak konca 00:09:59 w polach: \(first)")

        hosting.rootView = AKPerfHeartRateTabView(ride: longRide, settings: Settings()).id("b")
        settle(hosting)
        let second = Self.textFieldValues(in: hosting)
        XCTAssertTrue(second.contains { $0.contains("00:19:59") }, "Brak konca 00:19:59 po zmianie pliku w polach: \(second)")
        window.contentView = nil
    }
}
