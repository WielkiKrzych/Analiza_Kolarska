import XCTest
@testable import AK

final class QualityCoreTests: XCTestCase {
    private func rampRide(duration: Int = 600) -> Ride {
        let pattern = [0.0, 2.0, -2.0, 1.0, -1.0]
        let time = (0..<duration).map { Double($0) }
        let power = (0..<duration).map { index in
            100.0 + (200.0 * Double(index) / Double(duration - 1)) + pattern[index % 5]
        }
        return Ride(columns: ["time": time, "power": power], name: "ramp.csv")
    }

    func testSignalQualityMatchesPythonBehaviour() {
        let cleanValues = Array(repeating: [60.0, 62.0, 58.0, 61.0, 59.0], count: 20).flatMap { $0 }
        let clean = CoreQuality.checkSignalQuality(cleanValues, metricName: "SmO2")
        XCTAssertEqual(clean.score, 0.7, accuracy: 1e-9)
        XCTAssertTrue(clean.isValid)
        XCTAssertEqual(clean.issues, ["SmO2: High Signal Noise"])

        var dropValues = cleanValues
        for index in 0..<30 { dropValues[index] = .nan }
        let drop = CoreQuality.checkSignalQuality(dropValues, metricName: "SmO2")
        XCTAssertEqual(drop.score, 0.2, accuracy: 1e-9)
        XCTAssertFalse(drop.isValid)
        XCTAssertEqual(
            drop.issues,
            ["SmO2: High dropout rate (30.0% missing)", "SmO2: High Signal Noise"]
        )

        let empty = CoreQuality.checkSignalQuality([], metricName: "SmO2")
        XCTAssertEqual(empty.score, 0)
        XCTAssertFalse(empty.isValid)
        XCTAssertEqual(empty.issues, ["SmO2: No data"])

        let allNaN = CoreQuality.checkSignalQuality([.nan, .nan], metricName: "SmO2")
        XCTAssertEqual(allNaN.score, 0)
        XCTAssertFalse(allNaN.isValid)
        XCTAssertEqual(allNaN.issues, ["SmO2: All Empty"])

        let outOfRangeValues = Array(repeating: [0.0, 5.0, 3000.0], count: 10).flatMap { $0 }
        let outOfRange = CoreQuality.checkSignalQuality(
            outOfRangeValues, metricName: "SmO2", validRange: 0.0...100.0
        )
        XCTAssertEqual(outOfRange.score, 0.4, accuracy: 1e-9)
        XCTAssertFalse(outOfRange.isValid)
        XCTAssertEqual(
            outOfRange.issues,
            ["SmO2: Values out of range (33.3%)", "SmO2: High Signal Noise"]
        )
    }

    func testStepProtocolContinuousRamp() {
        let report = CoreQuality.checkStepTestProtocol(rampRide())
        XCTAssertTrue(report.isValid)
        XCTAssertTrue(report.issues.isEmpty)
        XCTAssertEqual(report.protocolType, "continuous_ramp")
        XCTAssertEqual(report.slope ?? Double.nan, 0.334, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(report.rSquared ?? 0, 0.99)
    }

    func testStepProtocolStaircase() {
        let pattern = [0.0, 2.0, -2.0, 1.0, -1.0]
        let bases = [100.0, 130.0, 160.0, 190.0, 220.0]
        var power: [Double] = []
        for base in bases {
            for index in 0..<120 {
                power.append(base + pattern[index % 5])
            }
        }
        let ride = Ride(
            columns: ["time": (0..<power.count).map { Double($0) }, "power": power],
            name: "stairs.csv"
        )
        let report = CoreQuality.checkStepTestProtocol(ride)
        XCTAssertTrue(report.isValid)
        XCTAssertEqual(report.protocolType, "staircase")
        XCTAssertEqual(report.stepsDetected, 4)
        XCTAssertEqual(report.powerRange?.lowerBound ?? Double.nan, 100.0, accuracy: 1e-9)
        XCTAssertEqual(report.powerRange?.upperBound ?? Double.nan, 190.0, accuracy: 1e-9)
        XCTAssertEqual(report.notes, ["Detected 4 steps"])
    }

    func testStepProtocolRejectsFlatRide() {
        let pattern = [0.0, 2.0, -2.0, 1.0, -1.0]
        let power = (0..<600).map { 200.0 + pattern[$0 % 5] }
        let ride = Ride(
            columns: ["time": (0..<600).map { Double($0) }, "power": power],
            name: "flat.csv"
        )
        let report = CoreQuality.checkStepTestProtocol(ride)
        XCTAssertFalse(report.isValid)
        XCTAssertNil(report.protocolType)
        XCTAssertTrue(report.issues.contains(where: { $0.contains("slope too low") }))
        XCTAssertTrue(report.issues.contains("Only 0 valid duration steps"))
        XCTAssertTrue(report.issues.contains(where: { $0.contains("not linear") }))
        XCTAssertTrue(report.issues.contains("Power range too small (<50W) for threshold detection."))
        XCTAssertEqual(report.rSquared ?? Double.nan, 0.0, accuracy: 1e-9)
    }

    func testStepProtocolMissingColumnsAndSuitability() {
        let onlyTime = Ride(columns: ["time": (0..<600).map { Double($0) }], name: "t.csv")
        let missing = CoreQuality.checkStepTestProtocol(onlyTime)
        XCTAssertFalse(missing.isValid)
        XCTAssertEqual(missing.issues, ["Missing time or watts columns"])

        let short = Ride(columns: ["time": (0..<299).map { Double($0) }], name: "short.csv")
        let tooShort = CoreQuality.checkDataSuitability(short)
        XCTAssertFalse(tooShort.isValid)
        XCTAssertEqual(tooShort.issues, ["Duration too short (< 5 min)"])

        let longEnough = Ride(columns: ["time": (0..<300).map { Double($0) }], name: "ok.csv")
        let suitable = CoreQuality.checkDataSuitability(longEnough)
        XCTAssertTrue(suitable.isValid)
        XCTAssertTrue(suitable.issues.isEmpty)
    }
}
