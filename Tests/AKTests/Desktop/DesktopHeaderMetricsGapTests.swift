import XCTest
import Foundation
@testable import AK

/// Header NP/IF/TSS must match services/session_analysis.py::calculate_header_metrics
/// when `watts` contains NaNs from recording pauses (> 30 s): pandas rolling(30,
/// min_periods=1).mean() skips NaN, and np.mean(Series) skips NaN as well
/// (Series.mean(skipna=True)), so all-NaN windows are dropped from the 4th-power mean.
final class DesktopHeaderMetricsGapTests: XCTestCase {

    // MARK: - Direct headerMetrics on a frame with a NaN pause region

    func testHeaderMetricsSkipsNaNFromAllNaNRollingWindows() {
        // 40 rows @200 W, 40 NaN rows (40 s pause), 40 rows @300 W.
        let n = 120
        var watts = [Double](repeating: 200.0, count: 40)
        watts += [Double](repeating: Double.nan, count: 40)
        watts += [Double](repeating: 300.0, count: 40)
        let df = AKDProcessed(columns: ["watts": watts], n: n)
        let cp = 280.0
        let header = AKDCalculations.headerMetrics(df, cp: cp)

        // Trailing 30-row windows:
        //   rows 0..39   -> 200 W (full pre-gap window)
        //   rows 40..68  -> 200 W (window still reaches pre-gap valid rows) -> 29 rows
        //   rows 69..79  -> NaN (window lies entirely in the NaN pause)    -> 11 rows
        //   rows 80..119 -> 300 W (post-gap)
        // np.mean(Series) skips NaN -> mean over 109 values.
        let expectedAvgPow4 = (69.0 * pow(200.0, 4.0) + 40.0 * pow(300.0, 4.0)) / 109.0
        let expectedNP = pow(expectedAvgPow4, 0.25)
        let expectedIF = expectedNP / cp
        let expectedTSS = (Double(n) * expectedNP * expectedIF) / (cp * 3600.0) * 100.0

        // Guard: the old NaN-propagating mean fell back to the plain mean (250 W).
        XCTAssertGreaterThan(abs(header.np - 250.0), 1e-6)
        XCTAssertEqual(header.np, expectedNP, accuracy: 1e-9)
        XCTAssertEqual(header.ifFactor, expectedIF, accuracy: 1e-12)
        XCTAssertEqual(header.tss, expectedTSS, accuracy: 1e-9)
    }

    // MARK: - Full pipeline with a recording pause > 30 s

    func testHeaderAndHistoryWithRecordingGapOver30s() {
        // 3 s @100 W, 37 s pause (time jumps 2 -> 40), 3 s @400 W.
        let ride = Ride(columns: [
            "time": [0.0, 1.0, 2.0, 40.0, 41.0, 42.0],
            "power": [100.0, 100.0, 100.0, 400.0, 400.0, 400.0]
        ], name: "gap_over_30s.csv")
        var settings = Settings()
        settings.cp = 280.0
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: settings)

        // Resampled 1 s frame: 3 valid rows, 37 masked gap rows, 3 valid rows (43 rows).
        let watts = pipeline.processed.col("watts") ?? []
        XCTAssertEqual(pipeline.processed.n, 43)
        XCTAssertEqual(watts.count, 43)
        for i in 0..<3 { XCTAssertEqual(watts[i], 100.0, accuracy: 1e-9) }
        for i in 3..<40 { XCTAssertTrue(watts[i].isNaN) }
        for i in 40..<43 { XCTAssertEqual(watts[i], 400.0, accuracy: 1e-9) }

        // Trailing 30-row windows (skipna):
        //   rows 0..31  -> 100 W (32 rows; rows 3..31 still see rows 0..2)
        //   rows 32..39 -> NaN (all-NaN window) -> 8 rows
        //   rows 40..42 -> 400 W (3 rows)
        // np.mean(Series) skips the 8 NaNs -> mean over 35 values.
        let cp = settings.cp
        let expectedAvgPow4 = (32.0 * pow(100.0, 4.0) + 3.0 * pow(400.0, 4.0)) / 35.0
        let expectedNP = pow(expectedAvgPow4, 0.25)
        let expectedIF = expectedNP / cp
        let expectedTSS = (43.0 * expectedNP * expectedIF) / (cp * 3600.0) * 100.0

        // Old NaN-propagating mean fell back to the skipna mean of watts (250 W).
        XCTAssertGreaterThan(abs(pipeline.header.np - 250.0), 1e-6)
        XCTAssertEqual(pipeline.header.np, expectedNP, accuracy: 1e-9)
        XCTAssertEqual(pipeline.header.ifFactor, expectedIF, accuracy: 1e-12)
        XCTAssertEqual(pipeline.header.tss, expectedTSS, accuracy: 1e-9)
        // Metrics NP already used the skipna (nanmean) path and must agree.
        XCTAssertEqual(pipeline.metrics.np, expectedNP, accuracy: 1e-9)
        // Unrelated header value stays untouched.
        XCTAssertEqual(pipeline.header.workKj, 1.5, accuracy: 1e-9)

        // History autosave record stores the same header NP/IF/TSS.
        let record = AKDSessionAutosave.record(
            fileName: "gap_over_30s.csv",
            fileHash: "test-hash",
            pipeline: pipeline,
            date: "2026-01-01"
        )
        XCTAssertEqual(record.np, expectedNP, accuracy: 1e-9)
        XCTAssertEqual(record.ifFactor, expectedIF, accuracy: 1e-12)
        XCTAssertEqual(record.tss, expectedTSS, accuracy: 1e-9)
        XCTAssertEqual(record.durationSec, 43)
    }
}
