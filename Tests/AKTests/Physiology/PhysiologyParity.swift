import Foundation
#if SWIFT_PACKAGE
@testable import AK
#endif

/// Cross-language parity harness for the Physiology module.
///
/// Contract: `PhysiologyParity.metrics(ride:settings:url:)` receives the raw
/// `RideImporter.load(url)` result and `Settings()` defaults (same defaults as
/// the Python UI settings). `PhysiologyParity.py::metrics(path)` loads the CSV
/// with the Python `load_data`. Both sides call the real application functions
/// for the Physiology tabs: SmO2, wentylacja, HRV, progi/testy, termika, heat
/// strain, żywienie, fueling, hemo and efektywność tlenowa.
///
/// Keys are flat and prefixed with `physiology.`. Only finite numbers are
/// returned: optional values (nil / None / NaN) are omitted on both sides and
/// every optional block has a `present` flag. Series are flattened to
/// count/min/max/mean/median/first/last/sum statistics. No database is opened
/// and no file is written; input errors are thrown, never swallowed.
enum PhysiologyParity {

    // Tab-local defaults from the Python UI (same constants on the Python side).
    private static let smo2StartSec = 600.0
    private static let smo2EndSec = 1200.0
    private static let ventStartSec = 600.0
    private static let ventEndSec = 1200.0
    private static let nutritionCarbIntakeGPH = 60.0
    private static let nutritionInitialGlycogenG = 450.0
    private static let fuelingDurationH = 3.0
    private static let fuelingIntensityPctFTP = 0.70
    private static let thermalHRThreshold = 165.0
    private static let thermalTargetTemp = 39.0
    private static let thermalHRIncreasePerC = 3.0
    private static let thermalFTPDefault = 275.0
    // Local UI widget defaults from modules/ui/thermal.py and fueling_ui.py.
    private static let thermalLocalCPDefault = 280.0
    private static let thermalLocalWPrimeKJDefault = 20.0
    private static let fuelingLocalWeightDefault = 75.0
    private static let trainingZonesMaxHR = 185
    private static let stepDurationSec = 180

    private static let processedSeries: [String] = [
        "time", "time_min",
        "watts", "watts_smooth", "watts_smooth_5s",
        "heartrate", "heartrate_smooth", "heartrate_smooth_5s",
        "cadence", "cadence_smooth", "cadence_smooth_5s",
        "smo2", "smo2_smooth", "smo2_smooth_5s",
        "thb", "thb_smooth", "thb_smooth_5s",
        "tymeventilation", "tymeventilation_smooth", "tymeventilation_smooth_5s",
        "tymebreathrate", "tymebreathrate_smooth", "tymebreathrate_smooth_5s",
        "core_temperature", "core_temperature_smooth",
        "skin_temperature", "skin_temperature_smooth",
        "heat_strain_index", "hsi"
    ]

    private static let powerZoneNames: [String] = [
        "Z1_Recovery", "Z2_Endurance", "Z3a_LowTempo", "Z3b_SweetSpot",
        "Z4_Threshold", "Z5_VO2max", "Z6_Anaerobic"
    ]
    private static let hrZoneNames: [String] = [
        "Z1_Recovery", "Z2_Endurance", "Z3a_LowTempo", "Z3b_SweetSpot",
        "Z4_Threshold", "Z5_VO2max"
    ]

