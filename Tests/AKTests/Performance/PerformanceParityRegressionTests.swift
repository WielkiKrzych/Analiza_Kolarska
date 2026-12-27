import XCTest
import Foundation
@testable import AK

final class AKPerformanceParityRegressionTests: XCTestCase {

    private func makeFrame(_ columns: [String: [Double]]) -> AKPerfFrame {
        let n = columns.values.map { $0.count }.max() ?? 0
        var padded: [String: [Double]] = [:]
        for (key, arr) in columns {
            padded[key] = arr.count < n ? arr + Array(repeating: Double.nan, count: n - arr.count) : arr
        }
        return AKPerfFrame(columns: padded, count: n)
    }

    private func assertWPrimeSamples(
        _ actual: [Double],
        _ expected: [Double],
        accuracy: Double = 1e-9,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (index, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(
                pair.0, pair.1, accuracy: accuracy,
                "sample \(index)", file: file, line: line
            )
        }
    }

    // MARK: - W' balance across paused (NaN) power samples

    func testWPrimeBalanceKeepsFiniteValuesAcrossNaNPowerPause() {
        let cp = 250.0
        let cap = 20000.0

        // Python reference (calculate_w_prime_fast under Numba fastmath on
        // arm64): 100 samples above CP, 50 NaN samples, 100 samples above CP.
        // A NaN sample takes the linear branch (`power_diff > 0` is false for
        // NaN), makes `curr_w` NaN, and the boundary check (`curr_w < 0` is
        // true for NaN) resets it to 0.0; subsequent above-CP samples stay at 0.
        let watts = Array(repeating: 300.0, count: 100)
            + Array(repeating: Double.nan, count: 50)
            + Array(repeating: 300.0, count: 100)
        let time = (0..<250).map { Double($0) }
        let balance = AKPerfProcessor.wPrimeBalance(
            watts: watts, time: time, cp: cp, wPrimeCap: cap
        )
        let expected = (0..<100).map { cap - 50.0 * Double($0 + 1) }
            + Array(repeating: 0.0, count: 150)
        assertWPrimeSamples(balance, expected)
        XCTAssertTrue(balance.allSatisfy { $0.isFinite })
        XCTAssertTrue(balance.allSatisfy { $0 >= 0 && $0 <= cap })

        // Resumption below CP after a NaN pause: recovery starts from the
        // reset value 0 and uses tau = tau_base * (cp / watts).
        let resumeWatts = Array(repeating: 300.0, count: 5)
            + Array(repeating: Double.nan, count: 2)
            + Array(repeating: 120.0, count: 5)
        let resumeBalance = AKPerfProcessor.wPrimeBalance(
            watts: resumeWatts,
            time: (0..<12).map { Double($0) },
            cp: cp, wPrimeCap: cap
        )
        assertWPrimeSamples(resumeBalance, [
            19950.0, 19900.0, 19850.0, 19800.0, 19750.0,
            0.0, 0.0,
            0.4, 0.799992, 1.19997600016, 1.5999520006399968, 1.999920001599984,
        ])

        // First sample NaN resets to 0.0 as well.
        let leadingNaN = AKPerfProcessor.wPrimeBalance(
            watts: [Double.nan] + Array(repeating: 300.0, count: 10),
            time: (0..<11).map { Double($0) },
            cp: cp, wPrimeCap: cap
        )
        assertWPrimeSamples(leadingNaN, Array(repeating: 0.0, count: 11))

        // Exact Python result for calculate_w_prime_fast(np.array([300., 500.,
        // np.nan, 120., np.nan]), np.arange(5.), 300., 16000.) under Numba
        // fastmath on arm64.
        let falsification = AKPerfProcessor.wPrimeBalance(
            watts: [300.0, 500.0, Double.nan, 120.0, Double.nan],
            time: (0..<5).map { Double($0) },
            cp: 300.0, wPrimeCap: 16000.0
        )
        assertWPrimeSamples(falsification, [16000.0, 15800.0, 0.0, 0.4, 0.0])
    }

