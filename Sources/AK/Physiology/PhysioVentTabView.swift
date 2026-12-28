import SwiftUI
import Charts
import Foundation


// MARK: - PhysioVentTabView view state
final class PhysioVentTabViewState: ObservableObject {
    @Published var startSec: Double = 600
    @Published var endSec: Double = 1200
    @Published var brStart: Double = 600
    @Published var brEnd: Double = 1200
    @Published var tvStart: Double = 600
    @Published var tvEnd: Double = 1200
}

struct PhysioVentTabView: View {
    @StateObject private var state = PhysioVentTabViewState()
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "Analiza Wentylacji (VE & Breathing Rate)") {
            Text("Analiza dynamiki oddechu dla dowolnego treningu. Szukaj anomalii w wentylacji i częstości oddechów.")
                .font(.callout).foregroundStyle(.secondary)
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik w sidebar.", color: .red)
            } else if frame.col("ve") == nil {
                PhysioInfoText(text: "ℹ️ Brak danych wentylacji (tymeventilation) w tym pliku.")
            } else {
                content(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func content(frame: PhysioFrame) -> some View {
        let ve = frame.colOrEmpty("ve")
        let qual = PhysioQuality.checkSignalQuality(ve, metricName: "VE", validRange: (0, 300))
        if !qual.isValid {
            PhysioWarningText(text: String(format: "⚠️ Niska Jakość Sygnału VE (Score: %.2f)", qual.score), color: .orange)
            ForEach(Array(qual.issues.enumerated()), id: \.offset) { pair in
                Text("❌ " + qual.issues[pair.offset]).font(.caption)
            }
        }
        PhysioNotesSection(
            trainingFile: ride.name,
            metric: "ventilation",
            maxTimeMinutes: Double(frame.rowCount) / 60.0,
            notesTitle: "📋 Notatki Wentylacji",
            placeholder: "Np. 'VE jump', 'Spłycenie oddechu', 'Hiperwentylacja'"
        )
        PhysioInfoText(text: "💡 ANALIZA MANUALNA: Zaznacz obszar na wykresie poniżej (kliknij i przeciągnij), aby sprawdzić nachylenie lokalne.")
        HStack {
            PhysioRangeInput(label: "Start VE [s]", value: Binding(get: { state.startSec }, set: { state.startSec = $0 }))
            PhysioRangeInput(label: "Koniec VE [s]", value: Binding(get: { state.endSec }, set: { state.endSec = $0 }))
        }
        veSection(frame: frame)
        brSection(frame: frame)
        tvSection(frame: frame, tvStartBinding: Binding(get: { state.tvStart }, set: { state.tvStart = $0 }), tvEndBinding: Binding(get: { state.tvEnd }, set: { state.tvEnd = $0 }))
        advancedSection(frame: frame)
        rawSection(frame: frame)
        theorySection
    }

    @ViewBuilder
    private func veSection(frame: PhysioFrame) -> some View {
        let time = frame.colOrEmpty("time")
        let ve = frame.colOrEmpty("ve")
        let idx = physioIndicesInRange(time: time, limit: ve.count, start: state.startSec, end: state.endSec)
        if idx.isEmpty || state.endSec <= state.startSec {
            PhysioWarningText(text: "Brak danych w wybranym zakresie.", color: .orange)
        } else {
            let intTime = idx.map { time[$0] }
            let intVE = idx.map { ve[$0] }
            let watts = frame.colOrEmpty("watts")
            let intWatts = idx.map { $0 < watts.count ? watts[$0] : Double.nan }
            let avgWatts = PhysioMath.mean(intWatts)
            let avgVE = PhysioMath.mean(intVE)
            let rrCol = physioBreathRateColumn(frame)
            let rrArr = rrCol.map { frame.colOrEmpty($0) } ?? []
            let avgRR = rrCol != nil ? PhysioMath.mean(idx.map { $0 < rrArr.count ? rrArr[$0] : Double.nan }) : 0
            let slope = (try? PhysioMath.linregress(intTime, intVE))?.slope ?? 0
            let intercept = (try? PhysioMath.linregress(intTime, intVE))?.intercept ?? 0
            let trendDesc = intTime.count > 1 ? String(format: "%.4f L/s", slope) : "N/A"
            let durSec = Int(state.endSec - state.startSec)
            Text("METRYKI MANUALNE: \(physioTimeStringFromDouble(state.startSec)) - \(physioTimeStringFromDouble(state.endSec)) (\(durSec)s)")
                .font(.headline).padding(.top, 6)
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Śr. Moc", value: String(format: "%.0f W", avgWatts)),
                PhysioMetricCard(label: "Śr. VE", value: String(format: "%.1f L/min", avgVE)),
                PhysioMetricCard(label: "Śr. BR", value: String(format: "%.1f /min", avgRR)),
                PhysioMetricCard(label: "Trend VE (Slope)", value: trendDesc)
            ])
            let veSmooth = PhysioMath.rollingMean(ve, window: 10, minPeriods: 10, center: true)
            let trendX = intTime
            let trendY = intTime.map { intercept + slope * $0 }
            PhysioLineChart(
                title: "Dynamika Wentylacji vs Moc",
                xLabel: "Czas [s]",
                yLabel: "Wentylacja (L/min)",
                series: [
                    PhysioChartSeries(name: "VE (L/min)", color: .orange, points: physioLinePoints(x: time, y: veSmooth)),
                    PhysioChartSeries(name: "Trend VE (Man)", color: .yellow, points: physioLinePoints(x: trendX, y: trendY))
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
                    series: [PhysioChartSeries(name: "Power", color: .blue, points: physioLinePoints(x: time, y: p5))],
                    vLines: [state.startSec, state.endSec],
                    height: 130
                )
            }
        }
    }

    @ViewBuilder
    private func brSection(frame: PhysioFrame) -> some View {
        if let rrName = physioBreathRateColumn(frame) {
            let time = frame.colOrEmpty("time")
            let rr = frame.colOrEmpty(rrName)
            let rrSmooth = PhysioMath.rollingMean(rr, window: 10, minPeriods: 10, center: true)
            PhysioSectionTitle(text: "🫁 Częstość Oddechów (Breath Rate)")
            PhysioInfoText(text: "💡 ANALIZA BR: Zaznacz obszar na wykresie (kliknij i przeciągnij), aby sprawdzić statystyki i trend.")
            HStack {
                PhysioRangeInput(label: "Start BR [s]", value: Binding(get: { state.brStart }, set: { state.brStart = $0 }))
                PhysioRangeInput(label: "Koniec BR [s]", value: Binding(get: { state.brEnd }, set: { state.brEnd = $0 }))
            }
            let idx = physioIndicesInRange(time: time, limit: rr.count, start: state.brStart, end: state.brEnd)
            if !idx.isEmpty && state.brEnd > state.brStart {
                let intTime = idx.map { time[$0] }
                let intRR = idx.map { rr[$0] }
                let avgBR = PhysioMath.mean(intRR)
                let minBR = PhysioMath.minValue(intRR)
                let maxBR = PhysioMath.maxValue(intRR)
                let watts = frame.colOrEmpty("watts")
                let avgWatts = PhysioMath.mean(idx.map { $0 < watts.count ? watts[$0] : Double.nan })
                let slope = (try? PhysioMath.linregress(intTime, intRR))?.slope ?? 0
                let intercept = (try? PhysioMath.linregress(intTime, intRR))?.intercept ?? 0
                let trendDesc = intTime.count > 1 ? String(format: "%.4f /s", slope) : "N/A"
                PhysioMetricRow(cards: [
                    PhysioMetricCard(label: "Śr. BR", value: String(format: "%.1f /min", avgBR)),
                    PhysioMetricCard(label: "Min BR", value: String(format: "%.1f /min", minBR)),
                    PhysioMetricCard(label: "Max BR", value: String(format: "%.1f /min", maxBR)),
                    PhysioMetricCard(label: "Śr. Moc", value: String(format: "%.0f W", avgWatts)),
                    PhysioMetricCard(label: "Trend BR (Slope)", value: trendDesc)
                ])
                let trendY = intTime.map { intercept + slope * $0 }
                PhysioLineChart(
                    title: "Dynamika Częstości Oddechów vs Moc",
                    xLabel: "Czas [s]",
                    yLabel: "BR (/min)",
                    series: [
                        PhysioChartSeries(name: "BR (/min)", color: .green, points: physioLinePoints(x: time, y: rrSmooth)),
                        PhysioChartSeries(name: "Trend BR", color: .yellow, points: physioLinePoints(x: intTime, y: trendY))
                    ],
                    vLines: [state.brStart, state.brEnd],
                    height: 220,
                    onRangeSelect: { a, b in state.brStart = a; state.brEnd = b }
                )
            } else {
                PhysioWarningText(text: "Brak danych w wybranym zakresie BR.", color: .orange)
            }
        } else {
            PhysioWarningText(text: "Brak danych Breath Rate (tymebreathrate) w pliku.", color: .orange)
        }
    }

    @ViewBuilder
    private func tvSection(frame: PhysioFrame, tvStartBinding: Binding<Double>, tvEndBinding: Binding<Double>) -> some View {
        if let rrName = physioBreathRateColumn(frame), let veArr = frame.col("ve"), let rrArr = frame.col(rrName) {
            let time = frame.colOrEmpty("time")
            let tidal = physioTidalArray(ve: veArr, rr: rrArr)
            let tvSmooth = PhysioMath.rollingMean(tidal, window: 10, minPeriods: 10, center: true)
            PhysioSectionTitle(text: "💨 Objętość Oddechowa (Tidal Volume)")
            PhysioInfoText(text: "💡 ANALIZA VT: Zaznacz obszar na wykresie (kliknij i przeciągnij), aby sprawdzić statystyki i trend. VT = VE / BR.")
            HStack {
                PhysioRangeInput(label: "Start VT [s]", value: tvStartBinding)
                PhysioRangeInput(label: "Koniec VT [s]", value: tvEndBinding)
            }
            let idx = physioIndicesInRange(time: time, limit: tidal.count, start: state.tvStart, end: state.tvEnd)
            if !idx.isEmpty && state.tvEnd > state.tvStart {
                let intTime = idx.map { time[$0] }
                let intTV = idx.map { tidal[$0] }.filter { $0.isFinite }
                let avgTV = PhysioMath.mean(intTV)
                let minTV = PhysioMath.minValue(intTV)
                let maxTV = PhysioMath.maxValue(intTV)
                let watts = frame.colOrEmpty("watts")
                let avgWatts = PhysioMath.mean(idx.map { $0 < watts.count ? watts[$0] : Double.nan })
                let validPairs = idx.compactMap { i -> (Double, Double)? in
                    if i < tidal.count && tidal[i].isFinite && i < time.count {
                        return (time[i], tidal[i])
                    }
                    return nil
                }
                let validTime = validPairs.map { $0.0 }
                let validTV = validPairs.map { $0.1 }
                let lr = try? PhysioMath.linregress(validTime, validTV)
                let slope = lr?.slope ?? 0
                let intercept = lr?.intercept ?? 0
                let trendDesc = validTime.count > 1 ? String(format: "%.5f L/s", slope) : "N/A"
                PhysioMetricRow(cards: [
                    PhysioMetricCard(label: "Śr. VT", value: String(format: "%.2f L", avgTV)),
                    PhysioMetricCard(label: "Min VT", value: String(format: "%.2f L", minTV)),
                    PhysioMetricCard(label: "Max VT", value: String(format: "%.2f L", maxTV)),
                    PhysioMetricCard(label: "Śr. Moc", value: String(format: "%.0f W", avgWatts)),
                    PhysioMetricCard(label: "Trend VT (Slope)", value: trendDesc)
                ])
                let trendY = validTime.map { intercept + slope * $0 }
                PhysioLineChart(
                    title: "Dynamika Objętości Oddechowej vs Moc",
                    xLabel: "Czas [s]",
                    yLabel: "VT (L)",
                    series: [
                        PhysioChartSeries(name: "VT (L)", color: .purple, points: physioLinePoints(x: time, y: tvSmooth)),
                        PhysioChartSeries(name: "Trend VT", color: .yellow, points: physioLinePoints(x: validTime, y: trendY))
                    ],
                    vLines: [state.tvStart, state.tvEnd],
                    height: 220,
                    onRangeSelect: { a, b in tvStartBinding.wrappedValue = a; tvEndBinding.wrappedValue = b }
                )
            } else {
                PhysioWarningText(text: "Brak danych w wybranym zakresie VT.", color: .orange)
            }
        } else {
            PhysioWarningText(text: "Brak danych do obliczenia Tidal Volume (wymagane: tymeventilation i tymebreathrate).", color: .orange)
        }
    }

    @ViewBuilder
    private func advancedSection(frame: PhysioFrame) -> some View {
        DisclosureGroup("🫁 Analiza wentylacji i progi VT") {
            let metrics = PhysioVentAdvanced.analyzeVentilation(frame, veCol: "ve", rrCol: "rr", powerCol: "watts")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "VE avg", value: String(format: "%.1f L/min", metrics.veAvg)),
                PhysioMetricCard(label: "VE max", value: String(format: "%.1f L/min", metrics.veMax)),
                PhysioMetricCard(label: "RR avg", value: String(format: "%.1f /min", metrics.rrAvg)),
                PhysioMetricCard(label: "VE/RR (TV proxy)", value: String(format: "%.2f", metrics.veRrRatio)),
                PhysioMetricCard(label: "VE slope", value: String(format: "%.3f L/min/100W", metrics.veSlope)),
                PhysioMetricCard(label: "Kontrola wentylacji", value: metrics.controlStatus, detail: String(format: "pewność %.2f", metrics.controlConfidence))
            ])
            if !metrics.interpretation.isEmpty {
                Text(metrics.interpretation).font(.callout)
            }
            ForEach(Array(metrics.recommendations.enumerated()), id: \.offset) { pair in
                let rec = metrics.recommendations[pair.offset]
                Text("• [\(rec["type"] ?? "")] \(rec["action"] ?? "") — \(rec["expected"] ?? "") (ryzyko: \(rec["risk"] ?? ""))")
                    .font(.caption)
            }
            let stepResult = PhysioThresholds.analyzeStepTest(frame, stepDurationSec: 180, powerColumn: "watts", veColumn: "ve", smo2Column: "smo2", hrColumn: "hr", timeColumn: "time", validateData: true)
            PhysioSectionTitle(text: "Wynik detekcji progów VT1 / VT2")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "VT1", value: PhysioFormat.int(stepResult.vt1Watts, fallback: "—") + " W", detail: stepResult.vt1HR != nil ? String(format: "HR %.0f bpm", stepResult.vt1HR!) : nil),
                PhysioMetricCard(label: "VT2", value: PhysioFormat.int(stepResult.vt2Watts, fallback: "—") + " W", detail: stepResult.vt2HR != nil ? String(format: "HR %.0f bpm", stepResult.vt2HR!) : nil),
                PhysioMetricCard(label: "Stopnie", value: "\(stepResult.stepsAnalyzed)"),
                PhysioMetricCard(label: "VT1 VE", value: PhysioFormat.num(stepResult.vt1VE, digits: 1, fallback: "—") + " L/min"),
                PhysioMetricCard(label: "VT2 VE", value: PhysioFormat.num(stepResult.vt2VE, digits: 1, fallback: "—") + " L/min")
            ])
            ForEach(Array(stepResult.analysisNotes.prefix(20).enumerated()), id: \.offset) { pair in
                Text(stepResult.analysisNotes[pair.offset]).font(.caption)
            }
        }
        .padding(6)
    }

    @ViewBuilder
    private func rawSection(frame: PhysioFrame) -> some View {
        DisclosureGroup("🔧 Szczegółowa Analiza (Surowe Dane)") {
            let time = frame.colOrEmpty("time")
            let idx = physioIndicesInRange(time: time, limit: time.count, start: state.startSec, end: state.endSec)
            let watts = frame.colOrEmpty("watts")
            let ve = frame.colOrEmpty("ve")
            let intWatts = idx.compactMap { i -> Double? in i < watts.count ? watts[i] : nil }
            let intVE = idx.compactMap { i -> Double? in i < ve.count ? ve[i] : nil }
            if !intWatts.isEmpty {
                PhysioScatterChart(
                    title: "Korelacja: VE vs Moc",
                    xLabel: "Power (W)",
                    yLabel: "VE (L/min)",
                    points: physioScatterPoints(x: intWatts, y: intVE, maxPoints: 800)
                )
            }
        }
        .padding(6)
    }

    private var theorySection: some View {
        PhysioTheoryBox(
            title: "🫁 TEORIA: Interpretacja Wentylacji",
            text: "VE (Minute Ventilation) to objętość powietrza wdychanego/wydychanego na minutę [L/min]. BR/RR to częstość oddechów [oddechy/min]. VT = VE / BR. Strefy VE: 20–40 spokojny oddech, 40–80 umiarkowany wysiłek, 80–120 intensywny wysiłek, >120 maksymalny wysiłek. Gwałtowny wzrost VE (>0.05) sugeruje próg wentylacyjny VT1/VT2. Wzrost BR przy stałej VE oznacza płytszy oddech i możliwe zmęczenie przepony."
        )
    }
}

func physioBreathRateColumn(_ frame: PhysioFrame) -> String? {
    let candidates = ["tymebreathrate", "br", "rr", "breath_rate", "respiration"]
    for c in candidates {
        if let v = frame.columns[c], v.contains(where: { !$0.isNaN }) { return c }
    }
    for c in frame.columns.keys.sorted() {
        let norm = c.lowercased().replacingOccurrences(of: "_", with: "")
        if ["tymebreathrate", "br", "rr", "breathrate", "respirationrate", "respiration"].contains(norm) {
            if let v = frame.columns[c], v.contains(where: { !$0.isNaN }) { return c }
        }
    }
    return nil
}
