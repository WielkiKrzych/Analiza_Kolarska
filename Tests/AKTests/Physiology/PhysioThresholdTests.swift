import XCTest
import Foundation
@testable import AK

final class PhysioThresholdTests: XCTestCase {

    // MARK: - Sliding-window VT transition zone

    private func referenceTransitionZone(
        _ frame: PhysioFrame, windowDuration: Int, stepSize: Int,
        veColumn: String, powerColumn: String, hrColumn: String?, timeColumn: String
    ) throws -> (PhysioTransitionZone?, PhysioTransitionZone?) {
        if frame.rowCount < windowDuration { return (nil, nil) }
        let time = frame.colOrEmpty(timeColumn)
        let ve = frame.colOrEmpty(veColumn)
        let power = frame.colOrEmpty(powerColumn)
        let hasHR = hrColumn != nil && frame.col(hrColumn!) != nil
        let hr = hasHR ? frame.colOrEmpty(hrColumn!) : []
        let minTime = PhysioMath.minValue(time)
        let maxTime = PhysioMath.maxValue(time)
        struct Row { var avgWatts: Double; var avgHR: Double?; var stdErr: Double }
        var vt1C: [Row] = []
        var vt2C: [Row] = []
        var t = Int(minTime)
        while t < Int(maxTime) - windowDuration {
            var idx: [Int] = []
            for i in 0..<frame.rowCount {
                let tv = i < time.count ? time[i] : Double.nan
                if tv >= Double(t) && tv < Double(t + windowDuration) { idx.append(i) }
            }
            if idx.count >= 10 {
                var xs: [Double] = []
                var ys: [Double] = []
                for i in idx where i < time.count && i < ve.count {
                    if !time[i].isNaN && !ve[i].isNaN {
                        xs.append(time[i]); ys.append(ve[i])
                    }
                }
                var slope = 0.0
                var err = 0.0
                if xs.count >= 2 {
                    let lr = try PhysioMath.linregress(xs, ys)
                    slope = lr.slope; err = lr.stderr
                }
                let low = slope - 1.96 * err
                let up = slope + 1.96 * err
                let pvals = idx.compactMap { i -> Double? in i < power.count && !power[i].isNaN ? power[i] : nil }
                let avgWatts = pvals.isEmpty ? Double.nan : PhysioMath.npMean(pvals)
                let hv: Double? = hasHR ? (idx.compactMap { i -> Double? in i < hr.count && !hr[i].isNaN ? hr[i] : nil }.isEmpty ? Double.nan : PhysioMath.npMean(idx.compactMap { i -> Double? in i < hr.count && !hr[i].isNaN ? hr[i] : nil })) : nil
                let row = Row(avgWatts: avgWatts, avgHR: hv, stdErr: err)
                if low <= 0.05 && 0.05 <= up && 0.02 <= slope && slope <= 0.08 { vt1C.append(row) }
                if low <= 0.15 && 0.15 <= up && 0.10 <= slope && slope <= 0.20 { vt2C.append(row) }
            }
            t += stepSize
        }
        func process(_ c: [Row], _ threshold: Double, _ errScale: Double) -> PhysioTransitionZone? {
            if c.isEmpty { return nil }
            let watts = c.map { $0.avgWatts }.filter { !$0.isNaN }
            if watts.isEmpty { return nil }
            var rangeHR: (Double, Double)? = nil
            if hasHR {
                let hrs = c.compactMap { $0.avgHR }.filter { !$0.isNaN }
                if let mn = hrs.min(), mn != 0 { rangeHR = (mn, hrs.max()!) }
            }
            let avgErr = PhysioMath.npMean(c.map { $0.stdErr })
            return PhysioTransitionZone(
                rangeWatts: (watts.min()!, watts.max()!),
                rangeHR: rangeHR,
                confidence: max(0.1, min(1.0, 1.0 - avgErr * errScale)),
                method: "Sliding Window (threshold \(threshold))",
                description: "Region where slope CI overlaps \(threshold)."
            )
        }
        return (process(vt1C, 0.05, 100), process(vt2C, 0.15, 50))
    }

