import SwiftUI
import Charts
import Foundation


// MARK: - PhysioSmO2TabView view state
final class PhysioSmO2TabViewState: ObservableObject {
    @Published var startSec: Double = 600
    @Published var endSec: Double = 1200
}

struct PhysioSmO2TabView: View {
    @StateObject private var state = PhysioSmO2TabViewState()
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "Analiza SmO2 (Oksygenacja Mięśniowa)") {
            Text("Analiza surowych danych SmO2, trendów i kontekstu obciążenia.")
                .font(.callout).foregroundStyle(.secondary)
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik w sidebar.", color: .red)
            } else if frame.columns["smo2"] == nil {
                PhysioInfoText(text: "ℹ️ Brak danych SmO2 w tym pliku.")
            } else {
                mainContent(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func mainContent(frame: PhysioFrame) -> some View {
        let smo2 = frame.colOrEmpty("smo2")
        let qual = PhysioQuality.checkSignalQuality(smo2, metricName: "SmO2", validRange: (0, 100))
        if !qual.isValid {
            PhysioWarningText(text: String(format: "⚠️ Niska Jakość Sygnału SmO2 (Score: %.2f)", qual.score), color: .orange)
            ForEach(Array(qual.issues.enumerated()), id: \.offset) { pair in
                Text("❌ " + qual.issues[pair.offset]).font(.caption)
            }
        }
        PhysioNotesSection(
            trainingFile: ride.name,
            metric: "smo2",
            maxTimeMinutes: Double(frame.rowCount) / 60.0,
            notesTitle: "📋 Notatki SmO2",
            placeholder: "Np. 'Atak 500W', 'Próg beztlenowy', 'Błąd sensoryka'"
        )
        PhysioInfoText(text: "💡 ANALIZA MANUALNA: Zaznacz obszar na wykresie poniżej (kliknij i przeciągnij), aby sprawdzić nachylenie lokalne.")
        HStack {
            PhysioRangeInput(label: "Start [s]", value: Binding(get: { state.startSec }, set: { state.startSec = $0 }))
            PhysioRangeInput(label: "Koniec [s]", value: Binding(get: { state.endSec }, set: { state.endSec = $0 }))
        }
        intervalSection(frame: frame)
        advancedSection(frame: frame)
        theorySection
    }

    @ViewBuilder
    private func intervalSection(frame: PhysioFrame) -> some View {
        let time = frame.colOrEmpty("time")
        let smo2 = frame.colOrEmpty("smo2")
        let idx = physioIndicesInRange(time: time, limit: smo2.count, start: state.startSec, end: state.endSec)
        if idx.isEmpty || state.endSec <= state.startSec {
            PhysioWarningText(text: "Brak danych w wybranym zakresie.", color: .orange)
        } else {
            let intTime = idx.map { time[$0] }
            let intSmo2 = idx.map { smo2[$0] }
            let watts = frame.colOrEmpty("watts")
            let intWatts = idx.map { $0 < watts.count ? watts[$0] : Double.nan }
            let thb = frame.col("thb")
            let intTHB = thb.map { arr in idx.map { $0 < arr.count ? arr[$0] : Double.nan } }
            let avgWatts = PhysioMath.mean(intWatts)
            let avgSmo2 = PhysioMath.mean(intSmo2)
            let avgTHB = intTHB.map { PhysioMath.mean($0) }
            let durSec = state.endSec - state.startSec
            let lr = try? PhysioMath.linregress(intTime, intSmo2)
            let slope = lr?.slope ?? 0
            let intercept = lr?.intercept ?? 0
            let trendDesc = lr != nil ? String(format: "%.4f %%/s", slope) : "N/A"
            let cadence = frame.colOrEmpty("cadence")
            let intCadence = idx.map { $0 < cadence.count ? cadence[$0] : Double.nan }

            Text("METRYKI MANUALNE: \(physioTimeStringFromDouble(state.startSec)) - \(physioTimeStringFromDouble(state.endSec)) (\(Int(durSec))s)")
                .font(.headline).padding(.top, 6)
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Śr. Moc", value: String(format: "%.0f W", avgWatts)),
                PhysioMetricCard(label: "Śr. SmO2", value: String(format: "%.1f %%", avgSmo2)),
                PhysioMetricCard(label: avgTHB != nil ? "Śr. THb" : "Śr. Kadencja",
                                 value: avgTHB != nil ? String(format: "%.2f g/dL", avgTHB!) : String(format: "%.0f rpm", PhysioMath.mean(intCadence))),
                PhysioMetricCard(label: "Trend SmO2 (Slope)", value: trendDesc)
            ])
            let fullTime = time
            let smoothCol = frame.columns["smo2_smooth"] ?? PhysioMath.rollingMean(smo2, window: 5, minPeriods: 5, center: true)
            let trendX = intTime
            let trendY = intTime.map { intercept + slope * $0 }
            PhysioLineChart(
                title: "Dynamika SmO2 vs Moc (Surowe Wartości)",
                xLabel: "Czas [s]",
                yLabel: "SmO2 (%)",
                series: [
                    PhysioChartSeries(name: "SmO2 (%)", color: .red, points: physioLinePoints(x: fullTime, y: smoothCol)),
                    PhysioChartSeries(name: "Trend SmO2 (Man)", color: .orange, points: physioLinePoints(x: trendX, y: trendY))
                ],
                vLines: [state.startSec, state.endSec],
                height: 260,
                onRangeSelect: { a, b in state.startSec = a; state.endSec = b }
            )
            if let p5 = frame.columns["watts_smooth_5s"] ?? frame.columns["watts"] {
                PhysioLineChart(
                    title: "Moc (W)",
                    xLabel: "Czas [s]",
                    yLabel: "Moc [W]",
                    series: [PhysioChartSeries(name: "Power", color: .blue, points: physioLinePoints(x: fullTime, y: p5))],
                    vLines: [state.startSec, state.endSec],
                    height: 140
                )
            }
            if let thbArr = thb {
                thbSection(frame: frame, thb: thbArr, intTime: intTime, intTHB: intTHB ?? [], avgWatts: avgWatts, avgTHB: avgTHB)
            }
            legacySection(frame: frame, idx: idx)
        }
    }

    @ViewBuilder
    private func thbSection(frame: PhysioFrame, thb: [Double], intTime: [Double], intTHB: [Double], avgWatts: Double, avgTHB: Double?) -> some View {
        let thbSmooth = PhysioMath.rollingMedian(thb, window: 30, minPeriods: 30, center: true)
        let lr = try? PhysioMath.linregress(intTime, intTHB)
        let slope = lr?.slope ?? 0
        let intercept = lr?.intercept ?? 0
        let trendDesc = lr != nil ? String(format: "%.4f g/dL/s", slope) : "N/A"
        let time = frame.colOrEmpty("time")
        PhysioSectionTitle(text: "THb (Całkowita hemoglobina)")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Śr. Moc", value: String(format: "%.0f W", avgWatts)),
            PhysioMetricCard(label: "Śr. THb", value: String(format: "%.2f g/dL", avgTHB ?? 0)),
            PhysioMetricCard(label: "Trend THb (Slope)", value: trendDesc)
        ])
        let trendX = intTime
        let trendY = intTime.map { intercept + slope * $0 }
        PhysioLineChart(
            title: "Dynamika THb vs Moc (Surowe Wartości)",
            xLabel: "Czas [s]",
            yLabel: "THb (g/dL)",
            series: [
                PhysioChartSeries(name: "THb (g/dL)", color: .purple, points: physioLinePoints(x: time, y: thbSmooth)),
                PhysioChartSeries(name: "Trend THb (Man)", color: .orange, points: physioLinePoints(x: trendX, y: trendY))
            ],
            vLines: [state.startSec, state.endSec],
            height: 220,
            onRangeSelect: { a, b in state.startSec = a; state.endSec = b }
        )
    }

    @ViewBuilder
    private func legacySection(frame: PhysioFrame, idx: [Int]) -> some View {
        DisclosureGroup("🔧 Szczegółowa Analiza (Legacy Tools)") {
            let intWatts = idx.compactMap { i -> Double? in
                let arr = frame.colOrEmpty("watts")
                return i < arr.count ? arr[i] : nil
            }
            let intSmo2 = idx.compactMap { i -> Double? in
                let arr = frame.colOrEmpty("smo2")
                return i < arr.count ? arr[i] : nil
            }
            if !intWatts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    PhysioScatterChart(
                        title: "Korelacja: SmO2 vs Moc",
                        xLabel: "Power (W)",
                        yLabel: "SmO2 (%)",
                        points: physioScatterPoints(x: intWatts, y: intSmo2, maxPoints: 800)
                    )
                }
            }
        }
        .padding(6)
    }

    @ViewBuilder
    private func advancedSection(frame: PhysioFrame) -> some View {
        DisclosureGroup("🧠 Zaawansowana analiza SmO2 i progi") {
            let metrics = PhysioSmO2.analyzeSmo2Advanced(frame, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Slope", value: String(format: "%.2f %%/100W", metrics.slopePer100w), detail: String(format: "R² = %.2f", metrics.slopeR2)),
                PhysioMetricCard(label: "Half-time reoxygenacji", value: PhysioFormat.num(metrics.halftimeReoxySec, digits: 1, fallback: "N/A") + " s"),
                PhysioMetricCard(label: "Korelacja SmO2–HR", value: String(format: "r = %.3f", metrics.hrCouplingR)),
                PhysioMetricCard(label: "Drift SmO2", value: String(format: "%.2f %%", metrics.driftPct)),
                PhysioMetricCard(label: "Limiter", value: metrics.limiterType, detail: String(format: "pewność %.2f", metrics.limiterConfidence)),
                PhysioMetricCard(label: "SmO2min", value: PhysioFormat.num(metrics.smo2Min, digits: 1, fallback: "—") + " %", detail: metrics.vo2maxEstMlkg != nil ? String(format: "VO₂max ≈ %.1f ml/kg/min (%@)", metrics.vo2maxEstMlkg!, metrics.smo2minConfidence) : nil)
            ])
            if !metrics.interpretation.isEmpty {
                Text(metrics.interpretation).font(.callout)
            }
            ForEach(Array(metrics.recommendations.enumerated()), id: \.offset) { pair in
                Text("• " + metrics.recommendations[pair.offset]).font(.callout)
            }
            if frame.rowCount >= 100 {
                moxySection(frame: frame)
            }
        }
        .padding(6)
    }

    @ViewBuilder
    private func moxySection(frame: PhysioFrame) -> some View {
        let vt1: Int? = (settings.extra["vt1_watts"] ?? 0) > 0 ? Int(settings.extra["vt1_watts"]!) : nil
        let vt2: Int? = (settings.extra["vt2_watts"] ?? 0) > 0 ? Int(settings.extra["vt2_watts"]!) : nil
        let result = PhysioSmO2Thresholds.detectSmo2ThresholdsMoxy(
            frame, smo2Col: "smo2", powerCol: "watts", hrCol: "hr", timeCol: "time",
            vt1Watts: vt1, rcpOnsetWatts: vt2
        )
        PhysioSectionTitle(text: "Progi SmO₂ (Moxy ramp pipeline)")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "T1", value: result.t1Watts != nil ? "\(result.t1Watts!) W" : "—", detail: result.t1Smo2 != nil ? String(format: "SmO2 %.1f%%", result.t1Smo2!) : nil),
            PhysioMetricCard(label: "T2_onset", value: result.t2OnsetWatts != nil ? "\(result.t2OnsetWatts!) W" : "—", detail: result.t2OnsetSmO2 != nil ? String(format: "SmO2 %.1f%%", result.t2OnsetSmO2!) : nil),
            PhysioMetricCard(label: "Baseline", value: PhysioFormat.num(result.smo2Baseline, digits: 1) + " %"),
            PhysioMetricCard(label: "Zgoda fizjologiczna", value: result.physiologicalAgreement)
        ])
        ForEach(Array(result.zones.enumerated()), id: \.offset) { pair in
            let z = result.zones[pair.offset]
            Text(String(format: "Strefa %d – %@: %.0f–%.0f W – %@", z.zone, z.name, z.powerMin, z.powerMax, z.training))
                .font(.caption)
        }
        if !result.analysisNotes.isEmpty {
            DisclosureGroup("Notatki analizy SmO₂ (\(result.analysisNotes.count))") {
                ForEach(Array(result.analysisNotes.enumerated()), id: \.offset) { pair in
                    Text(result.analysisNotes[pair.offset]).font(.caption)
                }
            }
        }
    }

    private var theorySection: some View {
        PhysioTheoryBox(
            title: "🫁 TEORIA: Interpretacja SmO2",
            text: "SmO2 (Muscle Oxygen Saturation) to procent hemoglobiny związanej z tlenem w tkance mięśniowej (NIRS: Moxy, TrainRed, Humon Hex). THb odzwierciedla ilość krwi w obszarze pomiaru – wzrost THb oznacza większy przepływ, spadek sugeruje okluzję. Strefy: 70–80% pełna saturacja (recovery), 50–70% równowaga (tempo/Sweet Spot), 30–50% desaturacja (threshold/VO2max), <30% głęboka hipoksja (sprint). Trend: >0 reoksygenacja, ~0 steady state, <0 desaturacja. Grubość tkanki tłuszczowej >10 mm zaburza pomiar."
        )
    }
}

func physioTimeStringFromDouble(_ seconds: Double) -> String {
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%02d:%02d:%02d", h, m, s) }
    return String(format: "%02d:%02d", m, s)
}
