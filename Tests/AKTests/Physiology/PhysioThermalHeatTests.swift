import XCTest
import Foundation
@testable import AK

final class PhysioThermalHeatTests: XCTestCase {

    func testHeatStrainZoneTimeExclusiveAndSumsTo100() {
        let frame = PhysioFrame(columns: [
            "time": [0, 1, 2, 3, 4],
            "heat_strain_index": [0.0, 0.5, 1.2, 3.5, 7.2]
        ])
        let summary = PhysioHeatStrain.calculateHeatStrainSummary(frame)
        XCTAssertNotNil(summary)
        guard let s = summary else { return }
        let totalPct = s.zonePct.values.reduce(0, +)
        XCTAssertEqual(totalPct, 100.0, accuracy: 0.1)
        XCTAssertEqual(s.zonePct[PhysioConstants.hsiZoneLabels[0]] ?? 0, 40.0, accuracy: 0.1)
        XCTAssertEqual(s.zonePct[PhysioConstants.hsiZoneLabels[1]] ?? 0, 20.0, accuracy: 0.1)
        XCTAssertEqual(s.zonePct[PhysioConstants.hsiZoneLabels[2]] ?? 0, 20.0, accuracy: 0.1)
        XCTAssertEqual(s.zonePct[PhysioConstants.hsiZoneLabels[3]] ?? 0, 20.0, accuracy: 0.1)
        XCTAssertEqual(s.peakHSI, 7.2, accuracy: 1e-9)
        XCTAssertEqual(s.timeAbove1Pct, 60.0, accuracy: 0.1)
    }

    func testHeatStrainZoneTimeUsesMeasuredIntervals() {
        let frame = PhysioFrame(columns: [
            "time": [0.0, 5.0, 10.0, 15.0],
            "heat_strain_index": [0.0, 8.0, 8.0, 0.0]
        ])
        let summary = PhysioHeatStrain.calculateHeatStrainSummary(frame)!
        XCTAssertEqual(summary.timeHighSeconds, 10.0, accuracy: 1e-9)
        XCTAssertEqual(summary.zonePct.values.reduce(0, +), 100.0, accuracy: 0.1)
    }

    func testHeatStrainOutOfRangeDropped() {
        let frame = PhysioFrame(columns: ["time": [0.0, 1.0, 2.0], "heat_strain_index": [0.0, 70.0, 8.0]])
        let summary = PhysioHeatStrain.calculateHeatStrainSummary(frame)!
        XCTAssertEqual(summary.peakHSI, 8.0, accuracy: 1e-9)
        XCTAssertEqual(summary.meanHSI, 4.0, accuracy: 1e-9)
    }

    func testHeatStrainFileWithoutHSIDoesNotInventOne() {
        let frame = PhysioFrame(columns: [
            "time": (0..<10).map { Double($0) },
            "watts": [Double](repeating: 200, count: 10),
            "core_temperature": [Double](repeating: 37.5, count: 10),
            "skin_temperature": [Double](repeating: 33.0, count: 10)
        ])
        XCTAssertNil(PhysioHeatStrain.calculateHeatStrainSummary(frame))
        XCTAssertNil(PhysioHeatStrain.validatedHSISeries(frame: frame))
        let out = PhysioThermal.calculateHeatStrainIndex(frame)
        XCTAssertNil(out.columns["hsi"])
    }

    func testHeatStrainAllInvalidReturnsNil() {
        let frame = PhysioFrame(columns: ["time": [0.0, 1.0, 2.0], "heat_strain_index": [70.0, -3.0, Double.nan]])
        XCTAssertNil(PhysioHeatStrain.calculateHeatStrainSummary(frame))
    }

    func testHeatStrainRecordedColumnWins() {
        let frame = PhysioFrame(columns: [
            "time": [0.0, 1.0],
            "heat_strain_index": [1.0, 2.0],
            "hsi": [9.0, 9.0]
        ])
        XCTAssertEqual(PhysioHeatStrain.findHSIColumn(frame), "heat_strain_index")
        let summary = PhysioHeatStrain.calculateHeatStrainSummary(frame)!
        XCTAssertEqual(summary.peakHSI, 2.0, accuracy: 1e-9)
        let out = PhysioThermal.calculateHeatStrainIndex(frame)
        XCTAssertEqual(out.columns["hsi"] ?? [], [1.0, 2.0])
    }

    func testHeatStrainLegacyAliasOrderAndAmbientTemp() {
        let raw = PhysioFrame(columns: [
            "time": [0.0, 1.0],
            "HeatStrainIndex": [1.0, 2.0],
            "hsi": [9.0, 9.0]
        ])
        XCTAssertEqual(PhysioHeatStrain.findHSIColumn(raw), "HeatStrainIndex")
        let summary = PhysioHeatStrain.calculateHeatStrainSummary(raw)!
        XCTAssertEqual(summary.peakHSI, 2.0, accuracy: 1e-9)
        let ambient = PhysioFrame(columns: ["time": [0.0], "temp": [30.0]]).standardized()
        XCTAssertTrue(ambient.columns["temp"] != nil)
        XCTAssertNil(ambient.columns["core_temperature"])
    }