    func testVTTransitionZoneMatchesReferenceImplementation() throws {
        let n = 900
        let noise = physioDeterministicNormal(n, sd: 0.8, seed: 7)
        var time: [Double] = []; var watts: [Double] = []; var hr: [Double] = []; var ve: [Double] = []
        var cur = 20.0
        for i in 0..<n {
            let t = Double(i)
            let w = 100.0 + 30.0 * floor(t / 180.0)
            let slope = 0.02 + 0.000003 * pow(t, 2.0)
            if i > 0 { cur += slope }
            time.append(t)
            watts.append(w + 2.0 * sin(t / 5.0))
            hr.append(95.0 + 0.05 * t + sin(t / 7.0))
            ve.append(cur + noise[i])
        }
        let frame = PhysioFrame(columns: ["time": time, "watts": watts, "hr": hr, "tymeventilation": ve])
        let actual = try PhysioVentilatory.detectVTTransitionZone(frame, windowDuration: 45, stepSize: 5)
        let expected = try referenceTransitionZone(frame, windowDuration: 45, stepSize: 5, veColumn: "tymeventilation", powerColumn: "watts", hrColumn: "hr", timeColumn: "time")
        let a1 = actual.0
        let e1 = expected.0
        if let e = e1 {
            XCTAssertNotNil(a1)
            XCTAssertEqual(a1!.rangeWatts.0, e.rangeWatts.0, accuracy: 1e-6)
            XCTAssertEqual(a1!.rangeWatts.1, e.rangeWatts.1, accuracy: 1e-6)
            XCTAssertEqual(a1!.confidence, e.confidence, accuracy: 1e-6)
            XCTAssertEqual(a1!.method, e.method)
        } else {
            XCTAssertNil(a1)
        }
        let a2 = actual.1
        let e2 = expected.1
        if let e = e2 {
            XCTAssertNotNil(a2)
            XCTAssertEqual(a2!.rangeWatts.0, e.rangeWatts.0, accuracy: 1e-6)
            XCTAssertEqual(a2!.rangeWatts.1, e.rangeWatts.1, accuracy: 1e-6)
            XCTAssertEqual(a2!.confidence, e.confidence, accuracy: 1e-6)
        } else {
            XCTAssertNil(a2)
        }
    }

    func testVTTransitionZoneDetectsPlateaus() throws {
        let n = 1200
        let tinyNoise = physioDeterministicNormal(n, sd: 0.001, seed: 5)
        var time: [Double] = []; var watts: [Double] = []; var ve: [Double] = []
        var cur = 20.0
        for i in 0..<n {
            let t = Double(i)
            let slope: Double
            if t < 300 { slope = 0.02 }
            else if t < 600 { slope = 0.05 }
            else if t < 900 { slope = 0.15 }
            else { slope = 0.20 }
            if i > 0 { cur += slope }
            time.append(t)
            watts.append(100.0 + t / 1200.0 * 300.0)
            ve.append(cur + tinyNoise[i])
        }
        let frame = PhysioFrame(columns: ["time": time, "watts": watts, "tymeventilation": ve])
        let (vt1, vt2) = try PhysioVentilatory.detectVTTransitionZone(frame, windowDuration: 60, stepSize: 10)
        XCTAssertNotNil(vt1)
        XCTAssertNotNil(vt2)
        if let z1 = vt1 {
            XCTAssertGreaterThan(z1.rangeWatts.0, 170)
            XCTAssertLessThan(z1.rangeWatts.1, 250)
            XCTAssertGreaterThan(z1.confidence, 0.5)
        }
        if let z2 = vt2 {
            XCTAssertGreaterThan(z2.rangeWatts.0, 240)
            XCTAssertLessThan(z2.rangeWatts.1, 335)
        }
    }

