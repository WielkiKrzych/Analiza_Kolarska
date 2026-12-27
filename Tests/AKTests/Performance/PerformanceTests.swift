import XCTest
import Foundation
import SwiftUI
import Darwin
@testable import AK

final class AKPerformanceMathTests: XCTestCase {

    private func makeFrame(_ columns: [String: [Double]]) -> AKPerfFrame {
        let n = columns.values.map { $0.count }.max() ?? 0
        var padded: [String: [Double]] = [:]
        for (key, arr) in columns {
            padded[key] = arr.count < n ? arr + Array(repeating: Double.nan, count: n - arr.count) : arr
        }
        return AKPerfFrame(columns: padded, count: n)
    }

    private func makeRide(_ columns: [String: [Double]], name: String = "test") -> Ride {
        return Ride(columns: columns, name: name)
    }

    private func currentEnv(_ key: String) -> String? {
        key.withCString { name in
            guard let raw = getenv(name) else { return nil }
            return String(cString: raw)
        }
    }

    private func setEnv(_ key: String, _ value: String?) {
        if let value {
            key.withCString { name in
                value.withCString { val in _ = setenv(name, val, 1) }
            }
        } else {
            key.withCString { name in _ = unsetenv(name) }
        }
    }

    private func withEnvironment(_ values: [String: String?], _ body: () throws -> Void) rethrows {
        let saved = values.keys.map { ($0, currentEnv($0)) }
        defer {
            for (key, value) in saved { setEnv(key, value) }
        }
        for (key, value) in values { setEnv(key, value) }
        try body()
    }

    private func makeTempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perf-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Power Duration Curve / FRI / match burns

    func testPowerDurationCurveReturnsAllDurationsAndConstantPower() {
        let frame = makeFrame(["watts": Array(repeating: 250.0, count: 600)])
        let pdc = AKPerfPowerAnalytics.powerDurationCurve(frame: frame, durations: [30, 60, 300])
        XCTAssertEqual(pdc.values.count, 3)
        XCTAssertEqual(pdc[30] ?? 0, 250, accuracy: 1)
        XCTAssertEqual(pdc[60] ?? 0, 250, accuracy: 1)
        XCTAssertEqual(pdc[300] ?? 0, 250, accuracy: 1)

        let shortFrame = makeFrame(["watts": Array(repeating: 200.0, count: 30)])
        let shortPdc = AKPerfPowerAnalytics.powerDurationCurve(frame: shortFrame, durations: [60, 300])
        XCTAssertNil(shortPdc[60])
        XCTAssertNil(shortPdc[300])
        XCTAssertEqual(shortPdc.values.count, 2)

        let empty = AKPerfFrame(columns: [:], count: 0)
        XCTAssertTrue(AKPerfPowerAnalytics.powerDurationCurve(frame: empty).values.isEmpty)
        let noWatts = makeFrame(["heartrate": [140, 141]])
        XCTAssertTrue(AKPerfPowerAnalytics.powerDurationCurve(frame: noWatts).values.isEmpty)
    }