    func testThermalDecayAndPrediction() {
        var time: [Double] = []; var temp: [Double] = []; var hr: [Double] = []
        for i in 0..<600 {
            let t = 37.0 + Double(i) / 600.0 * 1.5
            time.append(Double(i))
            temp.append(t)
            hr.append(130.0 + (t - 37.0) * 20.0)
        }
        let frame = PhysioFrame(columns: [
            "time": time,
            "watts": [Double](repeating: 200, count: 600),
            "heartrate": hr,
            "core_temperature_smooth": temp
        ])
        let decay = PhysioThermal.calculateThermalDecay(frame)
        XCTAssertLessThan(decay.decayPctPerC, 0)
        XCTAssertGreaterThan(decay.rSquared, 0.3)
        XCTAssertTrue(decay.isSignificant)
        XCTAssertTrue(decay.message.contains("Spadek"))
        let missing = PhysioThermal.calculateThermalDecay(PhysioFrame(columns: ["time": [0, 1]]))
        XCTAssertEqual(missing.message, "Brak wymaganych kolumn (Moc, HR, Temp)")

        let pred = PhysioThermal.predictThermalPerformance(
            cp: 280, ftp: 275, wPrime: 20, baselineHR: 165,
            targetTemp: 39.0, decayPctPerC: -3.0, hrIncreasePerC: 3.0
        )
        XCTAssertEqual(pred.tempDelta, 1.5, accuracy: 1.0)
        XCTAssertEqual(pred.cpLossPct, 4.5, accuracy: 1e-9)
        XCTAssertEqual(pred.hrCostIncrease, 4.5, accuracy: 1e-9)
        XCTAssertEqual(pred.tteReductionPct, 7.5, accuracy: 1e-9)
        XCTAssertEqual(pred.riskLevel, "moderate")
        XCTAssertEqual(pred.riskLabel, "Umiarkowane")
        XCTAssertGreaterThan(pred.hsiEstimated, 0)
        let low = PhysioThermal.predictThermalPerformance(cp: 280, ftp: 275, wPrime: 20, baselineHR: 165, targetTemp: 37.5)
        XCTAssertEqual(low.riskLevel, "low")
        XCTAssertEqual(low.tempDelta, 0.0, accuracy: 1e-9)
    }

    func testThermoregulation() {
        let n = 600
        let time = (0..<n).map { Double($0) }
        let core = time.map { 37.0 + ($0 / Double(n - 1)) * 1.8 }
        let profile = PhysioThermoregulation.analyzeThermoregulation(coreTemp: core, timeSeconds: time)
        XCTAssertEqual(profile.heatTolerance, "moderate")
        XCTAssertEqual(profile.maxCoreTemp, 38.8, accuracy: 1e-9)
        XCTAssertEqual(profile.deltaCoreTemp, 1.8, accuracy: 1e-9)
        XCTAssertNotNil(profile.timeTo38_0)
        XCTAssertNotNil(profile.timeTo38_5)
        XCTAssertFalse(profile.recommendations.isEmpty)
        XCTAssertGreaterThan(profile.confidence, 0.9)
        let poor = PhysioThermoregulation.analyzeThermoregulation(coreTemp: core, timeSeconds: time, cardiacDriftPct: 15.0)
        XCTAssertEqual(poor.heatTolerance, "poor")
        XCTAssertTrue(poor.mechanismDescription.contains("SLABA"))
        let shortProfile = PhysioThermoregulation.analyzeThermoregulation(coreTemp: [37.0, 37.1], timeSeconds: [0, 1])
        XCTAssertEqual(shortProfile.mechanismDescription, "Niewystarczajace dane temperatury do analizy.")
    }

    func testCardiacDrift() {
        let n = 600
        let time = (0..<n).map { Double($0) }
        let power = [Double](repeating: 200, count: n)
        var hr = [Double](repeating: 140, count: 300)
        hr.append(contentsOf: [Double](repeating: 160, count: 300))
        let profile = PhysioCardiacDrift.analyzeCardiacDrift(power: power, hr: hr, timeSeconds: time)
        XCTAssertLessThan(profile.deltaEfPct, -10)
        XCTAssertEqual(profile.driftClassification, "high")
        XCTAssertGreaterThan(profile.hrDriftPct, 8)
        XCTAssertEqual(profile.driftType, "cardiac")
        XCTAssertFalse(profile.trainingImplications.isEmpty)
        XCTAssertFalse(profile.mechanismDescription.isEmpty)
        XCTAssertEqual(profile.confidence, 1.0, accuracy: 1e-9)
        let constant = PhysioCardiacDrift.analyzeCardiacDrift(power: power, hr: [Double](repeating: 140, count: n), timeSeconds: time)
        XCTAssertEqual(constant.driftClassification, "minimal")
        XCTAssertEqual(constant.driftPctApprox, 0.0, accuracy: 1e-6)
        let short = PhysioCardiacDrift.analyzeCardiacDrift(power: [200, 200], hr: [140, 140], timeSeconds: [0, 1])
        XCTAssertEqual(short.mechanismDescription, "Niewystarczające dane do analizy dryfu.")
    }

    func testCardioAdvanced() {
        let n = 600
        let frame = PhysioFrame(columns: [
            "time": (0..<n).map { Double($0) },
            "watts": [Double](repeating: 200, count: n),
            "hr": [Double](repeating: 140, count: n)
        ])
        let metrics = PhysioCardioAdvanced.analyzeCardiovascular(frame)
        XCTAssertEqual(metrics.pulsePower, 200.0 / 140.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.efficiencyFactor, 200.0 / 140.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.hrDriftPct, 0.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.efficiencyStatus, "efficient")
        XCTAssertFalse(metrics.interpretation.isEmpty)
        XCTAssertFalse(metrics.recommendations.isEmpty)
        XCTAssertEqual(PhysioCardioAdvanced.calculateHRDrift(frame), 0.0, accuracy: 1e-9)
        let missing = PhysioFrame(columns: ["watts": [200, 200]])
        XCTAssertEqual(PhysioCardioAdvanced.analyzeCardiovascular(missing).interpretation, "Brak danych HR.")
    }
}

private extension PhysioCardiacDriftProfile {
    var driftPctApprox: Double { return deltaEfPct }
}
