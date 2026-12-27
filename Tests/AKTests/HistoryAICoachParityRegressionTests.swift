import XCTest
@testable import AK

/// Synthetic regression coverage for the AI Coach cardiac-drift values compared
/// against `modules/ui/ai_coach.py` in `DesktopParity`.
final class HistoryAICoachParityRegressionTests: XCTestCase {

    private func table(watts: [Double], hr: [Double]) -> HistoryTable {
        HistoryTable(
            columns: ["watts": watts, "heartrate_smooth": hr],
            count: watts.count
        )
    }

    func testCardiacDriftMatchesPythonActiveHalves() throws {
        var watts: [Double] = []
        var hr: [Double] = []
        // 301 active rows first half: 200 W / 100 bpm -> EF 2.0.
        for _ in 0..<301 {
            watts.append(200)
            hr.append(100)
        }
        // Inactive rows (watts <= 50) must not change either active half.
        for _ in 0..<25 {
            watts.append(0)
            hr.append(80)
        }
        // 301 active rows second half: 180 W / 120 bpm -> EF 1.5.
        for _ in 0..<301 {
            watts.append(180)
            hr.append(120)
        }
        for _ in 0..<25 {
            watts.append(50)
            hr.append(80)
        }

        let result = try XCTUnwrap(historyCardiacDrift(table(watts: watts, hr: hr)))
        XCTAssertEqual(result.efFirst, 2.0, accuracy: 1e-12)
        XCTAssertEqual(result.efSecond, 1.5, accuracy: 1e-12)
        XCTAssertEqual(result.decouplingPct, 25.0, accuracy: 1e-12)
    }

    func testCardiacDriftRequiresMoreThan600ActiveRows() {
        let exactly600 = table(
            watts: Array(repeating: 200.0, count: 600),
            hr: Array(repeating: 100.0, count: 600)
        )
        XCTAssertNil(historyCardiacDrift(exactly600))

        let active601 = table(
            watts: Array(repeating: 200.0, count: 601),
            hr: Array(repeating: 100.0, count: 601)
        )
        XCTAssertNotNil(historyCardiacDrift(active601))
    }

    func testCardiacDriftRequiresWattsAndHeartrateSmoothColumns() {
        let missingHR = HistoryTable(
            columns: ["watts": Array(repeating: 200.0, count: 601)],
            count: 601
        )
        XCTAssertNil(historyCardiacDrift(missingHR))

        let missingWatts = HistoryTable(
            columns: ["heartrate_smooth": Array(repeating: 100.0, count: 601)],
            count: 601
        )
        XCTAssertNil(historyCardiacDrift(missingWatts))
    }
}
