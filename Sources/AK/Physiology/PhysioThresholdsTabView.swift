import SwiftUI
import Charts
import Foundation

struct PhysioThresholdsTabView: View {
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "📈 Testy, progi i profil metaboliczny") {
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else {
                content(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func content(frame: PhysioFrame) -> some View {
        validationSection(frame: frame)
        stepSection(frame: frame)
        stepTestResultSection(frame: frame)
        smo2ThresholdsSection(frame: frame)
        breakpointsSection(frame: frame)
        metabolicSection(frame: frame)
    }

    @ViewBuilder
    private func validationSection(frame: PhysioFrame) -> some View {
        let report = PhysioThresholds.validateRampTest(frame)
        PhysioSectionTitle(text: "Walidacja testu rampowego")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Status", value: report.status),
            PhysioMetricCard(label: "Ocena jakości", value: String(format: "%.1f%%", report.qualityScore), detail: report.qualityLabel)
        ])
        let order = ["duration", "steps_count", "monotonicity", "data_gaps", "cadence", "power_stability"]
        ForEach(Array(order.enumerated()), id: \.offset) { pair in
            let key = order[pair.offset]
            if let passed = report.criteria[key] {
                let detail = report.criteriaDetails[key]
                let desc = PhysioConstants.validationCriteria[key]?.description ?? key
                Text("\(passed ? "✅" : "❌") \(desc): \(detail?.display ?? "") (oczekiwane: \(detail?.expected ?? ""))")
                    .font(.caption)
            }
        }
        ForEach(Array(report.recommendations.enumerated()), id: \.offset) { pair in
            Text("💡 " + report.recommendations[pair.offset]).font(.caption)
        }
        ForEach(Array(report.warnings.enumerated()), id: \.offset) { pair in
            Text("⚠️ " + report.warnings[pair.offset]).font(.caption)
        }
    }

    @ViewBuilder
    private func stepSection(frame: PhysioFrame) -> some View {
        PhysioSectionTitle(text: "Detekcja stopni testu")
        if let sr = PhysioStepDetection.detectStepTestRange(frame) {
            if sr.isValid {
                PhysioMetricRow(cards: [
                    PhysioMetricCard(label: "Stopnie", value: "\(sr.steps.count)"),
                    PhysioMetricCard(label: "Start testu", value: String(format: "%.0f s", sr.startTime)),
                    PhysioMetricCard(label: "Koniec testu", value: String(format: "%.0f s", sr.endTime)),
                    PhysioMetricCard(label: "Min/Max moc", value: String(format: "%.0f / %.0f W", sr.minPower, sr.maxPower))
                ])
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("#").frame(width: 30, alignment: .leading)
                        Text("Start [s]").frame(width: 70, alignment: .trailing)
                        Text("Koniec [s]").frame(width: 70, alignment: .trailing)
                        Text("Czas [s]").frame(width: 70, alignment: .trailing)
                        Text("Śr. moc [W]").frame(width: 90, alignment: .trailing)
                        Text("Δ [W]").frame(width: 70, alignment: .trailing)
                    }.font(.caption).bold()
                    ForEach(Array(sr.steps.enumerated()), id: \.offset) { pair in
                        let s = sr.steps[pair.offset]
                        HStack {
                            Text("\(s.stepNumber)").frame(width: 30, alignment: .leading)
                            Text(String(format: "%.0f", s.startTime)).frame(width: 70, alignment: .trailing)
                            Text(String(format: "%.0f", s.endTime)).frame(width: 70, alignment: .trailing)
                            Text(String(format: "%.0f", s.durationSec)).frame(width: 70, alignment: .trailing)
                            Text(String(format: "%.0f", s.avgPower)).frame(width: 90, alignment: .trailing)
                            Text(String(format: "%.0f", s.powerDiffFromPrev)).frame(width: 70, alignment: .trailing)
                        }.font(.caption)
                    }
                }
            }
            ForEach(Array(sr.notes.enumerated()), id: \.offset) { pair in
                Text("• " + sr.notes[pair.offset]).font(.caption)
            }
        } else {
            PhysioInfoText(text: "Nie wykryto testu stopniowego (brak wymaganych kolumn lub za krótkie dane).")
        }
    }

    @ViewBuilder
    private func stepTestResultSection(frame: PhysioFrame) -> some View {
        let result = PhysioThresholds.analyzeStepTest(frame, stepDurationSec: 180, powerColumn: "watts", veColumn: "ve", smo2Column: "smo2", hrColumn: "hr", timeColumn: "time", validateData: true)
        PhysioSectionTitle(text: "Analiza testu schodkowego (VT / SmO₂ / histereza)")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "VT1", value: result.vt1Watts != nil ? String(format: "%.0f W", result.vt1Watts!) : "—", detail: result.vt1HR != nil ? String(format: "HR %.0f bpm", result.vt1HR!) : nil),
            PhysioMetricCard(label: "VT2", value: result.vt2Watts != nil ? String(format: "%.0f W", result.vt2Watts!) : "—", detail: result.vt2HR != nil ? String(format: "HR %.0f bpm", result.vt2HR!) : nil),
            PhysioMetricCard(label: "SmO₂ T1", value: result.smo2_1Watts != nil ? String(format: "%.0f W", result.smo2_1Watts!) : "—", detail: result.smo2_1Value != nil ? String(format: "SmO₂ %.1f%%", result.smo2_1Value!) : nil),
            PhysioMetricCard(label: "SmO₂ T2", value: result.smo2_2Watts != nil ? String(format: "%.0f W", result.smo2_2Watts!) : "—", detail: result.smo2_2Value != nil ? String(format: "SmO₂ %.1f%%", result.smo2_2Value!) : nil),
            PhysioMetricCard(label: "Stopnie użyte", value: "\(result.stepsAnalyzed)")
        ])
        if let h = result.hysteresis {
            Text(String(format: "Histereza VT1: %@ W, VT2: %@ W", PhysioFormat.num(h.vt1ShiftWatts, digits: 1), PhysioFormat.num(h.vt2ShiftWatts, digits: 1)))
                .font(.callout)
        }
        if let sens = result.sensitivity {
            Text(String(format: "Stabilność VT1: %.2f (zmienność %.1f W), VT2: %.2f (zmienność %.1f W); VT1 niezawodny: %@, VT2 niezawodny: %@",
                        sens.vt1StabilityScore, sens.vt1VariabilityWatts,
                        sens.vt2StabilityScore, sens.vt2VariabilityWatts,
                        sens.isVT1Unreliable ? "nie" : "tak", sens.isVT2Unreliable ? "czyli nie" : "tak"))
                .font(.callout)
        }
        DisclosureGroup("Notatki analizy (\(result.analysisNotes.count))") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(result.analysisNotes.enumerated()), id: \.offset) { pair in
                    Text(result.analysisNotes[pair.offset]).font(.caption)
                }
            }
        }
    }

    @ViewBuilder
    private func smo2ThresholdsSection(frame: PhysioFrame) -> some View {
        if frame.columns["smo2"] != nil && frame.rowCount >= 100 {
            let vt1: Int? = (settings.extra["vt1_watts"] ?? 0) > 0 ? Int(settings.extra["vt1_watts"]!) : nil
            let vt2: Int? = (settings.extra["vt2_watts"] ?? 0) > 0 ? Int(settings.extra["vt2_watts"]!) : nil
            let res = PhysioSmO2Thresholds.detectSmo2ThresholdsMoxy(
                frame, stepDurationSec: 180, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time",
                vt1Watts: vt1, rcpOnsetWatts: vt2
            )
            PhysioSectionTitle(text: "Progi SmO₂ (Moxy ramp pipeline)")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "T1", value: res.t1Watts != nil ? "\(res.t1Watts!) W" : "—", detail: res.t1Trend != nil ? String(format: "trend %.2f %%/min", res.t1Trend!) : nil),
                PhysioMetricCard(label: "T2_onset", value: res.t2OnsetWatts != nil ? "\(res.t2OnsetWatts!) W" : "—", detail: res.t2OnsetCurvature != nil ? String(format: "curv %.5f", res.t2OnsetCurvature!) : nil),
                PhysioMetricCard(label: "Exp-Dmax T2", value: res.t2ExpDmaxWatts != nil ? String(format: "%.0f W", res.t2ExpDmaxWatts!) : "—"),
                PhysioMetricCard(label: "4-Knot BP1/BP2", value: (res.segBP1Watts != nil ? String(format: "%.0f", res.segBP1Watts!) : "—") + " / " + (res.segBP2Watts != nil ? String(format: "%.0f", res.segBP2Watts!) : "—")),
                PhysioMetricCard(label: "Zgoda", value: res.physiologicalAgreement)
            ])
            ForEach(Array(res.zones.enumerated()), id: \.offset) { pair in
                let z = res.zones[pair.offset]
                Text(String(format: "Strefa %d – %@: %.0f–%.0f W (%@)", z.zone, z.name, z.powerMin, z.powerMax, z.training)).font(.caption)
            }
        }
    }

    @ViewBuilder
    private func breakpointsSection(frame: PhysioFrame) -> some View {
        if frame.columns["smo2"] != nil && frame.rowCount >= 100 {
            let power = frame.colOrEmpty("watts")
            let maxWatts = PhysioMath.maxValue(power)
            if !maxWatts.isNaN && maxWatts > 0 {
                let ftpEst = PhysioThresholds.estimateFTPFromRamp(frame)
                let ramp = PhysioThresholds.detectSmO2RampBreakpoints(frame, mapWatts: maxWatts)
                PhysioSectionTitle(text: "Breakpointy SmO₂ vs Moc")
                PhysioMetricRow(cards: [
                    PhysioMetricCard(label: "BP1 (2-segment)", value: ramp.bp1Watts != nil ? "\(ramp.bp1Watts!) W" : "—", detail: PhysioFormat.num(ramp.bp1RSquared, digits: 3, fallback: "")),
                    PhysioMetricCard(label: "BP2 (3-segment)", value: ramp.bp2Watts != nil ? "\(ramp.bp2Watts!) W" : "—", detail: PhysioFormat.num(ramp.bp2RSquared, digits: 3, fallback: "")),
                    PhysioMetricCard(label: "MAP (max moc)", value: String(format: "%.0f W", maxWatts), detail: ftpEst.ftpWatts != nil ? "FTP ≈ \(ftpEst.ftpWatts!) W" : nil)
                ])
                ForEach(Array(ramp.notes.enumerated()), id: \.offset) { pair in
                    Text(ramp.notes[pair.offset]).font(.caption)
                }
            }
        }
    }

    @ViewBuilder
    private func metabolicSection(frame: PhysioFrame) -> some View {
        let watts = frame.colOrEmpty("watts")
        if !watts.isEmpty {
            let cp = settings.cp > 0 ? settings.cp : 280.0
            let ftp = settings.ftp > 0 ? settings.ftp : cp
            let weight = settings.weight > 0 ? settings.weight : 75.0
            let wPrimeJ = settings.wPrime > 0 ? settings.wPrime : 20000.0
            let pmax = PhysioMath.maxValue(watts)
            let data: [String: Any] = [
                "metadata": ["athlete_weight_kg": weight],
                "cp_model": ["cp_watts": cp, "w_prime_joules": wPrimeJ],
                "thresholds": ["ftp_watts": ftp]
            ]
            let canonical = PhysioMetabolic.buildCanonicalPhysiology(data: data, timeSeries: ["power_watts": watts])
            let strategy = PhysioMetabolic.analyzeMetabolicEngine(
                vo2max: canonical.vo2max.value,
                vo2maxSource: canonical.vo2max.source,
                vo2maxConfidence: canonical.vo2max.confidence,
                cpWatts: cp,
                wPrimeKj: wPrimeJ / 1000.0,
                pmaxWatts: pmax,
                weightKg: weight,
                ftpWatts: ftp
            )
            PhysioSectionTitle(text: "Profil metaboliczny i strategia treningowa")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "VO₂max (kanoniczny)", value: String(format: "%.1f ml/kg/min", strategy.profile.vo2max), detail: strategy.profile.vo2maxSource),
                PhysioMetricCard(label: "VLaMax (est.)", value: String(format: "%.2f mmol/L/s", strategy.profile.vlamax)),
                PhysioMetricCard(label: "VO₂max/VLaMax", value: String(format: "%.1f", strategy.profile.vo2maxVlamaxRatio)),
                PhysioMetricCard(label: "Fenotyp", value: strategy.profile.phenotype),
                PhysioMetricCard(label: "Limiter", value: strategy.profile.limiter, detail: String(format: "pewność %.2f", strategy.profile.limiterConfidence)),
                PhysioMetricCard(label: "Cel adaptacji", value: strategy.profile.adaptationTarget)
            ])
            Text(strategy.profile.strategyInterpretation).font(.callout)
            Text("Blok: \(strategy.trainingBlock.name) (\(strategy.trainingBlock.durationWeeks) tyg.) – \(strategy.trainingBlock.primaryFocus)")
                .font(.headline)
            ForEach(Array(strategy.trainingBlock.sessions.enumerated()), id: \.offset) { pair in
                let s = strategy.trainingBlock.sessions[pair.offset]
                Text("• \(s.name): \(s.powerRange), \(s.duration), \(s.frequency) – \(s.adaptationGoal) [SmO₂: \(s.expectedSmo2); HR: \(s.expectedHR); VE: \(s.expectedVE); stop: \(s.failureCriteria)]")
                    .font(.caption)
            }
            Text("KPI postępu: " + strategy.trainingBlock.kpiProgress.joined(separator: "; ")).font(.caption)
            Text("KPI regresu: " + strategy.trainingBlock.kpiRegress.joined(separator: "; ")).font(.caption)
        }
    }
}
