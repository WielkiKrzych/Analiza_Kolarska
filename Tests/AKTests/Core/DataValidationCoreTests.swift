import XCTest
@testable import AK

final class DataValidationCoreTests: XCTestCase {
    private func validColumns() -> [String: [Double]] {
        [
            "time": (0..<100).map { Double($0) },
            "power": Array(repeating: 200.0, count: 100),
            "hr": Array(repeating: 140.0, count: 100),
            "cadence": Array(repeating: 90.0, count: 100),
            "smo2": Array(repeating: 60.0, count: 100)
        ]
    }

    func testValidDataFrame() {
        let result = CoreDataValidation.validate(Ride(columns: validColumns(), name: "valid.csv"))
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.message, "")
    }

    func testMissingTimeColumn() {
        var columns = validColumns()
        columns.removeValue(forKey: "time")
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "no_time.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Brak wymaganej kolumny"))
    }

    func testMissingDataColumns() {
        let ride = Ride(
            columns: ["time": (0..<50).map { Double($0) }],
            name: "time_only.csv"
        )
        let result = CoreDataValidation.validate(ride)
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Brak wymaganych kolumn danych"))
    }

    func testInsufficientLength() {
        var columns = validColumns()
        for key in columns.keys {
            columns[key] = Array(columns[key]!.prefix(5))
        }
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "short.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Za mało danych"))
    }

    func testNonNumericTime() {
        var columns = validColumns()
        columns["time"] = Array(repeating: Double.nan, count: 100)
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "bad_time.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Kolumna 'time' musi być liczbowa"))
    }

    func testPowerExceedsLimit() {
        var columns = validColumns()
        var power = columns["power"]!
        power[5] = CoreConfig.validationMaxWatts + 100
        columns["power"] = power
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "power.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Moc maksymalna"))
        XCTAssertTrue(result.message.contains("przekracza limit"))
    }

    func testHeartRateExceedsLimit() {
        var columns = validColumns()
        var hr = columns["hr"]!
        hr[5] = CoreConfig.validationMaxHR + 10
        columns["hr"] = hr
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "hr.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Tętno maksymalne"))
    }

    func testCadenceExceedsLimit() {
        var columns = validColumns()
        var cadence = columns["cadence"]!
        cadence[5] = CoreConfig.validationMaxCadence + 10
        columns["cadence"] = cadence
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "cadence.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Kadencja"))
    }

    func testMultipleFailures() {
        var columns = validColumns()
        var power = columns["power"]!
        power[5] = 10_000
        columns["power"] = power
        var hr = columns["hr"]!
        hr[5] = 500
        columns["hr"] = hr
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "multi.csv"))
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("Moc maksymalna"))
        XCTAssertTrue(result.message.contains("Tętno maksymalne"))
    }

    func testCSVWithoutPowerIsRejected() {
        let ride = Ride(
            columns: [
                "time": (0..<50).map { Double($0) },
                "hr": Array(repeating: 140.0, count: 50)
            ],
            name: "no_power.csv"
        )
        let result = CoreDataValidation.validate(ride)
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.message.contains("kolumnę mocy"))
    }

    func testPowerColumnStillAccepted() {
        let ride = Ride(
            columns: [
                "time": (0..<50).map { Double($0) },
                "power": Array(repeating: 200.0, count: 50)
            ],
            name: "power_only.csv"
        )
        let result = CoreDataValidation.validate(ride)
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.message, "")
    }

    func testMalformedMixedValuesPassLikePython() {
        let columns: [String: [Double]] = [
            "time": (0..<15).map { Double($0) },
            "power": [100, .nan, 200, .nan] + Array(repeating: 100.0, count: 11),
            "hr": [120, 130, .nan, 150] + Array(repeating: 140.0, count: 11),
            "cadence": [80, 85, 90, 95] + Array(repeating: 90.0, count: 11)
        ]
        let result = CoreDataValidation.validate(Ride(columns: columns, name: "malformed.csv"))
        XCTAssertTrue(result.isValid)
    }
}
