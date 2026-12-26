import XCTest
import Foundation
@testable import AK

final class DesktopSmo2MoxyTests: XCTestCase {

    private func advancedProcessed(oscillation: Bool = false) -> AKDProcessed {
        let ride = makeAdvancedMoxyRampRide(oscillation: oscillation)
        return AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
    }

    // MARK: - Legacy compatibility + extended branches

    func testExtendedMoxyAddsExpDmaxRegressionZonesAndBaseline() {
        let df = advancedProcessed(oscillation: false)
        let legacy = AKDSmO2Detection.detectSmo2ThresholdsMoxy(
            df: df, stepDurationSec: 180, smo2Col: "smo2",
            powerCol: "watts", hrCol: "heartrate", timeCol: "time"
        )
        let ext = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(
            df: df, stepDurationSec: 180, smo2Col: "smo2",
            powerCol: "watts", hrCol: "heartrate", timeCol: "time"
        )

        // T1/T2_onset stay identical to the legacy smo2_advanced path.
        XCTAssertEqual(ext.t1Watts ?? -1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(ext.t1Smo2 ?? -1, 66.2, accuracy: 1e-9)
        XCTAssertEqual(ext.t2OnsetWatts ?? -1, 280.0, accuracy: 1e-9)
        XCTAssertEqual(ext.t2OnsetSmo2 ?? -1, 59.5, accuracy: 1e-9)
        XCTAssertEqual(ext.t1Watts, legacy.t1Watts)
        XCTAssertEqual(ext.t1HR, legacy.t1HR)
        XCTAssertEqual(ext.t2OnsetWatts, legacy.t2OnsetWatts)
        XCTAssertEqual(ext.t2OnsetHR, legacy.t2OnsetHR)

        // Legacy result keeps the smo2_advanced contract (no extra branches).
        XCTAssertNil(legacy.smo2Baseline)
        XCTAssertNil(legacy.t2InflectionType)
        XCTAssertFalse(legacy.analysisNotes.contains(where: { $0.contains("Exp-Dmax") }))
        XCTAssertFalse(legacy.analysisNotes.contains(where: { $0.contains("4-Knot") }))
        XCTAssertTrue(legacy.analysisNotes.contains(
            "Ramp Test Pipeline: T1+T2_onset only, no T2_steady. Confidence: 95%."
        ))

        // Baseline: mean of median-smoothed SmO2 in the first step window.
        let rawSmo2 = df.col("smo2") ?? []
        let smooth = AKDMath.rollingMedian(rawSmo2, window: 45, minPeriods: 1, centered: true)
        let time = df.time
        var baselineVals: [Double] = []
        for k in 0..<df.n where time[k] <= 180.0 {
            baselineVals.append(smooth[k])
        }
        let expectedBaseline = AKDMath.meanValid(baselineVals)
        XCTAssertEqual(ext.smo2Baseline ?? -1, expectedBaseline, accuracy: 1e-9)

        // Exp-Dmax and 4-knot regression reuse the Physiology implementations on the same frame.
        let frame = PhysioFrame(columns: [
            "time": time,
            "watts": df.col("watts") ?? [],
            "smo2_smooth": smooth
        ], rowCount: df.n)
        let t1 = ext.t1Watts ?? 0
        let expectedExp = PhysioSmO2Breakpoints.detectExpDmax(
            frame, smo2Col: "smo2_smooth", powerCol: "watts",
            minPower: max(t1 * 1.2, 100), baseline: expectedBaseline
        )
        XCTAssertTrue(expectedExp.isValid)
        XCTAssertNotNil(ext.t2ExpDmaxWatts)
        XCTAssertEqual(ext.t2ExpDmaxWatts ?? -1, expectedExp.breakpointPower ?? -2, accuracy: 1e-9)
        XCTAssertEqual(ext.t2ExpDmaxSmO2 ?? -1, expectedExp.breakpointSmO2 ?? -2, accuracy: 1e-9)

        let expectedSeg = PhysioSmO2Breakpoints.detectSmo2Breakpoints(
            frame, smo2Col: "smo2_smooth", powerCol: "watts", method: "3-segment"
        )
        XCTAssertTrue(expectedSeg.isValid)
        XCTAssertEqual(ext.segBP1Watts ?? -1, expectedSeg.bp1Power ?? -2, accuracy: 1e-9)
        XCTAssertEqual(ext.segBP2Watts ?? -1, expectedSeg.bp2Power ?? -2, accuracy: 1e-9)

        // Notes and agreement checks for the extra branches.
        XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ Exp-Dmax T2:") }))
        XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ 4-Knot BP1:") }))
        XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ 4-Knot BP2:") }))
        if let expW = ext.t2ExpDmaxWatts, let t2 = ext.t2OnsetWatts {
            let divergence = abs(expW - t2) / max(t2, 1) * 100.0
            if divergence <= 10 {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("✅ Exp-Dmax agrees with step T2") }))
            } else if divergence <= 20 {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ Exp-Dmax vs step T2:") }))
            } else {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("⚠ Exp-Dmax vs step T2 divergent") }))
            }
        }
        if let b1 = ext.segBP1Watts, let t1W = ext.t1Watts {
            let divergence = abs(b1 - t1W) / max(t1W, 1) * 100.0
            if divergence <= 15 {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("✅ 4-Knot BP1 agrees with step T1") }))
            } else {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ 4-Knot BP1 vs step T1") }))
            }
        }
        if let b2 = ext.segBP2Watts, let t2 = ext.t2OnsetWatts {
            let divergence = abs(b2 - t2) / max(t2, 1) * 100.0
            if divergence <= 15 {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("✅ 4-Knot BP2 agrees with step T2") }))
            } else {
                XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ 4-Knot BP2 vs step T2") }))
            }
        }

        // Confidence points from Exp-Dmax/4-knot agreement (legacy is 95%).
        var expectedConfidence = 95
        if let expW = ext.t2ExpDmaxWatts, let t2 = ext.t2OnsetWatts,
           abs(expW - t2) / max(t2, 1) * 100.0 <= 10 {
            expectedConfidence += 15
        }
        if let b1 = ext.segBP1Watts, let t1W = ext.t1Watts,
           abs(b1 - t1W) / max(t1W, 1) * 100.0 <= 15 {
            expectedConfidence += 10
        }
        if let b2 = ext.segBP2Watts, let t2 = ext.t2OnsetWatts,
           abs(b2 - t2) / max(t2, 1) * 100.0 <= 15 {
            expectedConfidence += 10
        }
        expectedConfidence = min(100, expectedConfidence)
        XCTAssertTrue(ext.analysisNotes.contains(
            "Ramp Test Pipeline: T1+T2_onset only, no T2_steady. Confidence: \(expectedConfidence)%."
        ))

        // Inflection type and 4-domain zones.
        XCTAssertEqual(ext.t2InflectionType, "negative")
        XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("ℹ BP2 inflection: negative") }))
        XCTAssertEqual(ext.zones.map { $0.zone }, [1, 2, 3, 4])
        XCTAssertEqual(ext.zones.map { $0.name }, [
            "Stable Aerobic", "Progressive Extraction", "Non-Steady Severe", "Ischemic Collapse"
        ])
        XCTAssertEqual(ext.zones[0].powerMin, 0.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[0].powerMax, 220.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[1].powerMin, 220.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[1].powerMax, 280.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[2].powerMin, 280.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[2].powerMax, 370.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[3].powerMin, 370.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[3].powerMax, 370.0, accuracy: 1e-9)
        XCTAssertEqual(ext.zones[3].training, "N/A")
        XCTAssertEqual(ext.physiologicalAgreement, legacy.physiologicalAgreement)
    }

    // MARK: - ATT validation flags

    func testExtendedMoxyStoresAttFlags() {
        let df = advancedProcessed(oscillation: false)
        let warn = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(
            df: df, attMm: 12.0
        )
        XCTAssertEqual(warn.attMm ?? -1, 12.0, accuracy: 1e-9)
        XCTAssertTrue(warn.attWarning)
        XCTAssertFalse(warn.attUnreliable)
        XCTAssertTrue(warn.analysisNotes.contains("WARNING: ATT=12.0mm > 10mm - reduced signal quality"))

        let critical = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(
            df: df, attMm: 16.0
        )
        XCTAssertEqual(critical.attMm ?? -1, 16.0, accuracy: 1e-9)
        XCTAssertTrue(critical.attWarning)
        XCTAssertTrue(critical.attUnreliable)
        XCTAssertTrue(critical.analysisNotes.contains("CRITICAL: ATT=16.0mm > 15mm - SmO2 readings UNRELIABLE"))

        let none = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(df: df)
        XCTAssertNil(none.attMm)
        XCTAssertFalse(none.attWarning)
        XCTAssertFalse(none.attUnreliable)
    }

    // MARK: - Optional smoothing

    func testSmoothingMethodsUsePhysiologyHelpers() {
        let n = 300
        let time = (0..<n).map { Double($0) }
        let smo2 = (0..<n).map { 65.0 + 5.0 * sin(Double($0) * 0.7) - 0.01 * Double($0) }

        let median = AKDSmO2Detection.smoothSmo2(smo2, count: n, time: time, method: "median")
        let legacyWindow = AKDSmO2Detection.legacyMedianWindow(count: n)
        XCTAssertEqual(legacyWindow, 31)
        XCTAssertEqual(median, AKDMath.rollingMedian(smo2, window: legacyWindow, minPeriods: 1, centered: true))

        let adaptiveWindow = AKDSmO2Detection.adaptiveMoxyWindow(count: n, time: time)
        XCTAssertEqual(adaptiveWindow, 31)
        let savgol = AKDSmO2Detection.smoothSmo2(smo2, count: n, time: time, method: "savgol")
        XCTAssertEqual(savgol, PhysioMath.savgolFilter(smo2, windowLength: adaptiveWindow, polyorder: 3))
        XCTAssertGreaterThan(zip(savgol, median).map { abs($0.0 - $0.1) }.max() ?? 0, 1e-6)

        let fs = Double(n) / (time.last! - time.first!)
        let ba = PhysioMath.butter2Lowpass(wn: 0.2 / (fs / 2.0))
        let padlen = min(3 * max(ba.b.count, ba.a.count), n - 1)
        let butter = AKDSmO2Detection.smoothSmo2(smo2, count: n, time: time, method: "butterworth")
        XCTAssertEqual(butter, PhysioMath.filtfilt(ba.b, ba.a, smo2, padlen: padlen))
        XCTAssertGreaterThan(zip(butter, median).map { abs($0.0 - $0.1) }.max() ?? 0, 1e-6)

        // Low sample rate (cutoff >= Nyquist) falls back to adaptive-window median.
        let slowTime = (0..<n).map { Double($0) * 1000.0 }
        let slowWindow = AKDSmO2Detection.adaptiveMoxyWindow(count: n, time: slowTime)
        XCTAssertEqual(slowWindow, 5)
        let fallback = AKDSmO2Detection.smoothSmo2(smo2, count: n, time: slowTime, method: "butterworth")
        XCTAssertEqual(fallback, AKDMath.rollingMedian(smo2, window: slowWindow, minPeriods: 1, centered: true))
    }

    func testExtendedMoxyRecordsSmoothingMethod() {
        let df = advancedProcessed(oscillation: false)
        let ext = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(
            df: df, smoothingMethod: "savgol"
        )
        XCTAssertEqual(ext.smoothingMethod, "savgol")
        XCTAssertTrue(ext.analysisNotes.contains(where: { $0.hasPrefix("Ramp Test Pipeline:") }))
    }

    // MARK: - Missing columns

    func testExtendedMoxyMissingColumns() {
        let res = AKDSmO2Detection.detectSmo2ThresholdsMoxyExtended(df: AKDProcessed.empty)
        XCTAssertTrue(res.analysisNotes.contains("❌ Brak kolumny SmO2"))
        XCTAssertTrue(res.zones.isEmpty)
        XCTAssertNil(res.t2ExpDmaxWatts)
        XCTAssertNil(res.segBP1Watts)
        XCTAssertNil(res.smo2Baseline)
    }
}