    @MainActor
    static func metrics(ride: Ride, settings: Settings, url: URL) throws -> [String: Double] {
        _ = url
        let rawFrame = PhysioFrame(ride: ride).standardized()
        let frame = PhysioFrame.processed(ride: ride).standardized()
        let rowCount = frame.rowCount

        let cp = settings.cp
        let wPrimeJ = settings.wPrime
        let riderWeight = settings.weight
        let vt1Watts = settings.vt1Watts
        let vt2Watts = settings.vt2Watts
        let ftp = settings.ftp == 0 ? thermalFTPDefault : settings.ftp

        let hasTime = frame.col("time") != nil
        let hasWatts = frame.col("watts") != nil
        let hasHR = frame.col("heartrate") != nil
        let hasSmo2 = frame.col("smo2") != nil
        let hasThb = frame.col("thb") != nil
        let hasCadence = frame.col("cadence") != nil
        let hasVE = frame.col("tymeventilation") != nil
        let hasRR = frame.col("tymebreathrate") != nil

        let timeArr: [Double] = hasTime
            ? frame.colOrEmpty("time")
            : (0..<rowCount).map { Double($0) }
        let wattsArr: [Double] = hasWatts ? frame.colOrEmpty("watts") : []
        let hrArr: [Double] = hasHR ? frame.colOrEmpty("heartrate") : []
        let smo2Arr: [Double] = hasSmo2 ? frame.colOrEmpty("smo2") : []
        let thbArr: [Double] = hasThb ? frame.colOrEmpty("thb") : []
        let cadenceArr: [Double] = hasCadence ? frame.colOrEmpty("cadence") : []
        let veArr: [Double] = hasVE ? frame.colOrEmpty("tymeventilation") : []
        let rrBreathArr: [Double] = hasRR ? frame.colOrEmpty("tymebreathrate") : []

        let finiteWatts = wattsArr.filter { $0.isFinite }
        let maxWatts: Double = finiteWatts.max() ?? Double.nan

        var out: [String: Double] = [:]

        // MARK: Processed frame series (shared across tabs)
        for name in processedSeries {
            let prefix = "physiology.series.\(name)"
            if let values = frame.columns[name] {
                putBool(prefix + ".present", true, into: &out)
                putSeries(prefix, values, into: &out)
            } else {
                putBool(prefix + ".present", false, into: &out)
            }
        }

        // MARK: Basic session metrics (app pipeline)
        let baseMetrics = PhysioMetricsCalc.calculateMetrics(frame, cpVal: cp)
        put("physiology.metrics.avg_watts", baseMetrics.avgWatts, into: &out)
        put("physiology.metrics.avg_hr", baseMetrics.avgHR, into: &out)
        put("physiology.metrics.avg_cadence", baseMetrics.avgCadence, into: &out)
        put("physiology.metrics.avg_vent", baseMetrics.avgVent, into: &out)
        put("physiology.metrics.avg_rr", baseMetrics.avgRR, into: &out)
        put("physiology.metrics.power_hr", baseMetrics.powerHR, into: &out)
        put("physiology.metrics.ef_factor", baseMetrics.efFactor, into: &out)
        put("physiology.metrics.work_above_cp_kj", baseMetrics.workAboveCPkJ, into: &out)
        let advancedKPI = PhysioMetricsCalc.calculateAdvancedKPI(frame)
        put("physiology.metrics.advanced_kpi.decoupling_pct", advancedKPI.decouplingPct, into: &out)
        put("physiology.metrics.advanced_kpi.ef", advancedKPI.ef, into: &out)
        put("physiology.metrics.z2_drift", PhysioMetricsCalc.calculateZ2Drift(frame, cp: cp), into: &out)

        // MARK: SmO2 tab
        if hasSmo2 {
            let qual = PhysioQuality.checkSignalQuality(
                frame.col("smo2"), metricName: "SmO2", validRange: (0, 100)
            )
            put("physiology.smo2.quality.score", qual.score, into: &out)
            putBool("physiology.smo2.quality.valid", qual.isValid, into: &out)
        }

        if hasTime && hasSmo2 {
            let idx = physioIndicesInRange(
                time: timeArr, limit: smo2Arr.count, start: smo2StartSec, end: smo2EndSec
            )
            if !idx.isEmpty && smo2EndSec > smo2StartSec {
                let p = "physiology.smo2.manual."
                put("\(p)count", Double(idx.count), into: &out)
                put("\(p)duration_sec", smo2EndSec - smo2StartSec, into: &out)
                if hasWatts {
                    putOpt("\(p)avg_watts", finiteMean(idx.map { $0 < wattsArr.count ? wattsArr[$0] : Double.nan }), into: &out)
                }
                putOpt("\(p)avg_smo2", finiteMean(idx.map { $0 < smo2Arr.count ? smo2Arr[$0] : Double.nan }), into: &out)
                if hasThb {
                    putOpt("\(p)avg_thb", finiteMean(idx.map { $0 < thbArr.count ? thbArr[$0] : Double.nan }), into: &out)
                    putOpt("\(p)slope_thb", linregressSlope(
                        idx.map { timeArr[$0] },
                        idx.map { $0 < thbArr.count ? thbArr[$0] : Double.nan }
                    ), into: &out)
                }
                if hasCadence {
                    putOpt("\(p)avg_cadence", finiteMean(idx.map { $0 < cadenceArr.count ? cadenceArr[$0] : Double.nan }), into: &out)
                }
                putOpt("\(p)slope_smo2", linregressSlope(
                    idx.map { timeArr[$0] },
                    idx.map { $0 < smo2Arr.count ? smo2Arr[$0] : Double.nan }
                ), into: &out)
            }
        }

        if hasSmo2 {
            let smo2Metrics = PhysioSmO2.analyzeSmo2Advanced(
                frame, smo2Col: "smo2", powerCol: "watts", hrCol: "heartrate", timeCol: "time"
            )
            put("physiology.smo2.advanced.slope_per_100w", smo2Metrics.slopePer100w, into: &out)
            put("physiology.smo2.advanced.slope_r2", smo2Metrics.slopeR2, into: &out)
            putOpt("physiology.smo2.advanced.halftime_reoxy_sec", smo2Metrics.halftimeReoxySec, into: &out)
            put("physiology.smo2.advanced.hr_coupling_r", smo2Metrics.hrCouplingR, into: &out)
            put("physiology.smo2.advanced.drift_pct", smo2Metrics.driftPct, into: &out)
            put("physiology.smo2.advanced.limiter_confidence", smo2Metrics.limiterConfidence, into: &out)
            putOpt("physiology.smo2.advanced.phase1_to_phase2_power", smo2Metrics.phase1ToPhase2Power, into: &out)
            putOpt("physiology.smo2.advanced.phase1_to_phase2_smo2", smo2Metrics.phase1ToPhase2SmO2, into: &out)
            putOpt("physiology.smo2.advanced.smo2_min", smo2Metrics.smo2Min, into: &out)
            putOpt("physiology.smo2.advanced.smo2_min_power", smo2Metrics.smo2MinPower, into: &out)
            putOpt("physiology.smo2.advanced.smo2_min_time", smo2Metrics.smo2MinTime, into: &out)
            putOpt("physiology.smo2.advanced.vo2max_est_mlkg", smo2Metrics.vo2maxEstMlkg, into: &out)
        }

        if hasSmo2 && rowCount > 0 {
            let vt1Int: Int? = vt1Watts > 0 ? Int(vt1Watts) : nil
            let vt2Int: Int? = vt2Watts > 0 ? Int(vt2Watts) : nil
            let moxy = PhysioSmO2Thresholds.detectSmo2ThresholdsMoxy(
                frame,
                stepDurationSec: stepDurationSec,
                smo2Col: "smo2",
                powerCol: "watts",
                hrCol: "heartrate",
                timeCol: "time",
                vt1Watts: vt1Int,
                rcpOnsetWatts: vt2Int
            )
            let p = "physiology.smo2.thresholds."
            putOpt("\(p)t1_watts", moxy.t1Watts.map(Double.init), into: &out)
            putOpt("\(p)t1_hr", moxy.t1HR.map(Double.init), into: &out)
            putOpt("\(p)t1_smo2", moxy.t1Smo2, into: &out)
            putOpt("\(p)t1_gradient", moxy.t1Gradient, into: &out)
            putOpt("\(p)t1_trend", moxy.t1Trend, into: &out)
            putOpt("\(p)t1_sd", moxy.t1SD, into: &out)
            putOpt("\(p)t1_step", moxy.t1Step.map(Double.init), into: &out)
            putOpt("\(p)t2_onset_watts", moxy.t2OnsetWatts.map(Double.init), into: &out)
            putOpt("\(p)t2_onset_hr", moxy.t2OnsetHR.map(Double.init), into: &out)
            putOpt("\(p)t2_onset_smo2", moxy.t2OnsetSmO2, into: &out)
            putOpt("\(p)t2_onset_gradient", moxy.t2OnsetGradient, into: &out)
            putOpt("\(p)t2_onset_curvature", moxy.t2OnsetCurvature, into: &out)
            putOpt("\(p)t2_onset_sd", moxy.t2OnsetSD, into: &out)
            putOpt("\(p)t2_onset_step", moxy.t2OnsetStep.map(Double.init), into: &out)
            putOpt("\(p)t2_steady_watts", moxy.t2SteadyWatts.map(Double.init), into: &out)
            putOpt("\(p)t2_steady_hr", moxy.t2SteadyHR.map(Double.init), into: &out)
            putOpt("\(p)t2_steady_smo2", moxy.t2SteadySmO2, into: &out)
            putOpt("\(p)t2_steady_gradient", moxy.t2SteadyGradient, into: &out)
            putOpt("\(p)t2_steady_trend", moxy.t2SteadyTrend, into: &out)
            putOpt("\(p)t2_steady_sd", moxy.t2SteadySD, into: &out)
            putOpt("\(p)t2_steady_step", moxy.t2SteadyStep.map(Double.init), into: &out)
            putOpt("\(p)t2_watts", moxy.t2Watts.map(Double.init), into: &out)
            putOpt("\(p)t2_hr", moxy.t2HR.map(Double.init), into: &out)
            putOpt("\(p)t2_smo2", moxy.t2SmO2, into: &out)
            putOpt("\(p)t2_gradient", moxy.t2Gradient, into: &out)
            putOpt("\(p)t2_step", moxy.t2Step.map(Double.init), into: &out)
            putOpt("\(p)vt1_correlation_watts", moxy.vt1CorrelationWatts.map(Double.init), into: &out)
            putOpt("\(p)rcp_onset_correlation_watts", moxy.rcpOnsetCorrelationWatts.map(Double.init), into: &out)
            putOpt("\(p)rcp_steady_correlation_watts", moxy.rcpSteadyCorrelationWatts.map(Double.init), into: &out)
            putOpt("\(p)att_mm", moxy.attMm, into: &out)
            putOpt("\(p)smo2_baseline", moxy.smo2Baseline, into: &out)
            putOpt("\(p)dsmo2_t1", moxy.dsmo2T1, into: &out)
            putOpt("\(p)dsmo2_t2_onset", moxy.dsmo2T2Onset, into: &out)
            putOpt("\(p)t2_exp_dmax_watts", moxy.t2ExpDmaxWatts, into: &out)
            putOpt("\(p)t2_exp_dmax_smo2", moxy.t2ExpDmaxSmO2, into: &out)
            putOpt("\(p)seg_bp1_watts", moxy.segBP1Watts, into: &out)
            putOpt("\(p)seg_bp2_watts", moxy.segBP2Watts, into: &out)
            putBool("\(p)att_warning", moxy.attWarning, into: &out)
            putBool("\(p)att_unreliable", moxy.attUnreliable, into: &out)
            put("\(p)zones.count", Double(moxy.zones.count), into: &out)
            for zone in moxy.zones {
                put("\(p)zone\(zone.zone).power_min", zone.powerMin, into: &out)
                put("\(p)zone\(zone.zone).power_max", zone.powerMax, into: &out)
            }
            let rows = moxy.stepData
            putSeries("\(p)step_data.step", rows.map { Double($0.step) }, into: &out)
            putSeries("\(p)step_data.power", rows.map { $0.power }, into: &out)
            putSeries("\(p)step_data.smo2", rows.map { $0.smo2 }, into: &out)
            putOptionalSeries("\(p)step_data.hr", rows.map { $0.hr }, into: &out)
            putOptionalSeries("\(p)step_data.end_time", rows.map { $0.endTime }, into: &out)
            putSeries("\(p)step_data.sd", rows.map { $0.sd }, into: &out)
            putSeries("\(p)step_data.cv", rows.map { $0.cv }, into: &out)
            putSeries("\(p)step_data.osc_amp", rows.map { $0.oscAmp }, into: &out)
            putSeries("\(p)step_data.trend", rows.map { $0.trend }, into: &out)
            putOptionalSeries("\(p)step_data.hr_slope", rows.map { $0.hrSlope }, into: &out)
            putSeries("\(p)step_data.gradient", rows.map { $0.gradient }, into: &out)
            putSeries("\(p)step_data.curvature", rows.map { $0.curvature }, into: &out)
            putSeries("\(p)step_data.is_last_step", rows.map { $0.isLastStep ? 1.0 : 0.0 }, into: &out)
        }

        if rowCount > 0 && hasSmo2 && hasWatts {
            let doubleLinear = PhysioSmO2Breakpoints.detectDoubleLinear(
                frame, smo2Col: "smo2", powerCol: "watts"
            )
            var p = "physiology.smo2.breakpoints.double_linear."
            putBool(p + "present", doubleLinear.isValid, into: &out)
            if doubleLinear.isValid {
                putOpt(p + "bp1_power", doubleLinear.bp1Power, into: &out)
                putOpt(p + "bp1_smo2", doubleLinear.bp1SmO2, into: &out)
                putOpt(p + "slope1", doubleLinear.slope1, into: &out)
                putOpt(p + "slope2", doubleLinear.slope2, into: &out)
                putOpt(p + "r_squared", doubleLinear.rSquared, into: &out)
                put(p + "confidence", doubleLinear.confidence, into: &out)
            }

            let segmented = PhysioSmO2Breakpoints.detectSegmented(
                frame, smo2Col: "smo2", powerCol: "watts"
            )
            p = "physiology.smo2.breakpoints.segmented."
            putBool(p + "present", segmented.isValid, into: &out)
            if segmented.isValid {
                putOpt(p + "bp1_power", segmented.bp1Power, into: &out)
                putOpt(p + "bp1_smo2", segmented.bp1SmO2, into: &out)
                putOpt(p + "bp2_power", segmented.bp2Power, into: &out)
                putOpt(p + "bp2_smo2", segmented.bp2SmO2, into: &out)
                putOpt(p + "slope1", segmented.slope1, into: &out)
                putOpt(p + "slope2", segmented.slope2, into: &out)
                putOpt(p + "slope3", segmented.slope3, into: &out)
                putOpt(p + "r_squared", segmented.rSquared, into: &out)
                put(p + "confidence", segmented.confidence, into: &out)
            }

            let expDmax = PhysioSmO2Breakpoints.detectExpDmax(
                frame, smo2Col: "smo2", powerCol: "watts"
            )
            p = "physiology.smo2.breakpoints.exp_dmax."
            putBool(p + "present", expDmax.isValid, into: &out)
            if expDmax.isValid {
                putOpt(p + "breakpoint_power", expDmax.breakpointPower, into: &out)
                putOpt(p + "breakpoint_smo2", expDmax.breakpointSmO2, into: &out)
                putOpt(p + "max_distance", expDmax.maxDistance, into: &out)
                putOpt(p + "r_squared", expDmax.rSquared, into: &out)
            }
        }

        var t2Exp: PhysioExpDmaxT2Result? = nil
        if rowCount > 0 && hasSmo2 && hasWatts && wattsArr.count == smo2Arr.count {
            t2Exp = PhysioSmO2Breakpoints.detectT2ExpDmax(power: wattsArr, smo2: smo2Arr)
        }
        let t2Prefix = "physiology.smo2.breakpoints.t2_exp_dmax."
        putBool(t2Prefix + "present", t2Exp != nil, into: &out)
        if let t2 = t2Exp {
            put(t2Prefix + "t2_power", t2.t2Power, into: &out)
            put(t2Prefix + "t2_smo2", t2.t2SmO2, into: &out)
            put(t2Prefix + "distance", t2.distance, into: &out)
            put(t2Prefix + "slope_at_t2", t2.slopeAtT2, into: &out)
            put(t2Prefix + "confidence", t2.confidence, into: &out)
        }

        // MARK: Ventilation tab
        if hasVE {
            let qual = PhysioQuality.checkSignalQuality(
                frame.col("tymeventilation"), metricName: "VE", validRange: (0, 300)
            )
            put("physiology.vent.quality.score", qual.score, into: &out)
            putBool("physiology.vent.quality.valid", qual.isValid, into: &out)
        }

        if hasTime && hasVE {
            let idx = physioIndicesInRange(
                time: timeArr, limit: veArr.count, start: ventStartSec, end: ventEndSec
            )
            if !idx.isEmpty && ventEndSec > ventStartSec {
                let p = "physiology.vent.manual.ve."
                put("\(p)count", Double(idx.count), into: &out)
                put("\(p)duration_sec", ventEndSec - ventStartSec, into: &out)
                if hasWatts {
                    putOpt("\(p)avg_watts", finiteMean(idx.map { $0 < wattsArr.count ? wattsArr[$0] : Double.nan }), into: &out)
                }
                putOpt("\(p)avg_ve", finiteMean(idx.map { $0 < veArr.count ? veArr[$0] : Double.nan }), into: &out)
                if hasRR {
                    putOpt("\(p)avg_rr", finiteMean(idx.map { $0 < rrBreathArr.count ? rrBreathArr[$0] : Double.nan }), into: &out)
                } else {
                    put("\(p)avg_rr", 0.0, into: &out)
                }
                putOpt("\(p)slope_ve", linregressSlope(
                    idx.map { timeArr[$0] },
                    idx.map { $0 < veArr.count ? veArr[$0] : Double.nan }
                ), into: &out)

                if hasRR {
                    var bp = "physiology.vent.manual.br."
                    let brSlice = idx.map { $0 < rrBreathArr.count ? rrBreathArr[$0] : Double.nan }
                    put("\(bp)count", Double(idx.count), into: &out)
                    putOpt("\(bp)avg_br", finiteMean(brSlice), into: &out)
                    putOpt("\(bp)min_br", finiteMin(brSlice), into: &out)
                    putOpt("\(bp)max_br", finiteMax(brSlice), into: &out)
                    if hasWatts {
                        putOpt("\(bp)avg_watts", finiteMean(idx.map { $0 < wattsArr.count ? wattsArr[$0] : Double.nan }), into: &out)
                    }
                    putOpt("\(bp)slope_br", linregressSlope(idx.map { timeArr[$0] }, brSlice), into: &out)

                    bp = "physiology.vent.manual.tv."
                    let tidal = physioTidalArray(ve: veArr, rr: rrBreathArr)
                    let tvSlice = idx.map { $0 < tidal.count ? tidal[$0] : Double.nan }
                    put("\(bp)count", Double(idx.count), into: &out)
                    putOpt("\(bp)avg_tv", finiteMean(tvSlice), into: &out)
                    putOpt("\(bp)min_tv", finiteMin(tvSlice), into: &out)
                    putOpt("\(bp)max_tv", finiteMax(tvSlice), into: &out)
                    if hasWatts {
                        putOpt("\(bp)avg_watts", finiteMean(idx.map { $0 < wattsArr.count ? wattsArr[$0] : Double.nan }), into: &out)
                    }
                    putOpt("\(bp)slope_tv", linregressSlope(idx.map { timeArr[$0] }, tvSlice), into: &out)
                }
            }
        }

        if hasVE {
            let vent = PhysioVentAdvanced.analyzeVentilation(
                frame,
                veCol: "tymeventilation",
                rrCol: "tymebreathrate",
                powerCol: "watts"
            )
            put("physiology.vent.advanced.ve_avg", vent.veAvg, into: &out)
            put("physiology.vent.advanced.ve_max", vent.veMax, into: &out)
            put("physiology.vent.advanced.rr_avg", vent.rrAvg, into: &out)
            put("physiology.vent.advanced.rr_max", vent.rrMax, into: &out)
            put("physiology.vent.advanced.ve_rr_ratio", vent.veRrRatio, into: &out)
            put("physiology.vent.advanced.ve_slope", vent.veSlope, into: &out)
            putOpt("physiology.vent.advanced.ve_breakpoint_watts", vent.veBreakpointWatts, into: &out)
            putOpt("physiology.vent.advanced.rr_breakpoint_watts", vent.rrBreakpointWatts, into: &out)
            put("physiology.vent.advanced.control_confidence", vent.controlConfidence, into: &out)
            let profile = vent.veProfile
            putSeries("physiology.vent.advanced.ve_profile.power", profile.map { $0["power"] ?? Double.nan }, into: &out)
            putSeries("physiology.vent.advanced.ve_profile.ve", profile.map { $0["ve"] ?? Double.nan }, into: &out)
        }

        // MARK: HRV tab (raw frame, like Python UI)
        let dfaOutcome = PhysioHRV.calculateDynamicDFAV2(rawFrame)
        if let dfa = dfaOutcome.result, !dfa.time.isEmpty {
            putBool("physiology.hrv.dfa.present", true, into: &out)
            let order = dfa.time.indices.sorted { a, b in
                if dfa.time[a] == dfa.time[b] { return a < b }
                return dfa.time[a] < dfa.time[b]
            }
            let times = order.map { dfa.time[$0] }
            let alpha = order.map { $0 < dfa.alpha1.count ? dfa.alpha1[$0] : Double.nan }
            let rmssd = order.map { $0 < dfa.rmssd.count ? dfa.rmssd[$0] : Double.nan }
            let sdnn = order.map { $0 < dfa.sdnn.count ? dfa.sdnn[$0] : Double.nan }
            let meanRR = order.map { $0 < dfa.meanRR.count ? dfa.meanRR[$0] : Double.nan }
            putSeries("physiology.hrv.dfa.time", times, into: &out)
            putSeries("physiology.hrv.dfa.alpha1", alpha, into: &out)
            putSeries("physiology.hrv.dfa.rmssd", rmssd, into: &out)
            putSeries("physiology.hrv.dfa.sdnn", sdnn, into: &out)
            putSeries("physiology.hrv.dfa.mean_rr", meanRR, into: &out)
            let meanRMSSD = finiteMean(rmssd)
            let meanSDNN = finiteMean(sdnn)
            let meanRRVal = finiteMean(meanRR)
            let meanAlpha = finiteMean(alpha)
            putOpt("physiology.hrv.dfa.mean_rmssd", meanRMSSD, into: &out)
            putOpt("physiology.hrv.dfa.mean_sdnn", meanSDNN, into: &out)
            putOpt("physiology.hrv.dfa.mean_rr", meanRRVal, into: &out)
            var meanHR = 0.0
            if let meanRRValue = meanRRVal, meanRRValue > 0 {
                meanHR = 60000.0 / meanRRValue
            }
            put("physiology.hrv.dfa.mean_hr", meanHR, into: &out)
            let quality = PhysioHRV.validateDFAQuality(
                windowSec: 300,
                dataQuality: 1.0,
                meanAlpha1: meanAlpha,
                windowsAnalyzed: dfa.time.count
            )
            putBool("physiology.hrv.dfa.quality.is_uncertain", quality.isUncertain, into: &out)
        } else {
            putBool("physiology.hrv.dfa.present", false, into: &out)
        }

        if let poincare = PhysioHRV.poincare(rawFrame) {
            putBool("physiology.hrv.poincare.present", true, into: &out)
            put("physiology.hrv.poincare.sd1", poincare.sd1, into: &out)
            put("physiology.hrv.poincare.sd2", poincare.sd2, into: &out)
            put("physiology.hrv.poincare.ratio", poincare.ratio, into: &out)
        } else {
            putBool("physiology.hrv.poincare.present", false, into: &out)
        }

        // MARK: Thermal tab + cardiac drift + thermoregulation
        let decay = PhysioThermal.calculateThermalDecay(frame)
        put("physiology.thermal.decay.decay_pct_per_c", decay.decayPctPerC, into: &out)
        put("physiology.thermal.decay.r_squared", decay.rSquared, into: &out)
        putBool("physiology.thermal.decay.is_significant", decay.isSignificant, into: &out)
        let defaultDecay = decay.isSignificant ? decay.decayPctPerC : -3.0
        let prediction = PhysioThermal.predictThermalPerformance(
            cp: cp,
            ftp: ftp,
            wPrime: wPrimeJ / 1000.0,
            baselineHR: thermalHRThreshold,
            targetTemp: thermalTargetTemp,
            decayPctPerC: defaultDecay,
            hrIncreasePerC: thermalHRIncreasePerC
        )
        putThermalPrediction(
            prefix: "physiology.thermal.prediction.", prediction: prediction, into: &out
        )
        let uiPrediction = PhysioThermal.predictThermalPerformance(
            cp: thermalLocalCPDefault,
            ftp: thermalFTPDefault,
            wPrime: thermalLocalWPrimeKJDefault,
            baselineHR: thermalHRThreshold,
            targetTemp: thermalTargetTemp,
            decayPctPerC: defaultDecay,
            hrIncreasePerC: thermalHRIncreasePerC
        )
        putThermalPrediction(
            prefix: "physiology.thermal.ui_defaults.prediction.", prediction: uiPrediction, into: &out
        )

        let coreCol: String? = frame.columns["core_temperature_smooth"] != nil
            ? "core_temperature_smooth"
            : (frame.columns["core_temperature"] != nil ? "core_temperature" : nil)
        let coreArr: [Double] = coreCol.map { frame.colOrEmpty($0) } ?? []
        let hsiArr: [Double]? = PhysioHeatStrain.validatedHSISeries(frame: frame)

        let driftPresent = hasWatts && hasHR && hasTime
        var drift: PhysioCardiacDriftProfile? = nil
        putBool("physiology.thermal.cardiac_drift.present", driftPresent, into: &out)
        if driftPresent {
            let profile = PhysioCardiacDrift.analyzeCardiacDrift(
                power: wattsArr,
                hr: hrArr,
                timeSeconds: timeArr,
                coreTemp: coreCol != nil ? coreArr : nil,
                smo2: hasSmo2 ? smo2Arr : nil,
                hsi: hsiArr
            )
            drift = profile
            put("physiology.thermal.cardiac_drift.ef_start", profile.efStart, into: &out)
            put("physiology.thermal.cardiac_drift.ef_end", profile.efEnd, into: &out)
            put("physiology.thermal.cardiac_drift.delta_ef_abs", profile.deltaEfAbs, into: &out)
            put("physiology.thermal.cardiac_drift.delta_ef_pct", profile.deltaEfPct, into: &out)
            put("physiology.thermal.cardiac_drift.ef_vs_temp_slope", profile.efVsTempSlope, into: &out)
            putOpt("physiology.thermal.cardiac_drift.temp_at_10pct_drop", profile.tempAt10pctDrop, into: &out)
            put("physiology.thermal.cardiac_drift.hsi_peak", profile.hsiPeak, into: &out)
            put("physiology.thermal.cardiac_drift.smo2_drift_pct", profile.smo2DriftPct, into: &out)
            put("physiology.thermal.cardiac_drift.hr_drift_pct", profile.hrDriftPct, into: &out)
            put("physiology.thermal.cardiac_drift.data_points", Double(profile.dataPoints), into: &out)
            put("physiology.thermal.cardiac_drift.confidence", profile.confidence, into: &out)
        }

        let thermoPresent = coreCol != nil && hasTime && coreArr.count >= 30
        putBool("physiology.thermal.thermoregulation.present", thermoPresent, into: &out)
        if thermoPresent {
            let driftProfile: PhysioCardiacDriftProfile
            if let existing = drift {
                driftProfile = existing
            } else {
                driftProfile = PhysioCardiacDrift.analyzeCardiacDrift(
                    power: hasWatts ? wattsArr : [],
                    hr: hasHR ? hrArr : [],
                    timeSeconds: timeArr,
                    coreTemp: coreArr,
                    smo2: hasSmo2 ? smo2Arr : nil,
                    hsi: hsiArr
                )
            }
            let thermo = PhysioThermoregulation.analyzeThermoregulation(
                coreTemp: coreArr,
                timeSeconds: timeArr,
                hr: hasHR ? hrArr : [],
                power: hasWatts ? wattsArr : [],
                hsi: hsiArr,
                cardiacDriftPct: driftProfile.hrDriftPct,
                efDropPct: driftProfile.deltaEfPct
            )
            put("physiology.thermal.thermoregulation.max_core_temp", thermo.maxCoreTemp, into: &out)
            put("physiology.thermal.thermoregulation.min_core_temp", thermo.minCoreTemp, into: &out)
            put("physiology.thermal.thermoregulation.delta_core_temp", thermo.deltaCoreTemp, into: &out)
            put("physiology.thermal.thermoregulation.delta_per_10min", thermo.deltaPer10min, into: &out)
            putOpt("physiology.thermal.thermoregulation.time_to_38_0", thermo.timeTo38_0, into: &out)
            putOpt("physiology.thermal.thermoregulation.time_to_38_5", thermo.timeTo38_5, into: &out)
            put("physiology.thermal.thermoregulation.peak_hsi", thermo.peakHSI, into: &out)
            put("physiology.thermal.thermoregulation.mean_hsi", thermo.meanHSI, into: &out)
            put("physiology.thermal.thermoregulation.data_points", Double(thermo.dataPoints), into: &out)
            put("physiology.thermal.thermoregulation.confidence", thermo.confidence, into: &out)
        }

        // MARK: Heat strain tab (CORE HSI)
        let hsiSummary = PhysioHeatStrain.calculateHeatStrainSummary(frame)
        putBool("physiology.heat_strain.present", hsiSummary != nil, into: &out)
        if let summary = hsiSummary {
            put("physiology.heat_strain.peak_hsi", summary.peakHSI, into: &out)
            put("physiology.heat_strain.mean_hsi", summary.meanHSI, into: &out)
            put("physiology.heat_strain.total_seconds", summary.totalSeconds, into: &out)
            put("physiology.heat_strain.sample_interval_sec", summary.sampleIntervalSec, into: &out)
            put("physiology.heat_strain.time_above_1_seconds", summary.timeAbove1Seconds, into: &out)
            put("physiology.heat_strain.time_above_1_pct", summary.timeAbove1Pct, into: &out)
            put("physiology.heat_strain.time_high_seconds", summary.timeHighSeconds, into: &out)
            put("physiology.heat_strain.time_high_pct", summary.timeHighPct, into: &out)
            for (index, label) in PhysioConstants.hsiZoneLabels.enumerated() {
                put("physiology.heat_strain.zone\(index + 1)_seconds", summary.zoneSeconds[label] ?? 0.0, into: &out)
                put("physiology.heat_strain.zone\(index + 1)_pct", summary.zonePct[label] ?? 0.0, into: &out)
            }
        }
        putBool("physiology.heat_strain.hsi_series.present", hsiArr != nil, into: &out)
        if let hsi = hsiArr {
            putSeries("physiology.heat_strain.hsi_series", hsi, into: &out)
        }

        // MARK: Tests / thresholds tab
        let validation = PhysioThresholds.validateRampTest(
            frame, powerColumn: "watts", timeColumn: "time", cadenceColumn: "cadence"
        )
        let vp = "physiology.thresholds.validation."
        put(vp + "quality_score", validation.qualityScore, into: &out)
        putBool(vp + "is_valid", validation.isValid, into: &out)
        let criteriaNames = ["duration", "steps_count", "monotonicity", "data_gaps", "cadence", "power_stability"]
        for criterion in criteriaNames {
            putBool(vp + "criterion." + criterion, validation.criteria[criterion] ?? false, into: &out)
            putOpt(vp + "detail." + criterion + ".value", validation.criteriaDetails[criterion]?.value, into: &out)
        }
        let validationSteps = validation.criteriaDetails["steps_count"]?.steps ?? []
        putSeries(vp + "steps.avg_power", validationSteps.map { $0["avg_power"] ?? Double.nan }, into: &out)
        putSeries(vp + "steps.duration", validationSteps.map { $0["duration"] ?? Double.nan }, into: &out)

        let stepRange = PhysioStepDetection.detectStepTestRange(
            frame, powerColumn: "watts", timeColumn: "time"
        )
        let srp = "physiology.thresholds.step_range."
        putBool(srp + "present", stepRange != nil, into: &out)
        if let sr = stepRange {
            putBool(srp + "is_valid", sr.isValid, into: &out)
            put(srp + "start_time", sr.startTime, into: &out)
            put(srp + "end_time", sr.endTime, into: &out)
            put(srp + "min_power", sr.minPower, into: &out)
            put(srp + "max_power", sr.maxPower, into: &out)
            put(srp + "steps_count", Double(sr.steps.count), into: &out)
            putSeries(srp + "steps.step_number", sr.steps.map { Double($0.stepNumber) }, into: &out)
            putSeries(srp + "steps.start_time", sr.steps.map { $0.startTime }, into: &out)
            putSeries(srp + "steps.end_time", sr.steps.map { $0.endTime }, into: &out)
            putSeries(srp + "steps.duration_sec", sr.steps.map { $0.durationSec }, into: &out)
            putSeries(srp + "steps.avg_power", sr.steps.map { $0.avgPower }, into: &out)
            putSeries(srp + "steps.power_diff_from_prev", sr.steps.map { $0.powerDiffFromPrev }, into: &out)
        }

        let stepTestAvailable = rowCount > 0
        putBool("physiology.thresholds.step_test.present", stepTestAvailable, into: &out)
        if stepTestAvailable {
            let stepTest = PhysioThresholds.analyzeStepTest(
                frame,
                stepDurationSec: stepDurationSec,
                powerColumn: "watts",
                veColumn: "tymeventilation",
                smo2Column: "smo2",
                hrColumn: "heartrate",
                timeColumn: "time",
                validateData: true
            )
            let tp = "physiology.thresholds.step_test."
            putOpt(tp + "vt1_watts", stepTest.vt1Watts, into: &out)
            putOpt(tp + "vt2_watts", stepTest.vt2Watts, into: &out)
            putOpt(tp + "lt1_watts", stepTest.lt1Watts, into: &out)
            putOpt(tp + "lt2_watts", stepTest.lt2Watts, into: &out)
            putOpt(tp + "vt1_hr", stepTest.vt1HR, into: &out)
            putOpt(tp + "vt2_hr", stepTest.vt2HR, into: &out)
            put(tp + "steps_analyzed", Double(stepTest.stepsAnalyzed), into: &out)
            putOpt(tp + "vt1_ve", stepTest.vt1VE, into: &out)
            putOpt(tp + "vt1_br", stepTest.vt1BR, into: &out)
            putOpt(tp + "vt2_ve", stepTest.vt2VE, into: &out)
            putOpt(tp + "vt2_br", stepTest.vt2BR, into: &out)
            putOpt(tp + "smo2_1_watts", stepTest.smo2_1Watts, into: &out)
            putOpt(tp + "smo2_2_watts", stepTest.smo2_2Watts, into: &out)
            putOpt(tp + "smo2_1_hr", stepTest.smo2_1HR, into: &out)
            putOpt(tp + "smo2_2_hr", stepTest.smo2_2HR, into: &out)
            putOpt(tp + "smo2_1_value", stepTest.smo2_1Value, into: &out)
            putOpt(tp + "smo2_2_value", stepTest.smo2_2Value, into: &out)
            putZone(tp + "vt1_zone", stepTest.vt1Zone, into: &out)
            putZone(tp + "vt2_zone", stepTest.vt2Zone, into: &out)
            putBool(tp + "hysteresis.present", stepTest.hysteresis != nil, into: &out)
            if let hysteresis = stepTest.hysteresis {
                putOpt(tp + "hysteresis.vt1_shift_watts", hysteresis.vt1ShiftWatts, into: &out)
                putOpt(tp + "hysteresis.vt2_shift_watts", hysteresis.vt2ShiftWatts, into: &out)
                putZone(tp + "hysteresis.vt1_inc", hysteresis.vt1IncZone, into: &out)
                putZone(tp + "hysteresis.vt1_dec", hysteresis.vt1DecZone, into: &out)
                putZone(tp + "hysteresis.vt2_inc", hysteresis.vt2IncZone, into: &out)
                putZone(tp + "hysteresis.vt2_dec", hysteresis.vt2DecZone, into: &out)
            }
            putBool(tp + "sensitivity.present", stepTest.sensitivity != nil, into: &out)
            if let sensitivity = stepTest.sensitivity {
                put(tp + "sensitivity.vt1_stability_score", sensitivity.vt1StabilityScore, into: &out)
                put(tp + "sensitivity.vt2_stability_score", sensitivity.vt2StabilityScore, into: &out)
                put(tp + "sensitivity.vt1_variability_watts", sensitivity.vt1VariabilityWatts, into: &out)
                put(tp + "sensitivity.vt2_variability_watts", sensitivity.vt2VariabilityWatts, into: &out)
                putBool(tp + "sensitivity.is_vt1_unreliable", sensitivity.isVT1Unreliable, into: &out)
                putBool(tp + "sensitivity.is_vt2_unreliable", sensitivity.isVT2Unreliable, into: &out)
            }
            let veRows = stepTest.stepVEAnalysis
            putSeries(tp + "step_ve_analysis.step_number", veRows.map { Double($0.stepNumber) }, into: &out)
            putSeries(tp + "step_ve_analysis.avg_power", veRows.map { $0.avgPower }, into: &out)
            putOptionalSeries(tp + "step_ve_analysis.avg_hr", veRows.map { $0.avgHR }, into: &out)
            putSeries(tp + "step_ve_analysis.avg_ve", veRows.map { $0.avgVE }, into: &out)
            putOptionalSeries(tp + "step_ve_analysis.avg_br", veRows.map { $0.avgBR }, into: &out)
            putSeries(tp + "step_ve_analysis.ve_slope", veRows.map { $0.veSlope }, into: &out)
            putSeries(tp + "step_ve_analysis.start_time", veRows.map { $0.startTime }, into: &out)
            putSeries(tp + "step_ve_analysis.end_time", veRows.map { $0.endTime }, into: &out)
            putSeries(tp + "step_ve_analysis.is_skipped", veRows.map { $0.isSkipped ? 1.0 : 0.0 }, into: &out)
            putSeries(tp + "step_ve_analysis.is_vt1", veRows.map { $0.isVT1 ? 1.0 : 0.0 }, into: &out)
            putSeries(tp + "step_ve_analysis.is_vt2", veRows.map { $0.isVT2 ? 1.0 : 0.0 }, into: &out)
            let smo2Rows = stepTest.stepSmO2Analysis
            putSeries(tp + "step_smo2_analysis.step_number", smo2Rows.map { Double($0.stepNumber) }, into: &out)
            putSeries(tp + "step_smo2_analysis.start_time", smo2Rows.map { $0.startTime }, into: &out)
            putSeries(tp + "step_smo2_analysis.end_time", smo2Rows.map { $0.endTime }, into: &out)
            putSeries(tp + "step_smo2_analysis.avg_power", smo2Rows.map { $0.avgPower }, into: &out)
            putOptionalSeries(tp + "step_smo2_analysis.avg_hr", smo2Rows.map { $0.avgHR }, into: &out)
            putSeries(tp + "step_smo2_analysis.avg_smo2", smo2Rows.map { $0.avgSmO2 }, into: &out)
            putSeries(tp + "step_smo2_analysis.slope", smo2Rows.map { $0.slope }, into: &out)
            putSeries(tp + "step_smo2_analysis.is_t1", smo2Rows.map { $0.isT1 ? 1.0 : 0.0 }, into: &out)
            putSeries(tp + "step_smo2_analysis.is_t2", smo2Rows.map { $0.isT2 ? 1.0 : 0.0 }, into: &out)
            putSeries(tp + "step_smo2_analysis.is_skipped", smo2Rows.map { $0.isSkipped ? 1.0 : 0.0 }, into: &out)
        }

        let zones = PhysioThresholds.calculateTrainingZonesFromThresholds(
            vt1Watts: Int(vt1Watts), vt2Watts: Int(vt2Watts),
            cp: Int(cp), maxHR: trainingZonesMaxHR
        )
        let zp = "physiology.thresholds.training_zones."
        for zoneName in powerZoneNames {
            if let bounds = zones.powerZones[zoneName] {
                put("\(zp)power.\(zoneName).min", Double(bounds.0), into: &out)
                put("\(zp)power.\(zoneName).max", Double(bounds.1), into: &out)
            }
        }
        for zoneName in hrZoneNames {
            if let bounds = zones.hrZones[zoneName] {
                put("\(zp)hr.\(zoneName).min", Double(bounds.0), into: &out)
                put("\(zp)hr.\(zoneName).max", Double(bounds.1), into: &out)
            }
        }

        let ftpEstimate = PhysioThresholds.estimateFTPFromRamp(frame, mapRatio: 0.75)
        let fp = "physiology.thresholds.ftp."
        putBool(fp + "present", ftpEstimate.mapWatts != nil, into: &out)
        put(fp + "map_ratio", ftpEstimate.mapRatio, into: &out)
        putOpt(fp + "map_watts", ftpEstimate.mapWatts.map(Double.init), into: &out)
        putOpt(fp + "ftp_watts", ftpEstimate.ftpWatts.map(Double.init), into: &out)

        let rampBPAvailable = hasSmo2 && hasWatts && rowCount >= 100
            && maxWatts.isFinite && maxWatts > 0
        let rbp = "physiology.thresholds.ramp_breakpoints."
        putBool(rbp + "present", rampBPAvailable, into: &out)
        if rampBPAvailable {
            let rampBP = PhysioThresholds.detectSmO2RampBreakpoints(frame, mapWatts: maxWatts)
            putOpt(rbp + "bp1_watts", rampBP.bp1Watts.map(Double.init), into: &out)
            putOpt(rbp + "bp2_watts", rampBP.bp2Watts.map(Double.init), into: &out)
            putOpt(rbp + "bp1_r_squared", rampBP.bp1RSquared, into: &out)
            putOpt(rbp + "bp2_r_squared", rampBP.bp2RSquared, into: &out)
        }

        let metabolicAvailable = hasWatts && rowCount > 0
        putBool("physiology.thresholds.metabolic.present", metabolicAvailable, into: &out)
        if metabolicAvailable {
            let pmax = maxWatts.isFinite ? maxWatts : 0.0
            var metadata: [String: Any] = ["athlete_weight_kg": riderWeight]
            if pmax > 0 { metadata["pmax_watts"] = pmax }
            let data: [String: Any] = [
                "metadata": metadata,
                "cp_model": ["cp_watts": cp, "w_prime_joules": wPrimeJ] as [String: Any],
                "thresholds": ["ftp_watts": ftp] as [String: Any]
            ]
            let canonical = PhysioMetabolic.buildCanonicalPhysiology(
                data: data, timeSeries: ["power_watts": wattsArr]
            )
            let cnp = "physiology.thresholds.canonical."
            let canonicalMetrics: [(String, PhysioCanonicalMetric)] = [
                ("vo2max", canonical.vo2max),
                ("vlamax", canonical.vlamax),
                ("cp_watts", canonical.cpWatts),
                ("ftp_watts", canonical.ftpWatts),
                ("weight_kg", canonical.weightKg),
                ("pmax_watts", canonical.pmaxWatts),
                ("w_prime_kj", canonical.wPrimeKj)
            ]
            for (name, metric) in canonicalMetrics {
                put("\(cnp)\(name).value", metric.value, into: &out)
                put("\(cnp)\(name).confidence", metric.confidence, into: &out)
                putBool("\(cnp)\(name).valid", metric.isValid(), into: &out)
                for altKey in metric.alternatives.keys.sorted() {
                    if let value = metric.alternatives[altKey] {
                        put("\(cnp)\(name).alternatives.\(altKey)", value, into: &out)
                    }
                }
            }
            let strategy = PhysioMetabolic.analyzeMetabolicEngine(
                vo2max: canonical.vo2max.value,
                vo2maxSource: canonical.vo2max.source,
                vo2maxConfidence: canonical.vo2max.confidence,
                cpWatts: cp,
                wPrimeKj: wPrimeJ / 1000.0,
                pmaxWatts: pmax,
                weightKg: riderWeight,
                ftpWatts: ftp
            )
            let profile = strategy.profile
            let mp = "physiology.thresholds.metabolic."
            put(mp + "vo2max", profile.vo2max, into: &out)
            put(mp + "vo2max_confidence", profile.vo2maxConfidence, into: &out)
            put(mp + "vlamax", profile.vlamax, into: &out)
            put(mp + "cp_watts", profile.cpWatts, into: &out)
            put(mp + "ftp_watts", profile.ftpWatts, into: &out)
            put(mp + "w_prime_kj", profile.wPrimeKj, into: &out)
            put(mp + "vo2max_vlamax_ratio", profile.vo2maxVlamaxRatio, into: &out)
            put(mp + "anaerobic_reserve_pct", profile.anaerobicReservePct, into: &out)
            put(mp + "limiter_confidence", profile.limiterConfidence, into: &out)
            put(mp + "training_block.duration_weeks", Double(strategy.trainingBlock.durationWeeks), into: &out)
        }

        // MARK: Nutrition tab
        let nutritionAvailable = hasWatts && rowCount > 0
        putBool("physiology.nutrition.simulation.present", nutritionAvailable, into: &out)
        if nutritionAvailable {
            let cpNutrition = cp > 0 ? cp : 280.0
            let sim = PhysioNutrition.simulateNutrition(
                frame,
                cp: cpNutrition,
                carbIntakeGPH: nutritionCarbIntakeGPH,
                initialGlycogen: nutritionInitialGlycogenG
            )
            let n = sim.timeMin.count
            if n > 0 {
                let p = "physiology.nutrition.simulation."
                putSeries(p + "time_min", sim.timeMin, into: &out)
                putSeries(p + "glycogen_balance", sim.glycogenBalance, into: &out)
                putSeries(p + "cumulative_burn", sim.cumulativeBurn, into: &out)
                putSeries(p + "cumulative_intake", sim.cumulativeIntake, into: &out)
                putSeries(p + "burn_rate_gh", sim.burnRateGH, into: &out)
                putSeries(p + "burn_rate_smooth", sim.burnRateSmooth, into: &out)
                put("physiology.nutrition.total_burn", sim.cumulativeBurn.last ?? 0.0, into: &out)
                put("physiology.nutrition.total_intake", sim.cumulativeIntake.last ?? 0.0, into: &out)
                let finalBalance = sim.glycogenBalance.last ?? 0.0
                put("physiology.nutrition.final_balance", finalBalance, into: &out)
                putOpt("physiology.nutrition.avg_burn_rate", finiteMean(sim.burnRateGH), into: &out)
                putOpt("physiology.nutrition.min_balance", finiteMin(sim.glycogenBalance), into: &out)
                put("physiology.nutrition.duration_min", sim.timeMin.last ?? 0.0, into: &out)
                if finalBalance < 0, let bonkIndex = sim.glycogenBalance.firstIndex(where: { $0 < 0 }),
                   bonkIndex < sim.timeMin.count {
                    put("physiology.nutrition.bonk_time_min", sim.timeMin[bonkIndex], into: &out)
                }
            }
        }

        if hasWatts {
            put(
                "physiology.nutrition.carbs_burned_total",
                PhysioNutrition.estimateCarbsBurned(frame, vt1Watts: vt1Watts, vt2Watts: vt2Watts),
                into: &out
            )
        }

        let glycogen = PhysioNutrition.calculateGlycogenConsumption(power: cp, cp: cp)
        let gp = "physiology.nutrition.glycogen_model."
        put(gp + "cho_g_per_hour", glycogen.choGPerHour, into: &out)
        put(gp + "cho_base", glycogen.choBase, into: &out)
        put(gp + "total_modifier", glycogen.totalModifier, into: &out)
        put(gp + "intensity_pct", glycogen.intensityPct, into: &out)
        for key in glycogen.breakdown.keys.sorted() {
            if let value = glycogen.breakdown[key] {
                put(gp + "breakdown." + key, value, into: &out)
            }
        }
        let cadenceCmp = PhysioNutrition.compareCadenceGlycogen(power: cp, cp: cp)
        let cc = "physiology.nutrition.cadence_comparison."
        put(cc + "power", cadenceCmp.power, into: &out)
        put(cc + "low_cadence", cadenceCmp.lowCadence, into: &out)
        put(cc + "low_torque", cadenceCmp.torqueLow, into: &out)
        put(cc + "low_cho_g_per_hour", cadenceCmp.lowCho, into: &out)
        put(cc + "low_occlusion_index", cadenceCmp.lowOcclusion, into: &out)
        put(cc + "high_cadence", cadenceCmp.highCadence, into: &out)
        put(cc + "high_torque", cadenceCmp.torqueHigh, into: &out)
        put(cc + "high_cho_g_per_hour", cadenceCmp.highCho, into: &out)
        put(cc + "high_occlusion_index", cadenceCmp.highOcclusion, into: &out)
        put(cc + "delta_cho_g_per_hour", cadenceCmp.deltaCho, into: &out)
        put(cc + "delta_pct", cadenceCmp.deltaPct, into: &out)

        // MARK: Fueling tab
        putFueling(prefix: "physiology.fueling", cp: cp, weightKg: riderWeight, into: &out)
        putFueling(
            prefix: "physiology.fueling.ui_defaults",
            cp: cp,
            weightKg: fuelingLocalWeightDefault,
            into: &out
        )

        // MARK: Hemo tab (processed THb/SmO2 series; no dedicated calc function in the app)
        let hemoAvailable = hasThb && (frame.columns["smo2_smooth"] != nil || hasSmo2)
        putBool("physiology.hemo.present", hemoAvailable, into: &out)
        if hemoAvailable {
            for name in ["thb", "thb_smooth", "smo2", "smo2_smooth"] {
                let prefix = "physiology.hemo.series.\(name)"
                if let values = frame.columns[name] {
                    putBool(prefix + ".present", true, into: &out)
                    putSeries(prefix, values, into: &out)
                } else {
                    putBool(prefix + ".present", false, into: &out)
                }
            }
        }

        // MARK: Aerobic efficiency tab
        let aerobicAvailable = hasWatts && hasHR
        putBool("physiology.aerobic.present", aerobicAvailable, into: &out)
        if aerobicAvailable {
            let cpEff = cp > 0 ? cp : 280.0
            let efficiency = PhysioAerobicEfficiency.calculateSessionEfficiency(
                power: wattsArr, hr: hrArr, time: timeArr, cp: cpEff
            )
            let ap = "physiology.aerobic.session."
            put(ap + "overall_ef", efficiency.overallEf, into: &out)
            put(ap + "zone1_ef", efficiency.zone1Ef, into: &out)
            put(ap + "zone2_ef", efficiency.zone2Ef, into: &out)
            put(ap + "zone3_ef", efficiency.zone3Ef, into: &out)
            put(ap + "zone4_ef", efficiency.zone4Ef, into: &out)
            put(ap + "zone5_ef", efficiency.zone5Ef, into: &out)
            put(ap + "ef_start", efficiency.efStart, into: &out)
            put(ap + "ef_end", efficiency.efEnd, into: &out)
            put(ap + "ef_delta_pct", efficiency.efDeltaPct, into: &out)
            let trend = PhysioAerobicEfficiency.calculateEfficiencyTrend([efficiency])
            put("physiology.aerobic.trend.overall_trend_slope", trend.overallTrendSlope, into: &out)
            put("physiology.aerobic.trend.overall_trend_r", trend.overallTrendR, into: &out)
            let efArray = physioEfficiencySeries(watts: wattsArr, hr: hrArr)
            let window = max(30, efArray.count / 60)
            let efSmooth = PhysioMath.rollingMean(efArray, window: window, minPeriods: 1, center: true)
            putSeries("physiology.aerobic.ef_rolling", efSmooth, into: &out)
        }

        return out
    }

