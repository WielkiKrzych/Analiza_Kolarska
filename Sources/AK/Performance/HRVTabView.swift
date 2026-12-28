import Foundation
import SwiftUI


// MARK: - AKPerfHRVTabView view state
final class AKPerfHRVTabViewState: ObservableObject {
    @Published var result: AKPerfHRVResult? = nil
    @Published var errorMessage: String? = nil
}

struct AKPerfHRVTabView: View {
    private let raw: AKPerfRawData
    @StateObject private var state = AKPerfHRVTabViewState()

    init(ride: Ride, settings: Settings) {
        _ = settings
        self.raw = AKPerfRawData(ride: ride)
    }

    private var hasRows: Bool {
        return !(state.result?.rows.isEmpty ?? true)
    }

    private func enrichedRows() -> [AKPerfHRVRow] {
        guard let rows = state.result?.rows, !rows.isEmpty else { return [] }
        let origTimes = raw.values("time")
        let origWatts: [Double]
        if let w = raw.columns["power_smooth"] ?? raw.columns["watts_smooth"] {
            origWatts = w
        } else {
            origWatts = Array(repeating: 0.0, count: origTimes.count)
        }
        let origHr: [Double]
        if let h = raw.columns["hr_smooth"] ?? raw.columns["heartrate_smooth"] {
            origHr = h
        } else {
            origHr = Array(repeating: 0.0, count: origTimes.count)
        }
        let dfaTimes = rows.map { $0.time }
        let watts: [Double]
        let hr: [Double]
        if origTimes.count >= 2 {
            watts = AKPerfMath.interp(x: dfaTimes, xp: origTimes, fp: origWatts)
            hr = AKPerfMath.interp(x: dfaTimes, xp: origTimes, fp: origHr)
        } else {
            watts = Array(repeating: 0.0, count: rows.count)
            hr = Array(repeating: 0.0, count: rows.count)
        }
        var enriched: [AKPerfHRVRow] = []
        for i in 0..<rows.count {
            var row = rows[i]
            row.watts = i < watts.count ? watts[i] : 0
            row.hr = i < hr.count ? hr[i] : 0
            enriched.append(row)
        }
        return enriched
    }

    private var hrvColumnNames: [String] {
        return raw.order.filter { col in
            let lower = col.lowercased()
            return ["rr", "hrv", "ibi", "r-r"].contains(where: { lower.contains($0) })
        }
    }

    private func dfaChartSeries(_ rows: [AKPerfHRVRow]) -> [AKPerfChartSeries] {
        var alphaPts: [AKPerfChartPoint] = []
        var wattsPts: [AKPerfChartPoint] = []
        for row in rows {
            let timeMin = row.time / 60.0
            alphaPts.append(AKPerfChartPoint(
                x: timeMin, y: row.alpha1,
                label: "Indeks: \(AKPerfMath.formatFixed(row.alpha1, 2))"
            ))
            wattsPts.append(AKPerfChartPoint(
                x: timeMin, y: row.watts,
                label: "Moc: \(AKPerfMath.formatFixed(row.watts, 0)) W"
            ))
        }
        return [
            AKPerfChartSeries(
                name: "Indeks HRV", color: AKPerfTheme.power, points: alphaPts, width: 2
            ),
            AKPerfChartSeries(
                name: "Moc", color: .white.opacity(0.1), points: wattsPts,
                width: 0.5, fill: true, fillColor: .white.opacity(0.08),
                axis: 1, interactive: true
            ),
        ]
    }

    private func rmssdChartSeries(_ rows: [AKPerfHRVRow]) -> [AKPerfChartSeries] {
        var rmssdPts: [AKPerfChartPoint] = []
        var wattsPts: [AKPerfChartPoint] = []
        for row in rows {
            let timeMin = row.time / 60.0
            rmssdPts.append(AKPerfChartPoint(
                x: timeMin, y: row.rmssd,
                label: "RMSSD: \(AKPerfMath.formatFixed(row.rmssd, 1)) ms"
            ))
            wattsPts.append(AKPerfChartPoint(
                x: timeMin, y: row.watts,
                label: "Moc: \(AKPerfMath.formatFixed(row.watts, 0)) W"
            ))
        }
        return [
            AKPerfChartSeries(
                name: "RMSSD", color: Color(akHex: "#636efa"), points: rmssdPts, width: 2
            ),
            AKPerfChartSeries(
                name: "Moc", color: .white.opacity(0.1), points: wattsPts,
                width: 0.5, fill: true, fillColor: .white.opacity(0.08),
                axis: 1, interactive: true
            ),
        ]
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "Analiza Zmienności Rytmu Serca (HRV)")

