import XCTest
import Foundation
@testable import AK

final class DesktopThresholdsTests: XCTestCase {

    private func makeSettings() -> Settings {
        var s = Settings()
        s.cp = 280.0
        s.wPrime = 20000.0
        s.weight = 75.0
        s.extra["vt1_watts"] = 220.0
        s.extra["vt2_watts"] = 290.0
        s.extra["vt1_vent"] = 50.0
        s.extra["vt2_vent"] = 80.0
        return s
    }

    private func rampRide() -> Ride {
        let n = 1800
        var time = [Double](repeating: 0, count: n)
        var power = [Double](repeating: 0, count: n)
        var hr = [Double](repeating: 0, count: n)
        var smo2 = [Double](repeating: 0, count: n)
        var ve = [Double](repeating: 0, count: n)
        var br = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i)
            let w = 100.0 + 30.0 * floor(t / 180.0)
            let intensity = (w - 100.0) / 270.0
            time[i] = t
            power[i] = w
            hr[i] = 95.0 + 85.0 * intensity
            smo2[i] = 72.0 - 45.0 * pow(intensity, 1.6)
            let excess = max(intensity - 0.55, 0.0)
            ve[i] = 25.0 + 20.0 * intensity + 90.0 * pow(excess, 1.5)
            br[i] = 20.0 + 25.0 * intensity
        }
        return Ride(columns: [
            "time": time, "power": power, "hr": hr,
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": smo2, "thb": Array(repeating: 12.5, count: n),
            "ve": ve, "tymebreathrate": br
        ], name: "ramp.csv")
    }

    private func processedRamp() -> AKDProcessed {
        let frame = AKDFrameBuilder.frame(from: rampRide())
        return AKDProcessing.processData(frame)
    }

    // MARK: - Step detection (step_detection.py)

    func testStepTestRangeOnDeterministicRamp() {
        let df = processedRamp()
        let range = AKDStepDetection.detectStepTestRange(df, powerColumn: "watts", timeColumn: "time")
        XCTAssertNotNil(range)
        guard let r = range else { return }
        XCTAssertTrue(r.isValid)
        XCTAssertEqual(r.steps.count, 10)
        XCTAssertEqual(r.startTime, 0.0, accuracy: 1e-9)
        XCTAssertEqual(r.endTime, 1799.0, accuracy: 1e-9)
        XCTAssertEqual(r.minPower, 100.0, accuracy: 1e-9)
        XCTAssertEqual(r.maxPower, 370.0, accuracy: 1e-9)
        XCTAssertEqual(r.notes, ["Detected 10 steps"])

        let first = r.steps[0]
        XCTAssertEqual(first.stepNumber, 1)
        XCTAssertEqual(first.startTime, 0.0, accuracy: 1e-9)
        XCTAssertEqual(first.endTime, 180.0, accuracy: 1e-9)
        XCTAssertEqual(first.durationSec, 180.0, accuracy: 1e-9)
        XCTAssertEqual(first.avgPower, 100.0, accuracy: 1e-6)
        XCTAssertEqual(first.powerDiffFromPrev, 0.0, accuracy: 1e-9)

        let second = r.steps[1]
        XCTAssertEqual(second.startTime, 180.0, accuracy: 1e-9)
        XCTAssertEqual(second.avgPower, 130.0, accuracy: 1e-6)
        XCTAssertEqual(second.powerDiffFromPrev, 30.0, accuracy: 1e-6)

        let last = r.steps[9]
        XCTAssertEqual(last.stepNumber, 10)
        XCTAssertEqual(last.startTime, 1620.0, accuracy: 1e-9)
        XCTAssertEqual(last.endTime, 1770.0, accuracy: 1e-9)
        XCTAssertEqual(last.durationSec, 150.0, accuracy: 1e-9)
        XCTAssertEqual(last.avgPower, 370.0, accuracy: 1e-6)
    }

    // MARK: - Validator (test_validator.py)

    func testValidationReportOnDeterministicRamp() {
        let df = processedRamp()
        let report = AKDTestValidator.validateRampTest(df, powerColumn: "watts", timeColumn: "time")
        XCTAssertEqual(report.status, "valid")
        XCTAssertEqual(report.qualityScore, 100.0, accuracy: 1e-6)
        XCTAssertEqual(report.qualityLabel, "Wysoka")
        XCTAssertTrue(report.criteria.values.allSatisfy { $0 })
        XCTAssertEqual(report.criteriaOrder, ["duration", "steps_count", "monotonicity", "power_stability", "data_gaps", "cadence"])
        XCTAssertEqual(report.details["duration"]?.valueDisplay, "30.0 min")
        XCTAssertEqual(report.details["duration"]?.expected, "5-60 min")
        XCTAssertEqual(report.details["steps_count"]?.valueDisplay, "10 stopni")
        XCTAssertEqual(report.details["steps_count"]?.expected, "3-20 stopni")
        XCTAssertEqual(report.details["monotonicity"]?.valueDisplay, "100%")
        XCTAssertEqual(report.details["monotonicity"]?.expected, "≥70%")
        XCTAssertEqual(report.details["power_stability"]?.valueDisplay, "3.9% CV")
        XCTAssertEqual(report.details["power_stability"]?.expected, "≤15%")
        XCTAssertEqual(report.details["data_gaps"]?.valueDisplay, "0s")
        XCTAssertEqual(report.details["data_gaps"]?.expected, "≤5s")
        XCTAssertEqual(report.details["cadence"]?.valueDisplay, "100% w zakresie")
        XCTAssertEqual(report.details["cadence"]?.expected, "60-120 rpm (≥80%)")
        XCTAssertTrue(report.recommendations.isEmpty)
        XCTAssertTrue(report.warnings.isEmpty)
    }

    // MARK: - VT detection (ventilatory.py)

    func testDetectVtFromStepsDeterministicRamp() {
        let df = processedRamp()
        guard let range = AKDStepDetection.detectStepTestRange(df) else {
            XCTFail("Expected valid step range")
            return
        }
        let vt = AKDVentilatory.detectVtFromSteps(
            df: df, stepRange: range,
            veColumn: "tymeventilation", powerColumn: "watts",
            hrColumn: "heartrate", timeColumn: "time",
            vt1SlopeThreshold: 0.07, vt2SlopeThreshold: 0.10
        )
        XCTAssertEqual(vt.vt1Watts ?? -1, 334.0, accuracy: 1e-6)
        XCTAssertEqual(vt.vt1HR ?? -1, 169.0, accuracy: 1e-6)
        XCTAssertEqual(vt.vt1VE ?? -1, 72.2, accuracy: 1e-6)
        XCTAssertEqual(vt.vt1BR ?? -1, 45.0, accuracy: 1e-6)
        XCTAssertEqual(vt.vt1StepNumber, 10)
        XCTAssertNil(vt.vt2Watts)
        XCTAssertNil(vt.vt2HR)
        XCTAssertNotNil(vt.vt1Zone)
        if let zone = vt.vt1Zone {
            XCTAssertEqual(zone.rangeWatts.0, 250.0, accuracy: 1e-6)
            XCTAssertEqual(zone.rangeWatts.1, 370.0, accuracy: 1e-6)
            XCTAssertEqual(zone.confidence, -0.08620602419807372, accuracy: 1e-6)
            XCTAssertEqual(zone.method, "step_ve_slope_range")
            XCTAssertEqual(zone.description, "VT1 zone spanning Steps 6-10")
            if let hrRange = zone.rangeHR {
                XCTAssertEqual(hrRange.0, 142.2222222222222, accuracy: 1e-4)
                XCTAssertEqual(hrRange.1, 180.0, accuracy: 1e-6)
            } else {
                XCTFail("Expected VT1 HR range")
            }
        }
    }

    func testAnalyzeStepTestAggregatesThresholds() {
        let df = processedRamp()
        let result = AKDVentilatory.analyzeStepTest(
            df, stepDurationSec: 180, powerColumn: "watts",
            veColumn: "tymeventilation", smo2Column: "smo2",
            hrColumn: "heartrate", timeColumn: "time"
        )
        XCTAssertEqual(result.stepsAnalyzed, 10)
        XCTAssertEqual(result.vt1Watts ?? -1, 334.0, accuracy: 1e-6)
        XCTAssertEqual(result.vt1HR ?? -1, 169.0, accuracy: 1e-6)
        XCTAssertEqual(result.vt1VE ?? -1, 72.2, accuracy: 1e-6)
        XCTAssertEqual(result.vt1BR ?? -1, 45.0, accuracy: 1e-6)
        XCTAssertNil(result.vt2Watts)
        // Python analyze_step_test does not copy vt zones from detect_vt_from_steps
        XCTAssertNil(result.vt1Zone)
        XCTAssertNil(result.vt2Zone)
        XCTAssertNotNil(result.validationReport)
        XCTAssertEqual(result.validationReport?.status, "valid")
        XCTAssertEqual(result.smo2_1_watts ?? -1, 181.0, accuracy: 1e-6)
        XCTAssertEqual(result.smo2_1_hr ?? -1, 120.0, accuracy: 1e-6)
        XCTAssertEqual(result.smo2_1_value ?? -1, 65.3, accuracy: 1e-6)
        XCTAssertNil(result.smo2_2_watts)
    }

    // MARK: - SmO2 step detection (metabolic.py)

    func testSmo2FromStepsDeterministicRamp() {
        let df = processedRamp()
        guard let range = AKDStepDetection.detectStepTestRange(df) else {
            XCTFail("Expected valid step range")
            return
        }
        let res = AKDSmO2Detection.detectSmo2FromSteps(
            df: df, stepRange: range, smo2Column: "smo2",
            powerColumn: "watts", hrColumn: "heartrate", timeColumn: "time"
        )
        XCTAssertEqual(res.smo2_1_watts ?? -1, 181.0, accuracy: 1e-6)
        XCTAssertEqual(res.smo2_1_hr ?? -1, 120.0, accuracy: 1e-6)
        XCTAssertEqual(res.smo2_1_value ?? -1, 65.3, accuracy: 1e-6)
        XCTAssertNil(res.smo2_2_watts)
        XCTAssertFalse(res.notes.isEmpty)
    }

    func testSmo2FromStepsRequiresThreeSteps() {
        let df = processedRamp()
        let tiny = AKDStepTestRange(startTime: 0, endTime: 100, steps: [], minPower: 0, maxPower: 0, isValid: true, notes: [])
        let res = AKDSmO2Detection.detectSmo2FromSteps(
            df: df, stepRange: tiny, smo2Column: "smo2",
            powerColumn: "watts", hrColumn: "heartrate", timeColumn: "time"
        )
        XCTAssertTrue(res.notes.contains("Insufficient steps for SmO2 detection (need > 2)"))
    }

    // MARK: - Moxy pipeline (smo2_thresholds.py)

    func testMoxyThresholdsOnDeterministicRamp() {
        let df = processedRamp()
        let res = AKDSmO2Detection.detectSmo2ThresholdsMoxy(
            df: df, stepDurationSec: 180, smo2Col: "smo2", powerCol: "watts",
            hrCol: "heartrate", timeCol: "time", cpWatts: 280, hrMax: 180,
            vt1Watts: 334.0, rcpOnsetWatts: nil
        )
        XCTAssertNil(res.t1Watts)
        XCTAssertNil(res.t2OnsetWatts)
        XCTAssertNil(res.t1HR)
        XCTAssertEqual(res.physiologicalAgreement, "low")
        XCTAssertTrue(res.analysisNotes.contains("⚠️ T1 nie wykryto"))
        XCTAssertTrue(res.analysisNotes.contains("⚠️ T2_onset nie wykryto"))
        XCTAssertTrue(res.analysisNotes.contains("ℹ️ T2_steady N/A w teście rampowym (brak plateau do detekcji MLSS_local)"))
    }

    // MARK: - Session thresholds (summary.py::detect_session_thresholds)

    func testDetectSessionThresholdsConstantRide() {
        let n = 600
        let ride = Ride(columns: [
            "time": (0..<n).map { Double($0) },
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 140.0, count: n),
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": Array(repeating: 60.0, count: n),
            "thb": Array(repeating: 12.0, count: n),
            "ve": Array(repeating: 50.0, count: n),
            "tymebreathrate": Array(repeating: 25.0, count: n)
        ], name: "const.csv")
        let processed = AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
        let (threshold, smo2) = AKDVentilatory.detectSessionThresholds(processed, cpInput: 280.0)
        XCTAssertEqual(threshold.validationReport?.status, "conditional")
        XCTAssertEqual(threshold.validationReport?.qualityScore ?? -1, 80.0, accuracy: 1e-6)
        XCTAssertNil(threshold.vt1Watts)
        XCTAssertNil(threshold.vt2Watts)
        XCTAssertNil(threshold.vt1Zone)
        XCTAssertNil(threshold.vt2Zone)
        XCTAssertNotNil(smo2)
        XCTAssertNil(smo2?.t1Watts)
        XCTAssertNil(smo2?.t2OnsetWatts)
    }

    // MARK: - Sliding-window VT fallback (ventilatory.py)

    func testDetectVtTransitionZonePiecewiseLinearRamp() {
        let n = 1200
        var time = [Double](repeating: 0, count: n)
        var power = [Double](repeating: 0, count: n)
        var ve = [Double](repeating: 0, count: n)
        var hr = [Double](repeating: 0, count: n)
        var cur = 20.0
        for t in 0..<n {
            let tv = Double(t)
            time[t] = tv
            power[t] = 100.0 + (tv / 1200.0) * 300.0
            hr[t] = 100.0 + (tv / 1200.0) * 80.0
            let slope = t < 400 ? 0.02 : (t < 800 ? 0.06 : 0.16)
            if t > 0 { cur += slope }
            ve[t] = cur
        }
        let processed = AKDProcessed(columns: [
            "time": time, "watts": power, "tymeventilation": ve, "hr": hr
        ], n: n)
        let (z1, z2) = AKDVentilatory.detectVtTransitionZone(
            processed, windowDuration: 60, stepSize: 10,
            veColumn: "tymeventilation", powerColumn: "watts",
            hrColumn: "hr", timeColumn: "time"
        )
        XCTAssertNotNil(z1)
        if let zone = z1 {
            XCTAssertEqual(zone.rangeWatts.0, 202.375, accuracy: 1e-3)
            XCTAssertEqual(zone.rangeWatts.1, 202.375, accuracy: 1e-3)
            XCTAssertEqual(zone.confidence, 0.892, accuracy: 5e-3)
            XCTAssertEqual(zone.method, "Sliding Window (threshold 0.05)")
        }
        XCTAssertNil(z2)
    }

    // MARK: - Math helpers

    func testPandasRollingSemantics() {
        // centered even/odd windows
        let values = (0..<10).map { Double($0) }
        let centered5 = AKDMath.rollingMean(values, window: 5, minPeriods: 1, centered: true)
        XCTAssertEqual(centered5, [1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 7.5, 8.0])
        let centered4 = AKDMath.rollingMean(values, window: 4, minPeriods: 1, centered: true)
        XCTAssertEqual(centered4[0], 0.5, accuracy: 1e-9)
        XCTAssertEqual(centered4[1], 1.0, accuracy: 1e-9)
        XCTAssertEqual(centered4[2], 1.5, accuracy: 1e-9)
        XCTAssertEqual(centered4[9], 8.0, accuracy: 1e-9)

        // linregress matches scipy example: x=[0,1,2,5], y=[2,1,4,8]
        let reg = AKDMath.linregress([0, 1, 2, 5], [2, 1, 4, 8])
        XCTAssertEqual(reg?.slope ?? -1, 1.3571428571428572, accuracy: 1e-9)
        XCTAssertEqual(reg?.intercept ?? -1, 1.0357142857142856, accuracy: 1e-9)
        XCTAssertEqual(reg?.r ?? -1, 0.947045093930531, accuracy: 1e-9)
        XCTAssertEqual(reg?.stderr ?? -1, 0.32537262782658183, accuracy: 1e-9)

        // savgol_filter(window 5, polyorder 2) reference
        let sg = AKDMath.savgol5Poly2([5, 3, 8, 1, 9, 2, 7])
        let expected = [5.142857142857146, 4.02857142857143, 4.057142857142854, 5.885714285714284, 4.114285714285711, 4.65714285714286, 6.485714285714288]
        for i in 0..<expected.count {
            XCTAssertEqual(sg[i], expected[i], accuracy: 1e-9)
        }

        // centered rolling median
        let med = AKDMath.rollingMedian([5, 1, 2, 9, 3, 4, 7], window: 5, minPeriods: 1, centered: true)
        XCTAssertEqual(med, [2.0, 3.5, 3.0, 3.0, 4.0, 5.5, 4.0])
    }

    // MARK: - Summary/PDF SmO2 thresholds (smo2_advanced.py)

    func testSummaryMoxyThresholdsUseAdvancedAlgorithm() {
        let ride = makeAdvancedMoxyRampRide(oscillation: false)
        let processed = AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
        let res = AKDSmO2Detection.detectSmo2ThresholdsMoxy(
            df: processed, stepDurationSec: 180, smo2Col: "smo2",
            powerCol: "watts", hrCol: "heartrate", timeCol: "time"
        )
        XCTAssertEqual(res.t1Watts ?? -1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(res.t1HR ?? -1, 146.0, accuracy: 1e-9)
        XCTAssertEqual(res.t1Smo2 ?? -1, 66.2, accuracy: 1e-9)
        XCTAssertEqual(res.t1Gradient ?? 1, -0.1292, accuracy: 1e-9)
        XCTAssertEqual(res.t1Trend ?? 1, -0.72, accuracy: 1e-9)
        XCTAssertEqual(res.t1SD ?? -1, 0.31, accuracy: 1e-9)
        XCTAssertEqual(res.t1Step ?? -1, 4)
        XCTAssertEqual(res.t2OnsetWatts ?? -1, 280.0, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetHR ?? -1, 166.0, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetSmo2 ?? -1, 59.5, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetGradient ?? 1, -0.196, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetCurvature ?? 1, -0.00272, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetSD ?? -1, 0.1, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetStep ?? -1, 6)
        XCTAssertEqual(res.t2Watts ?? -1, 280.0, accuracy: 1e-9)
        XCTAssertEqual(res.physiologicalAgreement, "low")
        XCTAssertNil(res.smo2Baseline)
        XCTAssertTrue(res.analysisNotes.contains(
            "SmO₂ T1: 220W @ 66.2% (slope=-0.72%/min, CV=0.5%) [🟡 Local]"
        ))
        XCTAssertTrue(res.analysisNotes.contains(
            "SmO₂ T2_onset: 280W @ 59.5% (slope=-0.2%/min, curv=-0.00272) [🟡 Local]"
        ))
        XCTAssertTrue(res.analysisNotes.contains(
            "Ramp Test Pipeline: T1+T2_onset only, no T2_steady. Confidence: 95%."
        ))
    }

    func testSummaryMoxyUsesFixedWindowAndTwoStepTrend() {
        let ride = makeAdvancedMoxyRampRide(oscillation: true)
        let processed = AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
        let res = AKDSmO2Detection.detectSmo2ThresholdsMoxy(
            df: processed, stepDurationSec: 180, smo2Col: "smo2",
            powerCol: "watts", hrCol: "heartrate", timeCol: "time"
        )
        // Reference values from Python smo2_advanced.py (window 45 s, no baseline):
        // the old smo2_thresholds port (31 s window) yields 65.9 / -2.1 / 1.31 here.
        XCTAssertEqual(res.t1Watts ?? -1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(res.t1Smo2 ?? -1, 65.2, accuracy: 1e-9)
        XCTAssertEqual(res.t1Gradient ?? 1, -0.1468, accuracy: 1e-9)
        XCTAssertEqual(res.t1Trend ?? 1, -0.72, accuracy: 1e-9)
        XCTAssertEqual(res.t1SD ?? -1, 0.34, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetWatts ?? -1, 280.0, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetSmo2 ?? -1, 58.8, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetGradient ?? 1, -0.1784, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetCurvature ?? 1, -0.00258, accuracy: 1e-9)
        XCTAssertEqual(res.t2OnsetSD ?? -1, 0.13, accuracy: 1e-9)
        XCTAssertNil(res.smo2Baseline)
        XCTAssertTrue(res.analysisNotes.contains(
            "SmO₂ T1: 220W @ 65.2% (slope=-0.72%/min, CV=0.5%) [🟡 Local]"
        ))
        XCTAssertTrue(res.analysisNotes.contains(
            "SmO₂ T2_onset: 280W @ 58.8% (slope=-0.3%/min, curv=-0.00258) [🟡 Local]"
        ))
    }

    func testDetectSessionThresholdsUsesAdvancedMoxy() {
        let ride = makeAdvancedMoxyRampRide(oscillation: false)
        let processed = AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
        let (_, smo2) = AKDVentilatory.detectSessionThresholds(processed, cpInput: 280.0)
        XCTAssertEqual(smo2?.t1Watts ?? -1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(smo2?.t1HR ?? -1, 146.0, accuracy: 1e-9)
        XCTAssertEqual(smo2?.t1Smo2 ?? -1, 66.2, accuracy: 1e-9)
        XCTAssertEqual(smo2?.t2OnsetWatts ?? -1, 280.0, accuracy: 1e-9)
        XCTAssertEqual(smo2?.t2OnsetHR ?? -1, 166.0, accuracy: 1e-9)
        XCTAssertEqual(smo2?.t2OnsetSmo2 ?? -1, 59.5, accuracy: 1e-9)
    }
}

/// Deterministic 10 x 180 s ramp whose SmO2 drops steeply in steps 4-5 and 7-9.
/// Reference values are generated with modules/calculations/smo2_advanced.py.
func makeAdvancedMoxyRampRide(oscillation: Bool) -> Ride {
    let n = 1800
    var time = [Double](repeating: 0, count: n)
    var power = [Double](repeating: 0, count: n)
    var hr = [Double](repeating: 0, count: n)
    var smo2 = [Double](repeating: 0, count: n)
    for i in 0..<10 {
        for phase in 0..<180 {
            let idx = i * 180 + phase
            let p = Double(phase)
            time[idx] = Double(idx)
            power[idx] = 100.0 + 30.0 * Double(i)
            hr[idx] = 100.0 + 10.0 * Double(i) + 8.0 * p / 179.0
            var base: Double
            switch i {
            case 4: base = 68.03 - 0.012 * p
            case 5: base = 65.07 - 0.012 * p
            case 6: base = 60.11 - 0.004 * p
            case 7: base = 56.0 - 0.03 * p
            case 8: base = 46.0 - 0.02 * p
            case 9: base = 38.0 - 0.02 * p
            default: base = 72.0 - 0.3 * Double(i) - 0.0005 * p
            }
            if oscillation && (i == 4 || i == 5 || i == 6) {
                let amp: Double = (i == 4 || i == 5) ? 1.2 : 0.8
                base += ((phase % 45) < 22 ? amp : -amp)
            }
            smo2[idx] = base
        }
    }
    return Ride(columns: [
        "time": time, "power": power, "hr": hr, "smo2": smo2
    ], name: "moxy_ramp.csv")
}