    // MARK: - Helpers

    private static func putThermalPrediction(
        prefix: String,
        prediction: PhysioThermalPrediction,
        into out: inout [String: Double]
    ) {
        put(prefix + "target_temp", prediction.targetTemp, into: &out)
        put(prefix + "temp_delta", prediction.tempDelta, into: &out)
        put(prefix + "baseline_temp", prediction.baselineTemp, into: &out)
        put(prefix + "cp_baseline", prediction.cpBaseline, into: &out)
        put(prefix + "cp_degraded", prediction.cpDegraded, into: &out)
        put(prefix + "cp_loss_pct", prediction.cpLossPct, into: &out)
        put(prefix + "ftp_baseline", prediction.ftpBaseline, into: &out)
        put(prefix + "ftp_degraded", prediction.ftpDegraded, into: &out)
        put(prefix + "ftp_loss_pct", prediction.ftpLossPct, into: &out)
        put(prefix + "w_prime_baseline", prediction.wPrimeBaseline, into: &out)
        put(prefix + "w_prime_degraded", prediction.wPrimeDegraded, into: &out)
        put(prefix + "w_prime_loss_pct", prediction.wPrimeLossPct, into: &out)
        put(prefix + "hr_baseline", prediction.hrBaseline, into: &out)
        put(prefix + "hr_at_threshold", prediction.hrAtThreshold, into: &out)
        put(prefix + "hr_cost_increase", prediction.hrCostIncrease, into: &out)
        put(prefix + "tte_baseline_min", prediction.tteBaselineMin, into: &out)
        put(prefix + "tte_degraded_min", prediction.tteDegradedMin, into: &out)
        put(prefix + "tte_reduction_pct", prediction.tteReductionPct, into: &out)
        put(prefix + "hsi_estimated", prediction.hsiEstimated, into: &out)
        put(prefix + "decay_pct_per_c", prediction.decayPctPerC, into: &out)
        put(prefix + "hr_increase_per_c", prediction.hrIncreasePerC, into: &out)
    }

