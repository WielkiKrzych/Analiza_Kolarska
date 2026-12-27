import XCTest
@testable import AK

final class HistoryProcessingTests: XCTestCase {
    func testProcessDataInterpolatesResamplesAndSmooths() {
        let table = HistoryProcessing.processData([
            "time": [0, 1, 2],
            "watts": [100, 200, Double.nan],
            "heartrate": [120, Double.nan, 140],
        ])
        XCTAssertEqual(table.count, 3)
        XCTAssertEqual(table.values("time"), [0, 1, 2])
        XCTAssertEqual(table.values("time_min")[1], 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertEqual(table.values("watts"), [100, 200, 200])
        XCTAssertEqual(table.values("heartrate"), [120, 130, 140])
        XCTAssertEqual(table.values("watts_smooth"), [100, 150, 500.0 / 3.0])
        XCTAssertEqual(table.values("watts_smooth_5s"), [100, 150, 500.0 / 3.0])
        XCTAssertEqual(table.values("heartrate_smooth"), [120, 125, 130])
    }

    func testResampleFloorsToSecondBins() {
        let table = HistoryProcessing.processData([
            "time": [0.2, 0.5, 1.2, 1.8],
            "watts": [10, 30, 50, 70],
        ])
        XCTAssertEqual(table.count, 2)
        XCTAssertEqual(table.values("time"), [0, 1])
        XCTAssertEqual(table.values("watts"), [20, 60])
        XCTAssertEqual(table.values("time_min"), [0, 1.0 / 60.0])
    }

    func testGapIsMaskedBeforeSmoothing() {
        let table = HistoryProcessing.processData([
            "time": [0, 1, 40, 41],
            "watts": [100, 100, 200, 200],
        ])
        XCTAssertEqual(table.count, 42)
        XCTAssertEqual(table.values("watts")[0], 100)
        XCTAssertEqual(table.values("watts")[1], 100)
        XCTAssertTrue(table.values("watts")[2].isNaN)
        XCTAssertTrue(table.values("watts")[39].isNaN)
        XCTAssertEqual(table.values("watts")[40], 200)
        XCTAssertEqual(table.values("watts")[41], 200)
        // Trailing 30s rolling mean over the masked series.
        XCTAssertEqual(table.values("watts_smooth")[2], 100, accuracy: 1e-9)
        XCTAssertEqual(table.values("watts_smooth")[40], 200, accuracy: 1e-9)
    }

    func testResampleForDisplayTakesEveryFifthRowAboveThreshold() {
        let n = 10001
        let table = HistoryTable(
            columns: ["time": (0..<n).map { Double($0) }, "watts": Array(repeating: 200.0, count: n)],
            count: n
        )
        let resampled = HistoryProcessing.resampleForDisplay(table)
        XCTAssertEqual(resampled.count, 2001)
        XCTAssertEqual(resampled.values("time").first, 0)
        XCTAssertEqual(resampled.values("time")[1], 5)
        XCTAssertEqual(resampled.values("time").last, 10000)

        let small = HistoryTable(columns: ["time": [0, 1, 2], "watts": [1, 2, 3]], count: 3)
        let unchanged = HistoryProcessing.resampleForDisplay(small)
        XCTAssertEqual(unchanged.count, 3)
        XCTAssertEqual(unchanged.values("time"), [0, 1, 2])
    }

    func testNormalizedPowerMatchesCogganFormula() {
        XCTAssertEqual(HistoryProcessing.normalizedPower(Array(repeating: 200.0, count: 60)), 200.0, accuracy: 1e-9)
        let watts = [100.0, 200.0, 300.0, 400.0]
        let rolling = [100.0, 150.0, 250.0, 350.0]
        let expected = pow(rolling.map { pow($0, 4) }.reduce(0, +) / 4.0, 0.25)
        XCTAssertEqual(HistoryProcessing.normalizedPower(watts, window: 2), expected, accuracy: 1e-9)
        XCTAssertEqual(HistoryProcessing.normalizedPower([], window: 30), 0.0)
    }

    func testCalculateMetricsAveragesAndWorkAboveCP() {
        let table = HistoryTable(columns: [
            "time": [0, 1, 2],
            "watts": [300, 400, 100],
            "cadence": [80, 90, Double.nan],
            "tymeventilation": [Double.nan, Double.nan, Double.nan],
        ], count: 3)
        let metrics = HistoryProcessing.calculateMetrics(table, cp: 250)
        XCTAssertEqual(metrics.avgWatts, 800.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(metrics.avgHr, 0)
        XCTAssertEqual(metrics.avgCadence, 85)
        XCTAssertEqual(metrics.avgVent, 0)
        XCTAssertEqual(metrics.powerHr, 0)
        XCTAssertEqual(metrics.workAboveCpKj, 0.2, accuracy: 1e-9)
        XCTAssertEqual(metrics.efFactor, 0)
    }

    func testMaxRollingMeanRequiresFullWindow() {
        XCTAssertNil(HistoryProcessing.maxRollingMean([100, 200, 300], window: 5))
        XCTAssertEqual(HistoryProcessing.maxRollingMean([100, 200, 300], window: 3), 200.0)
        XCTAssertNil(HistoryProcessing.maxRollingMean([Double.nan, Double.nan, Double.nan], window: 3))
    }

    func testValidateRawMessages() {
        XCTAssertEqual(
            HistoryProcessing.validateRaw([:]),
            "Plik jest pusty lub nie udało się go wczytać."
        )

        var raw: [String: [Double]] = [
            "time": (0..<10).map { Double($0) },
            "heartrate": Array(repeating: 120.0, count: 10),
        ]
        XCTAssertEqual(HistoryProcessing.validateRaw(raw), "Plik musi zawierać kolumnę mocy ('watts').")

        raw["watts"] = Array(repeating: 200.0, count: 10)
        raw.removeValue(forKey: "time")
        XCTAssertEqual(HistoryProcessing.validateRaw(raw), "Brak wymaganej kolumny: 'time'")

        raw["time"] = (0..<5).map { Double($0) }
        raw["watts"] = Array(repeating: 200.0, count: 5)
        raw["heartrate"] = Array(repeating: 120.0, count: 5)
        XCTAssertEqual(HistoryProcessing.validateRaw(raw), "Za mało danych (5 rekordów). Minimum: 10.")

        raw["time"] = Array(repeating: Double.nan, count: 10)
        raw["watts"] = Array(repeating: 200.0, count: 10)
        XCTAssertEqual(HistoryProcessing.validateRaw(raw), "Kolumna 'time' zawiera same wartości puste (NaN).")

        raw["time"] = (0..<10).map { Double($0) }
        var watts = Array(repeating: 200.0, count: 10)
        watts[0] = 3500.0
        raw["watts"] = watts
        XCTAssertEqual(
            HistoryProcessing.validateRaw(raw),
            "Błędy walidacji danych:\nMoc maksymalna (3500 W) przekracza limit (3000 W). Sprawdź jednostki."
        )

        raw["watts"] = Array(repeating: 200.0, count: 10)
        var hr = Array(repeating: 120.0, count: 10)
        hr[0] = 260.0
        raw["heartrate"] = hr
        var cadence = Array(repeating: 90.0, count: 10)
        cadence[0] = 260.0
        raw["cadence"] = cadence
        XCTAssertEqual(
            HistoryProcessing.validateRaw(raw),
            "Błędy walidacji danych:\nTętno maksymalne (260 bpm) przekracza limit (250 bpm).\nKadencja (260 rpm) przekracza limit (250 rpm)."
        )

        raw["heartrate"] = Array(repeating: 120.0, count: 10)
        raw["cadence"] = Array(repeating: 90.0, count: 10)
        XCTAssertNil(HistoryProcessing.validateRaw(raw))
    }

    func testRideAdapterMapsContractKeys() {
        let ride = Ride(columns: [
            "time": [0, 1],
            "power": [200, 210],
            "hr": [140, 141],
            "ve": [60, 61],
            "temp": [20, 21],
        ], name: "ride.csv")
        let raw = HistoryRideAdapter.rawColumns(from: ride)
        XCTAssertEqual(raw["watts"], [200, 210])
        XCTAssertEqual(raw["heartrate"], [140, 141])
        XCTAssertEqual(raw["tymeventilation"], [60, 61])
        XCTAssertEqual(raw["temp"], [20, 21])
        XCTAssertNil(raw["power"])
        XCTAssertNil(raw["hr"])
        XCTAssertNil(raw["ve"])

        let noTime = Ride(columns: ["power": [100, 120], "cadence": [80, 82]], name: "x")
        let rawNoTime = HistoryRideAdapter.rawColumns(from: noTime)
        XCTAssertEqual(rawNoTime["time"], [0, 1])
        XCTAssertEqual(rawNoTime["watts"], [100, 120])
        XCTAssertEqual(rawNoTime["cadence"], [80, 82])
    }

    func testProcessedDisplayOfEmptyRide() {
        let empty = Ride(columns: [:], name: "")
        let table = HistoryProcessing.processedDisplay(from: empty)
        XCTAssertEqual(table.count, 0)
    }
}
