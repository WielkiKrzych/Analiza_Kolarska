import Foundation
import XCTest
@testable import AK

final class RideImporterRRIntegrationTests: XCTestCase {
    private func pad3(_ value: Int) -> String {
        if value < 10 { return "00\(value)" }
        if value < 100 { return "0\(value)" }
        return String(value)
    }

    private func makeTextRRRide() throws -> (ride: Ride, expectedRR: [Double], lastTime: Double) {
        let count = 721
        var lines = ["time,rr_interval,power,hr"]
        var expectedRR: [Double] = []
        expectedRR.reserveCapacity(count)
        var timeMs = 0
        var lastTime = 0.0
        for i in 0..<count {
            let rr = 800.0 + 40.0 * sin(Double(i) / 7.0) + 15.0 * cos(Double(i) / 13.0)
            let rrMs = Int(rr.rounded())
            expectedRR.append(Double(rrMs))
            lastTime = Double(timeMs) / 1000.0
            let rrField: String
            if i == 500 {
                rrField = "681:07:00"
            } else if i % 3 == 0 {
                rrField = String(rrMs)
            } else if i % 3 == 1 {
                rrField = "0:00:00.\(pad3(rrMs))"
            } else {
                rrField = "0.\(pad3(rrMs))"
            }
            let timeField = "\(timeMs / 1000).\(pad3(timeMs % 1000))"
            lines.append("\(timeField),\(rrField),\(200 + i % 5),\(140 + i % 3)")
            timeMs += rrMs
        }
        let ride = try CoreTestSupport.loadCSV(lines.joined(separator: "\n"), name: "rr.csv")
        return (ride, expectedRR, lastTime)
    }

    func testImportedTextRRDrivesPerformanceAndPhysiologyHRV() throws {
        let fixture = try makeTextRRRide()
        let ride = fixture.ride
        let count = fixture.expectedRR.count

        let rr = ride["rr_interval"]
        XCTAssertEqual(rr.count, count)
        XCTAssertEqual(rr[0], fixture.expectedRR[0], accuracy: 1e-6)
        XCTAssertEqual(rr[1], fixture.expectedRR[1], accuracy: 1e-6)
        XCTAssertEqual(rr[2], fixture.expectedRR[2], accuracy: 1e-6)
        XCTAssertTrue(rr[500].isNaN, "Excel 681:07:00 value must be dropped (NaN)")
        XCTAssertEqual(ride["time"][0], 0, accuracy: 1e-9)
        XCTAssertEqual(ride["time"][count - 1], fixture.lastTime, accuracy: 1e-9)
        XCTAssertEqual(ride["power"][0], 200)
        XCTAssertEqual(ride["hr"][0], 140)

        // Next normalization in Performance: values imported as cleaned ms are
        // idempotent under cleanRRValue (no double ms/s/µs conversion).
        for value in rr where value.isFinite {
            XCTAssertEqual(AKPerfHRV.cleanRRValue(value), value, accuracy: 1e-9)
        }
        XCTAssertTrue(AKPerfHRV.cleanRRValue(rr[500]).isNaN)

        let raw = AKPerfRawData(ride: ride)
        let perf = AKPerfHRV.calculateDynamicDFA(raw: raw)
        XCTAssertNil(perf.error)
        XCTAssertFalse(perf.rows.isEmpty)
        XCTAssertTrue(perf.rows.allSatisfy { $0.alpha1 >= 0.2 && $0.alpha1 <= 1.8 })
        XCTAssertNotNil(AKPerfHRV.poincareData(raw: raw))

        // Next normalization in Physiology: same idempotence and DFA/Poincaré.
        for value in rr where value.isFinite {
            XCTAssertEqual(PhysioHRV.cleanRRValue(value), value, accuracy: 1e-9)
        }
        XCTAssertTrue(PhysioHRV.cleanRRValue(rr[500]).isNaN)

        let frame = PhysioFrame(ride: ride).standardized()
        let outcome = PhysioHRV.calculateDynamicDFAV2(frame)
        XCTAssertNil(outcome.error)
        if let result = outcome.result {
            XCTAssertFalse(result.time.isEmpty)
            XCTAssertEqual(result.alpha1.count, result.time.count)
            XCTAssertTrue(result.alpha1.allSatisfy { $0 >= 0.2 && $0 <= 1.8 })
        } else {
            XCTFail("Expected Physiology DFA result from imported text RR")
        }
        XCTAssertNotNil(PhysioHRV.poincare(frame))
    }
}
