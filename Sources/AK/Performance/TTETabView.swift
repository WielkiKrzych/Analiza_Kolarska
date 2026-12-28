import Foundation
import SwiftUI


// MARK: - AKPerfTTETabView view state
final class AKPerfTTETabViewState: ObservableObject {
    @Published var targetPct: Double = 100
    @Published var tolPct: Double = 5
}

struct AKPerfTTETabView: View {
    @StateObject private var state = AKPerfTTETabViewState()
    let settings: Settings
    private let frame: AKPerfFrame

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.frame = session.plot
    }

    private func evaluation(_ tteSeconds: Int) -> (status: String, color: String) {
        if tteSeconds >= 3600 { return ("🏆 Elitarny", "🟢") }
        if tteSeconds >= 1800 { return ("💪 Dobry", "🟢") }
        if tteSeconds >= 600 { return ("📈 Rozwijający się", "🟡") }
        return ("🔄 Do poprawy", "🟠")
    }

    private func distributionSeries(_ result: AKPerfTTEResult) -> [AKPerfChartSeries] {
        let x = frame.values("time_min")
        let watts = frame.values("watts")
        var pts: [AKPerfChartPoint] = []
        for i in 0..<min(x.count, watts.count) {
            pts.append(AKPerfChartPoint(
                x: x[i], y: watts[i],
                label: "\(AKPerfMath.formatFixed(watts[i], 0)) W"
            ))
        }
        return [AKPerfChartSeries(
            name: "Moc", color: Color(akHex: "#1f77b4"), points: pts,
            width: 1, fill: true, fillColor: Color(akHex: "#1f77b4").opacity(0.2)
        )]
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "⏱️ Time-to-Exhaustion (TTE)")
            AKPerfMarkdownText(text: AKPerfCopy.tteIntro)

            if !frame.has("watts") {
                AKPerfCallout(kind: .error, text: "Brak danych mocy (watts) w pliku.")
            } else {
                AKPerfSectionTitle(text: "⚙️ Konfiguracja")
                HStack(alignment: .center, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Docelowy % FTP: \(AKPerfMath.formatFixed(state.targetPct, 0))")
                            .font(.system(size: 11))
                            .foregroundColor(AKPerfTheme.mutedText)
                        Slider(value: Binding(get: { state.targetPct }, set: { state.targetPct = $0 }), in: 70...120, step: 5)
                            .frame(width: 260)
                            .help("Procent FTP, który chcesz analizować")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tolerancja [%]: \(AKPerfMath.formatFixed(state.tolPct, 0))")
                            .font(.system(size: 11))
                            .foregroundColor(AKPerfTheme.mutedText)
                        Slider(value: Binding(get: { state.tolPct }, set: { state.tolPct = $0 }), in: 1...10, step: 1)
                            .frame(width: 220)
                            .help("Dopuszczalne odchylenie od docelowej mocy")
                    }
                }

                let result = AKPerfTTE.computeTTEResult(
                    powerSeries: frame.values("watts"),
                    targetPct: state.targetPct,
                    ftp: AKPerfSettingsAccess.tteFTP(settings),
                    tolPct: state.tolPct
                )
                AKPerfSectionTitle(text: "📊 Wyniki Sesji")
                let evalResult = evaluation(result.tteSeconds)
                HStack(alignment: .top, spacing: 10) {
                    AKPerfMetricCard(
                        label: "Maksymalny TTE",
                        value: AKPerfTTE.formatTTE(result.tteSeconds),
                        help: "Najdłuższy ciągły czas utrzymania mocy w zadanym zakresie"
                    )
                    AKPerfMetricCard(
                        label: "Zakres Mocy",
                        value: "\(AKPerfMath.formatFixed(result.targetPowerMin, 0)) - \(AKPerfMath.formatFixed(result.targetPowerMax, 0)) W",
                        help: "\(AKPerfMath.formatFixed(state.targetPct, 0))% FTP ± \(AKPerfMath.formatFixed(state.tolPct, 0))%"
                    )
                    AKPerfMetricCard(
                        label: "Ocena",
                        value: "\(evalResult.color) \(evalResult.status)"
                    )
                }

                AKPerfLineChart(
                    series: distributionSeries(result),
                    bands: [AKPerfChartBand(
                        y0: result.targetPowerMin,
                        y1: result.targetPowerMax,
                        color: Color.green.opacity(0.1),
                        label: "Zakres TTE (\(AKPerfMath.formatFixed(result.targetPct, 0))% ± \(AKPerfMath.formatFixed(result.tolerancePct, 0))%)"
                    )],
                    title: "Rozkład Mocy z Zakresem TTE",
                    xLabel: "Czas [min]",
                    yLabel: "Moc [W]",
                    height: 450
                )

                AKPerfDivider()
                let jsonText = AKPerfTTE.exportJSON(result)
                AKPerfExpander(title: "📥 Eksport JSON") {
                    Text(jsonText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(AKPerfTheme.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Button("Pobierz JSON") {
                            AKPerfSavePanel.save(
                                text: jsonText,
                                defaultName: "tte_\(result.sessionId).json"
                            )
                        }
                        Button("Kopiuj JSON") {
                            AKPerfSavePanel.copyToPasteboard(jsonText)
                        }
                    }
                }
                AKPerfExpander(title: "📖 Time-to-Exhaustion (TTE) — Teoria i Fizjologia") {
                    AKPerfMarkdownText(text: AKPerfCopy.tteTheory)
                }
            }
        }
    }
}
