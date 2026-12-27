import XCTest
import Foundation
@testable import AK

final class PhysioMathTests: XCTestCase {

    func testLinregressKnownLine() throws {
        let x = [0.0, 1.0, 2.0, 3.0, 4.0]
        let y = [1.0, 3.0, 5.0, 7.0, 9.0]
        let lr = try PhysioMath.linregress(x, y)
        XCTAssertEqual(lr.slope, 2.0, accuracy: 1e-9)
        XCTAssertEqual(lr.intercept, 1.0, accuracy: 1e-9)
        XCTAssertEqual(lr.r, 1.0, accuracy: 1e-9)
        XCTAssertEqual(lr.stderr, 0.0, accuracy: 1e-9)
    }

    func testLinregressIdenticalXThrows() {
        XCTAssertThrowsError(try PhysioMath.linregress([1.0, 1.0, 1.0], [2.0, 3.0, 4.0]))
    }

    func testQuantileLinear() {
        XCTAssertEqual(PhysioMath.quantile([1, 2, 3, 4], 0.25), 1.75, accuracy: 1e-9)
        XCTAssertEqual(PhysioMath.median([4, 1, 3, 2]), 2.5, accuracy: 1e-9)
    }

    func testRollingMeanCenter() {
        let a = [1.0, 2.0, 3.0, 4.0, 5.0]
        let centered = PhysioMath.rollingMean(a, window: 3, minPeriods: 1, center: true)
        XCTAssertEqual(centered[0], 1.5, accuracy: 1e-9)
        XCTAssertEqual(centered[1], 2.0, accuracy: 1e-9)
        XCTAssertEqual(centered[2], 3.0, accuracy: 1e-9)
        XCTAssertEqual(centered[3], 4.0, accuracy: 1e-9)
        XCTAssertEqual(centered[4], 4.5, accuracy: 1e-9)
        let trailing = PhysioMath.rollingMean(a, window: 3, minPeriods: 1)
        XCTAssertEqual(trailing[0], 1.0, accuracy: 1e-9)
        XCTAssertEqual(trailing[2], 2.0, accuracy: 1e-9)
        XCTAssertEqual(trailing[4], 4.0, accuracy: 1e-9)
    }

    func testGradientUnit() {
        let y = [0.0, 1.0, 4.0, 9.0]
        let g = PhysioMath.gradientUnit(y)
        XCTAssertEqual(g[0], 1.0, accuracy: 1e-9)
        XCTAssertEqual(g[1], 2.0, accuracy: 1e-9)
        XCTAssertEqual(g[2], 4.0, accuracy: 1e-9)
        XCTAssertEqual(g[3], 5.0, accuracy: 1e-9)
    }

    func testPyRoundHalfEven() {
        XCTAssertEqual(PhysioMath.pyRound(2.5), 2.0)
        XCTAssertEqual(PhysioMath.pyRound(3.5), 4.0)
        XCTAssertEqual(PhysioMath.pyRound(1.2345, 2), 1.23, accuracy: 1e-9)
    }

    func testStudentTQuantile() {
        let t = PhysioMath.tQuantile(0.975, df: 10)
        XCTAssertEqual(t, 2.228, accuracy: 0.01)
        XCTAssertEqual(PhysioMath.tQuantile(0.5, df: 5), 0.0, accuracy: 1e-9)
    }

    func testSavGolPreservesConstantAndLinear() {
        let linear = (0..<50).map { 2.0 * Double($0) + 1.0 }
        let smoothed = PhysioMath.savgolFilter(linear, windowLength: 11, polyorder: 3)
        for i in 0..<linear.count {
            XCTAssertEqual(smoothed[i], linear[i], accuracy: 1e-6)
        }
    }

    func testPeakFinding() {
        let x = [0.0, 1.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 0.0, 1.5, 0.0]
        let peaks = PhysioMath.findPeaks(x, distance: 2, prominence: 0.5)
        XCTAssertEqual(peaks, [1, 4, 9])
    }

    func testFrameStandardizationAliases() {
        let ride = Ride(columns: [
            "time": [0, 1, 2, 3],
            "power": [100, 200, 300, 400],
            "hr": [120, 130, 140, 150],
            "heat_strain_index": [0.0, 1.0, 2.0, 8.0]
        ], name: "test")
        let frame = PhysioFrame(ride: ride).standardized()
        XCTAssertEqual(frame.col("watts")?.count, 4)
        XCTAssertEqual(frame.col("watts")?[2], 300)
        XCTAssertEqual(frame.col("heartrate")?[3], 150)
        XCTAssertEqual(frame.columns["hsi"]?.last, 8.0)
        XCTAssertNil(frame.columns["core_temperature"])
    }
}