    func testVTTransitionZoneDuplicateTimestampsThrow() {
        var time: [Double] = []
        for k in 0..<10 { for _ in 0..<20 { time.append(Double(k) * 20.0) } }
        let frame = PhysioFrame(columns: [
            "time": time,
            "watts": [Double](repeating: 200, count: 200),
            "hr": [Double](repeating: 140, count: 200),
            "tymeventilation": (0..<200).map { 20.0 + Double($0) * 0.2 }
        ])
        XCTAssertThrowsError(try PhysioVentilatory.detectVTTransitionZone(frame, windowDuration: 10, stepSize: 5))
    }

    // MARK: - Step detection / analyze_step_test / hysteresis / sensitivity

    func testStepTestDetectionOnSyntheticSteps() {
        let frame = physioStepTestFrame()
        let sr = PhysioStepDetection.detectStepTestRange(frame)
        XCTAssertNotNil(sr)
        XCTAssertTrue(sr?.isValid ?? false)
        XCTAssertEqual(sr?.steps.count, 10)
        if let steps = sr?.steps {
            XCTAssertEqual(steps[0].stepNumber, 1)
            XCTAssertEqual(steps[0].durationSec, 180, accuracy: 1)
            XCTAssertGreaterThan(steps[9].avgPower, steps[0].avgPower)
        }
    }

    func testAnalyzeStepTestSynthetic() {
        let frame = physioStepTestFrame()
        let result = PhysioThresholds.analyzeStepTest(frame)
        XCTAssertEqual(result.stepsAnalyzed, 10)
        XCTAssertNotNil(result.validationReport)
        XCTAssertFalse(result.analysisNotes.isEmpty)
        if let v1 = result.vt1Watts, let v2 = result.vt2Watts {
            XCTAssertLessThan(v1, v2)
        }
        XCTAssertEqual(result.stepVEAnalysis.count, 9)
        XCTAssertEqual(result.stepSmO2Analysis.count, 9)
    }

    private func hysteresisFrame() -> PhysioFrame {
        let n = 1201
        let noise = physioDeterministicNormal(n, sd: 0.2, seed: 42)
        var time: [Double] = []; var watts: [Double] = []; var ve: [Double] = []; var hr: [Double] = []
        var cur = 20.0
        for i in 0..<n {
            let t = Double(i)
            let w: Double
            if t <= 600 { w = 100.0 + (t / 600.0) * 300.0 }
            else { w = 400.0 - ((t - 600.0) / 600.0) * 300.0 }
            let slope: Double
            if t <= 600 {
                if t >= 170 && t < 280 { slope = 0.05 }
                else if t >= 370 && t < 480 { slope = 0.15 }
                else if t < 170 { slope = 0.02 }
                else if t < 370 { slope = 0.07 }
                else if t < 480 { slope = 0.15 }
                else { slope = 0.20 }
            } else {
                if t >= 830 && t < 920 { slope = 0.15 }
                else if t >= 1000 && t < 1070 { slope = 0.05 }
                else if t < 830 { slope = 0.20 }
                else if t < 1000 { slope = 0.07 }
                else { slope = 0.02 }
            }
            if i > 0 { cur += slope }
            time.append(t)
            watts.append(w)
            ve.append(cur + noise[i])
            hr.append(100.0 + (w / 400.0) * 80.0)
        }
        return PhysioFrame(columns: ["time": time, "watts": watts, "tymeventilation": ve, "hr": hr])
    }

    func testHysteresisDetection() {
        let frame = hysteresisFrame()
        let result = PhysioThresholds.analyzeStepTest(frame, powerColumn: "watts", timeColumn: "time")
        XCTAssertNotNil(result.vt1Zone)
        if let vt1Up = result.vt1Zone {
            XCTAssertGreaterThan(vt1Up.rangeWatts.0, 185)
            XCTAssertLessThan(vt1Up.rangeWatts.1, 240)
        }
        XCTAssertNotNil(result.hysteresis)
        if let h = result.hysteresis {
            XCTAssertNotNil(h.vt1DecZone)
            if let dec = h.vt1DecZone {
                XCTAssertGreaterThan(dec.rangeWatts.0, 160)
                XCTAssertLessThan(dec.rangeWatts.0, 185)
            }
            if let shift = h.vt1ShiftWatts {
                XCTAssertLessThan(shift, -15)
            }
        }
    }