    private static func putFueling(
        prefix: String,
        cp: Double,
        weightKg: Double,
        into out: inout [String: Double]
    ) {
        let targetPower = cp * fuelingIntensityPctFTP
        let fuelingPlan = PhysioFueling.calculateFuelingPlan(
            durationHours: fuelingDurationH,
            targetPowerW: targetPower,
            weightKg: weightKg,
            intensityPctFTP: fuelingIntensityPctFTP,
            heat: false,
            altitude: false
        )
        let fpp = prefix + ".plan."
        put(fpp + "duration_hours", fuelingPlan.durationHours, into: &out)
        put(fpp + "target_power", fuelingPlan.targetPower, into: &out)
        put(fpp + "weight", fuelingPlan.weight, into: &out)
        put(fpp + "carb_intake_g_h", fuelingPlan.carbIntakeGH, into: &out)
        put(fpp + "sodium_mg_h", fuelingPlan.sodiumMgH, into: &out)
        put(fpp + "fluid_ml_h", fuelingPlan.fluidMlH, into: &out)
        put(fpp + "glycogen_stores_g", fuelingPlan.glycogenStoresG, into: &out)
        let fuelingSteps = fuelingPlan.planSteps
        let fsp = prefix + ".plan_steps."
        put(fsp + "count", Double(fuelingSteps.count), into: &out)
        putSeries(fsp + "time_min", fuelingSteps.map { $0.timeMin }, into: &out)
        putSeries(fsp + "carb_g", fuelingSteps.map { $0.carbG }, into: &out)
        putSeries(fsp + "fluid_ml", fuelingSteps.map { $0.fluidMl }, into: &out)
        putSeries(fsp + "sodium_mg", fuelingSteps.map { $0.sodiumMg }, into: &out)
        putSeries(fsp + "glycogen_balance", fuelingSteps.map { $0.glycogenBalance }, into: &out)
        put(prefix + ".total_carb", fuelingSteps.reduce(0) { $0 + $1.carbG }, into: &out)
        put(prefix + ".total_fluid", fuelingSteps.reduce(0) { $0 + $1.fluidMl }, into: &out)
        put(prefix + ".total_sodium", fuelingSteps.reduce(0) { $0 + $1.sodiumMg }, into: &out)
        put(
            prefix + ".carb_burn_rate_at_target",
            PhysioFueling.estimateCarbBurnRate(
                powerW: targetPower, weightKg: weightKg, intensityPctFTP: fuelingIntensityPctFTP
            ),
            into: &out
        )
        put(
            prefix + ".sweat_rate_lph",
            PhysioFueling.estimateSweatRate(
                intensityPct: fuelingIntensityPctFTP, weightKg: weightKg
            ),
            into: &out
        )
        let fuelingZonePcts = [0.50, 0.65, 0.82, 0.95, 1.10]
        for (index, zonePct) in fuelingZonePcts.enumerated() {
            put(
                prefix + ".burn_rate_zone\(index + 1)",
                PhysioFueling.estimateCarbBurnRate(
                    powerW: cp * zonePct, weightKg: weightKg, intensityPctFTP: zonePct
                ),
                into: &out
            )
        }
    }