            if !hasRows {
                AKPerfCallout(kind: .info, text: AKPerfCopy.hrvInfo)
                HStack(spacing: 12) {
                    Button("🚀 Oblicz HRV i DFA Alpha-1") {
                        let computed = AKPerfHRV.calculateDynamicDFA(raw: raw)
                        state.result = computed
                        state.errorMessage = computed.error
                    }
                    if state.errorMessage != nil {
                        Button("🧹 Wyczyść błędy") {
                            state.errorMessage = nil
                        }
                    }
                }
                debugSection
                if let error = state.errorMessage {
                    AKPerfCallout(kind: .error, text: "❌ Błąd DFA: \(error)")
                }
                AKPerfCallout(kind: .warning, text: AKPerfCopy.hrvMissingDataWarning)
            } else {
                analysisSection(rows: enrichedRows())
            }
        }
    }

    @ViewBuilder
    private var debugSection: some View {
        let hrvCols = hrvColumnNames
        if !hrvCols.isEmpty {
            AKPerfCallout(kind: .info, text: "🔍 Znaleziono kolumny HRV: \(hrvCols)")
            VStack(alignment: .leading, spacing: 2) {
                ForEach(hrvCols, id: \.self) { col in
                    let values = raw.values(col).filter { $0.isFinite }
                    let validCount = values.filter { $0 > 0 }.count
                    let mean = AKPerfMath.nanMean(values)
                    let minV = AKPerfMath.nanMin(values)
                    let maxV = AKPerfMath.nanMax(values)
                    Text("  - \(col): \(validCount) wartości > 0, średnia: \(AKPerfMath.formatFixed(mean, 2)), zakres: \(AKPerfMath.formatFixed(minV, 2)) - \(AKPerfMath.formatFixed(maxV, 2))")
                        .font(.system(size: 11))
                        .foregroundColor(AKPerfTheme.mutedText)
                }
            }
        } else {
            AKPerfCallout(kind: .info, text: "🔍 Dostępne kolumny: \(raw.order)")
        }
    }

    @ViewBuilder
    private func analysisSection(rows: [AKPerfHRVRow]) -> some View {
        let avgRmssd = AKPerfMath.nanMean(rows.map { $0.rmssd })
        let avgSdnn = AKPerfMath.nanMean(rows.map { $0.sdnn })
        let avgMeanRR = AKPerfMath.nanMean(rows.map { $0.meanRR })
        let meanHr = 60000.0 / avgMeanRR
        HStack(alignment: .top, spacing: 10) {
            AKPerfMetricCard(
                label: "Śr. RMSSD",
                value: "\(AKPerfMath.formatFixed(avgRmssd, 1)) ms"
            )
            AKPerfMetricCard(
                label: "Śr. SDNN",
                value: "\(AKPerfMath.formatFixed(avgSdnn, 1)) ms"
            )
            AKPerfMetricCard(
                label: "Śr. RR",
                value: "\(AKPerfMath.formatFixed(avgMeanRR, 0)) ms"
            )
            if meanHr > 220 {
                AKPerfMetricCard(
                    label: "Śr. HR (z RR)",
                    value: "\(AKPerfMath.formatFixed(meanHr, 0)) bpm ⚠️",
                    delta: "Prawdopodobny błąd danych RR",
                    deltaColor: .inverse
                )
            } else {
                AKPerfMetricCard(
                    label: "Śr. HR (z RR)",
                    value: "\(AKPerfMath.formatFixed(meanHr, 0)) bpm"
                )
            }
        }

        AKPerfSectionTitle(text: "Analiza Fraktalna DFA Alpha-1")
        Text("Współczynnik korelacji: 1.0 = Stan optymalny (Szum Różowy), 0.75 = Próg VT1, 0.50 = Próg VT2 (Szum Biały).")
            .font(.system(size: 11))
            .foregroundColor(AKPerfTheme.mutedText)
        AKPerfLineChart(
            series: dfaChartSeries(rows),
            hlines: [
                AKPerfChartHLine(y: 0.75, color: Color(akHex: "#ef553b"), dashed: false, label: "VT1/LT1 (0.75)"),
                AKPerfChartHLine(y: 0.50, color: Color(akHex: "#ab63fa"), dashed: false, label: "VT2/LT2 (0.50)"),
            ],
            title: "Indeks Zmienności HRV (DFA Alpha-1) vs Czas",
            xLabel: "Czas [min]",
            yLabel: "Indeks HRV (Alpha-1)",
            y2Label: "Moc [W]",
            yRange: 0.2...1.4,
            height: 500
        )

        AKPerfSectionTitle(text: "RMSSD w czasie")
        AKPerfLineChart(
            series: rmssdChartSeries(rows),
            title: "RMSSD (Root Mean Square of Successive Differences)",
            xLabel: "Czas [min]",
            yLabel: "RMSSD [ms]",
            y2Label: "Moc [W]",
            height: 400
        )

        AKPerfDivider()
        AKPerfSectionTitle(text: "Wykres Poincaré (Geometria Rytmu)")
        let hasRRRaw = !hrvColumnNames.isEmpty
        if let poincare = AKPerfHRV.poincareData(raw: raw) {
            Text("Poincaré Plot (SD1: \(AKPerfMath.formatFixed(poincare.sd1, 1))ms, SD2: \(AKPerfMath.formatFixed(poincare.sd2, 1))ms, Ratio: \(AKPerfMath.formatFixed(poincare.ratio, 2)))")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AKPerfTheme.text)
            HStack(alignment: .top, spacing: 12) {
                AKPerfPoincareChart(data: poincare)
                    .frame(maxWidth: 460)
                AKPerfCallout(
                    kind: .info,
                    text: AKPerfCopy.hrvPoincareInterpretation(sd1: poincare.sd1, sd2: poincare.sd2)
                )
            }
        } else if hasRRRaw {
            AKPerfCallout(kind: .warning, text: "Za mało danych R-R po filtracji artefaktów.")
        } else {
            AKPerfCallout(kind: .warning, text: "Brak surowych danych R-R do wygenerowania wykresu Poincaré.")
        }

        AKPerfExpander(title: "🧠 O co chodzi z DFA Alpha-1?", initiallyExpanded: true) {
            AKPerfMarkdownText(text: AKPerfCopy.hrvTheory)
        }
    }
}