    private func sensitivityFrame(noiseLevel: Double) -> PhysioFrame {
        let n = 901
        let noise = physioDeterministicNormal(n, sd: noiseLevel, seed: 11)
        var time: [Double] = []; var watts: [Double] = []; var ve: [Double] = []; var hr: [Double] = []
        var cur = 20.0
        for i in 0..<n {
            let t = Double(i)
            let w = 100.0 + (t / 900.0) * 300.0
            let slope: Double
            if t < 150 { slope = 0.02 }
            else if t < 450 { slope = 0.05 }
            else if t < 750 { slope = 0.15 }
            else { slope = 0.20 }
            if i > 0 { cur += slope }
            time.append(t)
            watts.append(w)
            ve.append(cur + noise[i])
            hr.append(100.0 + (w / 400.0) * 80.0)
        }
        return PhysioFrame(columns: ["time": time, "watts": watts, "tymeventilation": ve, "hr": hr])
    }

    func testSensitivityNoisyLowerThanClean() {
        let clean = PhysioThresholds.analyzeStepTest(sensitivityFrame(noiseLevel: 0.2), powerColumn: "watts", timeColumn: "time")
        let noisy = PhysioThresholds.analyzeStepTest(sensitivityFrame(noiseLevel: 3.0), powerColumn: "watts", timeColumn: "time")
        guard let sc = clean.sensitivity, let sn = noisy.sensitivity else {
            XCTFail("missing sensitivity")
            return
        }
        XCTAssertGreaterThan(sc.vt1StabilityScore, 0.6)
        XCTAssertFalse(sc.isVT1Unreliable)
        XCTAssertLessThan(sn.vt1StabilityScore, sc.vt1StabilityScore)
    }

    // MARK: - Validator / quality / interpretation

    private func syntheticRamp(durationSec: Int, steps: Int, noiseSd: Double = 4.0, seed: UInt64 = 3) -> PhysioFrame {
        let stepDuration = durationSec / steps
        let noise = physioDeterministicNormal(durationSec, sd: noiseSd, seed: seed)
        var watts: [Double] = []
        for i in 0..<durationSec {
            let step = min(i / stepDuration, steps - 1)
            watts.append(100.0 + Double(step) * 50.0 + noise[i])
        }
        let time = (0..<durationSec).map { Double($0) }
        let cadence = [Double](repeating: 85.0, count: durationSec)
        return PhysioFrame(columns: ["time": time, "watts": watts, "cadence": cadence])
    }

    func testValidateRampTestValid() {
        let frame = syntheticRamp(durationSec: 600, steps: 5)
        let report = PhysioThresholds.validateRampTest(frame)
        XCTAssertEqual(report.status, "valid")
        XCTAssertGreaterThanOrEqual(report.qualityScore, 80)
        XCTAssertTrue(report.criteria.values.allSatisfy { $0 })
        XCTAssertEqual(report.qualityLabel, "Wysoka")
    }

    func testValidateRampTestTooShort() {
        let frame = syntheticRamp(durationSec: 180, steps: 2)
        let report = PhysioThresholds.validateRampTest(frame)
        XCTAssertTrue(report.status == "conditional" || report.status == "invalid")
        XCTAssertFalse(report.criteria["duration"] ?? true)
        XCTAssertEqual(report.qualityLabel == "Niska" || report.qualityLabel == "Średnia", true)
    }

    func testValidateRampTestMissingPower() {
        let frame = PhysioFrame(columns: ["time": (0..<600).map { Double($0) }, "cadence": [Double](repeating: 80, count: 600)])
        let report = PhysioThresholds.validateRampTest(frame)
        XCTAssertFalse(report.criteria["steps_count"] ?? true)
        XCTAssertFalse(report.criteria["monotonicity"] ?? true)
    }

