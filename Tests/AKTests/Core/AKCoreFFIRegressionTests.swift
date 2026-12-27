import XCTest
import Foundation
@testable import AK

final class AKCoreFFIRegressionTests: XCTestCase {

    // MARK: - Butterworth + filtfilt

    func testButter2LowpassCoefficientsAndFiltfilt() {
        let coeffs = akPhysioButter2Lowpass(wn: 0.1)
        XCTAssertEqual(coeffs.b.count, 3)
        XCTAssertEqual(coeffs.a.count, 3)
        XCTAssertEqual(coeffs.a[0], 1.0)

        let bSum = coeffs.b.reduce(0, +)
        let aSum = coeffs.a.reduce(0, +)
        XCTAssertEqual(bSum / aSum, 1.0, accuracy: 1e-12, "DC gain must be 1")

        let n = 200
        let constant = [Double](repeating: 3.5, count: n)
        let filteredConstant = akPhysioFiltfilt(b: coeffs.b, a: coeffs.a, x: constant, padlen: 9)
        XCTAssertEqual(filteredConstant.count, n)
        for value in filteredConstant {
            XCTAssertEqual(value, 3.5, accuracy: 1e-9)
        }

        let oscillation = (0..<n).map { $0 % 2 == 0 ? 1.0 : -1.0 }
        let filteredOscillation = akPhysioFiltfilt(b: coeffs.b, a: coeffs.a, x: oscillation, padlen: 9)
        XCTAssertEqual(filteredOscillation.count, n)
        let interior = Array(filteredOscillation.dropFirst(60).dropLast(60))
        let maxAbs = interior.map { abs($0) }.max() ?? 0
        XCTAssertLessThan(maxAbs, 1e-3, "filtfilt must suppress fast oscillation")
    }

    // MARK: - centeredRollingMean

    func testCenteredRollingMeanHonorsMinPeriods() {
        let values = [1.0, 2.0, Double.nan, 4.0, 5.0]
        let result = AKPerfMath.centeredRollingMean(values, window: 3, minPeriods: 1)
        XCTAssertEqual(result.count, 5)
        XCTAssertEqual(result[0], 1.5, accuracy: 1e-12)
        XCTAssertEqual(result[1], 1.5, accuracy: 1e-12)
        XCTAssertEqual(result[2], 3.0, accuracy: 1e-12)
        XCTAssertEqual(result[3], 4.5, accuracy: 1e-12)
        XCTAssertEqual(result[4], 4.5, accuracy: 1e-12)
    }

    func testCenteredRollingMeanMinPeriodsAboveFiniteValuesIsNaN() {
        let values = [1.0, Double.nan, 3.0]
        let result = AKPerfMath.centeredRollingMean(values, window: 3, minPeriods: 3)
        XCTAssertEqual(result.count, 3)
        for value in result {
            XCTAssertTrue(value.isNaN)
        }
    }

    // MARK: - Linear regression

    func testLinearRegressionExposesPValueAndStdErr() {
        let x = [1.0, 2.0, 3.0, 4.0, 5.0]
        let y = [2.0, 4.0, 5.0, 4.0, 5.0]
        let reg = AKPerfMath.linearRegression(x, y)
        XCTAssertEqual(reg.slope, 0.6, accuracy: 1e-12)
        XCTAssertEqual(reg.intercept, 2.2, accuracy: 1e-12)
        XCTAssertEqual(reg.r, 0.7745966692414835, accuracy: 1e-12)
        XCTAssertEqual(reg.pValue, 0.12402706265755445, accuracy: 1e-9)
        XCTAssertEqual(reg.stdErr, 0.28284271247461895, accuracy: 1e-12)
        XCTAssertEqual(reg.n, 5)
    }

    func testLinearRegressionCountsFinitePairsForN() {
        let withNaN = AKPerfMath.linearRegression(
            [1.0, 2.0, 3.0, 4.0, Double.nan],
            [2.0, 4.0, 6.0, 8.0, 10.0]
        )
        XCTAssertEqual(withNaN.n, 4)
        XCTAssertEqual(withNaN.slope, 2.0, accuracy: 1e-12)
        XCTAssertEqual(withNaN.intercept, 0.0, accuracy: 1e-12)

        let noPairs = AKPerfMath.linearRegression(
            [1.0, Double.nan],
            [Double.nan, 2.0]
        )
        XCTAssertEqual(noPairs.n, 0)
        XCTAssertTrue(noPairs.slope.isNaN)
    }

    // MARK: - Curve fitting

    func testCurveFitExpTwoPointsReturnsNil() {
        XCTAssertNil(akPhysioCurveFitExp([0.0, 1.0], [1.0, 2.0]))

        let x = (0..<10).map { Double($0) }
        let y = x.map { -2.0 * exp(-0.1 * $0) + 5.0 }
        XCTAssertNotNil(akPhysioCurveFitExp(x, y))
    }

    func testCurveFitMonoExponentialFailedFitReturnsNil() {
        XCTAssertNil(akPhysioCurveFitMonoExponential(
            [0.0, 1.0, 2.0],
            [0.0, Double.nan, 1.0],
            amplitudeGuess: 10.0
        ))
    }

    // MARK: - CP1250 import and ride name

    func testImportCP1250TetnoHeaderAndRideName() throws {
        let content = "time;tętno\n0;93\n1;95\n"
        guard let data = content.data(using: .windowsCP1250) else {
            XCTFail("windowsCP1250 encoding unavailable")
            return
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("tetno-cp1250.csv")
        try data.write(to: url)

        let ride = try RideImporter.load(url)
        XCTAssertEqual(ride["hr"], [93.0, 95.0])
        XCTAssertEqual(ride.name, "tetno-cp1250.csv")

        let akRide = try akImportCSV(path: url.path)
        XCTAssertEqual(akRide.name, "tetno-cp1250.csv")
        XCTAssertEqual(akRide.allColumns()["tętno"] ?? [], [93.0, 95.0])
    }

    func testPreprocessPreservesRideName() throws {
        var ride = try AKRide(name: "Jazda ę.csv")
        try ride.addColumn(key: "time", values: [0.0, 1.0, 2.0])
        try ride.addColumn(key: "power", values: [100.0, 110.0, 120.0])
        try ride.preprocess()
        XCTAssertEqual(ride.name, "Jazda ę.csv")
    }
}
