import XCTest
import Foundation
@testable import AK

final class DesktopCalculationsTests: XCTestCase {

    private func makeSettings() -> Settings {
        var s = Settings()
        s.cp = 280.0
        s.wPrime = 20000.0
        s.weight = 75.0
        s.maxHR = 185.0
        s.extra["vt1_watts"] = 220.0
        s.extra["vt2_watts"] = 290.0
        s.extra["vt1_vent"] = 50.0
        s.extra["vt2_vent"] = 80.0
        return s
    }

    /// 600 s constant ride (mirrors the reference Python check in services/session_analysis.py).
    private func constantRide() -> Ride {
        let n = 600
        let time = (0..<n).map { Double($0) }
        return Ride(columns: [
            "time": time,
            "power": Array(repeating: 200.0, count: n),
            "hr": Array(repeating: 140.0, count: n),
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": Array(repeating: 60.0, count: n),
            "thb": Array(repeating: 12.0, count: n),
            "ve": Array(repeating: 50.0, count: n),
            "tymebreathrate": Array(repeating: 25.0, count: n)
        ], name: "const.csv")
    }

    /// 3-block variable ride: 200 s @150 W, 200 s @300 W (HR ramps 120->150), 200 s @180 W.
    private func variableRide() -> Ride {
        let n = 600
        let time = (0..<n).map { Double($0) }
        var power = [Double](repeating: 150.0, count: n)
        for i in 200..<400 { power[i] = 300.0 }
        for i in 400..<600 { power[i] = 180.0 }
        var hr = [Double](repeating: 120.0, count: n)
        for i in 0..<200 { hr[i] = 120.0 }
        for i in 0..<200 { hr[200 + i] = 120.0 + 30.0 * Double(i) / 199.0 }
        for i in 400..<600 { hr[i] = 155.0 }
        return Ride(columns: [
            "time": time,
            "power": power,
            "hr": hr,
            "cadence": Array(repeating: 90.0, count: n)
        ], name: "variable.csv")
    }

