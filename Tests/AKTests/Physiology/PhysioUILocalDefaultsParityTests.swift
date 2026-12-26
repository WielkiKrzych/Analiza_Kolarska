import XCTest
import Foundation
@testable import AK

@MainActor
final class PhysioUILocalDefaultsParityTests: XCTestCase {

    private static let thermalPredictionSuffixes = [
        "target_temp", "temp_delta", "baseline_temp", "cp_baseline", "cp_degraded",
        "cp_loss_pct", "ftp_baseline", "ftp_degraded", "ftp_loss_pct",
        "w_prime_baseline", "w_prime_degraded", "w_prime_loss_pct",
        "hr_baseline", "hr_at_threshold", "hr_cost_increase",
        "tte_baseline_min", "tte_degraded_min", "tte_reduction_pct",
        "hsi_estimated", "decay_pct_per_c", "hr_increase_per_c"
    ]

    private func syntheticRide() -> Ride {
        let n = 600
        let time = (0..<n).map { Double($0) }
        let watts = (0..<n).map { 200.0 + 25.0 * sin(Double($0) / 12.0) }
        let hr = (0..<n).map { 140.0 + 6.0 * sin(Double($0) / 17.0) }
        return Ride(columns: ["time": time, "watts": watts, "heartrate": hr], name: "synthetic")
    }

    private func predictionFields(_ p: PhysioThermalPrediction) -> [String: Double] {
        return [
            "target_temp": p.targetTemp,
            "temp_delta": p.tempDelta,
            "baseline_temp": p.baselineTemp,
            "cp_baseline": p.cpBaseline,
            "cp_degraded": p.cpDegraded,
            "cp_loss_pct": p.cpLossPct,
            "ftp_baseline": p.ftpBaseline,
            "ftp_degraded": p.ftpDegraded,
            "ftp_loss_pct": p.ftpLossPct,
            "w_prime_baseline": p.wPrimeBaseline,
            "w_prime_degraded": p.wPrimeDegraded,
            "w_prime_loss_pct": p.wPrimeLossPct,
            "hr_baseline": p.hrBaseline,
            "hr_at_threshold": p.hrAtThreshold,
            "hr_cost_increase": p.hrCostIncrease,
            "tte_baseline_min": p.tteBaselineMin,
            "tte_degraded_min": p.tteDegradedMin,
            "tte_reduction_pct": p.tteReductionPct,
            "hsi_estimated": p.hsiEstimated,
            "decay_pct_per_c": p.decayPctPerC,
            "hr_increase_per_c": p.hrIncreasePerC
        ]
    }

    func testViewWidgetDefaultsMatchPythonLocalDefaults() {
        XCTAssertEqual(PhysioThermalTabView.defaultCP, 280.0)
        XCTAssertEqual(PhysioThermalTabView.defaultFTP, 275.0)
        XCTAssertEqual(PhysioThermalTabView.defaultWPrimeKJ, 20.0)
        XCTAssertEqual(PhysioThermalTabView.defaultHRThreshold, 165.0)
        XCTAssertEqual(PhysioThermalTabView.defaultHRIncreasePerC, 3.0)
        XCTAssertEqual(PhysioThermalTabView.defaultTargetTemp, 39.0)
        XCTAssertEqual(PhysioFuelingTabView.defaultDurationHours, 3.0)
        XCTAssertEqual(PhysioFuelingTabView.defaultIntensityPct, 70.0)
        XCTAssertEqual(PhysioFuelingTabView.defaultWeightKg, 75.0)
    }