    func testValidateRampTestWithDataGaps() {
        var frame = syntheticRamp(durationSec: 610, steps: 5)
        let time = frame.colOrEmpty("time")
        let watts = frame.colOrEmpty("watts")
        let cadence = frame.colOrEmpty("cadence")
        var idx: [Int] = []
        for i in 0..<time.count where !(i >= 100 && i < 110) { idx.append(i) }
        frame = PhysioStepDetection.subsetFrame(frame, indices: idx)
        _ = watts; _ = cadence
        let report = PhysioThresholds.validateRampTest(frame)
        XCTAssertTrue(report.hasWarnings)
        XCTAssertFalse(report.criteria["data_gaps"] ?? true)
    }

    func testDetectPowerStepsAndMonotonicity() {
        let steps = PhysioThresholds.detectPowerSteps([Double](repeating: 200, count: 20))
        XCTAssertTrue(steps.isEmpty)
        var power: [Double] = []
        for s in 0..<5 {
            for _ in 0..<60 {
                power.append(100.0 + Double(s) * 40.0 + 2.0 * sin(Double(power.count)))
            }
        }
        let detected = PhysioThresholds.detectPowerSteps(power)
        XCTAssertGreaterThanOrEqual(detected.count, 3)
        let linear = (0..<600).map { 100.0 + Double($0) * 0.5 }
        XCTAssertGreaterThanOrEqual(PhysioThresholds.calculateMonotonicity(linear), 0.9)
        let constant = [Double](repeating: 200, count: 600)
        XCTAssertEqual(PhysioThresholds.calculateMonotonicity(constant), 1.0)
        var time = (0..<100).map { Double($0) }
        time.append(contentsOf: (110..<600).map { Double($0) })
        XCTAssertGreaterThanOrEqual(PhysioThresholds.detectMaxGap(time), 9)
        let score = PhysioThresholds.calculateQualityScore(criteria: ["duration": true, "steps_count": true, "monotonicity": true])
        XCTAssertEqual(score, 100.0, accuracy: 1e-9)
    }

    func testSignalQuality() {
        let clean = (0..<100).map { 60.0 + 2.0 * sin(Double($0) * 0.7) }
        let qClean = PhysioQuality.checkSignalQuality(clean, metricName: "SmO2")
        XCTAssertTrue(qClean.isValid)
        var drop = clean
        for i in 0..<30 { drop[i] = Double.nan }
        let qDrop = PhysioQuality.checkSignalQuality(drop, metricName: "SmO2")
        XCTAssertFalse(qDrop.isValid)
        XCTAssertLessThan(qDrop.score, 0.6)
        let empty = PhysioQuality.checkSignalQuality([], metricName: "SmO2")
        XCTAssertFalse(empty.isValid)
        XCTAssertEqual(empty.score, 0.0)
    }

    func testStepTestProtocolChecks() {
        let time = (0..<600).map { Double($0) }
        let ramp = time.map { 100.0 + $0 * (200.0 / 599.0) + 3.0 * sin($0 / 4.0) }
        let valid = PhysioQuality.checkStepTestProtocol(PhysioFrame(columns: ["time": time, "watts": ramp]))
        XCTAssertTrue(valid.isValid)
        let flat = [Double](repeating: 200, count: 600).enumerated().map { $0.element + 2.0 * sin(Double($0.offset)) }
        let invalid = PhysioQuality.checkStepTestProtocol(PhysioFrame(columns: ["time": time, "watts": flat]))
        XCTAssertFalse(invalid.isValid)
        XCTAssertTrue(invalid.issues.contains(where: { $0.contains("slope too low") }))
    }

