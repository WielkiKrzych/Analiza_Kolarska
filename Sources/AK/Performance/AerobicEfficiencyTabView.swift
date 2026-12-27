import Foundation
import SwiftUI

struct AKPerfAerobicEfficiencyTabView: View {
    private let frame: AKPerfFrame
    private let cp: Double

    init(ride: Ride, settings: Settings) {
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.frame = session.plot
        self.cp = settings.cp
    }

    private func resolveHRColumn() -> String? {
        let aliases = ["hr", "heart_rate", "heart rate", "bpm", "tętno", "heartrate", "heart_rate_bpm"]
        for alias in aliases where frame.has(alias) { return alias }
        return nil
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "📊 Efektywność Tlenowa — Power/HR Ratio")
            if frame.count == 0 {
                AKPerfCallout(kind: .error, text: "Brak danych. Najpierw wgraj plik w sidebar.")
            } else if !frame.has("watts") {
                AKPerfCallout(kind: .info, text: "ℹ️ Brak danych watts w tym pliku.")
            } else if let hrCol = resolveHRColumn() {
                efficiencyContent(hrCol: hrCol)
            } else {
                AKPerfCallout(kind: .info, text: "ℹ️ Brak danych HR w tym pliku.")
            }
        }
    }

    private func efSmoothSeries(
        watts: [Double], hr: [Double], timeMin: [Double], n: Int
    ) -> [AKPerfChartSeries] {
        var efArray = Array(repeating: Double.nan, count: n)
        for i in 0..<n where hr[i].isFinite && hr[i] > 50 && watts[i].isFinite {
            efArray[i] = watts[i] / hr[i]
        }
        let window = max(30, n / 60)
        let efSmooth = AKPerfMath.centeredRollingMean(efArray, window: window, minPeriods: 1)
        var efPoints: [AKPerfChartPoint] = []
        for i in 0..<min(timeMin.count, efSmooth.count) {
            efPoints.append(AKPerfChartPoint(
                x: timeMin[i], y: efSmooth[i],
                label: "Czas: \(AKPerfMath.formatFixed(timeMin[i], 1)) min EF: \(AKPerfMath.formatFixed(efSmooth[i], 3))"
            ))
        }
        return [AKPerfChartSeries(
            name: "EF (rolling)", color: AKPerfTheme.power, points: efPoints, width: 2
        )]
    }

    @ViewBuilder
    private func efficiencyContent(hrCol: String) -> some View {
        let watts = frame.values("watts")
        let hr = frame.values(hrCol)
        let n = min(watts.count, hr.count)
        let timeArr: [Double] = frame.has("time")
            ? frame.values("time")
            : (0..<n).map { Double($0) }
        let timeMin = timeArr.map { $0 / 60.0 }
        let eff = AKPerfAerobicEfficiency.calculateSessionEfficiency(
            power: Array(watts.prefix(n)),
            hr: Array(hr.prefix(n)),
            time: Array(timeArr.prefix(n)),
            cp: cp
        )
        if eff.overallEf <= 0 {
            AKPerfCallout(kind: .warning, text: "Brak wystarczających danych do obliczenia EF.")
        } else {
            HStack(alignment: .top, spacing: 10) {
                AKPerfMetricCard(
                    label: "EF Ogólny",
                    value: "\(AKPerfMath.formatFixed(eff.overallEf, 3)) W/bpm"
                )
                AKPerfMetricCard(
                    label: "EF Start",
                    value: "\(AKPerfMath.formatFixed(eff.efStart, 3)) W/bpm"
                )
                AKPerfMetricCard(
                    label: "EF Koniec",
                    value: "\(AKPerfMath.formatFixed(eff.efEnd, 3)) W/bpm"
                )
                AKPerfMetricCard(
                    label: "ΔEF",
                    value: "\(AKPerfMath.formatSignedFixed(eff.efDeltaPct, 1)) %",
                    deltaColor: .inverse
                )
            }

            AKPerfLineChart(
                series: efSmoothSeries(watts: watts, hr: hr, timeMin: timeMin, n: n),
                hlines: [AKPerfChartHLine(
                    y: eff.overallEf, color: Color(akHex: "#636efa"), dashed: true,
                    label: "Średnia: \(AKPerfMath.formatFixed(eff.overallEf, 3))"
                )],
                title: "Efficiency Factor w czasie",
                xLabel: "Czas [min]",
                yLabel: "EF [W/bpm]",
                height: 550,
                showLegend: false
            )

            AKPerfVerticalBarChart(
                title: "EF wg Strefy Mocy",
                labels: ["Z1 (<55%CP)", "Z2 (55-75%)", "Z3 (75-90%)", "Z4 (90-105%)", "Z5 (>105%CP)"],
                values: [eff.zone1Ef, eff.zone2Ef, eff.zone3Ef, eff.zone4Ef, eff.zone5Ef],
                colors: [
                    Color(akHex: "#636efa"), Color(akHex: "#00cc96"), Color(akHex: "#ab63fa"),
                    Color(akHex: "#ff7f0e"), Color(akHex: "#ef553b"),
                ],
                yLabel: "EF [W/bpm]",
                height: 380
            )

            AKPerfSectionTitle(text: "💊 Wskaźnik Dryfu Sercowego")
            let driftPct = eff.efDeltaPct
            if driftPct < -10 {
                AKPerfCallout(
                    kind: .error,
                    text: "🔴 WYSOKI DRYF: EF spadł o \(AKPerfMath.formatFixed(abs(driftPct), 1))% — możliwe przegrzanie lub zmęczenie centralne"
                )
            } else if driftPct < -5 {
                AKPerfCallout(
                    kind: .warning,
                    text: "🟡 Umiarkowany dryf: EF spadł o \(AKPerfMath.formatFixed(abs(driftPct), 1))%"
                )
            } else {
                AKPerfCallout(
                    kind: .success,
                    text: "🟢 Stabilny EF: zmiana \(AKPerfMath.formatSignedFixed(driftPct, 1))%"
                )
            }
            let direction = abs(driftPct) < 5
                ? "stable" : (driftPct < -5 ? "declining" : "improving")
            Text(AKPerfAerobicEfficiency.interpretTrend(direction))
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.mutedText)

            AKPerfExpander(title: "📖 Teoria — Efficiency Factor") {
                AKPerfMarkdownText(text: AKPerfCopy.aerobicEfficiencyTheory)
            }
        }
    }
}
