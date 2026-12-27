import XCTest
import Foundation
@testable import AK

final class PhysioNutritionFuelingMiscTests: XCTestCase {

    func testFuelingEstimatesAndPlan() {
        let burn = PhysioFueling.estimateCarbBurnRate(powerW: 200, weightKg: 75, intensityPctFTP: 0.5)
        XCTAssertEqual(burn, 200.0 * 3.6 * 0.15 / 4.0, accuracy: 1e-9)
        let burnHigh = PhysioFueling.estimateCarbBurnRate(powerW: 300, weightKg: 75, intensityPctFTP: 1.2)
        XCTAssertEqual(burnHigh, 300.0 * 3.6 * 1.0 / 4.0, accuracy: 1e-9)
        let sweatBase = PhysioFueling.estimateSweatRate(intensityPct: 0.7, weightKg: 75)
        XCTAssertEqual(sweatBase, 0.5 + 0.7 * 0.8, accuracy: 1e-9)
        let sweatHot = PhysioFueling.estimateSweatRate(intensityPct: 0.7, weightKg: 75, tempC: 35, humidity: 80)
        XCTAssertGreaterThan(sweatHot, sweatBase)
        XCTAssertLessThanOrEqual(sweatHot, 2.5)

        let plan = PhysioFueling.calculateFuelingPlan(
            durationHours: 3.0, targetPowerW: 200, weightKg: 75,
            intensityPctFTP: 0.7, heat: false, altitude: false
        )
        XCTAssertEqual(plan.planSteps.count, 6)
        XCTAssertEqual(plan.glycogenStoresG, 450.0)
        let planBurn = PhysioFueling.estimateCarbBurnRate(powerW: 200, weightKg: 75, intensityPctFTP: 0.7)
        XCTAssertEqual(plan.carbIntakeGH, min(planBurn, 90.0), accuracy: 1e-9)
        XCTAssertEqual(plan.sodiumMgH, (0.5 + 0.7 * 0.8) * 800.0, accuracy: 1e-9)
        XCTAssertEqual(plan.planSteps[0].timeMin, 30.0, accuracy: 1e-9)
        let alt = PhysioFueling.calculateFuelingPlan(durationHours: 1.0, targetPowerW: 200, weightKg: 75, intensityPctFTP: 0.7, altitude: true)
        XCTAssertEqual(alt.carbIntakeGH, min(plan.carbIntakeGH + 10.0, 120.0), accuracy: 1e-9)
        let hot = PhysioFueling.calculateFuelingPlan(durationHours: 1.0, targetPowerW: 200, weightKg: 75, intensityPctFTP: 0.7, heat: true)
        XCTAssertGreaterThan(hot.fluidMlH, plan.fluidMlH * 0.3)
    }