    func testFatigueResistanceIndex() {
        XCTAssertEqual(AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: 300, mmp20min: 300), 1.0, accuracy: 1e-9)
        let amateur = AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: 350, mmp20min: 280)
        XCTAssertTrue(amateur > 0.75 && amateur < 0.85)
        XCTAssertEqual(AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: 0, mmp20min: 280), 0.0)
        XCTAssertEqual(AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: nil, mmp20min: 280), 0.0)
        XCTAssertEqual(AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: 350, mmp20min: nil), 0.0)
    }

    func testMatchBurns() {
        let cap = 20000.0
        var wBal = Array(repeating: cap, count: 600)
        for i in 0..<50 { wBal[100 + i] = cap + (cap * 0.4 - cap) * Double(i) / 49.0 }
        for i in 0..<50 { wBal[150 + i] = cap * 0.4 + (cap * 0.8 - cap * 0.4) * Double(i) / 49.0 }
        for i in 0..<50 { wBal[250 + i] = cap * 0.8 + (cap * 0.2 - cap * 0.8) * Double(i) / 49.0 }
        for i in 0..<80 { wBal[300 + i] = cap * 0.2 + (cap * 0.9 - cap * 0.2) * Double(i) / 79.0 }
        for i in 0..<50 { wBal[450 + i] = cap * 0.9 + (cap * 0.25 - cap * 0.9) * Double(i) / 49.0 }
        for i in 0..<100 { wBal[500 + i] = cap * 0.25 + (cap * 0.7 - cap * 0.25) * Double(i) / 99.0 }
        XCTAssertEqual(AKPerfPowerAnalytics.countMatchBurns(wBalance: wBal, wPrimeCapacity: cap, thresholdPct: 0.3), 2)
        XCTAssertEqual(
            AKPerfPowerAnalytics.countMatchBurns(
                wBalance: Array(repeating: cap * 0.5, count: 100), wPrimeCapacity: cap, thresholdPct: 0.3
            ), 0
        )
        XCTAssertEqual(AKPerfPowerAnalytics.countMatchBurns(wBalance: [], wPrimeCapacity: cap), 0)
        XCTAssertEqual(AKPerfPowerAnalytics.countMatchBurns(wBalance: Array(repeating: 1, count: 10), wPrimeCapacity: 0), 0)
        var custom = Array(repeating: cap, count: 200)
        for i in 50..<70 { custom[i] = cap * 0.4 }
        for i in 150..<170 { custom[i] = cap * 0.4 }
        XCTAssertEqual(AKPerfPowerAnalytics.countMatchBurns(wBalance: custom, wPrimeCapacity: cap, thresholdPct: 0.3), 0)
        XCTAssertEqual(AKPerfPowerAnalytics.countMatchBurns(wBalance: custom, wPrimeCapacity: cap, thresholdPct: 0.5), 2)
    }

    func testPowerZonesTime() {
        let watts: [Double] = (0..<600).map { Double(($0 * 37) % 400) }
        let frame = makeFrame(["watts": watts])
        let zones = AKPerfPowerAnalytics.powerZonesTime(frame: frame, cp: 280)
        XCTAssertTrue(zones.contains { $0.name == "Z1 Recovery" })
        XCTAssertTrue(zones.contains { $0.name == "Z2 Endurance" })
        XCTAssertTrue(zones.contains { $0.name == "Z4 Threshold" })
        XCTAssertEqual(zones.reduce(0) { $0 + $1.seconds }, watts.count)
        XCTAssertTrue(AKPerfPowerAnalytics.powerZonesTime(frame: frame, cp: 0).isEmpty)
        let noWatts = makeFrame(["heartrate": [140, 141]])
        XCTAssertTrue(AKPerfPowerAnalytics.powerZonesTime(frame: noWatts, cp: 280).isEmpty)
    }

    func testFriInterpretation() {
        XCTAssertTrue(AKPerfPowerAnalytics.friInterpretation(fri: 0.96).lowercased().contains("wyjątkowa"))
        XCTAssertTrue(AKPerfPowerAnalytics.friInterpretation(fri: 0.92).lowercased().contains("pro"))
        XCTAssertTrue(AKPerfPowerAnalytics.friInterpretation(fri: 0.75).lowercased().contains("sprint"))
    }

    func testEstimateTTE() {
        XCTAssertEqual(AKPerfPowerAnalytics.estimateTTE(targetPower: 350, cp: 280, wPrime: 20000), 285.7142857, accuracy: 0.01)
        XCTAssertTrue(AKPerfPowerAnalytics.estimateTTE(targetPower: 280, cp: 280, wPrime: 20000).isInfinite)
        XCTAssertEqual(AKPerfPowerAnalytics.estimateTTE(targetPower: 350, cp: 280, wPrime: 0), 0.0)
        XCTAssertTrue(AKPerfPowerAnalytics.estimateTTE(targetPower: -1, cp: 280, wPrime: 20000).isNaN)
    }

    // MARK: - W' models

    func testWPrimeFast() {
        let watts = Array(repeating: 350.0, count: 300)
        let time = (0..<300).map { Double($0) }
        let balance = AKPerfProcessor.wPrimeBalance(watts: watts, time: time, cp: 250, wPrimeCap: 20000)
        XCTAssertEqual(balance.count, 300)
        XCTAssertEqual(balance[0], 19900.0, accuracy: 1e-6)
        XCTAssertEqual(balance[299], 0.0, accuracy: 1e-6)

        let lowWatts = Array(repeating: 100.0, count: 600)
        let lowTime = (0..<600).map { Double($0) }
        let recovered = AKPerfProcessor.wPrimeBalance(watts: lowWatts, time: lowTime, cp: 250, wPrimeCap: 20000)
        XCTAssertEqual(recovered[0], 20000.0, accuracy: 1e-6)
        for i in 1..<recovered.count {
            XCTAssertGreaterThanOrEqual(recovered[i], recovered[i - 1] - 1e-9)
            XCTAssertLessThanOrEqual(recovered[i], 20000.0 + 1e-9)
        }

        let mixed = Array(repeating: 350.0, count: 100) + Array(repeating: 100.0, count: 500)
        let mixedTime = (0..<600).map { Double($0) }
        let mixedBalance = AKPerfProcessor.wPrimeBalance(watts: mixed, time: mixedTime, cp: 250, wPrimeCap: 20000)
        XCTAssertLessThan(mixedBalance[100], mixedBalance[0])
        XCTAssertGreaterThan(mixedBalance[599], mixedBalance[100])
        XCTAssertTrue(mixedBalance.allSatisfy { $0 >= 0 && $0 <= 20000 })
    }

    func testWPrimeBiexp() {
        let watts = Array(repeating: 100.0, count: 600)
        let time = (0..<600).map { Double($0) }
        let balance = AKPerfProcessor.wPrimeBiexp(watts: watts, time: time, cp: 250, wPrimeCap: 20000, sport: 0)
        XCTAssertEqual(balance.count, 600)
        XCTAssertTrue(balance.allSatisfy { $0 >= 0 && $0 <= 20000 })
        let depleting = AKPerfProcessor.wPrimeBiexp(
            watts: Array(repeating: 350.0, count: 300), time: (0..<300).map { Double($0) },
            cp: 250, wPrimeCap: 20000, sport: 0
        )
        XCTAssertLessThan(depleting[299], depleting[0])
        let unknownSport = AKPerfProcessor.wPrimeBiexp(watts: watts, time: time, cp: 250, wPrimeCap: 20000, sport: 99)
        XCTAssertEqual(unknownSport, balance)
        let mixed = Array(repeating: 350.0, count: 100) + Array(repeating: 100.0, count: 1200)
        let mixedTime = (0..<1300).map { Double($0) }
        let cycling = AKPerfProcessor.wPrimeBiexp(watts: mixed, time: mixedTime, cp: 250, wPrimeCap: 20000, sport: 0)
        let running = AKPerfProcessor.wPrimeBiexp(watts: mixed, time: mixedTime, cp: 250, wPrimeCap: 20000, sport: 1)
        XCTAssertNotEqual(cycling, running)
    }

    func testWPrimeBalanceColumnAddedAndMissingWatts() {
        var settings = Settings()
        settings.cp = 250
        settings.wPrime = 20000
        let ride = makeRide([
            "time": (0..<1200).map { Double($0) },
            "power": Array(repeating: 300.0, count: 600) + Array(repeating: 100.0, count: 600),
            "hr": Array(repeating: 140.0, count: 1200),
        ])
        let processed = AKPerfProcessor.process(ride)
        let derived = AKPerfProcessor.addDerivedColumns(plot: processed, settings: settings)
        XCTAssertEqual(derived.plot.values("w_prime_balance").count, derived.plot.count)
        XCTAssertTrue(derived.plot.values("time").count == derived.plot.count)

        let noPower = AKPerfProcessor.process(makeRide(["time": [0, 1, 2], "hr": [100, 120, 110]]))
        let noPowerDerived = AKPerfProcessor.addDerivedColumns(plot: noPower, settings: settings)
        XCTAssertTrue(noPowerDerived.plot.values("w_prime_balance").allSatisfy { $0.isNaN })
    }

    func testRecoveryScoreAndReconstitution() {
        XCTAssertEqual(AKPerfWPrimeRecovery.recoveryScore(wBalEnd: 20000, wPrimeCapacity: 20000), 100.0)
        let half = AKPerfWPrimeRecovery.recoveryScore(wBalEnd: 10000, wPrimeCapacity: 20000)
        XCTAssertTrue(half >= 45 && half <= 55)
        XCTAssertEqual(AKPerfWPrimeRecovery.recoveryScore(wBalEnd: 0, wPrimeCapacity: 0), 0.0)
        let base = AKPerfWPrimeRecovery.recoveryScore(wBalEnd: 12000, wPrimeCapacity: 20000)
        let withBonus = AKPerfWPrimeRecovery.recoveryScore(
            wBalEnd: 12000, wPrimeCapacity: 20000, timeSinceEffortSec: 1800
        )
        XCTAssertGreaterThanOrEqual(withBonus, base)
        XCTAssertTrue(AKPerfWPrimeRecovery.recoveryRecommendation(95).zone.contains("Pełna gotowość"))
        XCTAssertTrue(AKPerfWPrimeRecovery.recoveryRecommendation(75).zone.contains("Dobra gotowość"))
        XCTAssertTrue(AKPerfWPrimeRecovery.recoveryRecommendation(55).zone.contains("Częściowe odzyskanie"))
        XCTAssertTrue(AKPerfWPrimeRecovery.recoveryRecommendation(35).zone.contains("Zmęczenie"))
        XCTAssertTrue(AKPerfWPrimeRecovery.recoveryRecommendation(10).zone.contains("Wyczerpanie"))

        XCTAssertEqual(AKPerfWPrimeRecovery.estimateReconstitution(depletedPct: 50, recoveryTimeSec: 0), 50.0)
        let afterTau = AKPerfWPrimeRecovery.estimateReconstitution(depletedPct: 50, recoveryTimeSec: 400)
        XCTAssertTrue(afterTau >= 79 && afterTau <= 83)
        let afterLong = AKPerfWPrimeRecovery.estimateReconstitution(depletedPct: 50, recoveryTimeSec: 3600)
        XCTAssertGreaterThan(afterLong, 99.0)
        for pct in [0.0, 25.0, 100.0] {
            for t in [0, 60, 400, 3600] {
                let result = AKPerfWPrimeRecovery.estimateReconstitution(depletedPct: pct, recoveryTimeSec: t)
                XCTAssertTrue(result >= 0 && result <= 100)
            }
        }
    }

    func testNormalizedPowerPulseStatsAndAdvancedKPI() {
        let constant = Array(repeating: 200.0, count: 100)
        XCTAssertEqual(AKPerfSessionMetrics.normalizedPower(constant), 200.0, accuracy: 1.0)
        XCTAssertEqual(AKPerfSessionMetrics.normalizedPower([]), 0.0)
        let frame = makeFrame([
            "time": (0..<600).map { Double($0) },
            "watts": (0..<600).map { Double(180 + ($0 % 40)) },
            "heartrate": Array(repeating: 140.0, count: 600),
            "watts_smooth": Array(repeating: 200.0, count: 600),
            "heartrate_smooth": Array(repeating: 140.0, count: 600),
        ])
        let np = AKPerfSessionMetrics.normalizedPower(frame.values("watts"))
        XCTAssertGreaterThan(np, 0)
        let pulse = AKPerfPowerAnalytics.pulsePowerStats(frame: frame)
        XCTAssertTrue(pulse.avg > 0.5 && pulse.avg < 5.0)
        XCTAssertEqual(pulse.dropPct, 0.0, accuracy: 0.001)
        let (decoupling, ef) = AKPerfSessionMetrics.advancedKPI(frame)
        XCTAssertEqual(decoupling, 0.0, accuracy: 1e-9)
        XCTAssertEqual(ef, 200.0 / 140.0, accuracy: 0.001)
    }

    // MARK: - Durability / Stamina

    func testDurabilityIndex() {
        let strong = makeFrame([
            "watts": Array(repeating: 250.0, count: 1800) + Array(repeating: 245.0, count: 1800)
        ])
        let strongResult = AKPerfDurability.calculateDurabilityIndex(frame: strong, minDurationMin: 20, method: "half")
        XCTAssertTrue(strongResult.isAvailable)
        XCTAssertTrue(strongResult.index >= 90 && strongResult.index <= 100)
        XCTAssertEqual(strongResult.earlyAvg, 250, accuracy: 0.01)
        XCTAssertEqual(strongResult.lateAvg, 245, accuracy: 0.01)

        let dropping = makeFrame([
            "watts": Array(repeating: 250.0, count: 1800) + Array(repeating: 150.0, count: 1800)
        ])
        let dropHalf = AKPerfDurability.calculateDurabilityIndex(frame: dropping, minDurationMin: 20, method: "half")
        XCTAssertEqual(dropHalf.index, 60.0, accuracy: 0.1)
        let dropThird = AKPerfDurability.calculateDurabilityIndex(frame: dropping, minDurationMin: 20, method: "thirds")
        XCTAssertEqual(dropThird.index, 60.0, accuracy: 0.1)
        let dropQuarter = AKPerfDurability.calculateDurabilityIndex(frame: dropping, minDurationMin: 20, method: "quarter")
        XCTAssertEqual(dropQuarter.index, 60.0, accuracy: 0.1)
        let fallback = AKPerfDurability.calculateDurabilityIndex(frame: strong, minDurationMin: 20, method: "bogus")
        XCTAssertTrue(fallback.isAvailable && fallback.index >= 90)

        let short = makeFrame(["watts": Array(repeating: 250.0, count: 600)])
        XCTAssertFalse(AKPerfDurability.calculateDurabilityIndex(frame: short, minDurationMin: 20).isAvailable)
        let noWatts = makeFrame(["heartrate": Array(repeating: 120.0, count: 3600)])
        XCTAssertFalse(AKPerfDurability.calculateDurabilityIndex(frame: noWatts, minDurationMin: 20).isAvailable)
        let zeroEarly = makeFrame([
            "watts": Array(repeating: 0.0, count: 1800) + Array(repeating: 100.0, count: 1800)
        ])
        XCTAssertFalse(AKPerfDurability.calculateDurabilityIndex(frame: zeroEarly, minDurationMin: 20).isAvailable)
    }

    func testDurabilityInterpretation() {
        XCTAssertTrue(AKPerfDurability.interpretation(nil).contains("Brak danych"))
        XCTAssertTrue(AKPerfDurability.interpretation(98.5).contains("Fenomenalna"))
        XCTAssertTrue(AKPerfDurability.interpretation(91.0).contains("Dobra"))
        XCTAssertTrue(AKPerfDurability.interpretation(70.0).contains("Bardzo słaba"))
    }

    func testStaminaAndVlamax() {
        let score = AKPerfStamina.calculateStaminaScore(vo2max: 55, fri: 0.85, wPrime: 20000, cp: 280, weight: 75)
        XCTAssertTrue(score >= 0 && score <= 100)
        let low = AKPerfStamina.calculateStaminaScore(vo2max: 45, fri: 0.75, wPrime: 15000, cp: 220, weight: 80)
        let high = AKPerfStamina.calculateStaminaScore(vo2max: 70, fri: 0.95, wPrime: 25000, cp: 350, weight: 70)
        XCTAssertGreaterThan(high, low)
        XCTAssertEqual(AKPerfStamina.calculateStaminaScore(vo2max: 55, fri: 0.85, wPrime: 20000, cp: 280, weight: 0), 0)
        XCTAssertEqual(AKPerfStamina.calculateStaminaScore(vo2max: 55, fri: 0.85, wPrime: 20000, cp: 0, weight: 75), 0)

        let sprinter = AKPerfStamina.estimateVlamaxFromPDC(pdc: AKPerfPDC(values: [30: 600, 300: 280], durations: [30, 300]), weight: 75)
        let diesel = AKPerfStamina.estimateVlamaxFromPDC(pdc: AKPerfPDC(values: [30: 400, 300: 320], durations: [30, 300]), weight: 75)
        XCTAssertNotNil(sprinter)
        XCTAssertNotNil(diesel)
        if let s = sprinter, let d = diesel {
            XCTAssertTrue(s >= 0.2 && s <= 1.2)
            XCTAssertGreaterThan(s, d)
        }
        XCTAssertNil(AKPerfStamina.estimateVlamaxFromPDC(pdc: AKPerfPDC(values: [60: 350], durations: [60]), weight: 75))
        XCTAssertNil(AKPerfStamina.estimateVlamaxFromPDC(pdc: AKPerfPDC(values: [30: 500, 300: 320], durations: [30, 300]), weight: 0))

        XCTAssertTrue(AKPerfStamina.staminaInterpretation(85).lowercased().contains("tour"))
        XCTAssertTrue(AKPerfStamina.staminaInterpretation(42).lowercased().contains("amator"))
        XCTAssertTrue(AKPerfStamina.staminaInterpretation(25).contains("Początkujący"))
        XCTAssertTrue(AKPerfStamina.vlamaxInterpretation(1.0).lowercased().contains("sprinter"))
        XCTAssertTrue(AKPerfStamina.vlamaxInterpretation(0.35).lowercased().contains("climber"))

        let pdc = AKPerfPDC(values: [5: 600, 60: 400, 300: 320, 1200: 280], durations: [5, 60, 300, 1200])
        let aerobic = AKPerfStamina.aerobicContribution(pdc: pdc, vo2max: 55, weight: 75)
        if let long = aerobic[1200], let short = aerobic[5] { XCTAssertGreaterThan(long, short) }
        XCTAssertTrue(AKPerfStamina.aerobicContribution(pdc: AKPerfPDC(values: [:], durations: []), vo2max: 55, weight: 75).isEmpty)
        XCTAssertTrue(AKPerfStamina.aerobicContribution(pdc: pdc, vo2max: 0, weight: 75).isEmpty)
    }

    // MARK: - TTE module

    func testTTECompute() {
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: Array(repeating: 250, count: 120), targetPct: 100, ftp: 250, tolPct: 5), 120)
        let osc = [245.0, 255, 248, 252, 250]
        let oscSeries = Array(repeating: osc, count: 20).flatMap { $0 }
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: oscSeries, targetPct: 100, ftp: 250, tolPct: 5), 100)
        let multi = Array(repeating: 250.0, count: 30) + Array(repeating: 100.0, count: 10) + Array(repeating: 250.0, count: 60)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: multi, targetPct: 100, ftp: 250, tolPct: 5), 60)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: Array(repeating: 100, count: 100), targetPct: 100, ftp: 250, tolPct: 5), 0)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: [], targetPct: 100, ftp: 250, tolPct: 5), 0)
        let nanSeries = Array(repeating: 250.0, count: 30) + Array(repeating: Double.nan, count: 5) + Array(repeating: 250.0, count: 40)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: nanSeries, targetPct: 100, ftp: 250, tolPct: 5), 40)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: Array(repeating: 225, count: 60), targetPct: 90, ftp: 250, tolPct: 5), 60)
        XCTAssertEqual(AKPerfTTE.computeTTE(powerSeries: Array(repeating: 275, count: 45), targetPct: 110, ftp: 250, tolPct: 5), 45)
    }

    func testTTEResultRollingAndFormat() {
        let result = AKPerfTTE.computeTTEResult(powerSeries: Array(repeating: 250, count: 60), targetPct: 100, ftp: 250, tolPct: 5)
        XCTAssertEqual(result.tteSeconds, 60)
        XCTAssertEqual(result.targetPowerMin, 237.5, accuracy: 1e-9)
        XCTAssertEqual(result.targetPowerMax, 262.5, accuracy: 1e-9)
        let json = AKPerfTTE.exportJSON(result)
        XCTAssertTrue(json.contains("\"tte_seconds\": 60"))
        XCTAssertTrue(json.contains("\"tte_formatted\": \"01:00\""))

        let now = Date()
        let recent = ISO8601DateFormatter().string(from: now)
        let old = ISO8601DateFormatter().string(from: now.addingTimeInterval(-50 * 86400))
        let emptyStats = AKPerfTTE.rollingTTE(history: [])
        XCTAssertEqual(emptyStats.count, 0)
        let one = AKPerfTTE.rollingTTE(history: [AKPerfTTERecord(date: recent, tteSeconds: 120)])
        XCTAssertEqual(one.median, 120)
        XCTAssertEqual(one.count, 1)
        let filtered = AKPerfTTE.rollingTTE(history: [
            AKPerfTTERecord(date: recent, tteSeconds: 120),
            AKPerfTTERecord(date: old, tteSeconds: 180),
        ], windowDays: 30)
        XCTAssertEqual(filtered.count, 1)
        let stats = AKPerfTTE.rollingTTE(history: [
            AKPerfTTERecord(date: recent, tteSeconds: 60),
            AKPerfTTERecord(date: recent, tteSeconds: 120),
            AKPerfTTERecord(date: recent, tteSeconds: 180),
        ])
        XCTAssertEqual(stats.median, 120)
        XCTAssertEqual(stats.mean, 120)
        XCTAssertEqual(stats.max, 180)
        XCTAssertEqual(stats.min, 60)

        XCTAssertEqual(AKPerfTTE.formatTTE(0), "00:00")
        XCTAssertEqual(AKPerfTTE.formatTTE(30), "00:30")
        XCTAssertEqual(AKPerfTTE.formatTTE(60), "01:00")
        XCTAssertEqual(AKPerfTTE.formatTTE(3600), "60:00")
        XCTAssertEqual(AKPerfTTE.formatTTE(-10), "00:00")
    }

    // MARK: - Aerobic efficiency

    func testSessionEfficiency() {
        let n = 600
        let power = Array(repeating: 200.0, count: n)
        let hr = Array(repeating: 140.0, count: n)
        let time = (0..<n).map { Double($0) }
        let result = AKPerfAerobicEfficiency.calculateSessionEfficiency(power: power, hr: hr, time: time, cp: 280)
        XCTAssertEqual(result.overallEf, 200.0 / 140.0, accuracy: 0.01)
        XCTAssertEqual(result.efDeltaPct, 0.0, accuracy: 1e-9)

        let lowHr = AKPerfAerobicEfficiency.calculateSessionEfficiency(
            power: power, hr: Array(repeating: 40.0, count: n), time: time, cp: 280
        )
        XCTAssertEqual(lowHr.overallEf, 0.0)

        let risingHr = Array(repeating: 130.0, count: 150) + Array(repeating: 150.0, count: 450)
        let drift = AKPerfAerobicEfficiency.calculateSessionEfficiency(power: power, hr: risingHr, time: time, cp: 280)
        XCTAssertLessThan(drift.efDeltaPct, 0)

        let few = AKPerfAerobicEfficiency.calculateSessionEfficiency(
            power: [200, 210, 190, 0, 0], hr: [140, 142, 138, 40, 30],
            time: (0..<5).map { Double($0) }, cp: 280
        )
        XCTAssertEqual(few.overallEf, 0.0)
    }

    func testEfficiencyTrendAndInterpretation() {
        func session(_ ef: Double, zone: Double = 0) -> AKPerfSessionEfficiency {
            AKPerfSessionEfficiency(
                date: "2026-01-01", overallEf: ef, zone1Ef: zone, zone2Ef: zone,
                zone3Ef: zone, zone4Ef: zone, zone5Ef: zone,
                efStart: ef, efEnd: ef, efDeltaPct: 0
            )
        }
        let improving = AKPerfAerobicEfficiency.calculateEfficiencyTrend(
            sessions: (0..<6).map { session(1.2 + Double($0) * 0.1) }
        )
        XCTAssertEqual(improving.direction, "improving")
        XCTAssertGreaterThan(improving.overallTrendSlope, 0)
        let declining = AKPerfAerobicEfficiency.calculateEfficiencyTrend(
            sessions: (0..<6).map { session(2.0 - Double($0) * 0.1) }
        )
        XCTAssertEqual(declining.direction, "declining")
        let insufficient = AKPerfAerobicEfficiency.calculateEfficiencyTrend(sessions: [session(1.5)])
        XCTAssertEqual(insufficient.direction, "insufficient_data")
        let zones = AKPerfAerobicEfficiency.calculateEfficiencyTrend(
            sessions: (0..<4).map { session(1.5, zone: 0.8 + Double($0) * 0.05) }
        )
        XCTAssertNotNil(zones.zoneTrends["zone1"])

        XCTAssertTrue(AKPerfAerobicEfficiency.interpretTrend("improving").contains("Poprawa"))
        XCTAssertTrue(AKPerfAerobicEfficiency.interpretTrend("declining").contains("Spadek"))
        XCTAssertTrue(AKPerfAerobicEfficiency.interpretTrend("stable").contains("Stabilny"))
        XCTAssertTrue(AKPerfAerobicEfficiency.interpretTrend("something_else").contains("Nieznany"))
    }

    // MARK: - VO2max / extended metrics consistency

    func testVo2MaxEstimateMatchesExtendedMetrics() {
        let n = 3000
        let watts: [Double] = (0..<n).map { Double(100 + ($0 * 300) / n) }
        let hr: [Double] = (0..<n).map { Double(100 + ($0 * 80) / n) }
        var frame = makeFrame(["time": (0..<n).map { Double($0) }, "watts": watts, "heartrate": hr])
        frame.set("watts_smooth", AKPerfMath.trailingRollingMean(watts, window: 30, minPeriods: 1))
        frame.set("heartrate_smooth", AKPerfMath.trailingRollingMean(hr, window: 30, minPeriods: 1))
        let (_, ef) = AKPerfSessionMetrics.advancedKPI(frame)
        let mmp5 = AKPerfMath.nanMax(AKPerfMath.rollingMean(watts, window: 300, minPeriods: 300))
        let base = 10.8 * (mmp5 / 75.0) + 3.5
        let expected = AKPerfMath.pyRound(base / min(1.3, max(0.7, ef / 3.0)), 1)
        let actual = AKPerfSessionMetrics.vo2MaxEstimate(frame, weight: 75, efFactor: ef)
        XCTAssertEqual(actual, expected, accuracy: 0.01)
        XCTAssertEqual(AKPerfSessionMetrics.vo2MaxEstimate(frame, weight: 0, efFactor: ef), 0.0)
    }

    // MARK: - Data processing

    func testProcessDataResamplesAndSmooths() {
        let ride = makeRide([
            "time": [0.0, 1.0, 2.0],
            "power": [100.0, Double.nan, 300.0],
            "hr": [120.0, 140.0, 160.0],
            "smo2": [60.0, 62.0, 58.0],
        ])
        let frame = AKPerfProcessor.process(ride)
        XCTAssertEqual(frame.count, 3)
        XCTAssertEqual(frame.values("time"), [0, 1, 2])
        XCTAssertEqual(frame.values("time_min"), [0, 1.0 / 60.0, 2.0 / 60.0])
        XCTAssertEqual(frame.values("watts")[1], 200.0, accuracy: 0.01)
        XCTAssertTrue(frame.has("watts_smooth"))
        XCTAssertTrue(frame.has("watts_smooth_5s"))
        XCTAssertTrue(frame.has("heartrate_smooth"))
    }

    func testProcessDataFractionalStartAnchorsBinsAtFirstTimestamp() {
        let ride = makeRide([
            "time": [0.1, 0.9, 1.0, 1.9, 3.2],
            "power": [10, 20, 30, 40, 50],
        ])
        let frame = AKPerfProcessor.process(ride)
        XCTAssertEqual(frame.values("time")[0], 0.1, accuracy: 1e-9)
        XCTAssertEqual(frame.values("time").count, 4)
        XCTAssertEqual(frame.values("time")[1], 1.1, accuracy: 1e-9)
        XCTAssertEqual(frame.values("watts")[0], 20.0, accuracy: 0.001)
        XCTAssertEqual(frame.values("watts")[1], 40.0, accuracy: 0.001)
        XCTAssertEqual(frame.values("watts")[2], 45.0, accuracy: 0.001)
        XCTAssertEqual(frame.values("watts")[3], 50.0, accuracy: 0.001)
    }

    func testProcessDataMasksRecordingGaps() {
        let times = (0..<11).map { Double($0) } + (100..<111).map { Double($0) }
        let watts = Array(repeating: 200.0, count: times.count)
        let ride = makeRide(["time": times, "power": watts])
        let frame = AKPerfProcessor.process(ride)
        XCTAssertEqual(frame.count, 111)
        XCTAssertTrue(frame.values("watts")[50].isNaN)
        XCTAssertFalse(frame.values("watts")[10].isNaN)
        XCTAssertFalse(frame.values("watts")[100].isNaN)
    }

    func testAddDerivedColumnsResamplesLongAsync() {
        var settings = Settings()
        settings.cp = 250
        settings.wPrime = 20000
        let n = 10005
        let ride = makeRide(["time": (0..<n).map { Double($0) }, "power": Array(repeating: 200.0, count: n)])
        let processed = AKPerfProcessor.process(ride)
        let derived = AKPerfProcessor.addDerivedColumns(plot: processed, settings: settings)
        XCTAssertEqual(derived.plot.count, n)
        XCTAssertEqual(derived.resampled.count, (n + 4) / 5)
    }

    // MARK: - Drift maps

    func testConstantPowerSegments() {
        let frame = makeFrame([
            "watts": Array(repeating: 200.0, count: 300) + Array(repeating: 300.0, count: 300)
        ])
        let segments = AKPerfDriftMaps.detectConstantPowerSegments(frame: frame, tolerancePct: 5, minDurationSec: 120)
        XCTAssertGreaterThanOrEqual(segments.count, 2)
        XCTAssertTrue(segments[0].avgPower > 190 && segments[0].avgPower < 210)
    }

    func testTrendAtConstantPowerDetectsDrift() {
        let time = (0..<600).map { Double($0) }
        let hr = time.map { 140.0 + $0 / 60.0 * 0.5 }
        let frame = makeFrame([
            "time": time,
            "watts": Array(repeating: 200.0, count: 600),
            "heartrate": hr,
        ])
        let trend = AKPerfDriftMaps.trendAtConstantPower(frame: frame, powerTarget: 200, tolerancePct: 10)
        XCTAssertNotNil(trend)
        if let slope = trend?.metrics.hrDriftSlope {
            XCTAssertTrue(slope > 0.4 && slope < 0.6)
        } else {
            XCTFail("Missing HR drift slope")
        }

        let smo2 = time.map { 60.0 - $0 / 60.0 * 0.3 }
        let frame2 = makeFrame([
            "time": time,
            "watts": Array(repeating: 250.0, count: 600),
            "heartrate": Array(repeating: 150.0, count: 600),
            "smo2": smo2,
        ])
        let trend2 = AKPerfDriftMaps.trendAtConstantPower(frame: frame2, powerTarget: 250, tolerancePct: 10)
        XCTAssertNotNil(trend2?.metrics.smo2Slope)
        if let slope = trend2?.metrics.smo2Slope {
            XCTAssertTrue(slope > -0.35 && slope < -0.25)
        }
    }

    func testDriftMetricsAndScatters() {
        let n = 600
        let watts: [Double] = (0..<n).map { Double(150 + ($0 % 150)) }
        let hr: [Double] = watts.map { 100 + $0 * 0.3 }
        let frame = makeFrame(["watts": watts, "heartrate": hr])
        let metrics = AKPerfDriftMaps.calculateDriftMetrics(frame: frame)
        XCTAssertNotNil(metrics.correlationPowerHR)
        if let corr = metrics.correlationPowerHR { XCTAssertGreaterThan(corr, 0.5) }
        XCTAssertNil(metrics.correlationPowerSmo2)

        let scatter = AKPerfDriftMaps.scatterPowerHR(frame: frame)
        XCTAssertNotNil(scatter)
        let noHr = makeFrame(["watts": watts])
        XCTAssertNil(AKPerfDriftMaps.scatterPowerHR(frame: noHr))
        let few = makeFrame(["watts": [200, 210, 220], "heartrate": [140, 142, 144]])
        XCTAssertNil(AKPerfDriftMaps.scatterPowerHR(frame: few))
        XCTAssertNil(AKPerfDriftMaps.scatterPowerSmo2(frame: frame))

        let withSmo2 = makeFrame(["watts": watts, "smo2": watts.map { 70 - $0 * 0.05 }])
        XCTAssertNotNil(AKPerfDriftMaps.scatterPowerSmo2(frame: withSmo2))
    }

    // MARK: - Training distribution

    func testTrainingDistributionAndRecommendations() {
        let watts = Array(repeating: 150.0, count: 300) + Array(repeating: 300.0, count: 300)
        let hr = Array(repeating: 130.0, count: 300) + Array(repeating: 170.0, count: 300)
        let smo2 = Array(repeating: 60.0, count: 300) + Array(repeating: 35.0, count: 300)
        let frame = makeFrame(["watts": watts, "hr": hr, "smo2": smo2])
        let dist = AKPerfTrainingDistributionCalculator.calculateTrainingDistribution(
            frame: frame, cp: 280, hrMax: 190, hrRest: nil, smo2Min: 30, smo2Max: 70
        )
        XCTAssertEqual(dist.power.totalSeconds, 600)
        XCTAssertEqual(dist.power.zones.reduce(0) { $0 + $1.seconds }, 600)
        XCTAssertFalse(dist.heartRate.zones.isEmpty)
        XCTAssertEqual(dist.heartRate.zones.reduce(0) { $0 + $1.seconds }, 600)
        XCTAssertFalse(dist.smO2.zones.isEmpty)
        XCTAssertEqual(dist.smO2.zones.reduce(0) { $0 + $1.seconds }, 600)
        XCTAssertNotNil(dist.summary.intensityDistribution)
        XCTAssertFalse(dist.summary.recommendations.isEmpty)
        let first = AKPerfTrainingDistributionCalculator.generateTrainingRecommendations(
            AKPerfTrainingSummary(
                totalWorkoutTimeMin: 0, primaryZones: [:], zoneBalanceScore: 0,
                intensityDistribution: nil, recommendations: []
            )
        )
        XCTAssertEqual(first.first, "⚠️ Za mało danych do analizy rozkładu treningowego.")
    }

    // MARK: - CP model

    func testCPModelFit() {
        let n = 1800
        var watts = Array(repeating: 150.0, count: n)
        for start in stride(from: 300, to: 1500, by: 300) {
            for i in start..<(start + 120) { watts[i] = 320.0 }
        }
        let frame = makeFrame(["time": (0..<n).map { Double($0) }, "watts": watts])
        let model = AKPerfCPModel.fit(frame: frame, cp: 280, wPrime: 20000)
        if case .ok = model.status {
            XCTAssertTrue(model.modeledCP.isFinite)
            XCTAssertGreaterThan(model.modeledCP, 0)
            XCTAssertFalse(model.theoryPoints.isEmpty)
        } else {
            XCTFail("Expected a valid CP model fit")
        }
        let short = makeFrame(["watts": Array(repeating: 200.0, count: 100)])
        if case .tooLittleData = AKPerfCPModel.fit(frame: short, cp: 280, wPrime: 20000).status {
            // expected
        } else {
            XCTFail("Expected tooLittleData")
        }
    }

    // MARK: - HRV

    func testHRVCleanRRAndDFA() {
        XCTAssertEqual(AKPerfHRV.cleanRRValue(800), 800)
        XCTAssertEqual(AKPerfHRV.cleanRRValue(0.8), 800)
        XCTAssertEqual(AKPerfHRV.cleanRRValue(800_000), 800)
        XCTAssertTrue(AKPerfHRV.cleanRRValue(5).isNaN)

        let missing = AKPerfRawData(ride: makeRide(["time": [0, 1], "power": [100, 100]]))
        let missingResult = AKPerfHRV.calculateDynamicDFA(raw: missing)
        XCTAssertNotNil(missingResult.error)
        XCTAssertTrue(missingResult.rows.isEmpty)

        let fewRaw = AKPerfRawData(ride: makeRide([
            "time": (0..<50).map { Double($0) },
            "rr_interval": Array(repeating: 800.0, count: 50),
        ]))
        let fewResult = AKPerfHRV.calculateDynamicDFA(raw: fewRaw)
        XCTAssertTrue(fewResult.error?.contains("Za mało danych R-R") ?? false)

        let count = 700
        var times: [Double] = []
        var rr: [Double] = []
        var t = 0.0
        for i in 0..<count {
            let value = 800.0 + 25.0 * sin(Double(i) / 7.0) + 10.0 * cos(Double(i) / 13.0)
            rr.append(value)
            times.append(t)
            t += value / 1000.0
        }
        let raw = AKPerfRawData(ride: makeRide(["time": times, "rr_interval": rr]))
        let result = AKPerfHRV.calculateDynamicDFA(raw: raw)
        XCTAssertNil(result.error)
        XCTAssertFalse(result.rows.isEmpty)
        XCTAssertTrue(result.rows.allSatisfy { $0.alpha1 >= 0.2 && $0.alpha1 <= 1.8 })
    }

    // MARK: - Biomechanics

    func testTorqueBinsPulsePowerAndGrossEfficiency() {
        let n = 200
        var torque: [Double] = []
        var smo2: [Double] = []
        for i in 0..<n {
            torque.append(10.0 + Double(i % 10) * 2.0)
            smo2.append(70.0 - Double(i % 10) * 0.5)
        }
        let frame = makeFrame(["torque": torque, "smo2": smo2])
        let bins = AKPerfBiomechCalculator.torqueSmO2Bins(frame: frame)
        XCTAssertNotNil(bins)
        if let bins = bins {
            XCTAssertFalse(bins.bins.isEmpty)
            for i in 0..<bins.bins.count {
                XCTAssertEqual(bins.upper[i], bins.means[i] + bins.stds[i], accuracy: 1e-9)
                XCTAssertEqual(bins.lower[i], bins.means[i] - bins.stds[i], accuracy: 1e-9)
            }
        }

        let timeMin = (0..<600).map { Double($0) / 60.0 }
        let wattsSmooth = Array(repeating: 200.0, count: 600)
        let hrSmooth = Array(repeating: 140.0, count: 600)
        let resampled = makeFrame([
            "time_min": timeMin,
            "watts_smooth": wattsSmooth,
            "heartrate_smooth": hrSmooth,
        ])
        let pulse = AKPerfBiomechCalculator.pulsePower(frame: resampled)
        XCTAssertTrue(pulse.hasColumns && pulse.hasData)
        XCTAssertEqual(pulse.avgPulsePower, 200.0 / 140.0, accuracy: 0.01)
        XCTAssertEqual(pulse.totalDrop, 0.0, accuracy: 0.01)

        let ge = AKPerfBiomechCalculator.grossEfficiency(frame: resampled, weight: 75, age: 35, isMale: true)
        XCTAssertTrue(ge.hasColumns && ge.hasData)
        let ee = -55.0969 + 0.6309 * 140.0 + 0.1988 * 75.0 + 0.2017 * 35.0
        let pMet = ee * 1000.0 / 60.0
        XCTAssertEqual(ge.avgGE, (200.0 / pMet) * 100.0, accuracy: 0.01)
    }

    func testBiomechOcclusionAnalysis() {
        var torque: [Double] = []
        var smo2: [Double] = []
        for i in 0..<100 {
            torque.append(5.0 + Double(i) * 0.5)
            smo2.append(75.0 - Double(i) * 0.4)
        }
        let profile = AKPerfBiomechOcclusion.analyze(torque: torque, smo2: smo2)
        XCTAssertEqual(profile.dataPoints, 100)
        XCTAssertLessThan(profile.regressionSlope, 0)
        XCTAssertTrue(["low", "moderate", "high"].contains(profile.classification))
        XCTAssertFalse(profile.mechanismDescription.isEmpty)
        XCTAssertFalse(profile.trainingRecommendations.isEmpty)
        let empty = AKPerfBiomechOcclusion.analyze(torque: [1, 2], smo2: [50, 50])
        XCTAssertTrue(empty.mechanismDescription.contains("Niewystarczające"))
        XCTAssertEqual(AKPerfBiomechOcclusion.minimalSafeCadence(power: 300, torqueThreshold: 0), 0)
    }

    // MARK: - Contract / dispatch smoke

    func testPerformanceEnumContractAndEmptyRide() {
        XCTAssertTrue(Performance.tabs.contains("power"))
        XCTAssertTrue(Performance.tabs.contains("tte"))
        XCTAssertTrue(Performance.tabs.contains("training_distribution"))
        let emptyRide = Ride(columns: [:], name: "empty")
        let settings = Settings()
        for tab in Performance.tabs {
            _ = Performance.view(tab, ride: emptyRide, settings: settings, onLoad: { _ in })
        }
        XCTAssertEqual(Performance.normalize("🔋 Power"), "power")
        XCTAssertEqual(Performance.normalize("Moc w czasie"), "power_trends")
        XCTAssertTrue(Performance.tabs.contains("intervals"))
        XCTAssertEqual(Performance.title("intervals"), "🔁 Intervals")
        XCTAssertEqual(Performance.normalize("🔁 Intervals"), "intervals")
    }

    // MARK: - Intervals tab (modules/ui/intervals_ui.py)

    func testIntervalsTabCalculationsFollowIntervalsUI() {
        let n = 600
        let timeMin = (0..<n).map { Double($0) / 60.0 }
        let frame = makeFrame([
            "time_min": timeMin,
            "watts_smooth": Array(repeating: 80.0, count: n),
            "heartrate_smooth": Array(repeating: 140.0, count: n),
        ])

        let pulse = AKPerfIntervalsCalculator.pulsePower(frame: frame)
        XCTAssertTrue(pulse.hasColumns)
        XCTAssertTrue(pulse.hasData)
        XCTAssertEqual(pulse.avgPulsePower, 80.0 / 140.0, accuracy: 1e-9)
        XCTAssertEqual(pulse.totalDrop, 0.0, accuracy: 1e-9)

        // intervals_ui.py uses watts > 40 (and no HR > 110 check), unlike biomech.py.
        let ge = AKPerfIntervalsCalculator.grossEfficiency(
            frame: frame, weight: 75, age: 35, isMale: true
        )
        XCTAssertTrue(ge.hasColumns)
        XCTAssertTrue(ge.hasData)
        let ee = -55.0969 + 0.6309 * 140.0 + 0.1988 * 75.0 + 0.2017 * 35.0
        let pMet = ee * 1000.0 / 60.0
        XCTAssertEqual(ge.avgGE, (80.0 / pMet) * 100.0, accuracy: 1e-9)
        XCTAssertTrue(ge.hasTrend)
        XCTAssertEqual(ge.totalDriftGE, 0.0, accuracy: 1e-9)

        let biomechGE = AKPerfBiomechCalculator.grossEfficiency(
            frame: frame, weight: 75, age: 35, isMale: true
        )
        XCTAssertNotEqual(biomechGE.hasData, ge.hasData)

        // Low HR is accepted by the Intervals GE mask (Keytel still gives 5-35%).
        let lowHrFrame = makeFrame([
            "time_min": timeMin,
            "watts_smooth": Array(repeating: 80.0, count: n),
            "heartrate_smooth": Array(repeating: 105.0, count: n),
        ])
        let lowHrGE = AKPerfIntervalsCalculator.grossEfficiency(
            frame: lowHrFrame, weight: 75, age: 35, isMale: true
        )
        XCTAssertTrue(lowHrGE.hasData)
        XCTAssertFalse(AKPerfBiomechCalculator.grossEfficiency(
            frame: lowHrFrame, weight: 75, age: 35, isMale: true
        ).hasData)

        let missing = makeFrame(["time_min": timeMin])
        XCTAssertFalse(AKPerfIntervalsCalculator.pulsePower(frame: missing).hasColumns)
        XCTAssertFalse(AKPerfIntervalsCalculator.grossEfficiency(
            frame: missing, weight: 75, age: 35, isMale: true
        ).hasColumns)
    }

    func testIntervalsTabBuildsView() {
        let n = 300
        let ride = makeRide([
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 140.0, count: n),
        ], name: "intervals.csv")
        var settings = Settings()
        settings.weight = 75
        settings.cp = 280
        _ = Performance.view("intervals", ride: ride, settings: settings, onLoad: { _ in })
        _ = Performance.view("intervals", ride: Ride(columns: [:], name: "empty"), settings: settings, onLoad: { _ in })
    }

    // MARK: - Power Trends store path (same DB as HistoryPaths.dbURL)

    func testPowerTrendsStoreReadsHistoryDatabaseFromSharedPath() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = dir.appendingPathComponent("base", isDirectory: true)
        let today = HistoryDates.formatToday("yyyy-MM-dd")

        try withEnvironment([
            "AK_BASE_DIR": base.path,
            "AK_DB_PATH": nil,
            "AK_REPO_DIR": dir.path,
        ]) {
            let expected = base
                .appendingPathComponent("data", isDirectory: true)
                .appendingPathComponent("training_history.db")
                .path
            XCTAssertEqual(AKPerfPowerTrendsStore.candidatePaths(), [expected])
            XCTAssertNil(AKPerfPowerTrendsStore.resolveDatabasePath())

            let store = try HistorySessionStore()
            XCTAssertEqual(store.dbPath.path, expected)
            try store.addSession(HistorySessionRecord(
                date: today,
                filename: "ride.csv",
                mmp5s: 800.0,
                mmp1m: 450.0,
                mmp5m: 320.0,
                mmp20m: 280.0,
                fileHash: "hash-intervals-store"
            ))

            XCTAssertEqual(AKPerfPowerTrendsStore.resolveDatabasePath(), expected)
            let sessions = try AKPerfPowerTrendsStore.loadSessions(days: 3650)
            XCTAssertEqual(sessions.count, 1)
            XCTAssertEqual(sessions.first?.date, today)
            XCTAssertEqual(sessions.first?.mmp5s ?? -1, 800.0, accuracy: 1e-9)
            XCTAssertEqual(sessions.first?.mmp1m ?? -1, 450.0, accuracy: 1e-9)
            XCTAssertEqual(sessions.first?.mmp5m ?? -1, 320.0, accuracy: 1e-9)
            XCTAssertEqual(sessions.first?.mmp20m ?? -1, 280.0, accuracy: 1e-9)
        }
    }

    func testPowerTrendsStoreHonorsExplicitDatabasePathOverride() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let custom = dir.appendingPathComponent("custom/training_history.db")
        let today = HistoryDates.formatToday("yyyy-MM-dd")

        try withEnvironment([
            "AK_DB_PATH": custom.path,
            "AK_BASE_DIR": nil,
        ]) {
            XCTAssertEqual(AKPerfPowerTrendsStore.candidatePaths(), [custom.path])
            XCTAssertNil(AKPerfPowerTrendsStore.resolveDatabasePath())
            let store = try HistorySessionStore()
            XCTAssertEqual(store.dbPath.path, custom.path)
            try store.addSession(HistorySessionRecord(
                date: today,
                filename: "custom.csv",
                mmp5s: 900.0,
                fileHash: "hash-intervals-custom"
            ))
            XCTAssertEqual(AKPerfPowerTrendsStore.resolveDatabasePath(), custom.path)
            let sessions = try AKPerfPowerTrendsStore.loadSessions(days: 3650)
            XCTAssertEqual(sessions.count, 1)
            XCTAssertEqual(sessions.first?.mmp5s ?? -1, 900.0, accuracy: 1e-9)
        }
    }

    func testTabViewsBuildWithSyntheticRide() {
        let n = 1300
        let time = (0..<n).map { Double($0) }
        let power = time.map { 180.0 + 80.0 * sin($0 / 120.0) }
        let hr = time.map { 120.0 + 40.0 * sin($0 / 150.0) }
        let ride = makeRide([
            "time": time,
            "power": power,
            "hr": hr,
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": time.map { 65.0 - 10.0 * sin($0 / 200.0) },
            "torque": time.map { 20.0 + 5.0 * cos($0 / 90.0) },
            "thb": Array(repeating: 12.0, count: n),
        ], name: "synthetic.csv")
        var settings = Settings()
        settings.cp = 280
        settings.wPrime = 20000
        settings.weight = 75
        settings.ftp = 280
        settings.maxHR = 190
        for tab in Performance.tabs {
            _ = Performance.view(tab, ride: ride, settings: settings, onLoad: { _ in })
        }
    }
}
