import XCTest
import Foundation
@testable import AK

final class PhysioSmO2Tests: XCTestCase {

    func testNormalizeSmo2Series() {
        let data = [40.0, 50.0, 60.0, 70.0, 80.0]
        let norm = PhysioKinetics.normalizeSmo2Series(data)
        XCTAssertGreaterThanOrEqual(norm.min()!, 0.0)
        XCTAssertLessThanOrEqual(norm.max()!, 1.0)
        XCTAssertGreaterThanOrEqual(norm[2], 0.4)
        XCTAssertLessThanOrEqual(norm[2], 0.6)
        let withOutlier = PhysioKinetics.normalizeSmo2Series([10.0, 40, 50, 60, 70, 80, 100])
        XCTAssertGreaterThanOrEqual(withOutlier.min()!, 0.0)
        XCTAssertLessThanOrEqual(withOutlier.max()!, 1.0)
        let flat = PhysioKinetics.normalizeSmo2Series([50, 50, 50])
        XCTAssertTrue(flat.allSatisfy { $0 == 0.5 })
    }

    func testTrendDetection() {
        let time = (0..<100).map { Double($0) }
        let rapidDeox = time.map { 100.0 - 0.1 * $0 }
        let resA = PhysioKinetics.detectSmo2Trend(time, rapidDeox)
        XCTAssertTrue(resA.category.contains("deoksygenacja") || resA.category.contains("Deoksygenacja"))
        let stable = time.map { 50.0 + 0.001 * sin($0) }
        let resB = PhysioKinetics.detectSmo2Trend(time, stable)
        XCTAssertTrue(resB.category.contains("Równowaga") || resB.category.contains("Stabilny"))
        let reox = time.map { 40.0 + 0.06 * $0 }
        let resC = PhysioKinetics.detectSmo2Trend(time, reox)
        XCTAssertTrue(resC.category.lowercased().contains("reoksygenacja"))
        let short = PhysioKinetics.detectSmo2Trend([0, 1], [1, 2])
        XCTAssertTrue(short.category.contains("Niewystarczające"))
    }

    private func contextWindow(wattsSlope: Double, cadence: Double, smo2Slope: Double) -> PhysioFrame {
        let time = (0..<60).map { Double($0) }
        let watts = time.map { 200.0 + wattsSlope * $0 }
        let hr = time.map { _ in 140.0 }
        let cad = time.map { _ in cadence }
        let smo2 = time.map { 0.8 + smo2Slope * $0 }
        return PhysioFrame(columns: ["time": time, "watts": watts, "hr": hr, "cadence": cad, "smo2": smo2])
    }

    func testSmo2ContextClassification() {
        let demand = contextWindow(wattsSlope: 1.0, cadence: 90, smo2Slope: -0.02)
        let tDemand = PhysioKinetics.detectSmo2Trend(demand.colOrEmpty("time"), demand.colOrEmpty("smo2"))
        XCTAssertEqual(PhysioKinetics.classifySmo2Context(demand, tDemand).cause, "Napędzany popytem")

        let grind = contextWindow(wattsSlope: 0, cadence: 50, smo2Slope: -0.02)
        let tGrind = PhysioKinetics.detectSmo2Trend(grind.colOrEmpty("time"), grind.colOrEmpty("smo2"))
        XCTAssertEqual(PhysioKinetics.classifySmo2Context(grind, tGrind).cause, "Okluzja mechaniczna")

        let limit = contextWindow(wattsSlope: 0, cadence: 90, smo2Slope: -0.02)
        let tLimit = PhysioKinetics.detectSmo2Trend(limit.colOrEmpty("time"), limit.colOrEmpty("smo2"))
        XCTAssertEqual(PhysioKinetics.classifySmo2Context(limit, tLimit).cause, "Ograniczenie dostawy")

        let fade = contextWindow(wattsSlope: -1.0, cadence: 80, smo2Slope: -0.02)
        let tFade = PhysioKinetics.detectSmo2Trend(fade.colOrEmpty("time"), fade.colOrEmpty("smo2"))
        XCTAssertEqual(PhysioKinetics.classifySmo2Context(fade, tFade).cause, "Utrata efektywności")
    }