    private static func put(_ key: String, _ value: Double, into out: inout [String: Double]) {
        if value.isFinite { out[key] = value }
    }

    private static func putOpt(_ key: String, _ value: Double?, into out: inout [String: Double]) {
        if let value, value.isFinite { out[key] = value }
    }

    private static func putBool(_ key: String, _ value: Bool, into out: inout [String: Double]) {
        out[key] = value ? 1.0 : 0.0
    }

    private static func putSeries(_ prefix: String, _ values: [Double], into out: inout [String: Double]) {
        let numbers = values.filter { $0.isFinite }
        out[prefix + ".count"] = Double(numbers.count)
        guard !numbers.isEmpty else { return }
        let ordered = numbers.sorted()
        let n = ordered.count
        let median = n % 2 == 1
            ? ordered[n / 2]
            : (ordered[n / 2 - 1] + ordered[n / 2]) / 2.0
        put(prefix + ".min", ordered[0], into: &out)
        put(prefix + ".max", ordered[n - 1], into: &out)
        put(prefix + ".mean", finiteMean(numbers) ?? Double.nan, into: &out)
        put(prefix + ".median", median, into: &out)
        put(prefix + ".first", numbers[0], into: &out)
        put(prefix + ".last", numbers[n - 1], into: &out)
        put(prefix + ".sum", numbers.reduce(0, +), into: &out)
    }