    // MARK: - Gross Efficiency filters

    func testBiomechGrossEfficiencySupportsDefaultAndBroadFilters() {
        let n = 600
        let timeMin = (0..<n).map { Double($0) / 60.0 }
        let frame = makeFrame([
            "time_min": timeMin,
            "watts_smooth": Array(repeating: 80.0, count: n),
            "heartrate_smooth": Array(repeating: 140.0, count: n),
        ])
        let defaultGE = AKPerfBiomechCalculator.grossEfficiency(
            frame: frame, weight: 75, age: 35, isMale: true
        )
        XCTAssertTrue(defaultGE.hasColumns)
        XCTAssertFalse(defaultGE.hasData)

        let broadGE = AKPerfBiomechCalculator.grossEfficiency(
            frame: frame, weight: 75, age: 35, isMale: true, filter: .broad
        )
        XCTAssertTrue(broadGE.hasColumns)
        XCTAssertTrue(broadGE.hasData)
        let ee = -55.0969 + 0.6309 * 140.0 + 0.1988 * 75.0 + 0.2017 * 35.0
        let pMet = ee * 1000.0 / 60.0
        XCTAssertEqual(broadGE.avgGE, (80.0 / pMet) * 100.0, accuracy: 1e-9)
        let intervalsGE = AKPerfIntervalsCalculator.grossEfficiency(
            frame: frame, weight: 75, age: 35, isMale: true
        )
        XCTAssertEqual(broadGE.avgGE, intervalsGE.avgGE, accuracy: 1e-9)

        let lowHrFrame = makeFrame([
            "time_min": timeMin,
            "watts_smooth": Array(repeating: 80.0, count: n),
            "heartrate_smooth": Array(repeating: 105.0, count: n),
        ])
        let lowHrDefault = AKPerfBiomechCalculator.grossEfficiency(
            frame: lowHrFrame, weight: 75, age: 35, isMale: true
        )
        XCTAssertFalse(lowHrDefault.hasData)
        let lowHrBroad = AKPerfBiomechCalculator.grossEfficiency(
            frame: lowHrFrame, weight: 75, age: 35, isMale: true, filter: .broad
        )
        XCTAssertTrue(lowHrBroad.hasData)
    }

    // MARK: - Training Distribution HR zones default off

    func testTrainingDistributionDefaultOmitsHRZonesWithExplicitOption() {
        let n = 300
        let frame = makeFrame([
            "watts": Array(repeating: 150.0, count: n),
            "hr": Array(repeating: 150.0, count: n),
            "smo2": Array(repeating: 50.0, count: n),
        ])
        let defaultDist = AKPerfTrainingDistributionCalculator.calculateTrainingDistribution(
            frame: frame, cp: 280, smo2Min: 30, smo2Max: 70
        )
        XCTAssertEqual(defaultDist.power.totalSeconds, n)
        XCTAssertTrue(defaultDist.heartRate.zones.isEmpty)
        XCTAssertNil(defaultDist.heartRate.hrMaxUsed)
        XCTAssertNil(defaultDist.summary.primaryZones["heart_rate"])
        XCTAssertFalse(defaultDist.smO2.zones.isEmpty)

        let withHR = AKPerfTrainingDistributionCalculator.calculateTrainingDistribution(
            frame: frame, cp: 280, hrMax: 190, smo2Min: 30, smo2Max: 70
        )
        XCTAssertFalse(withHR.heartRate.zones.isEmpty)
        XCTAssertEqual(withHR.heartRate.hrMaxUsed, 190)
        XCTAssertEqual(withHR.heartRate.zones.reduce(0) { $0 + $1.seconds }, n)
        XCTAssertNotNil(withHR.summary.primaryZones["heart_rate"])
    }
}