    func testResaturationMetrics() {
        let time = (0..<120).map { Double($0) }
        let tau = 30.0
        let y = time.map { 1.0 - exp(-$0 / tau) }
        let res = PhysioKinetics.calculateResaturationMetrics(time, y)
        XCTAssertNotNil(res)
        if let r = res {
            XCTAssertEqual(r.tHalf, 20.8, accuracy: 1.0)
            XCTAssertEqual(r.tauEst, 30.0, accuracy: 2.0)
            XCTAssertGreaterThan(r.recoveryScore, 95)
        }
        let tauSlow = 60.0
        let ySlow = time.map { 1.0 - exp(-$0 / tauSlow) }
        let resSlow = PhysioKinetics.calculateResaturationMetrics(time, ySlow)!
        XCTAssertGreaterThan(resSlow.tauEst, res!.tauEst)
        XCTAssertLessThan(resSlow.recoveryScore, res!.recoveryScore)
        XCTAssertNil(PhysioKinetics.calculateResaturationMetrics([0, 1], [0, 1]))
    }

    func testSmO2AnalysisMetrics() {
        let power = (0..<200).map { 100.0 + Double($0) }
        let smo2 = power.map { 90.0 - 0.08 * $0 }
        let frame = PhysioFrame(columns: ["time": (0..<200).map { Double($0) }, "watts": power, "hr": (0..<200).map { 140.0 + 0.1 * Double($0) }, "smo2": smo2])
        let slope = PhysioSmO2.calculateSmo2Slope(frame, smo2Col: "smo2", powerCol: "watts")
        XCTAssertEqual(slope.slopePer100w, -8.0, accuracy: 1e-6)
        XCTAssertEqual(slope.rSquared, 1.0, accuracy: 1e-6)
        let metrics = PhysioSmO2.analyzeSmo2Advanced(frame, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time")
        XCTAssertEqual(metrics.slopePer100w, -8.0, accuracy: 1e-6)
        XCTAssertFalse(metrics.interpretation.isEmpty)
        XCTAssertFalse(metrics.recommendations.isEmpty)
        XCTAssertEqual(metrics.dataQuality, "good")
        let missing = PhysioFrame(columns: ["watts": [100, 200]])
        XCTAssertEqual(PhysioSmO2.analyzeSmo2Advanced(missing, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time").dataQuality, "no_smo2")
    }

    func testSmO2MinAndContextInfo() {
        var watts = [Double](repeating: 200.0, count: 12)
        var smo2 = [Double](repeating: 60.0, count: 12)
        watts[2] = 300.0
        smo2[2] = 25.0
        let frame = PhysioFrame(columns: [
            "time": (0..<12).map { Double($0) },
            "watts": watts,
            "smo2": smo2
        ])
        let res = PhysioSmO2.calculateSmo2Min(frame, smo2Col: "smo2", powerCol: "watts", timeCol: "time")
        XCTAssertNotNil(res)
        XCTAssertEqual(res?.smo2Min, 25.0)
        XCTAssertEqual(res?.smo2MinPower, 300.0)
        XCTAssertEqual(res?.smo2MinTime, 2.0)
        XCTAssertEqual(res?.vo2maxEstMlkg ?? 0, 72.7, accuracy: 0.05)
        XCTAssertEqual(res?.confidence, "medium")
        let context = PhysioSmO2.interpretSmo2InContext(avgSmo2: 20, intervalType: "Sprint")
        XCTAssertEqual(context.status, "normal")
        let z2 = PhysioSmO2.interpretSmo2InContext(avgSmo2: 70, intervalType: "endurance z2", recoveryHalfTime: 12)
        XCTAssertEqual(z2.status, "good")
        XCTAssertTrue(z2.recoveryNote.contains("Szybka"))
    }

    func testSmO2BreakpointsDoubleLinear() {
        var power: [Double] = []
        var smo2: [Double] = []
        for i in 0..<400 {
            let p = 100.0 + Double(i) * 0.75
            power.append(p)
            if p < 250 {
                smo2.append(75.0 - 0.005 * (p - 100.0))
            } else {
                smo2.append(75.0 - 0.005 * 150.0 - 0.04 * (p - 250.0))
            }
        }
        let frame = PhysioFrame(columns: ["watts": power, "smo2": smo2])
        let res = PhysioSmO2Breakpoints.detectDoubleLinear(frame)
        XCTAssertTrue(res.isValid)
        XCTAssertNotNil(res.bp1Power)
        if let bp = res.bp1Power {
            XCTAssertEqual(bp, 250, accuracy: 25)
        }
        let unified = PhysioSmO2Breakpoints.detectSmo2Breakpoints(frame, method: "unknown")
        XCTAssertFalse(unified.isValid)
    }

    func testSmO2ThresholdsMoxyPipeline() {
        let frame = physioStepTestFrame()
        let res = PhysioSmO2Thresholds.detectSmo2ThresholdsMoxy(frame, stepDurationSec: 180, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time")
        XCTAssertEqual(res.stepData.count, 10)
        XCTAssertNotNil(res.smo2Baseline)
        XCTAssertFalse(res.zones.isEmpty)
        XCTAssertFalse(res.analysisNotes.isEmpty)
        XCTAssertNotEqual(res.physiologicalAgreement, "not_checked")
        let multi = PhysioSmO2Thresholds.checkMultiMuscleMot2Consistency(results: [:])
        XCTAssertTrue(multi.consistent)
        XCTAssertEqual(multi.iccEstimate, "insufficient_data")
        var r1 = PhysioSmO2ThresholdResult(); r1.t2OnsetWatts = 280
        var r2 = PhysioSmO2ThresholdResult(); r2.t2OnsetWatts = 300
        let multi2 = PhysioSmO2Thresholds.checkMultiMuscleMot2Consistency(results: ["VL": r1, "BF": r2])
        XCTAssertTrue(multi2.consistent)
        XCTAssertEqual(multi2.mot2MeanWatts ?? 0, 290.0, accuracy: 0.2)
        XCTAssertEqual(multi2.iccEstimate, "good")
    }

    func testDetectSmO2FromSteps() {
        let frame = physioStepTestFrame()
        let sr = PhysioStepDetection.detectStepTestRange(frame)!
        let res = PhysioMetabolic.detectSmO2FromSteps(frame, stepRange: sr)
        XCTAssertTrue(res.notes.first?.contains("LOKALNY") ?? false)
        XCTAssertEqual(res.stepAnalysis.count, 9)
        XCTAssertTrue(res.isSupportingOnly)
        XCTAssertEqual(res.signalType, "LOCAL")
        let nilRes = PhysioMetabolic.detectSmO2FromSteps(frame, stepRange: nil)
        XCTAssertTrue(nilRes.stepAnalysis.isEmpty)
    }

    func testMetabolicEngineAndCanonical() {
        let vlamax = PhysioMetabolic.estimateVlamax(cpWatts: 280, wPrimeKj: 20, pmaxWatts: 450, weightKg: 75)
        XCTAssertGreaterThanOrEqual(vlamax, 0.2)
        XCTAssertLessThanOrEqual(vlamax, 1.0)
        XCTAssertEqual(PhysioMetabolic.estimateVlamax(cpWatts: 0, wPrimeKj: 20, pmaxWatts: 400), 0.0)
        XCTAssertEqual(PhysioMetabolic.classifyPhenotype(vo2max: 70, vlamax: 0.35, anaerobicReservePct: 0.2), "diesel")
        XCTAssertEqual(PhysioMetabolic.classifyPhenotype(vo2max: 62, vlamax: 0.5, anaerobicReservePct: 0.2), "allrounder")
        XCTAssertEqual(PhysioMetabolic.classifyPhenotype(vo2max: 55, vlamax: 0.7, anaerobicReservePct: 0.6), "sprinter")
        XCTAssertEqual(PhysioMetabolic.classifyPhenotype(vo2max: 0, vlamax: 0.5, anaerobicReservePct: 0.2), "unknown")
        let strategy = PhysioMetabolic.analyzeMetabolicEngine(
            vo2max: 55, vo2maxSource: "acsm_5min", vo2maxConfidence: 0.7,
            cpWatts: 280, wPrimeKj: 20, pmaxWatts: 450, weightKg: 75, ftpWatts: 0
        )
        XCTAssertEqual(strategy.profile.ftpWatts, 280)
        XCTAssertEqual(strategy.profile.vlamax, vlamax, accuracy: 1e-9)
        XCTAssertFalse(strategy.profile.strategyInterpretation.isEmpty)
        XCTAssertEqual(strategy.trainingBlock.sessions.count, 3)
        XCTAssertEqual(strategy.trainingBlock.durationWeeks, 6)
        XCTAssertFalse(strategy.trainingBlock.kpiProgress.isEmpty)

        // canonical 5-min MMP ignores windows containing NaN
        var power = [Double](repeating: 200.0, count: 3600)
        for i in 1000..<1300 { power[i] = 400.0 }
        for i in 2000..<2100 { power[i] = Double.nan }
        power[2050] = 2000.0
        let best = PhysioMetabolic.best5minPower(power)
        XCTAssertEqual(best, 400.0, accuracy: 1e-6)
        let data: [String: Any] = ["metadata": ["athlete_weight_kg": 75.0]]
        let canonical = PhysioMetabolic.buildCanonicalPhysiology(data: data, timeSeries: ["power_watts": power])
        XCTAssertEqual(canonical.vo2max.source, "acsm_5min")
        XCTAssertEqual(canonical.vo2max.value, PhysioMetabolic.calculateVo2maxACSM(powerWatts: 400.0, weightKg: 75.0), accuracy: 1e-6)
        let data2: [String: Any] = [
            "metadata": ["athlete_weight_kg": 75.0],
            "metrics": ["vo2max": 80.0]
        ]
        let canonical2 = PhysioMetabolic.buildCanonicalPhysiology(data: data2, timeSeries: ["power_watts": power])
        XCTAssertEqual(canonical2.vo2max.source, "acsm_5min")
        let expectedAlt = PhysioMath.pyRound(PhysioMetabolic.calculateVo2maxACSM(powerWatts: 400.0, weightKg: 75.0), 2)
        XCTAssertEqual(canonical2.vo2max.alternatives["time_series_estimate"] ?? 0, expectedAlt, accuracy: 1e-9)
    }

    func testKineticsDeficitAndFitNilShort() {
        let frame = PhysioFrame(columns: ["smo2": [5.0, 4.0, 3.0, 2.0, 1.0], "time": [0, 1, 2, 3, 4]])
        let deficit = PhysioKinetics.calculateO2Deficit(frame, intervalStart: 0, intervalEnd: 5, steadyStateSmo2: 4.0)
        XCTAssertEqual(deficit ?? 0, 6.0, accuracy: 1e-9)
        XCTAssertNil(PhysioKinetics.calculateO2Deficit(frame, intervalStart: 2, intervalEnd: 2, steadyStateSmo2: 4.0))
        XCTAssertNil(PhysioKinetics.fitSmo2Kinetics(frame, startIdx: 0, endIdx: 5))
        XCTAssertEqual(PhysioKinetics.getTauInterpretation(10), "⚡ Bardzo szybka kinetyka - doskonały system tlenowy")
        XCTAssertEqual(PhysioKinetics.getTauInterpretation(70), "🔴 Bardzo wolna kinetyka - wymagana praca nad bazą tlenową")
    }
}
