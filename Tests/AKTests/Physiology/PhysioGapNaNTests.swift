import XCTest
import Foundation
@testable import AK

final class PhysioGapNaNTests: XCTestCase {

    func testHalftimeReoxygenationGapSemantics() {
        let n = 100
        let time = (0..<n).map { Double($0) }
        var power = [Double](repeating: 200.0, count: n)
        power[50] = Double.nan
        for i in 60..<n { power[i] = 500.0 }
        var smo2 = [Double](repeating: 0.0, count: n)
        for i in 0..<50 { smo2[i] = 80.0 - 40.0 * Double(i) / 49.0 }
        smo2[50] = Double.nan
        for i in 51..<n { smo2[i] = 40.0 + 2.0 * Double(i - 50) }
        let frame = PhysioFrame(columns: ["time": time, "watts": power, "smo2": smo2])
        let halftime = PhysioSmO2.calculateHalftimeReoxygenation(
            frame, smo2Col: "smo2", timeCol: "time", powerCol: "watts"
        )
        XCTAssertEqual(halftime ?? Double.nan, 10.0, accuracy: 1e-12)

        var powerB = [Double](repeating: 200.0, count: n)
        powerB[60] = 500.0
        var smo2B = [Double](repeating: 0.0, count: n)
        for i in 0..<60 { smo2B[i] = 80.0 - 40.0 * Double(i) / 59.0 }
        smo2B[20] = Double.nan
        for i in 60..<n { smo2B[i] = 40.0 + 2.0 * Double(i - 60) }
        let frameB = PhysioFrame(columns: ["time": time, "watts": powerB, "smo2": smo2B])
        let halftimeB = PhysioSmO2.calculateHalftimeReoxygenation(
            frameB, smo2Col: "smo2", timeCol: "time", powerCol: "watts"
        )
        XCTAssertNil(halftimeB)
    }

    func testFeldmannPhaseTransitionGapNaN() {
        let n = 100
        var power = (0..<n).map { 100.0 + Double($0) }
        var smo2 = (0..<n).map { 70.0 - 0.05 * Double($0) }
        power[16] = 222.0
        smo2[16] = 61.5
        smo2[20] = Double.nan
        let frame = PhysioFrame(columns: ["watts": power, "smo2": smo2])
        let transition = PhysioSmO2.detectFeldmannPhaseTransition(
            frame, smo2Col: "smo2", powerCol: "watts"
        )
        XCTAssertEqual(transition.power ?? Double.nan, 222.0, accuracy: 1e-12)
        XCTAssertEqual(transition.smo2 ?? Double.nan, 61.5, accuracy: 1e-12)

        var powerB = (0..<n).map { 100.0 + Double($0) }
        powerB[15] = 250.0
        var smo2B = [Double](repeating: 70.0, count: n)
        for i in 0..<10 { smo2B[i] = 60.0 + 2.0 * Double(i) }
        for i in 10..<29 { smo2B[i] = 80.0 }
        smo2B[29] = Double.nan
        let frameB = PhysioFrame(columns: ["watts": powerB, "smo2": smo2B])
        let transitionB = PhysioSmO2.detectFeldmannPhaseTransition(
            frameB, smo2Col: "smo2", powerCol: "watts"
        )
        XCTAssertEqual(transitionB.power ?? Double.nan, 250.0, accuracy: 1e-12)
        XCTAssertEqual(transitionB.smo2 ?? Double.nan, 80.0, accuracy: 1e-12)
    }

    func testThresholdsHrSlopeGapNaN() {
        let stepSec = 180
        let nSteps = 5
        let n = stepSec * nSteps
        var time: [Double] = []
        var watts: [Double] = []
        var hr: [Double] = []
        var smo2: [Double] = []
        for i in 0..<n {
            let t = Double(i)
            let step = floor(t / Double(stepSec))
            time.append(t)
            watts.append(100.0 + 40.0 * step + 2.0 * sin(t / 7.0))
            hr.append(100.0 + 15.0 * step + 0.05 * t)
            smo2.append(75.0 - 6.0 * step - 0.01 * (t - step * Double(stepSec)))
        }
        hr[500] = Double.nan
        let frame = PhysioFrame(columns: [
            "time": time, "watts": watts, "hr": hr, "smo2": smo2
        ])
        let res = PhysioSmO2Thresholds.detectSmo2ThresholdsMoxy(
            frame,
            stepDurationSec: stepSec,
            smo2Col: "smo2",
            powerCol: "watts",
            hrCol: "hr",
            timeCol: "time"
        )
        XCTAssertGreaterThanOrEqual(res.stepData.count, 4)
        let step0 = res.stepData.first { $0.step == 0 }
        XCTAssertNotNil(step0?.hrSlope)
        XCTAssertTrue(step0?.hrSlope?.isFinite ?? false)
        let step2 = res.stepData.first { $0.step == 2 }
        XCTAssertNotNil(step2)
        XCTAssertTrue(step2?.hrSlope?.isNaN ?? false)
    }

    func testLimiterConfidenceWithHalftime() {
        var metrics = PhysioSmO2AdvancedMetrics()
        metrics.slopePer100w = -5.0
        metrics.halftimeReoxySec = 10.0
        metrics.hrCouplingR = -0.5
        let cls = PhysioSmO2.classifySmo2Limiter(metrics)
        XCTAssertEqual(cls.limiterType, "local")
        XCTAssertEqual(cls.confidence, 1.5 / 4.5, accuracy: 1e-12)

        var noHalf = metrics
        noHalf.halftimeReoxySec = nil
        let clsNoHalf = PhysioSmO2.classifySmo2Limiter(noHalf)
        XCTAssertEqual(clsNoHalf.confidence, 1.5 / 3.0, accuracy: 1e-12)
    }

    func testEstimateCarbsBurnedSkipsGapNaN() {
        let vt1 = 150.0
        let vt2 = 250.0
        let frame = PhysioFrame(columns: [
            "watts": [100.0, Double.nan, 200.0, 300.0, Double.nan]
        ])
        func term(_ w: Double, _ fraction: Double) -> Double {
            return (w / PhysioConstants.efficiencyFactor)
                * PhysioConstants.kcalPerJoule
                * fraction
                / PhysioConstants.kcalPerGramCarb
        }
        let expected = term(100.0, PhysioConstants.carbFractionBelowVT1)
            + term(200.0, PhysioConstants.carbFractionVT1VT2)
            + term(300.0, PhysioConstants.carbFractionAboveVT2)
        let got = PhysioNutrition.estimateCarbsBurned(frame, vt1Watts: vt1, vt2Watts: vt2)
        XCTAssertEqual(got, expected, accuracy: 1e-9)
        XCTAssertTrue(got.isFinite)
        let allNaN = PhysioFrame(columns: ["watts": [Double.nan, Double.nan]])
        XCTAssertEqual(
            PhysioNutrition.estimateCarbsBurned(allNaN, vt1Watts: vt1, vt2Watts: vt2),
            0.0,
            accuracy: 1e-12
        )
    }
}