    func testGlycogenConsumptionAndCadenceComparison() {
        let r = PhysioNutrition.calculateGlycogenConsumption(power: 280, cp: 280)
        XCTAssertGreaterThan(r.choGPerHour, 0)
        XCTAssertEqual(r.breakdown["temperature"] ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertEqual(r.breakdown["vlamax"] ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertTrue(r.warnings.isEmpty)
        let hot = PhysioNutrition.calculateGlycogenConsumption(power: 280, cp: 280, coreTemp: 39.0, occlusionIndex: 0.35)
        XCTAssertGreaterThan(hot.choGPerHour, r.choGPerHour)
        XCTAssertFalse(hot.warnings.isEmpty)
        let zero = PhysioNutrition.calculateGlycogenConsumption(power: 0, cp: 280)
        XCTAssertEqual(zero.choGPerHour, 0)
        let cmp = PhysioNutrition.compareCadenceGlycogen(power: 280, cp: 280)
        XCTAssertGreaterThan(cmp.deltaCho, 0)
        XCTAssertGreaterThan(cmp.lowCho, cmp.highCho)
        XCTAssertTrue(cmp.metabolicCostOcclusion.contains("RPM"))
    }

    func testNutritionSimulation() {
        let n = 600
        let frame = PhysioFrame(columns: [
            "time": (0..<n).map { Double($0) },
            "time_min": (0..<n).map { Double($0) / 60.0 },
            "watts": [Double](repeating: 200, count: n)
        ])
        let sim = PhysioNutrition.simulateNutrition(frame, cp: 280, carbIntakeGPH: 60, initialGlycogen: 450)
        XCTAssertEqual(sim.timeMin.count, n)
        XCTAssertGreaterThan(sim.cumulativeBurn.last!, 0)
        XCTAssertEqual(sim.cumulativeIntake.last!, 60.0 * 600.0 / 3600.0, accuracy: 1e-6)
        XCTAssertEqual(sim.burnRateSmooth.count, n)
        // burn rate at 200W: intensity 0.714 < 0.75 -> cho 0.30 + (0.714-0.55)*1.5
        let intensity = 200.0 / 280.0
        let expectedRate = 200.0 * 3.6 * (0.30 + (intensity - 0.55) * 1.5) / 4.0
        XCTAssertEqual(sim.burnRateGH[0], expectedRate, accuracy: 1e-6)
        let noWatts = PhysioNutrition.simulateNutrition(PhysioFrame(columns: ["time_min": [0, 1]]), cp: 280, carbIntakeGPH: 60, initialGlycogen: 450)
        XCTAssertTrue(noWatts.timeMin.isEmpty)
    }

    func testAerobicEfficiency() {
        let n = 600
        let power = [Double](repeating: 200, count: n)
        let hr = [Double](repeating: 140, count: n)
        let time = (0..<n).map { Double($0) }
        let eff = PhysioAerobicEfficiency.calculateSessionEfficiency(power: power, hr: hr, time: time, cp: 280)
        XCTAssertEqual(eff.overallEf, 200.0 / 140.0, accuracy: 1e-6)
        XCTAssertEqual(eff.efDeltaPct, 0.0, accuracy: 1e-6)
        XCTAssertEqual(eff.zone2Ef, 200.0 / 140.0, accuracy: 1e-6)
        XCTAssertEqual(eff.zone1Ef, 0.0, accuracy: 1e-9)
        let zeroHr = PhysioAerobicEfficiency.calculateSessionEfficiency(
            power: [Double](repeating: 200, count: 600),
            hr: [Double](repeating: 40, count: 600),
            time: time, cp: 280
        )
        XCTAssertEqual(zeroHr.overallEf, 0.0)
        var hrRise = [Double](repeating: 130, count: 150)
        hrRise.append(contentsOf: [Double](repeating: 150, count: 450))
        let drift = PhysioAerobicEfficiency.calculateSessionEfficiency(power: power, hr: hrRise, time: time, cp: 280)
        XCTAssertLessThan(drift.efDeltaPct, 0)
        let few = PhysioAerobicEfficiency.calculateSessionEfficiency(
            power: [200, 210, 190, 0, 0], hr: [140, 142, 138, 40, 30],
            time: [0, 1, 2, 3, 4], cp: 280
        )
        XCTAssertEqual(few.overallEf, 0.0)

        func session(_ ef: Double, zoneEf: Double = 0) -> PhysioSessionEfficiency {
            return PhysioSessionEfficiency(date: "2026-01-01", overallEf: ef, zone1Ef: zoneEf, zone2Ef: zoneEf, zone3Ef: zoneEf, zone4Ef: zoneEf, zone5Ef: zoneEf, efStart: ef, efEnd: ef, efDeltaPct: 0)
        }
        let improving = PhysioAerobicEfficiency.calculateEfficiencyTrend((0..<6).map { session(1.2 + Double($0) * 0.1) })
        XCTAssertEqual(improving.direction, "improving")
        XCTAssertGreaterThan(improving.overallTrendSlope, 0)
        let declining = PhysioAerobicEfficiency.calculateEfficiencyTrend((0..<6).map { session(2.0 - Double($0) * 0.1) })
        XCTAssertEqual(declining.direction, "declining")
        let insufficient = PhysioAerobicEfficiency.calculateEfficiencyTrend([session(1.5)])
        XCTAssertEqual(insufficient.direction, "insufficient_data")
        let zt = PhysioAerobicEfficiency.calculateEfficiencyTrend((0..<4).map { session(1.5, zoneEf: 0.8 + Double($0) * 0.05) })
        XCTAssertFalse(zt.zoneTrends.isEmpty)
        XCTAssertTrue(PhysioAerobicEfficiency.interpretTrend("improving").contains("Poprawa"))
        XCTAssertTrue(PhysioAerobicEfficiency.interpretTrend("declining").contains("Spadek"))
        XCTAssertTrue(PhysioAerobicEfficiency.interpretTrend("stable").contains("Stabilny"))
        XCTAssertTrue(PhysioAerobicEfficiency.interpretTrend("other").contains("Nieznany"))
    }

    func testHRVAndDFA() {
        let n = 600
        let time = (0..<n).map { Double($0) }
        let rr = (0..<n).map { 800.0 + 80.0 * sin(Double($0) * 0.4) + 20.0 * sin(Double($0) * 1.3) }
        let frame = PhysioFrame(columns: ["time": time, "rr": rr])
        let outcome = PhysioHRV.calculateDynamicDFAV2(frame, windowSec: 300, stepSec: 30, minSamplesHRV: 100)
        XCTAssertNil(outcome.error)
        XCTAssertNotNil(outcome.result)
        if let res = outcome.result {
            XCTAssertFalse(res.time.isEmpty)
            XCTAssertEqual(res.alpha1.count, res.time.count)
            XCTAssertTrue(res.alpha1.allSatisfy { $0 >= 0.2 && $0 <= 1.8 })
            XCTAssertGreaterThan(res.rmssd[0], 0)
            XCTAssertGreaterThan(res.sdnn[0], 0)
        }
        let noRR = PhysioHRV.calculateDynamicDFAV2(PhysioFrame(columns: ["time": time, "watts": [Double](repeating: 200, count: n)]))
        XCTAssertNotNil(noRR.error)
        XCTAssertNil(noRR.result)
        let tooFew = PhysioHRV.calculateDynamicDFAV2(PhysioFrame(columns: ["time": [0, 1, 2], "rr": [800, 810, 790]]))
        XCTAssertNotNil(tooFew.error)

        let qA = PhysioHRV.validateDFAQuality(windowSec: 300, dataQuality: 0.99, meanAlpha1: 1.0, windowsAnalyzed: 10)
        XCTAssertFalse(qA.isUncertain)
        XCTAssertEqual(qA.qualityGrade, "A")
        let qB = PhysioHRV.validateDFAQuality(windowSec: 300, dataQuality: 0.96, meanAlpha1: 1.0, windowsAnalyzed: 10)
        XCTAssertEqual(qB.qualityGrade, "B")
        let qAlpha = PhysioHRV.validateDFAQuality(windowSec: 300, dataQuality: 0.99, meanAlpha1: 1.7, windowsAnalyzed: 10)
        XCTAssertTrue(qAlpha.isUncertain)
        XCTAssertEqual(qAlpha.qualityGrade, "D")
        let qWin = PhysioHRV.validateDFAQuality(windowSec: 60, dataQuality: 0.99, meanAlpha1: 1.0, windowsAnalyzed: 10)
        XCTAssertTrue(qWin.isUncertain)
        XCTAssertEqual(qWin.qualityGrade, "D")
        let qShort = PhysioHRV.validateDFAQuality(windowSec: 300, dataQuality: 0.99, meanAlpha1: 1.0, windowsAnalyzed: 2)
        XCTAssertEqual(qShort.qualityGrade, "F")

        let poincare = PhysioHRV.poincare(frame)
        XCTAssertNotNil(poincare)
        XCTAssertGreaterThan(poincare?.sd1 ?? 0, 0)
        XCTAssertGreaterThan(poincare?.sd2 ?? 0, 0)
    }

    func testBiomechOcclusion() {
        let torque = (0..<100).map { 1.0 + Double($0) * 0.5 }
        let smo2 = torque.map { 80.0 - 0.5 * $0 }
        let profile = PhysioBiomechOcclusion.analyzeBiomechOcclusion(torque: torque, smo2: smo2)
        XCTAssertEqual(profile.dataPoints, 100)
        XCTAssertGreaterThan(profile.occlusionIndex, 0.3)
        XCTAssertEqual(profile.classification, "high")
        XCTAssertEqual(profile.regressionSlope, -0.5, accuracy: 1e-6)
        XCTAssertEqual(profile.regressionR2, 1.0, accuracy: 1e-6)
        XCTAssertFalse(profile.mechanismDescription.isEmpty)
        XCTAssertFalse(profile.trainingRecommendations.isEmpty)
        let short = PhysioBiomechOcclusion.analyzeBiomechOcclusion(torque: [1, 2], smo2: [50, 40])
        XCTAssertEqual(short.mechanismDescription, "Niewystarczające dane do analizy okluzji.")
        let cadence = PhysioBiomechOcclusion.minimalSafeCadence(power: 280, torqueThreshold: 40)
        XCTAssertEqual(cadence, 280.0 / (2.0 * Double.pi * 40.0) * 60.0, accuracy: 1e-6)
        XCTAssertEqual(PhysioBiomechOcclusion.minimalSafeCadence(power: 0, torqueThreshold: 40), 0.0)
    }

    func testTrainingDistribution() {
        let n = 600
        let frame = PhysioFrame(columns: [
            "time": (0..<n).map { Double($0) },
            "watts": [Double](repeating: 200, count: n),
            "hr": [Double](repeating: 140, count: n),
            "smo2": [Double](repeating: 50, count: n)
        ])
        let dist = PhysioTrainingDistribution.calculateTrainingDistribution(
            frame, cp: 280, hrMax: 190, hrRest: nil, smo2Min: 40, smo2Max: 80
        )
        XCTAssertEqual(dist.powerZones["Z2 Endurance"], 600)
        XCTAssertEqual(dist.powerZones["Z1 Recovery"], 0)
        XCTAssertEqual(dist.heartRateZones["Z4 Hard"], 600)
        XCTAssertEqual(dist.smo2Zones["Low"], 600)
        let summary = dist.summary
        XCTAssertEqual(summary.totalWorkoutTimeMin, 10.0, accuracy: 1e-9)
        let primary = summary.primaryZone["power"]
        XCTAssertEqual(primary?["zone"] as? String, "Z2 Endurance")
        XCTAssertEqual(summary.intensityDistribution["easy_percent"] ?? 0, 100.0, accuracy: 1e-9)
        XCTAssertEqual(summary.zoneBalanceScore, 0.0, accuracy: 1e-9)
        XCTAssertFalse(summary.recommendations.isEmpty)
        let hrr = PhysioTrainingDistribution.calculateHRZonesTime(frame, hrMax: 190, hrRest: 50)
        XCTAssertEqual(hrr["Z4 Hard"], 600)
        XCTAssertFalse(PhysioTrainingDistribution.getZoneColorMapping().isEmpty)
    }

    func testPhysioMaps() {
        var watts: [Double] = []
        watts.append(contentsOf: [Double](repeating: 200, count: 300))
        watts.append(contentsOf: [Double](repeating: 300, count: 300))
        let segFrame = PhysioFrame(columns: ["watts": watts])
        let segments = PhysioMaps.detectConstantPowerSegments(segFrame, tolerancePct: 5, minDurationSec: 120)
        XCTAssertGreaterThanOrEqual(segments.count, 2)
        XCTAssertEqual(segments[0].2, 200.0, accuracy: 1e-6)

        let time = (0..<600).map { Double($0) }
        let driftHR = time.map { 140.0 + $0 / 60.0 * 0.5 }
        let hrFrame = PhysioFrame(columns: ["watts": [Double](repeating: 200, count: 600), "heartrate": driftHR])
        if let analysis = PhysioMaps.trendAtConstantPower(hrFrame, powerTarget: 200, tolerancePct: 10) {
            XCTAssertNotNil(analysis.metrics.hrDriftSlope)
            XCTAssertGreaterThan(analysis.metrics.hrDriftSlope!, 0.4)
            XCTAssertLessThan(analysis.metrics.hrDriftSlope!, 0.6)
        } else {
            XCTFail("missing drift analysis")
        }
        let smo2Decline = time.map { 60.0 - $0 / 60.0 * 0.3 }
        let smo2Frame = PhysioFrame(columns: [
            "watts": [Double](repeating: 250, count: 600),
            "heartrate": [Double](repeating: 150, count: 600),
            "smo2": smo2Decline
        ])
        if let analysis = PhysioMaps.trendAtConstantPower(smo2Frame, powerTarget: 250, tolerancePct: 10) {
            XCTAssertNotNil(analysis.metrics.smo2Slope)
            XCTAssertGreaterThan(analysis.metrics.smo2Slope!, -0.35)
            XCTAssertLessThan(analysis.metrics.smo2Slope!, -0.25)
        } else {
            XCTFail("missing smo2 drift analysis")
        }
        let power = time.map { 200.0 + 60.0 * sin($0 / 40.0) }
        let hr = power.map { 100.0 + 0.3 * $0 }
        let corrFrame = PhysioFrame(columns: ["watts": power, "heartrate": hr])
        let metrics = PhysioMaps.calculateDriftMetrics(corrFrame)
        XCTAssertNotNil(metrics.correlationPowerHR)
        XCTAssertGreaterThan(metrics.correlationPowerHR!, 0.5)
        XCTAssertNil(metrics.correlationPowerSmo2)
    }

    func testPlateauDetection() {
        let dates = ["2026-01-01", "2026-01-08", "2026-01-15", "2026-01-22", "2026-01-29"]
        let values = [50.0, 50.0, 50.0, 50.0, 50.0]
        let result = PhysioPlateau.detectPlateau(values: values, dates: dates, metricName: "FTP")
        XCTAssertTrue(result.isPlateaued)
        XCTAssertNotNil(result.plateauStartDate)
        XCTAssertGreaterThan(result.confidence, 0.0)
        let short = PhysioPlateau.detectPlateau(values: [1, 2], dates: ["2026-01-01", "2026-01-02"])
        XCTAssertFalse(short.isPlateaued)
        XCTAssertEqual(short.description, "Za mało danych do analizy")
        let risingDates = ["2026-01-01", "2026-01-08", "2026-01-15", "2026-01-22", "2026-01-29"]
        let rising = PhysioPlateau.detectPlateau(values: [40, 45, 50, 55, 60], dates: risingDates)
        XCTAssertFalse(rising.isPlateaued)
        XCTAssertTrue(rising.description.contains("Trend wzrostowy"))
    }
}