    func testInterpretation() {
        let deficiency = PhysioInterpretation.generateTrainingAdvice(metrics: ["vt1_watts": 150, "vt2_watts": 300], qualityReport: (isValid: true, issues: []))
        XCTAssertTrue(deficiency.diagnostics.contains(where: { $0.contains("Deficyt aerobowy") }))
        XCTAssertTrue(deficiency.prescriptions.contains(where: { $0.contains("Strefy 2") || $0.contains("LSD") }))
        let diesel = PhysioInterpretation.generateTrainingAdvice(metrics: ["vt1_watts": 260, "vt2_watts": 300], qualityReport: (isValid: true, issues: []))
        XCTAssertTrue(diesel.diagnostics.contains(where: { $0.contains("Diesel") }))
        XCTAssertTrue(diesel.prescriptions.contains(where: { $0.lowercased().contains("spolaryzowany") }))
        let bad = PhysioInterpretation.generateTrainingAdvice(metrics: ["vt1_watts": 150, "vt2_watts": 300], qualityReport: (isValid: false, issues: ["Bad Data"]))
        XCTAssertFalse(bad.isValid)
        XCTAssertTrue(bad.diagnostics.isEmpty)
        XCTAssertEqual(PhysioInterpretation.getFeedbackStyle("high"), "🔴")
    }

    // MARK: - Metrics / nutrition / stamina / durability

    func testCalculateMetrics() {
        let frame = PhysioFrame(columns: [
            "time": [0, 1, 2],
            "watts": [100, 200, 300],
            "heartrate": [120, 140, 160],
            "cadence": [80, 90, 100]
        ])
        let m = PhysioMetricsCalc.calculateMetrics(frame, cpVal: 200)
        XCTAssertEqual(m.avgWatts, 200, accuracy: 1e-9)
        XCTAssertEqual(m.avgHR, 140, accuracy: 1e-9)
        XCTAssertEqual(m.avgCadence, 90, accuracy: 1e-9)
        let empty = PhysioFrame(columns: [:], rowCount: 0)
        let me = PhysioMetricsCalc.calculateMetrics(empty, cpVal: 280)
        XCTAssertEqual(me.avgWatts, 0)
        XCTAssertEqual(me.avgHR, 0)
    }

    func testCarbsBurned() {
        let frame = PhysioFrame(columns: ["watts": (0..<600).map { 200.0 + 20.0 * sin(Double($0)) }])
        let carbs = PhysioNutrition.estimateCarbsBurned(frame, vt1Watts: 150, vt2Watts: 250)
        XCTAssertGreaterThan(carbs, 0)
        let low = PhysioNutrition.estimateCarbsBurned(frame, vt1Watts: 300, vt2Watts: 400)
        let high = PhysioNutrition.estimateCarbsBurned(frame, vt1Watts: 100, vt2Watts: 150)
        XCTAssertGreaterThan(high, low)
        let noWatts = PhysioFrame(columns: ["heartrate": [140, 140]])
        XCTAssertEqual(PhysioNutrition.estimateCarbsBurned(noWatts, vt1Watts: 150, vt2Watts: 250), 0.0)
        let zero = PhysioFrame(columns: ["watts": [0, 0, 0], "time": [0, 1, 2]])
        XCTAssertEqual(PhysioNutrition.estimateCarbsBurned(zero, vt1Watts: 200, vt2Watts: 300), 0.0)
    }

    func testNormalizedPowerAndKPI() {
        let frame = physioRampFrame(n: 600)
        let np = PhysioMetricsCalc.calculateNormalizedPower(frame)
        XCTAssertGreaterThan(np, 0)
        let constant = PhysioFrame(columns: ["watts": [Double](repeating: 200, count: 100)])
        XCTAssertEqual(PhysioMetricsCalc.calculateNormalizedPower(constant), 200.0, accuracy: 1.0)
        let noPower = PhysioFrame(columns: ["heartrate": [Double](repeating: 140, count: 100)])
        XCTAssertEqual(PhysioMetricsCalc.calculateNormalizedPower(noPower), 0.0)
        let (decoupling, ef) = PhysioMetricsCalc.calculateAdvancedKPI(frame)
        XCTAssertTrue(decoupling.isFinite)
        XCTAssertTrue(ef.isFinite)
        let insufficient = PhysioFrame(columns: [
            "watts_smooth": [Double](repeating: 200, count: 100),
            "heartrate_smooth": [Double](repeating: 140, count: 100)
        ])
        XCTAssertEqual(PhysioMetricsCalc.calculateAdvancedKPI(insufficient).decouplingPct, 0.0)
        XCTAssertEqual(PhysioMetricsCalc.calculateVo2max(mmp5m: 300, riderWeight: 75), 16.61 + 8.87 * 4.0, accuracy: 1e-9)
        XCTAssertEqual(PhysioMetricsCalc.calculateVo2max(mmp5m: Double.nan, riderWeight: 75), 0.0)
    }

