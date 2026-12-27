import Foundation
import XCTest
@testable import AK

final class SafetyCoreTests: XCTestCase {
    // MARK: - Importer

    func testImporterSanitizesNonFiniteNumbersToNaN() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            time,power,hr
            0,1e309,inf
            0.5,-inf,
            1,nan,120
            """
        )

        XCTAssertEqual(ride["time"], [0, 0.5, 1])
        XCTAssertEqual(ride["power"].count, 3)
        XCTAssertTrue(ride["power"].allSatisfy { $0.isNaN })
        XCTAssertTrue(ride["hr"][0].isNaN)
        XCTAssertTrue(ride["hr"][1].isNaN)
        XCTAssertEqual(ride["hr"][2], 120)
    }

    func testImporterHRVOverflowSafeMeanAndInterpolation() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            time,hrv
            0,1e308:1e308
            1,
            2,-1e308:-1e308
            """
        )

        let hrv = ride["hrv"]
        XCTAssertEqual(hrv.count, 3)
        XCTAssertTrue(hrv.allSatisfy { $0.isFinite })
        XCTAssertEqual(hrv[0], 1e308, accuracy: 1e298)
        XCTAssertEqual(hrv[1], 0.0, accuracy: 1e-9)
        XCTAssertEqual(hrv[2], -1e308, accuracy: 1e298)

        let cleaned = CoreColumnAliases.cleanHRVValue("1e308:1e308")
        XCTAssertTrue(cleaned.isFinite)
        XCTAssertEqual(cleaned, 1e308, accuracy: 1e298)
    }

    /// Import must stay raw (the Desktop pipeline runs process_data itself):
    /// no sorting, no resampling, no interpolation of non-HRV columns.
    func testImporterPreservesRawRowsForDesktop() throws {
        let ride = try CoreTestSupport.loadCSV(
            """
            time,power
            0,100
            1000000000000,200
            1,
            """
        )

        XCTAssertEqual(ride.rowCount, 3)
        XCTAssertEqual(ride["time"], [0, 1e12, 1])
        XCTAssertEqual(ride["power"][0], 100)
        XCTAssertEqual(ride["power"][1], 200)
        XCTAssertTrue(ride["power"][2].isNaN)
    }

    // MARK: - Preprocessor / resampling

    func testGiantTimeGapFallsBackToBoundedSortedRows() {
        let raw = Ride(
            columns: ["time": [0, 1e12], "power": [100, 200]],
            name: "giant.csv"
        )
        let out = CorePreprocessor.process(raw)

        XCTAssertEqual(out.rowCount, 2)
        XCTAssertEqual(out["time"], [0, 1e12])
        XCTAssertEqual(out["power"], [100, 200])
        XCTAssertEqual(out["power_smooth"], [100, 150])
        XCTAssertEqual(out["power_smooth_5s"], [100, 150])
        XCTAssertEqual(out["time_min"][1], 1e12 / 60.0, accuracy: 1e-3)
    }

    func testUnconvertibleAndOverflowingTimeRangesDoNotTrap() {
        let huge = Ride(
            columns: ["time": [0, 1e30], "power": [10, 20]],
            name: "huge.csv"
        )
        let hugeOut = CorePreprocessor.process(huge)
        XCTAssertEqual(hugeOut.rowCount, 2)
        XCTAssertEqual(hugeOut["time"], [0, 1e30])
        XCTAssertEqual(hugeOut["power"], [10, 20])
        XCTAssertEqual(hugeOut["power_smooth"], [10, 15])

        let overflow = Ride(
            columns: ["time": [-1e308, 1e308], "power": [50, 150]],
            name: "overflow.csv"
        )
        let overflowOut = CorePreprocessor.process(overflow)
        XCTAssertEqual(overflowOut.rowCount, 2)
        XCTAssertEqual(overflowOut["power"], [50, 150])
        XCTAssertEqual(overflowOut["power_smooth"], [50, 100])
        XCTAssertTrue(overflowOut["time"].allSatisfy { $0.isFinite })
        XCTAssertTrue(overflowOut["time_min"].allSatisfy { $0.isFinite })
    }

    func testResamplingSkipsNonFiniteTimesAndValues() {
        let raw = Ride(
            columns: [
                "time": [0, .nan, 1, .infinity, 2],
                "power": [100, 999, .infinity, 999, 300]
            ],
            name: "nan.csv"
        )
        let out = CorePreprocessor.process(raw)

        XCTAssertEqual(out["time"], [0, 1, 2])
        XCTAssertEqual(out["power"], [100, 200, 300])
        XCTAssertEqual(out["power_smooth"], [100, 150, 200])
    }

    func testResamplingExtremeFiniteValuesStayFinite() {
        let extreme = 1e308
        let repeated = Ride(
            columns: [
                "time": [0, 0, 1, 2],
                "power": [extreme, extreme, extreme, extreme]
            ],
            name: "extreme.csv"
        )
        let repeatedOut = CorePreprocessor.process(repeated)
        XCTAssertEqual(repeatedOut.rowCount, 3)
        XCTAssertTrue(repeatedOut["power"].allSatisfy { $0.isFinite })
        XCTAssertTrue(repeatedOut["power_smooth"].allSatisfy { $0.isFinite })
        XCTAssertTrue(repeatedOut["power_smooth_5s"].allSatisfy { $0.isFinite })

        let opposite = Ride(
            columns: ["time": [0, 2], "power": [-extreme, extreme]],
            name: "opposite.csv"
        )
        let oppositeOut = CorePreprocessor.process(opposite)
        XCTAssertEqual(oppositeOut.rowCount, 3)
        XCTAssertTrue(oppositeOut["power"].allSatisfy { $0.isFinite })
        XCTAssertEqual(oppositeOut["power"][1], 0.0, accuracy: 1e-9)
        XCTAssertTrue(oppositeOut["power_smooth"].allSatisfy { $0.isFinite })
    }

    func testMultipleGapsAreMaskedInOnePass() {
        let raw = Ride(
            columns: ["time": [0, 31, 62], "power": [10, 20, 30]],
            name: "multi_gap.csv"
        )
        let out = CorePreprocessor.process(raw)

        XCTAssertEqual(out["time"].count, 63)
        XCTAssertTrue(out["power"][1...30].allSatisfy { $0.isNaN })
        XCTAssertEqual(out["power"][31], 20)
        XCTAssertTrue(out["power"][32...61].allSatisfy { $0.isNaN })
        XCTAssertEqual(out["power"][62], 30)
    }

    // MARK: - Step detection / validators

    func testExtremeTimesInStepDetectionAndValidatorDoNotTrap() {
        let ride = Ride(
            columns: ["time": [0, 1e30], "power": [100, 500]],
            name: "extreme_time.csv"
        )

        let range = CoreStepDetection.detectStepTestRange(ride)
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.isValid, false)

        let protocolReport = CoreQuality.checkStepTestProtocol(ride)
        XCTAssertFalse(protocolReport.isValid)

        let validation = CoreRampTestValidator.validateRampTest(ride)
        XCTAssertFalse(validation.isValid)

        XCTAssertEqual(CoreRampTestValidator.detectMaxGap([0, 1e30]), Int.max)
        XCTAssertEqual(CoreRampTestValidator.detectMaxGap([-1e308, 1e308]), Int.max)
        XCTAssertEqual(CoreRampTestValidator.detectMaxGap([0, 1, 2]), 0)
    }

    func testAllNaNTimesReturnNilFromStepDetection() {
        let ride = Ride(
            columns: ["time": [.nan, .nan], "power": [100, 200]],
            name: "nan_time.csv"
        )
        XCTAssertNil(CoreStepDetection.detectStepTestRange(ride))
    }
}
