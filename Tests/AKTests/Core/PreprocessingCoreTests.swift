import XCTest
@testable import AK

final class PreprocessingCoreTests: XCTestCase {
    func testProcessDataInterpolatesFieldsAndKeepsRecordedHSI() {
        let raw = Ride(
            columns: [
                "time": [0, 1, 2, 3, 4, 5],
                "power": [100, 200, .nan, 400, 500, 600],
                "hr": [120, 130, .nan, 150, 160, 170],
                "heat_strain_index": [0, .nan, 2, .nan, 4, 5]
            ],
            name: "ride.csv"
        )
        let out = CorePreprocessor.process(raw)

        XCTAssertEqual(out["time"], [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(out["power"], [100, 200, 300, 400, 500, 600])
        XCTAssertEqual(out["hr"], [120, 130, 140, 150, 160, 170])
        XCTAssertEqual(out["heat_strain_index"][0], 0)
        XCTAssertTrue(out["heat_strain_index"][1].isNaN)
        XCTAssertEqual(out["heat_strain_index"][2], 2)
        XCTAssertTrue(out["heat_strain_index"][3].isNaN)
        XCTAssertEqual(out["heat_strain_index"][4], 4)
        XCTAssertEqual(out["heat_strain_index"][5], 5)
        XCTAssertEqual(out["power_smooth"], [100, 150, 200, 250, 300, 350])
        XCTAssertEqual(out["power_smooth_5s"], [100, 150, 200, 250, 300, 400])
        XCTAssertEqual(out["hr_smooth"], [120, 125, 130, 135, 140, 145])
        XCTAssertEqual(out["hr_smooth_5s"], [120, 125, 130, 135, 140, 150])
        // Legacy Python names resolve through the alias layer.
        XCTAssertEqual(out["watts_smooth"], out["power_smooth"])
        XCTAssertEqual(out["heartrate_smooth"], out["hr_smooth"])
        XCTAssertEqual(out["time_min"][1], 1.0 / 60.0, accuracy: 1e-12)
    }

    func testDuplicateTimestampsAreSortedAndAveragedInResampleBins() {
        let raw = Ride(
            columns: [
                "time": [0, 1, 2, 1, 3],
                "power": [10, 20, 30, 40, 50]
            ],
            name: "dup.csv"
        )
        let out = CorePreprocessor.process(raw)
        XCTAssertEqual(out["time"], [0, 1, 2, 3])
        XCTAssertEqual(out["power"], [10, 30, 30, 50])
        XCTAssertEqual(out["power_smooth"][0], 10, accuracy: 1e-9)
        XCTAssertEqual(out["power_smooth"][1], 20, accuracy: 1e-9)
        XCTAssertEqual(out["power_smooth"][2], 70.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(out["power_smooth"][3], 30, accuracy: 1e-9)
        // A 5-second window is longer than this 4-row frame, so it equals the
        // cumulative mean except for the same values.
        XCTAssertEqual(out["power_smooth_5s"][3], 30, accuracy: 1e-9)
    }

    func testLongRecordingGapIsMaskedNotBridged() {
        let raw = Ride(
            columns: [
                "time": [0, 31, 32],
                "power": [100, 200, 300]
            ],
            name: "gap.csv"
        )
        let out = CorePreprocessor.process(raw)
        let time = out["time"]
        let power = out["power"]
        XCTAssertEqual(time.count, 33)
        XCTAssertEqual(time[0], 0)
        XCTAssertEqual(time[32], 32)
        XCTAssertEqual(power[0], 100)
        for index in 1...30 {
            XCTAssertTrue(power[index].isNaN, "power at \(index) should be masked")
        }
        XCTAssertEqual(power[31], 200)
        XCTAssertEqual(power[32], 300)

        let smooth = out["power_smooth"]
        XCTAssertEqual(smooth[0], 100)
        XCTAssertEqual(smooth[29], 100)
        XCTAssertTrue(smooth[30].isNaN)
        XCTAssertEqual(smooth[31], 200)
        XCTAssertEqual(smooth[32], 250)

        let smooth5 = out["power_smooth_5s"]
        for index in 0...4 {
            XCTAssertEqual(smooth5[index], 100, "index \(index)")
        }
        for index in 5...30 {
            XCTAssertTrue(smooth5[index].isNaN, "index \(index)")
        }
        XCTAssertEqual(smooth5[31], 200)
        XCTAssertEqual(smooth5[32], 250)
    }

    func testGapThresholdIsStrictlyGreaterThanThirtySeconds() {
        let exactThirty = Ride(columns: ["time": [0, 30, 60], "power": [100, 200, 300]], name: "a")
        let out = CorePreprocessor.process(exactThirty)
        XCTAssertEqual(out["time"].count, 61)
        // Exact 30 s spacing is not a pause, so interpolation fills the 1 Hz grid.
        XCTAssertEqual(out["power"][15], 150, accuracy: 1e-9)
        XCTAssertEqual(out["power"][45], 250, accuracy: 1e-9)

        let thirtyOne = Ride(columns: ["time": [0, 31], "power": [100, 200]], name: "b")
        let gapped = CorePreprocessor.process(thirtyOne)
        XCTAssertTrue(gapped["power"][1].isNaN)
        XCTAssertEqual(gapped["power"][31], 200)
    }

    func testRecordedHSIZeroAndMissingStaysUnchanged() {
        let raw = Ride(
            columns: [
                "time": [0, 1, 2, 3],
                "power": [200, 200, 200, 200],
                "heat_strain_index": [0, .nan, 2, 0]
            ],
            name: "hsi.csv"
        )
        let out = CorePreprocessor.process(raw)
        XCTAssertEqual(out["heat_strain_index"][0], 0)
        XCTAssertTrue(out["heat_strain_index"][1].isNaN)
        XCTAssertEqual(out["heat_strain_index"][2], 2)
        XCTAssertEqual(out["heat_strain_index"][3], 0)
    }

    func testUnsortedTimeAndMissingTime() {
        let unsorted = Ride(
            columns: ["time": [2, 0, 1], "power": [3, 1, 2]],
            name: "unsorted.csv"
        )
        let out = CorePreprocessor.process(unsorted)
        XCTAssertEqual(out["time"], [0, 1, 2])
        XCTAssertEqual(out["power"], [1, 2, 3])
        XCTAssertEqual(out["power_smooth"], [1, 1.5, 2])

        let noTime = Ride(columns: ["power": [1, 2]], name: "no_time.csv")
        let synthesized = CorePreprocessor.process(noTime)
        XCTAssertEqual(synthesized["time"], [0, 1])
        XCTAssertEqual(synthesized["power_smooth"], [1, 1.5])
    }

    func testEmptyRideReturnsEmptyColumns() {
        let raw = Ride(columns: ["time": [], "power": []], name: "empty.csv")
        let out = CorePreprocessor.process(raw)
        XCTAssertEqual(out["time"], [])
        XCTAssertEqual(out["time_min"], [])
        XCTAssertEqual(out["power"], [])
        XCTAssertEqual(out["power_smooth"], [])
        XCTAssertEqual(out["power_smooth_5s"], [])
    }
}