    func testStaminaAndDurability() {
        let low = PhysioStamina.calculateStaminaScore(vo2max: 45, fri: 0.75, wPrime: 15000, cp: 220, weight: 80)
        let high = PhysioStamina.calculateStaminaScore(vo2max: 70, fri: 0.95, wPrime: 25000, cp: 350, weight: 70)
        XCTAssertGreaterThan(high, low)
        XCTAssertEqual(PhysioStamina.calculateStaminaScore(vo2max: 55, fri: 0.85, wPrime: 20000, cp: 280, weight: 0), 0.0)
        XCTAssertEqual(PhysioStamina.calculateStaminaScore(vo2max: 55, fri: 0.85, wPrime: 20000, cp: 0, weight: 75), 0.0)
        let sprinter = PhysioStamina.estimateVlamaxFromPDC([30: 600, 300: 280], weight: 75)
        let diesel = PhysioStamina.estimateVlamaxFromPDC([30: 400, 300: 320], weight: 75)
        XCTAssertNotNil(sprinter)
        XCTAssertNotNil(diesel)
        XCTAssertGreaterThan(sprinter!, diesel!)
        XCTAssertNil(PhysioStamina.estimateVlamaxFromPDC([60: 350], weight: 75))
        XCTAssertNil(PhysioStamina.estimateVlamaxFromPDC([30: 500, 300: 320], weight: 0))
        XCTAssertTrue(PhysioStamina.getStaminaInterpretation(85).lowercased().contains("world tour"))
        XCTAssertTrue(PhysioStamina.getVlamaxInterpretation(1.0).lowercased().contains("sprinter"))
        let contrib = PhysioStamina.calculateAerobicContribution(pdc: [5: 600, 60: 400, 300: 320, 1200: 280], vo2max: 55, weight: 75)
        XCTAssertGreaterThan(contrib[1200]!, contrib[5]!)
        XCTAssertTrue(PhysioStamina.calculateAerobicContribution(pdc: [:], vo2max: 55, weight: 75).isEmpty)

        var watts: [Double] = []
        watts.append(contentsOf: [Double](repeating: 250, count: 1800))
        watts.append(contentsOf: [Double](repeating: 245, count: 1800))
        let durFrame = PhysioFrame(columns: ["watts": watts])
        let (di, early, late) = PhysioStamina.calculateDurabilityIndex(durFrame, minDurationMin: 20, method: "half")
        XCTAssertNotNil(di)
        XCTAssertEqual(early, 250)
        XCTAssertEqual(late, 245)
        XCTAssertTrue(di! >= 90 && di! <= 100)
        var bad: [Double] = []
        bad.append(contentsOf: [Double](repeating: 250, count: 1800))
        bad.append(contentsOf: [Double](repeating: 150, count: 1800))
        let (diBad, _, _) = PhysioStamina.calculateDurabilityIndex(PhysioFrame(columns: ["watts": bad]), minDurationMin: 20, method: "thirds")
        XCTAssertEqual(diBad ?? 0, 60.0, accuracy: 0.1)
        let (shortDi, _, _) = PhysioStamina.calculateDurabilityIndex(PhysioFrame(columns: ["watts": Array(watts.prefix(600))]), minDurationMin: 20)
        XCTAssertNil(shortDi)
        XCTAssertTrue(PhysioStamina.getDurabilityInterpretation(nil).contains("Brak danych"))
        XCTAssertTrue(PhysioStamina.getDurabilityInterpretation(98.5).contains("Fenomenalna"))
        XCTAssertTrue(PhysioStamina.getDurabilityInterpretation(70.0).contains("Bardzo słaba"))
    }
}
