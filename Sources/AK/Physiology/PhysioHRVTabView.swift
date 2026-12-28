import SwiftUI
import Charts
import Foundation


// MARK: - PhysioHRVTabView view state
final class PhysioHRVTabViewState: ObservableObject {
    @Published var dfaResult: PhysioDFAResult? = nil
    @Published var errorMessage: String? = nil
}

struct PhysioHRVTabView: View {
    @StateObject private var state = PhysioHRVTabViewState()
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        // Python HRV tab receives df_raw (not process_data output).
        self.frame = PhysioFrame(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "Analiza Zmienności Rytmu Serca (HRV)") {
            if let result = state.dfaResult, !result.time.isEmpty {
                resultContent(frame: frame, result: result)
            } else {
                startContent(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func startContent(frame: PhysioFrame) -> some View {
        PhysioInfoText(text: "💡 Analiza DFA Alpha-1 wymaga zaawansowanych obliczeń fraktalnych. Kliknij przycisk poniżej, aby uruchomić algorytm. Jeśli poprzednia próba się nie udała, upewnij się że dane są poprawne.")
        HStack {
            Button("🚀 Oblicz HRV i DFA Alpha-1") {
                let outcome = PhysioHRV.calculateDynamicDFAV2(frame)
                if let res = outcome.result {
                    state.dfaResult = res
                    state.errorMessage = outcome.error
                } else {
                    state.dfaResult = nil
                    state.errorMessage = outcome.error
                }
            }
            if state.errorMessage != nil {
                Button("🧹 Wyczyść błędy") {
                    state.errorMessage = nil
                }
            }
        }
        if let err = state.errorMessage {
            PhysioWarningText(text: "❌ Błąd DFA: \(err)", color: .red)
        }
        let hrvCols = frame.columns.keys.filter { c in
            let lc = c.lowercased()
            return lc.contains("rr") || lc.contains("hrv") || lc.contains("ibi") || lc.contains("r-r")
        }.sorted()
        if !hrvCols.isEmpty {
            PhysioInfoText(text: "🔍 Znaleziono kolumny HRV: \(hrvCols.joined(separator: ", "))")
            ForEach(Array(hrvCols.enumerated()), id: \.offset) { pair in
                let col = hrvCols[pair.offset]
                let values = (frame.columns[col] ?? []).filter { !$0.isNaN }
                if let mn = values.min(), let mx = values.max() {
                    let validCount = values.filter { $0 > 0 }.count
                    Text(String(format: "  - %@: %d wartości > 0, średnia: %.2f, zakres: %.2f - %.2f", col, validCount, PhysioMath.mean(values), mn, mx))
                        .font(.caption)
                }
            }
        } else {
            PhysioInfoText(text: "🔍 Dostępne kolumny: \(Array(frame.columns.keys).sorted().joined(separator: ", "))")
        }
        PhysioWarningText(text: "⚠️ Brak wystarczających danych R-R (Inter-Beat Intervals). Aby analiza DFA zadziałała, plik musi zawierać surowe dane o każdym uderzeniu serca. Wymagane jest minimum 300 próbek z interwałami R-R > 0.", color: .orange)
        theorySection
    }

    @ViewBuilder
    private func resultContent(frame: PhysioFrame, result: PhysioDFAResult) -> some View {
        let sortedIdx = result.time.indices.sorted { result.time[$0] < result.time[$1] }
        let times = sortedIdx.map { result.time[$0] }
        let alpha = sortedIdx.map { result.alpha1[$0] }
        let rmssd = sortedIdx.map { result.rmssd[$0] }
        let sdnn = sortedIdx.map { result.sdnn[$0] }
        let meanRR = sortedIdx.map { result.meanRR[$0] }
        let timeMin = times.map { $0 / 60.0 }
        let meanRMSSD = PhysioMath.npMean(rmssd)
        let meanSDNN = PhysioMath.npMean(sdnn)
        let meanRRVal = PhysioMath.npMean(meanRR)
        let meanHR = meanRRVal > 0 ? 60000.0 / meanRRVal : 0.0
        let origTime = frame.colOrEmpty("time")
        let origWatts: [Double] = frame.columns["watts_smooth"] ?? frame.colOrEmpty("watts_smooth")
        let origHR: [Double] = frame.columns["heartrate_smooth"] ?? frame.colOrEmpty("heartrate_smooth")
        let wattsInterp = times.map { physioInterp($0, xs: origTime, ys: origWatts) }
        let hrInterp = times.map { physioInterp($0, xs: origTime, ys: origHR) }
        let meanAlpha = PhysioMath.npMean(alpha)
        let quality = PhysioHRV.validateDFAQuality(windowSec: 300, dataQuality: 1.0, meanAlpha1: meanAlpha, windowsAnalyzed: alpha.count)

        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Śr. RMSSD", value: String(format: "%.1f ms", meanRMSSD)),
            PhysioMetricCard(label: "Śr. SDNN", value: String(format: "%.1f ms", meanSDNN)),
            PhysioMetricCard(label: "Śr. RR", value: String(format: "%.0f ms", meanRRVal)),
            PhysioMetricCard(label: "Śr. HR (z RR)", value: meanHR > 220 ? String(format: "%.0f bpm ⚠️", meanHR) : String(format: "%.0f bpm", meanHR), detail: meanHR > 220 ? "Prawdopodobny błąd danych RR" : nil)
        ])
        if quality.isUncertain {
            PhysioWarningText(text: "⚠️ Jakość DFA niepewna (ocena: \(quality.qualityGrade)): \(quality.reasons.joined(separator: "; "))", color: .orange)
        }
        PhysioSectionTitle(text: "Analiza Fraktalna DFA Alpha-1")
        Text("Współczynnik korelacji: 1.0 = Stan optymalny (Szum Różowy), 0.75 = Próg VT1, 0.50 = Próg VT2 (Szum Biały).")
            .font(.caption).foregroundStyle(.secondary)
        PhysioLineChart(
            title: "Indeks Zmienności HRV (DFA Alpha-1) vs Czas",
            xLabel: "Czas [min]",
            yLabel: "Alpha-1",
            series: [PhysioChartSeries(name: "Indeks HRV", color: .green, points: physioLinePoints(x: timeMin, y: alpha))],
            hLines: [PhysioRefLine(value: 0.75, color: .red), PhysioRefLine(value: 0.50, color: .purple)]
        )
        PhysioLineChart(
            title: "Moc [W]",
            xLabel: "Czas [min]",
            yLabel: "Moc [W]",
            series: [PhysioChartSeries(name: "Moc", color: .blue, points: physioLinePoints(x: timeMin, y: wattsInterp))],
            height: 150
        )
        PhysioLineChart(
            title: "RMSSD w czasie",
            xLabel: "Czas [min]",
            yLabel: "RMSSD [ms]",
            series: [PhysioChartSeries(name: "RMSSD", color: .indigo, points: physioLinePoints(x: timeMin, y: rmssd))]
        )
        PhysioLineChart(
            title: "Śr. HR z interwałów RR",
            xLabel: "Czas [min]",
            yLabel: "HR [bpm]",
            series: [PhysioChartSeries(name: "HR", color: .red, points: physioLinePoints(x: timeMin, y: hrInterp))],
            height: 150
        )
        poincareSection(frame: frame)
        theorySection
    }

    @ViewBuilder
    private func poincareSection(frame: PhysioFrame) -> some View {
        PhysioSectionTitle(text: "Wykres Poincaré (Geometria Rytmu)")
        if let p = PhysioHRV.poincare(frame) {
            let pts = zip(p.rrN, p.rrN1).map { pair in PhysioChartPoint(x: pair.0, y: pair.1) }
            PhysioScatterChart(
                title: String(format: "Poincaré Plot (SD1: %.1fms, SD2: %.1fms, Ratio: %.2f)", p.sd1, p.sd2, p.ratio),
                xLabel: "RR(n) [ms]",
                yLabel: "RR(n+1) [ms]",
                points: pts,
                pointColor: .teal
            )
            PhysioInfoText(text: String(format: "**Interpretacja kliniczna:** SD1 (%.1f ms) – aktywność nerwu błędnego (regeneracja). SD2 (%.1f ms) – długoterminowa zmienność. Kształt „komety” jest fizjologiczną normą u sportowca; kształt kulisty może wskazywać na wysoki stres współczulny.", p.sd1, p.sd2))
        } else {
            PhysioWarningText(text: "Brak surowych danych R-R do wygenerowania wykresu Poincaré.", color: .orange)
        }
    }

    private var theorySection: some View {
        PhysioTheoryBox(
            title: "🧠 O co chodzi z DFA Alpha-1?",
            text: "Detrended Fluctuation Analysis (α1) mierzy korelacje fraktalne rytmu serca. α1 ≈ 1.0 (szum różowy) to stan optymalny; α1 ≈ 0.75 to próg aerobowy VT1; α1 ≈ 0.50 (szum biały) to próg beztlenowy VT2. Analiza jest bardzo czuła na artefakty – wymagany pas piersiowy wysokiej precyzji (np. Polar H10) i ok. 2 minuty stabilnego wysiłku."
        )
    }
}
