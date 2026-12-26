import XCTest
import Foundation
@testable import AK

final class PhysioExpDmaxSolverTests: XCTestCase {

    private func repeatedPowers(_ values: [Double], _ count: Int) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(values.count * count)
        for value in values {
            for _ in 0..<count { out.append(value) }
        }
        return out
    }

    func testCurveFitExpMatchesScipyOnIncreasingExponentialWithRepeatedPowers() {
        let base = (0..<41).map { 100.0 + 5.0 * Double($0) }
        let x = repeatedPowers(base, 3)
        let y = x.map { 58.0 - 18.0 * exp(-0.006 * ($0 - 100.0)) + 0.25 * sin($0 / 9.0) }

        // scipy.optimize.curve_fit references for this synthetic array.
        let expectedA = -32.93188174322574
        let expectedB = -0.005977004271544532
        let expectedC = 58.0912456282491

        XCTAssertEqual(x.count, 123)
        guard let fit = PhysioExpDmaxSolver.curveFitExp(x, y) else {
            XCTFail("curveFitExp returned nil")
            return
        }
        XCTAssertEqual(fit.a, expectedA, accuracy: 1e-4)
        XCTAssertEqual(fit.b, expectedB, accuracy: 1e-6)
        XCTAssertEqual(fit.c, expectedC, accuracy: 1e-4)

        var ssRes = 0.0
        var ssTot = 0.0
        let meanY = PhysioMath.npMean(y)
        for i in 0..<x.count {
            let predicted = fit.a * exp(fit.b * x[i]) + fit.c
            let residual = y[i] - predicted
            let centered = y[i] - meanY
            ssRes += residual * residual
            ssTot += centered * centered
        }
        let rSquared = 1.0 - ssRes / ssTot
        XCTAssertEqual(rSquared, 0.9976803543857335, accuracy: 1e-4)
    }

    func testExpDmaxFlatRampFitMatchesScipyNotNegativeR2() {
        let base = (0..<61).map { 100.0 + 5.0 * Double($0) }
        let x = repeatedPowers(base, 4)
        let y = x.map { p -> Double in
            let sigmoid = 1.0 / (1.0 + exp(-(p - 280.0) / 30.0))
            return 70.0 - 25.0 * sigmoid + 0.35 * sin(p / 7.0)
        }
        let time = (0..<x.count).map { Double($0) }
        let frame = PhysioFrame(
            columns: ["time": time, "watts": x, "smo2": y], rowCount: x.count
        )
        let result = PhysioSmO2Breakpoints.detectExpDmax(frame)

        // scipy detect_exp_dmax references for this synthetic ramp.
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.breakpointPower ?? -1.0, 100.0, accuracy: 1e-6)
        XCTAssertEqual(result.breakpointSmO2 ?? -1.0, 70.37836024516663, accuracy: 1e-4)
        XCTAssertEqual(result.maxDistance ?? -1.0, 6.063298011819522e-15, accuracy: 1e-6)
        XCTAssertEqual(result.rSquared ?? -1.0, -6.013833875329055e-11, accuracy: 1e-6)
        XCTAssertGreaterThan(result.rSquared ?? -1.0, -1e-6)
    }

    func testDetectT2ExpDmaxMatchesScipyOnSyntheticIncreasingCurve() {
        let base = (0..<41).map { 100.0 + 5.0 * Double($0) }
        let x = repeatedPowers(base, 3)
        let y = x.map { 58.0 - 18.0 * exp(-0.006 * ($0 - 100.0)) + 0.25 * sin($0 / 9.0) }

        // scipy detect_t2_exp_dmax references for this synthetic array.
        guard let result = PhysioSmO2Breakpoints.detectT2ExpDmax(power: x, smo2: y) else {
            XCTFail("detectT2ExpDmax returned nil")
            return
        }
        XCTAssertEqual(result.t2Power, 190.0, accuracy: 1e-6)
        XCTAssertEqual(result.t2SmO2, 47.7032221444181, accuracy: 1e-4)
        XCTAssertEqual(result.distance, 1.8477909181854468, accuracy: 1e-4)
        XCTAssertEqual(result.slopeAtT2, 0.046458313048358686, accuracy: 1e-6)
        XCTAssertEqual(result.confidence, 0.85, accuracy: 1e-12)
        XCTAssertEqual(result.method, "exp_dmax")
    }

    func testDetectT2ExpDmaxMatchesScipyOnFlatRide() {
        let base = (0..<69).map { 60.0 + 5.0 * Double($0) }
        let x = repeatedPowers(base, 2)
        let y = x.map { p -> Double in
            let sigmoid = 1.0 / (1.0 + exp(-(p - 250.0) / 40.0))
            return 66.0 - 20.0 * sigmoid + 0.3 * sin(p / 11.0)
        }

        // scipy detect_t2_exp_dmax references for this flat synthetic ride.
        guard let result = PhysioSmO2Breakpoints.detectT2ExpDmax(power: x, smo2: y) else {
            XCTFail("detectT2ExpDmax returned nil")
            return
        }
        XCTAssertEqual(result.t2Power, 75.0, accuracy: 1e-6)
        XCTAssertEqual(result.t2SmO2, 65.90431839432136, accuracy: 1e-4)
        XCTAssertEqual(result.distance, 2.2831259497359176e-10, accuracy: 1e-6)
        XCTAssertEqual(result.slopeAtT2, -0.06072770114273007, accuracy: 1e-5)
    }

    func testDetectT2ExpDmaxPreservesDuplicatePowerOrder() {
        // Unsorted repeated powers: sorting x would change the first power and
        // the selected y value for equal distances.
        let x = (0..<80).map { 300.0 + 5.0 * Double((($0 * 17 + 3) % 21)) }
        XCTAssertEqual(x.first ?? -1.0, 315.0)
        XCTAssertTrue(x.indices.dropLast().contains { x[$0] > x[$0 + 1] })
        let y = x.enumerated().map { index, p -> Double in
            let sigmoid = 1.0 / (1.0 + exp(-(p - 260.0) / 35.0))
            return 72.0 - 35.0 * sigmoid + 0.4 * sin(Double(index) / 5.0)
        }

        // scipy detect_t2_exp_dmax references for this synthetic array.
        guard let result = PhysioSmO2Breakpoints.detectT2ExpDmax(power: x, smo2: y) else {
            XCTFail("detectT2ExpDmax returned nil")
            return
        }
        XCTAssertEqual(result.t2Power, 315.0, accuracy: 1e-6)
        XCTAssertEqual(result.t2SmO2, 43.02044915275165, accuracy: 1e-6)
        XCTAssertEqual(result.distance, 0.0, accuracy: 1e-6)
        XCTAssertEqual(result.slopeAtT2, -0.14180721004761665, accuracy: 1e-6)
    }

    func testRampPrefixUsesFirstMaximumWithRepeatedPowers() {
        let watts = [100.0, 200.0, 250.0, 300.0, 300.0, 300.0, 100.0, 200.0, 200.0]
        let smo2 = [70.0, 69.0, 68.0, 67.0, 66.0, 65.0, 64.0, 63.0, 62.0]
        let frame = PhysioFrame(
            columns: [
                "time": (0..<watts.count).map { Double($0) },
                "watts": watts,
                "smo2": smo2
            ],
            rowCount: watts.count
        )
        let beforePeak = PhysioSmO2Breakpoints.rampPrefix(
            frame, powerCol: "watts", includePeak: false
        )
        XCTAssertEqual(beforePeak.rowCount, 3)
        XCTAssertEqual(beforePeak.colOrEmpty("watts"), [100.0, 200.0, 250.0])
        XCTAssertEqual(beforePeak.colOrEmpty("smo2"), [70.0, 69.0, 68.0])

        let withPeak = PhysioSmO2Breakpoints.rampPrefix(
            frame, powerCol: "watts", includePeak: true
        )
        XCTAssertEqual(withPeak.rowCount, 4)
        XCTAssertEqual(withPeak.colOrEmpty("watts"), [100.0, 200.0, 250.0, 300.0])
        XCTAssertEqual(withPeak.colOrEmpty("smo2"), [70.0, 69.0, 68.0, 67.0])
    }

    func testCurveFitExpRejectsNonFiniteInputs() {
        XCTAssertNil(PhysioExpDmaxSolver.curveFitExp([], []))
        XCTAssertNil(PhysioExpDmaxSolver.curveFitExp([1.0, 2.0], [1.0]))
        XCTAssertNil(PhysioExpDmaxSolver.curveFitExp(
            [100.0, 110.0, 120.0], [60.0, Double.nan, 58.0]
        ))
        XCTAssertNil(PhysioExpDmaxSolver.curveFitExp(
            [100.0, Double.infinity, 120.0], [60.0, 59.0, 58.0]
        ))
    }
}