    func testThermalParityAddsLocalUIDefaultsVariantAndKeepsGlobal() throws {
        var settings = Settings()
        settings.cp = 350.0
        settings.ftp = 300.0
        settings.wPrime = 18000.0
        settings.weight = 82.0
        let ride = syntheticRide()
        let out = try PhysiologyParity.metrics(
            ride: ride, settings: settings, url: URL(fileURLWithPath: "/tmp/synthetic.csv")
        )

        let globalPrefix = "physiology.thermal.prediction."
        let localPrefix = "physiology.thermal.ui_defaults.prediction."
        let globalKeys = Set(out.keys.filter { $0.hasPrefix(globalPrefix) })
        let localKeys = Set(out.keys.filter { $0.hasPrefix(localPrefix) })
        let globalSuffixes = Set(globalKeys.map { String($0.dropFirst(globalPrefix.count)) })
        let localSuffixes = Set(localKeys.map { String($0.dropFirst(localPrefix.count)) })
        let expectedSuffixes = Set(Self.thermalPredictionSuffixes)
        XCTAssertEqual(globalSuffixes, expectedSuffixes)
        XCTAssertEqual(localSuffixes, expectedSuffixes)
        XCTAssertEqual(globalKeys.count, Self.thermalPredictionSuffixes.count)
        XCTAssertEqual(localKeys.count, Self.thermalPredictionSuffixes.count)

        // Existing global-parameter comparison still reflects user settings.
        XCTAssertEqual(out[globalPrefix + "cp_baseline"] ?? .nan, 350.0, accuracy: 1e-9)
        XCTAssertEqual(out[globalPrefix + "ftp_baseline"] ?? .nan, 300.0, accuracy: 1e-9)
        XCTAssertEqual(out[globalPrefix + "w_prime_baseline"] ?? .nan, 18.0, accuracy: 1e-9)

        // Local UI-default variant uses thermal.py widget defaults (CP 280, FTP 275, W' 20 kJ).
        let decay = PhysioThermal.calculateThermalDecay(
            PhysioFrame.processed(ride: ride).standardized()
        )
        let defaultDecay = decay.isSignificant ? decay.decayPctPerC : -3.0
        let expected = PhysioThermal.predictThermalPerformance(
            cp: 280.0, ftp: 275.0, wPrime: 20.0,
            baselineHR: 165.0, targetTemp: 39.0,
            decayPctPerC: defaultDecay, hrIncreasePerC: 3.0
        )
        for (suffix, value) in predictionFields(expected) {
            XCTAssertEqual(out[localPrefix + suffix] ?? .nan, value, accuracy: 1e-9, suffix)
        }
    }

    func testFuelingParityAddsLocalUIDefaultsVariantAndKeepsGlobal() throws {
        var settings = Settings()
        settings.cp = 350.0
        settings.weight = 82.0
        let ride = syntheticRide()
        let out = try PhysiologyParity.metrics(
            ride: ride, settings: settings, url: URL(fileURLWithPath: "/tmp/synthetic.csv")
        )

        let globalPrefix = "physiology.fueling."
        let localPrefix = "physiology.fueling.ui_defaults."
        let globalKeys = Set(out.keys.filter {
            $0.hasPrefix(globalPrefix) && !$0.hasPrefix(localPrefix)
        })
        let localKeys = Set(out.keys.filter { $0.hasPrefix(localPrefix) })
        let globalSuffixes = Set(globalKeys.map { String($0.dropFirst(globalPrefix.count)) })
        let localSuffixes = Set(localKeys.map { String($0.dropFirst(localPrefix.count)) })
        XCTAssertFalse(globalSuffixes.isEmpty)
        XCTAssertEqual(localSuffixes, globalSuffixes)
        XCTAssertEqual(localKeys.count, globalKeys.count)

        // Existing global-parameter comparison still uses settings weight.
        XCTAssertEqual(out[globalPrefix + "plan.weight"] ?? .nan, 82.0, accuracy: 1e-9)
        XCTAssertEqual(out[globalPrefix + "plan.target_power"] ?? .nan, 245.0, accuracy: 1e-9)

        // Local UI-default variant uses fueling_ui.py default weight (75 kg).
        let targetPower = 350.0 * 0.7
        let plan = PhysioFueling.calculateFuelingPlan(
            durationHours: 3.0, targetPowerW: targetPower, weightKg: 75.0,
            intensityPctFTP: 0.7, heat: false, altitude: false
        )
        XCTAssertEqual(out[localPrefix + "plan.weight"] ?? .nan, 75.0, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan.target_power"] ?? .nan, plan.targetPower, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan.carb_intake_g_h"] ?? .nan, plan.carbIntakeGH, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan.sodium_mg_h"] ?? .nan, plan.sodiumMgH, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan.fluid_ml_h"] ?? .nan, plan.fluidMlH, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan.glycogen_stores_g"] ?? .nan, plan.glycogenStoresG, accuracy: 1e-9)
        XCTAssertEqual(out[localPrefix + "plan_steps.count"] ?? .nan, Double(plan.planSteps.count), accuracy: 1e-9)
        XCTAssertEqual(
            out[localPrefix + "total_carb"] ?? .nan,
            plan.planSteps.reduce(0) { $0 + $1.carbG }, accuracy: 1e-9
        )
        XCTAssertEqual(
            out[localPrefix + "carb_burn_rate_at_target"] ?? .nan,
            PhysioFueling.estimateCarbBurnRate(powerW: targetPower, weightKg: 75.0, intensityPctFTP: 0.7),
            accuracy: 1e-9
        )
        XCTAssertEqual(
            out[localPrefix + "sweat_rate_lph"] ?? .nan,
            PhysioFueling.estimateSweatRate(intensityPct: 0.7, weightKg: 75.0),
            accuracy: 1e-9
        )
        XCTAssertEqual(
            out[localPrefix + "burn_rate_zone1"] ?? .nan,
            PhysioFueling.estimateCarbBurnRate(powerW: 350.0 * 0.5, weightKg: 75.0, intensityPctFTP: 0.5),
            accuracy: 1e-9
        )
    }
}