    private static func putOptionalSeries(
        _ prefix: String, _ values: [Double?], into out: inout [String: Double]
    ) {
        putSeries(prefix, values.map { $0 ?? Double.nan }, into: &out)
    }

    private static func finiteMean(_ values: [Double]) -> Double? {
        var total = 0.0
        var count = 0
        for value in values where value.isFinite {
            total += value
            count += 1
        }
        return count > 0 ? total / Double(count) : nil
    }

    private static func finiteMin(_ values: [Double]) -> Double? {
        values.filter { $0.isFinite }.min()
    }

    private static func finiteMax(_ values: [Double]) -> Double? {
        values.filter { $0.isFinite }.max()
    }

    private static func linregressSlope(_ xs: [Double], _ ys: [Double]) -> Double? {
        var x: [Double] = []
        var y: [Double] = []
        let n = min(xs.count, ys.count)
        for i in 0..<n where xs[i].isFinite && ys[i].isFinite {
            x.append(xs[i])
            y.append(ys[i])
        }
        if x.count < 2 { return nil }
        if x.allSatisfy({ $0 == x[0] }) { return nil }
        guard let fit = try? PhysioMath.linregress(x, y) else { return nil }
        return fit.slope
    }

    private static func putZone(
        _ prefix: String, _ zone: PhysioTransitionZone?, into out: inout [String: Double]
    ) {
        putBool(prefix + ".present", zone != nil, into: &out)
        guard let zone else { return }
        put(prefix + ".range_watts_min", zone.rangeWatts.0, into: &out)
        put(prefix + ".range_watts_max", zone.rangeWatts.1, into: &out)
        put(prefix + ".midpoint_watts", zone.midpointWatts, into: &out)
        put(prefix + ".range_width_watts", zone.rangeWidthWatts, into: &out)
        if let hr = zone.rangeHR {
            put(prefix + ".range_hr_min", hr.0, into: &out)
            put(prefix + ".range_hr_max", hr.1, into: &out)
        }
        putOpt(prefix + ".midpoint_hr", zone.midpointHR, into: &out)
        putOpt(prefix + ".midpoint_ve", zone.midpointVE, into: &out)
        putOpt(prefix + ".midpoint_br", zone.midpointBR, into: &out)
        if let rangeVE = zone.rangeVE, rangeVE.count >= 2 {
            put(prefix + ".range_ve_min", rangeVE[0], into: &out)
            put(prefix + ".range_ve_max", rangeVE[1], into: &out)
        }
        put(prefix + ".confidence", zone.confidence, into: &out)
        put(prefix + ".stability_score", zone.stabilityScore, into: &out)
        put(prefix + ".variability_watts", zone.variabilityWatts, into: &out)
    }
}