    /// Deterministic ramp: 10 x 180 s steps 100..370 W (30 W increments).
    func makeDeterministicRampRide(name: String = "ride.csv") -> Ride {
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
            "time": time,
            "power": power,
            "hr": hr,
            "cadence": Array(repeating: 90.0, count: n),
            "smo2": smo2,
            "thb": Array(repeating: 12.5, count: n),
            "ve": ve,
            "tymebreathrate": br
        ], name: name)
    }

    // MARK: - Header metrics

    func testHeaderMetricsConstant() {
        let settings = makeSettings()
        let pipeline = AKDPipeline.run(ride: constantRide(), hasRide: true, settings: settings)
        XCTAssertEqual(pipeline.header.np, 200.0, accuracy: 1e-6)
        XCTAssertEqual(pipeline.header.ifFactor, 0.7142857142857143, accuracy: 1e-6)
        XCTAssertEqual(pipeline.header.tss, 8.503401360544217, accuracy: 1e-3)
        XCTAssertEqual(pipeline.header.workKj, 120.0, accuracy: 1e-6)
    }

    func testHeaderMetricsVariable() {
        let settings = makeSettings()
        let pipeline = AKDPipeline.run(ride: variableRide(), hasRide: true, settings: settings)
        XCTAssertEqual(pipeline.header.np, 236.06453162238185, accuracy: 1e-3)
        XCTAssertEqual(pipeline.header.ifFactor, 0.843087612937078, accuracy: 1e-4)
        XCTAssertEqual(pipeline.header.tss, 11.846612051465673, accuracy: 1e-3)
        XCTAssertEqual(pipeline.header.workKj, 126.0, accuracy: 1e-6)
    }

    // MARK: - Metrics

    func testMetricsConstantRide() {
        let settings = makeSettings()
        let pipeline = AKDPipeline.run(ride: constantRide(), hasRide: true, settings: settings)
        let m = pipeline.metrics
        XCTAssertEqual(m.avgWatts, 200.0, accuracy: 1e-6)
        XCTAssertEqual(m.avgHR, 140.0, accuracy: 1e-6)
        XCTAssertEqual(m.avgCadence, 90.0, accuracy: 1e-6)
        XCTAssertEqual(m.avgVent, 50.0, accuracy: 1e-6)
        XCTAssertEqual(m.avgRR, 25.0, accuracy: 1e-6)
        XCTAssertEqual(m.powerHR, 1.4285714285714286, accuracy: 1e-6)
        XCTAssertEqual(m.efFactor, 1.4285714285714286, accuracy: 1e-6)
        XCTAssertEqual(m.workAboveCPKj, 0.0, accuracy: 1e-6)
        XCTAssertEqual(m.np, 200.0, accuracy: 1e-6)
        XCTAssertEqual(m.workKj, 120.0, accuracy: 1e-6)
        XCTAssertEqual(m.vlamaxEst ?? -1, 0.2, accuracy: 1e-6)
        XCTAssertEqual(m.vo2MaxEst, 46.1, accuracy: 1e-6)
        XCTAssertEqual(pipeline.decoupling, 0.0, accuracy: 1e-6)
        XCTAssertEqual(pipeline.driftZ2, 0.0, accuracy: 1e-6)
        XCTAssertNil(m.maxHSI)
    }

    func testMetricsVariableRide() {
        let settings = makeSettings()
        let pipeline = AKDPipeline.run(ride: variableRide(), hasRide: true, settings: settings)
        let m = pipeline.metrics
        XCTAssertEqual(m.avgWatts, 210.0, accuracy: 1e-6)
        XCTAssertEqual(m.avgHR, 136.66666666666666, accuracy: 1e-4)
        XCTAssertEqual(m.powerHR, 1.5365853658536586, accuracy: 1e-4)
        XCTAssertEqual(m.efFactor, 1.5494901088965713, accuracy: 1e-4)
        XCTAssertEqual(m.workAboveCPKj, 4.0, accuracy: 1e-4)
        XCTAssertEqual(m.np, 236.06453162238185, accuracy: 1e-3)
        XCTAssertEqual(m.workKj, 126.0, accuracy: 1e-6)
        XCTAssertEqual(m.vlamaxEst ?? -1, 0.2, accuracy: 1e-6)
        XCTAssertEqual(m.vo2MaxEst, 58.5, accuracy: 1e-6)
        XCTAssertEqual(pipeline.decoupling, 4.728154675356651, accuracy: 1e-4)
        XCTAssertEqual(pipeline.driftZ2, 0.0, accuracy: 1e-6)
    }

    func testVO2maxSitkoAndEmpty() {
        XCTAssertEqual(AKDCalculations.vo2maxSitko(mmp5min: 200.0, weight: 75.0), 40.26333333333333, accuracy: 1e-6)
        XCTAssertEqual(AKDCalculations.vo2maxSitko(mmp5min: nil, weight: 75.0), 0.0)
        XCTAssertEqual(AKDCalculations.vo2maxSitko(mmp5min: 200.0, weight: 0.0), 0.0)
    }

    func testNormalizedPowerConstant() {
        let frame = AKDFrameBuilder.frame(from: Ride(columns: [
            "power": Array(repeating: 200.0, count: 100)
        ], name: "p"))
        let processed = AKDProcessing.processData(frame)
        XCTAssertEqual(AKDCalculations.normalizedPower(processed), 200.0, accuracy: 1e-6)
    }

    // MARK: - Heat strain summary (tests/test_heat_strain_core.py)

    private func heatSummary(time: [Double], hsi: [Double], legacyHsi: [Double]? = nil) -> AKDHeatStrainSummary? {
        var cols: [String: [Double]] = ["time": time, "heat_strain_index": hsi]
        if let legacy = legacyHsi { cols["hsi"] = legacy }
        return AKDProcessing.heatStrainSummary(cols)
    }

    func testHeatStrainZonesExclusiveAndSumTo100() {
        let summary = heatSummary(time: (0..<5).map { Double($0) }, hsi: [0.0, 0.5, 1.2, 3.5, 7.2])
        XCTAssertNotNil(summary)
        guard let s = summary else { return }
        let sum = s.zonePct.reduce(0.0, +)
        XCTAssertEqual(sum, 100.0, accuracy: 0.1)
        XCTAssertEqual(s.zonePct[0], 40.0, accuracy: 1e-6)
        XCTAssertEqual(s.zonePct[1], 20.0, accuracy: 1e-6)
        XCTAssertEqual(s.zonePct[2], 20.0, accuracy: 1e-6)
        XCTAssertEqual(s.zonePct[3], 20.0, accuracy: 1e-6)
        XCTAssertEqual(s.peakHSI, 7.2, accuracy: 1e-6)
        XCTAssertEqual(s.timeAbove1Pct, 60.0, accuracy: 1e-6)
    }

    func testHeatStrainUsesMeasuredIntervals() {
        let s = heatSummary(time: [0.0, 5.0, 10.0, 15.0], hsi: [0.0, 8.0, 8.0, 0.0])
        XCTAssertNotNil(s)
        XCTAssertEqual(s?.timeHighSeconds ?? -1, 10.0, accuracy: 1e-6)
        let sum = s?.zonePct.reduce(0.0, +) ?? -1
        XCTAssertEqual(sum, 100.0, accuracy: 0.1)
    }

    func testHeatStrainDropsOutOfRangeValues() {
        let s = heatSummary(time: [0.0, 1.0, 2.0], hsi: [0.0, 70.0, 8.0])
        XCTAssertEqual(s?.peakHSI ?? -1, 8.0, accuracy: 1e-6)
        XCTAssertEqual(s?.meanHSI ?? -1, 4.0, accuracy: 1e-6)
    }

    func testHeatStrainMissingOrInvalidReturnsNil() {
        XCTAssertNil(AKDProcessing.heatStrainSummary(["time": [0, 1, 2], "watts": [200, 200, 200]]))
        XCTAssertNil(AKDProcessing.heatStrainSummary(["time": [0, 1, 2], "heat_strain_index": [70.0, -3.0, Double.nan]]))
    }

    func testHeatStrainRecordedColumnWinsOverLegacy() {
        let s = heatSummary(time: [0.0, 1.0], hsi: [1.0, 2.0], legacyHsi: [9.0, 9.0])
        XCTAssertEqual(s?.peakHSI ?? -1, 2.0, accuracy: 1e-6)
        XCTAssertEqual(AKDProcessing.findHSIColumn(["hsi": [9.0], "heat_strain_index": [1.0]]), "heat_strain_index")
    }

    // MARK: - Processing (data_processing.py)

    func testProcessingKeepsHSIZeroAndDoesNotInterpolate() {
        let ride = Ride(columns: [
            "time": [0.0, 1.0, 2.0, 3.0],
            "power": [200.0, 200.0, 200.0, 200.0],
            "heat_strain_index": [0.0, Double.nan, 2.0, 0.0]
        ], name: "hsi.csv")
        let frame = AKDFrameBuilder.frame(from: ride)
        let processed = AKDProcessing.processData(frame)
        let hsi = processed.col("heat_strain_index") ?? []
        XCTAssertEqual(hsi.count, 4)
        XCTAssertEqual(hsi[0], 0.0, accuracy: 1e-9)
        XCTAssertTrue(hsi[1].isNaN)
        XCTAssertEqual(hsi[2], 2.0, accuracy: 1e-9)
        XCTAssertEqual(hsi[3], 0.0, accuracy: 1e-9)
    }

    func testProcessingResamplesGapsAndSmooths() {
        let ride = Ride(columns: [
            "time": [0.0, 1.0, 2.0, 30.0, 31.0, 32.0],
            "power": [200.0, 200.0, 200.0, 200.0, 200.0, 200.0],
            "heat_strain_index": [0.0, Double.nan, 2.0, 0.0, 1.0, 2.0]
        ], name: "gap.csv")
        let processed = AKDProcessing.processData(AKDFrameBuilder.frame(from: ride))
        XCTAssertEqual(processed.n, 33)
        XCTAssertEqual(processed.time.last ?? -1, 32.0, accuracy: 1e-9)
        let watts = processed.col("watts") ?? []
        XCTAssertEqual(watts.count, 33)
        for v in watts { XCTAssertEqual(v, 200.0, accuracy: 1e-6) }
        let hsi = processed.col("heat_strain_index") ?? []
        XCTAssertEqual(hsi[0], 0.0, accuracy: 1e-9)
        XCTAssertTrue(hsi[1].isNaN)
        XCTAssertEqual(hsi[2], 2.0, accuracy: 1e-9)
        XCTAssertTrue(hsi[3].isNaN)
        XCTAssertEqual(hsi[30], 0.0, accuracy: 1e-9)
        XCTAssertEqual(hsi[31], 1.0, accuracy: 1e-9)
        XCTAssertEqual(hsi[32], 2.0, accuracy: 1e-9)
        let smooth = processed.col("watts_smooth") ?? []
        XCTAssertEqual(smooth.count, 33)
        for v in smooth { XCTAssertEqual(v, 200.0, accuracy: 1e-6) }
    }

    // MARK: - Session classification (modules/domain/session_type.py)

    func testSessionClassificationDeterministicRamp() {
        let ride = makeDeterministicRampRide(name: "ride.csv")
        let frame = AKDFrameBuilder.frame(from: ride)
        let type = AKDSessionClassifier.classifySessionType(frame, filename: "ride.csv")
        XCTAssertEqual(type, .rampTestConditional)

        let power = (frame.col("watts") ?? []).filter { !$0.isNaN }
        let cls = AKDSessionClassifier.classifyRampTest(powerInput: power)
        XCTAssertTrue(cls.isRamp)
        XCTAssertEqual(cls.confidence, 0.5, accuracy: 1e-9)
        XCTAssertEqual(cls.reason, "Wykryto Ramp Test (warunkowo) - odchylenia w profilu (2/4)")
        XCTAssertEqual(Set(cls.criteriaMet), Set(["monotonic_increase", "no_recovery_phases"]))
        XCTAssertEqual(Set(cls.criteriaFailed), Set(["constant_step_duration", "exhaustion_end"]))
        XCTAssertEqual(cls.suggestedType, .rampTestConditional)

        let byName = AKDSessionClassifier.classifySessionType(frame, filename: "ramp_test.csv")
        XCTAssertEqual(byName, .rampTest)
    }

    func testSessionClassificationConstantRide() {
        let ride = constantRide()
        let frame = AKDFrameBuilder.frame(from: ride)
        XCTAssertEqual(AKDSessionClassifier.classifySessionType(frame, filename: "ride.csv"), .training)
        let power = (frame.col("watts") ?? []).filter { !$0.isNaN }
        let cls = AKDSessionClassifier.classifyRampTest(powerInput: power)
        XCTAssertFalse(cls.isRamp)
        XCTAssertEqual(cls.confidence, 0.0, accuracy: 1e-9)
        XCTAssertEqual(cls.reason, "Wykryto tylko 1 kroków (minimum 3)")
        XCTAssertEqual(cls.criteriaFailed, ["min_steps"])
        XCTAssertNil(cls.suggestedType)
        // Too short for classification
        let short = AKDSessionClassifier.classifyRampTest(powerInput: Array(repeating: 200.0, count: 100))
        XCTAssertEqual(short.reason, "Za mało danych (100s < 300s minimum)")
    }

    // MARK: - Report data (modules/ui/report.py)

    func testReportDataConstantRide() {
        let settings = makeSettings()
        let ride = constantRide()
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: settings)
        let report = AKDReportBuilder.build(pipeline: pipeline, settings: settings)
        XCTAssertEqual(report.avgWatts, 200.0, accuracy: 1e-6)
        XCTAssertEqual(report.avgHR, 140.0, accuracy: 1e-6)
        XCTAssertEqual(report.avgSmo2, 60.0, accuracy: 1e-6)
        XCTAssertEqual(report.avgCadence, 90.0, accuracy: 1e-6)
        XCTAssertEqual(report.vo2maxEstimate, 40.26333333333333, accuracy: 1e-4)
        XCTAssertEqual(report.powerHR, 1.4285714285714286, accuracy: 1e-6)
        XCTAssertEqual(report.efFactor, 1.4285714285714286, accuracy: 1e-6)
        XCTAssertEqual(report.workAboveCP, 0.0, accuracy: 1e-6)
        XCTAssertNil(report.maxHSI)
        XCTAssertEqual(report.avgVent, 50.0, accuracy: 1e-6)
        XCTAssertEqual(report.avgRR, 25.0, accuracy: 1e-6)

        // Zone distribution: 200 W is in Z2 (154..210) for CP 280
        XCTAssertEqual(report.zones.count, 6)
        XCTAssertEqual(report.zones[1].pct, 100.0, accuracy: 1e-6)
        XCTAssertEqual(report.zones[0].pct, 0.0, accuracy: 1e-6)
        XCTAssertEqual(report.zoneZ2.0, 156)
        XCTAssertEqual(report.zoneZ2.1, 210)
        XCTAssertEqual(report.zoneZ3.0, 212)
        XCTAssertEqual(report.zoneZ3.1, 252)
        XCTAssertEqual(report.zoneZ4.0, 254)
        XCTAssertEqual(report.zoneZ4.1, 294)

        // HR histogram: 600 samples at 140 BPM
        XCTAssertEqual(report.hrHistogram.count, 1)
        XCTAssertEqual(report.hrHistogram.first?.bpm, 140)
        XCTAssertEqual(report.hrHistogram.first?.seconds, 600)

        // MMP: 5s/1m/5m = 200 W, 20m/60m missing
        XCTAssertEqual(report.mmp.count, 5)
        XCTAssertEqual(report.mmp[0].watts ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertEqual(report.mmp[2].watts ?? -1, 200.0, accuracy: 1e-6)
        XCTAssertNil(report.mmp[3].watts)
        XCTAssertNil(report.mmp[4].watts)
        XCTAssertEqual(report.mmp[0].wPerKg ?? -1, 200.0 / 75.0, accuracy: 1e-6)

        XCTAssertNotNil(report.mainChart)
        XCTAssertNotNil(report.driftChart)
        XCTAssertNotNil(report.smo2Chart)
        XCTAssertNotNil(report.hrChart)
        XCTAssertNotNil(report.veChart)
    }

    func testReportDataTrendLine() {
        let trend = AKDCalculations.trendLine(x: [0, 1, 2, 3, 4], y: [1, 2, 3, 4, 5])
        XCTAssertNotNil(trend)
        XCTAssertEqual(trend?[0] ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(trend?[4] ?? -1, 5.0, accuracy: 1e-9)
        XCTAssertNil(AKDCalculations.trendLine(x: [0], y: [1]))
    }

    // MARK: - Summary data (modules/ui/summary.py)

    func testSummaryDataConstantRide() {
        let settings = makeSettings()
        let ride = constantRide()
        let pipeline = AKDPipeline.run(ride: ride, hasRide: true, settings: settings)
        let summary = AKDSummaryBuilder.build(pipeline: pipeline, settings: settings)

        XCTAssertEqual(summary.durationMin, 10.0, accuracy: 1e-9)
        XCTAssertEqual(summary.avgPower, 200.0, accuracy: 1e-6)
        XCTAssertEqual(summary.npPower, 200.0, accuracy: 1e-6)
        XCTAssertEqual(summary.workKj, 120.0, accuracy: 1e-6)
        XCTAssertEqual(summary.hrStats?.avg ?? -1, 140.0, accuracy: 1e-6)
        XCTAssertEqual(summary.smo2Stats?.avg ?? -1, 60.0, accuracy: 1e-6)
        XCTAssertEqual(summary.veStats?.avg ?? -1, 50.0, accuracy: 1e-6)
        XCTAssertEqual(summary.brStats?.avg ?? -1, 25.0, accuracy: 1e-6)
        XCTAssertEqual(summary.estVO2Max, 46.1, accuracy: 1e-6)
        XCTAssertEqual(summary.estVLamax ?? -1, 0.2, accuracy: 1e-6)
        XCTAssertEqual(summary.estCP, 0.0)
        XCTAssertEqual(summary.estWPrime, 0.0)

        XCTAssertEqual(summary.effVT1, 220.0, accuracy: 1e-9)
        XCTAssertEqual(summary.effLT1, 0.0, accuracy: 1e-9)

        // TDI: no LT1 detected -> missingLT1
        if case .missingLT1 = summary.tdi {
            // expected
        } else {
            XCTFail("Expected missingLT1 TDI state")
        }

        // Validation report exists with Python reference values
        let report = summary.threshold.validationReport
        XCTAssertNotNil(report)
        XCTAssertEqual(report?.status, "conditional")
        XCTAssertEqual(report?.qualityScore ?? -1, 80.0, accuracy: 1e-6)
        XCTAssertEqual(report?.qualityLabel, "Wysoka")
        XCTAssertEqual(report?.criteria["steps_count"], false)
        XCTAssertEqual(report?.criteria["duration"], true)
        XCTAssertEqual(report?.details["duration"]?.valueDisplay, "10.0 min")
        XCTAssertEqual(report?.details["duration"]?.expected, "5-60 min")
        XCTAssertNil(summary.threshold.vt1Zone)
        XCTAssertNil(summary.threshold.vt2Zone)
        XCTAssertNotNil(summary.smo2)

        // VO2max uncertainty: constant power -> zero spread, 100% confidence
        if case .computed(let u) = summary.vo2 {
            XCTAssertEqual(u.vo2max, 40.26333333333333, accuracy: 1e-4)
            XCTAssertEqual(u.ci95Total, 0.0, accuracy: 1e-9)
            XCTAssertEqual(u.confidencePct, 100.0, accuracy: 1e-6)
            XCTAssertEqual(u.confLabel, "WYSOKA")
            XCTAssertEqual(u.confColorHex, "#00cc96")
            XCTAssertEqual(u.mmp5, 200.0, accuracy: 1e-6)
            XCTAssertEqual(u.powerSD, 0.0, accuracy: 1e-9)
            XCTAssertEqual(u.hrMean, 140.0, accuracy: 1e-6)
            XCTAssertEqual(u.hrCV, 0.0, accuracy: 1e-9)
        } else {
            XCTFail("Expected computed VO2max uncertainty")
        }
    }

    func testTDIComputedStates() {
        if case .computed(let t) = AKDSummaryBuilder.tdiState(vt1Watts: 200, lt1Watts: 190) {
            XCTAssertEqual(t.tdi, 5.0, accuracy: 1e-9)
            XCTAssertEqual(t.classification, "HETEROGENICZNY")
            XCTAssertEqual(t.delta, -10.0, accuracy: 1e-9)
        } else {
            XCTFail("Expected computed TDI")
        }
        if case .computed(let t) = AKDSummaryBuilder.tdiState(vt1Watts: 200, lt1Watts: 220) {
            XCTAssertEqual(t.tdi, 10.0, accuracy: 1e-9)
            XCTAssertEqual(t.classification, "HETEROGENICZNY")
            XCTAssertTrue(t.recommendation.contains("Sweet Spot"))
        } else {
            XCTFail("Expected computed TDI")
        }
        if case .computed(let t) = AKDSummaryBuilder.tdiState(vt1Watts: 200, lt1Watts: 205) {
            XCTAssertEqual(t.tdi, 2.5, accuracy: 1e-9)
            XCTAssertEqual(t.classification, "ZGODNY")
            XCTAssertEqual(t.colorHex, "#00cc96")
        } else {
            XCTFail("Expected computed TDI")
        }
        if case .computed(let t) = AKDSummaryBuilder.tdiState(vt1Watts: 200, lt1Watts: 180) {
            XCTAssertEqual(t.tdi, 10.0, accuracy: 1e-9)
            XCTAssertEqual(t.classification, "HETEROGENICZNY")
        } else {
            XCTFail("Expected computed TDI")
        }
        if case .missingVT1 = AKDSummaryBuilder.tdiState(vt1Watts: 0, lt1Watts: 180) {
            // expected
        } else {
            XCTFail("Expected missingVT1")
        }
    }

    func testVO2UncertaintyEdgeCases() {
        let noPower = AKDProcessed(columns: ["time": [0, 1, 2], "hr": [100, 101, 102]], n: 3)
        if case .missingPower = AKDSummaryBuilder.vo2State(df: noPower, weight: 75) {
        } else {
            XCTFail("Expected missingPower")
        }
        let shortFrame = AKDProcessed(columns: ["time": [0, 1, 2], "watts": [200, 200, 200]], n: 3)
        if case .tooShort = AKDSummaryBuilder.vo2State(df: shortFrame, weight: 75) {
        } else {
            XCTFail("Expected tooShort")
        }
        if case .invalidWeight = AKDSummaryBuilder.vo2State(df: shortFrame, weight: 0) {
        } else {
            XCTFail("Expected invalidWeight")
        }
    }

    func testEstimateCPWPrimeShortRideIsZero() {
        let frame = AKDFrameBuilder.frame(from: constantRide())
        let processed = AKDProcessing.processData(frame)
        let est = AKDSummaryBuilder.estimateCPWPrime(processed)
        XCTAssertEqual(est.cp, 0.0)
        XCTAssertEqual(est.wPrime, 0.0)
    }
}
