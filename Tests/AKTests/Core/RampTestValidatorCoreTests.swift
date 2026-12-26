import XCTest
@testable import AK

final class RampTestValidatorCoreTests: XCTestCase {
    private func linspace(_ start: Double, _ end: Double, _ count: Int) -> [Double] {
        guard count > 1 else { return count == 1 ? [start] : [] }
        return (0..<count).map { start + (end - start) * Double($0) / Double(count - 1) }
    }

    func testValidRampTest() {
        let report = CoreRampTestValidator.validateRampTest(
            CoreTestSupport.syntheticRamp(durationSec: 600, steps: 5)
        )
        XCTAssertEqual(report.status, .valid)
        XCTAssertGreaterThanOrEqual(report.qualityScore, 80)
        XCTAssertEqual(report.qualityScore, 100.0, accuracy: 1e-9)
        XCTAssertTrue(report.criteria.values.allSatisfy { $0 })
        XCTAssertTrue(report.isValid)
        XCTAssertFalse(report.hasWarnings)
        XCTAssertEqual(report.qualityLabel, "Wysoka")
        XCTAssertEqual(report.criteriaDetails["steps_count"]?.value ?? Double.nan, 5.0, accuracy: 1e-9)
        XCTAssertEqual(report.criteriaDetails["steps_count"]?.valueDisplay, "5 stopni")
        XCTAssertEqual(report.criteriaDetails["steps_count"]?.steps?.count, 5)
        XCTAssertEqual(
            report.criteriaDetails["monotonicity"]?.value ?? Double.nan,
            1.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(report.criteriaDetails["duration"]?.expected, "5-60 min")
    }

    func testTooShortTest() {
        let report = CoreRampTestValidator.validateRampTest(
            CoreTestSupport.syntheticRamp(durationSec: 180, steps: 2)
        )
        XCTAssertTrue(report.status == .conditional || report.status == .invalid)
        XCTAssertEqual(report.criteria["duration"], false)
        XCTAssertEqual(report.qualityScore, 65.0, accuracy: 1e-9)
        XCTAssertTrue(
            report.recommendations.contains("Test zbyt krótki (3.0 min). Minimum: 5 minut.")
        )
        XCTAssertTrue(
            report.recommendations.contains(
                "Wykryto tylko 2 stopni. Minimum: 3 dla wiarygodnej analizy."
            )
        )
    }

    func testMissingPowerColumn() {
        let ride = Ride(
            columns: [
                "time": (0..<600).map { Double($0) },
                "cadence": Array(repeating: 80.0, count: 600)
            ],
            name: "no_power.csv"
        )
        let report = CoreRampTestValidator.validateRampTest(ride)
        XCTAssertEqual(report.criteria["steps_count"], false)
        XCTAssertEqual(report.criteria["monotonicity"], false)
        XCTAssertEqual(report.criteria["power_stability"], false)
        XCTAssertEqual(report.status, .invalid)
        XCTAssertEqual(report.qualityScore, 40.0, accuracy: 1e-9)
        XCTAssertEqual(report.recommendations, ["Brak danych mocy - analiza nie będzie możliwa."])
        XCTAssertEqual(report.criteriaDetails["steps_count"]?.error, "Brak kolumny mocy")
        XCTAssertEqual(report.qualityLabel, "Niska")
    }

    func testWithDataGaps() {
        let full = CoreTestSupport.syntheticRamp(durationSec: 610, steps: 5)
        let keep = (0..<610).filter { !(100..<110).contains($0) }
        let ride = Ride(
            columns: [
                "time": keep.map { full["time"][$0] },
                "power": keep.map { full["power"][$0] },
                "cadence": keep.map { full["cadence"][$0] }
            ],
            name: "gapped.csv"
        )
        let report = CoreRampTestValidator.validateRampTest(ride)
        XCTAssertTrue(report.hasWarnings)
        XCTAssertEqual(report.criteria["data_gaps"], false)
        XCTAssertTrue(
            report.warnings.contains("Przerwa w danych: 10s. Może wpłynąć na dokładność.")
        )
        XCTAssertEqual(report.qualityScore, 85.0, accuracy: 1e-9)
        XCTAssertEqual(report.status, .conditional)
    }

    func testConditionalStatusWithNaNSpike() {
        var ride = CoreTestSupport.syntheticRamp(durationSec: 400, steps: 3)
        var power = ride["power"]
        for index in 100...110 { power[index] = .nan }
        ride.columns["power"] = power

        let report = CoreRampTestValidator.validateRampTest(ride)
        XCTAssertTrue(report.status == .valid || report.status == .conditional)
        XCTAssertTrue(report.isValid)
    }

    func testReportProperties() {
        let valid = CoreTestValidityReport(status: .valid, qualityScore: 90)
        XCTAssertTrue(valid.isValid)
        XCTAssertFalse(valid.hasWarnings)
        XCTAssertEqual(valid.qualityLabel, "Wysoka")

        let invalid = CoreTestValidityReport(status: .invalid, qualityScore: 30)
        XCTAssertFalse(invalid.isValid)
        XCTAssertEqual(invalid.qualityLabel, "Niska")

        let conditional = CoreTestValidityReport(
            status: .conditional, qualityScore: 65, warnings: ["Test warning"]
        )
        XCTAssertTrue(conditional.isValid)
        XCTAssertTrue(conditional.hasWarnings)
        XCTAssertEqual(conditional.qualityLabel, "Średnia")
    }

    func testDetectPowerSteps() {
        let power = CoreTestSupport.syntheticRamp(durationSec: 600, steps: 5)["power"]
        let steps = CoreRampTestValidator.detectPowerSteps(power)
        XCTAssertEqual(steps.count, 5)
        XCTAssertEqual(steps.first?.start, 0)
        XCTAssertEqual(steps.last?.end, 600)

        XCTAssertTrue(CoreRampTestValidator.detectPowerSteps([]).isEmpty)
        XCTAssertTrue(
            CoreRampTestValidator.detectPowerSteps(Array(repeating: 1.0, count: 20)).isEmpty
        )
    }

    func testCalculateMonotonicity() {
        let increasing = linspace(100, 400, 600)
        XCTAssertGreaterThanOrEqual(CoreRampTestValidator.calculateMonotonicity(increasing), 0.9)

        let constant = Array(repeating: 200.0, count: 600)
        XCTAssertEqual(CoreRampTestValidator.calculateMonotonicity(constant), 1.0, accuracy: 1e-9)

        let nonMonotonic = linspace(100, 250, 200)
            + linspace(250, 100, 150)
            + linspace(100, 300, 150)
        XCTAssertLessThan(CoreRampTestValidator.calculateMonotonicity(nonMonotonic), 1.0)

        XCTAssertEqual(
            CoreRampTestValidator.calculateMonotonicity(Array(repeating: 200.0, count: 10)),
            0.0
        )
    }

    func testDetectMaxGap() {
        let noGap = (0..<600).map { Double($0) }
        XCTAssertEqual(CoreRampTestValidator.detectMaxGap(noGap), 0)

        let gapped = (0..<100).map { Double($0) } + (110..<600).map { Double($0) }
        XCTAssertGreaterThanOrEqual(CoreRampTestValidator.detectMaxGap(gapped), 9)
        XCTAssertEqual(CoreRampTestValidator.detectMaxGap(gapped), 10)
    }

    func testCalculateQualityScore() {
        let allPassed = CoreRampTestValidator.calculateQualityScore(criteria: [
            "duration": true,
            "steps_count": true,
            "monotonicity": true
        ])
        XCTAssertEqual(allPassed, 100.0, accuracy: 1e-9)

        let someFailed = CoreRampTestValidator.calculateQualityScore(criteria: [
            "duration": true,
            "steps_count": false,
            "monotonicity": true
        ])
        XCTAssertLessThan(someFailed, 100.0)
        XCTAssertEqual(someFailed, 66.7, accuracy: 1e-9)

        XCTAssertEqual(CoreRampTestValidator.calculateQualityScore(criteria: [:]), 0.0)
    }
}
