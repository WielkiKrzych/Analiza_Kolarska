import Foundation
import SwiftUI

/// Calculations for the Intervals tab (port of `modules/ui/intervals_ui.py`).
enum AKPerfIntervalsCalculator {

    /// Pulse Power section — identical to the Biomech implementation.
    static func pulsePower(frame: AKPerfFrame) -> AKPerfPulsePowerData {
        return AKPerfBiomechCalculator.pulsePower(frame: frame)
    }

    /// Gross Efficiency (Keytel) with the Intervals mask (`watts > 40`, `5 < GE < 35`),
    /// which is broader than the Biomech mask (`watts > 100`, `GE < 30`, `HR > 110`).
    static func grossEfficiency(
        frame: AKPerfFrame, weight: Double, age: Double, isMale: Bool
    ) -> AKPerfGrossEfficiencyData {
        guard frame.has("watts_smooth"), frame.has("heartrate_smooth") else {
            return AKPerfGrossEfficiencyData(hasColumns: false, hasData: false)
        }
        let w = frame.values("watts_smooth")
        let hr = frame.values("heartrate_smooth")
        let time = frame.values("time_min")
        let n = min(w.count, hr.count)
        func timeAt(_ index: Int) -> Double {
            return index < time.count ? time[index] : Double(index)
        }
        let genderFactor = isMale ? -55.0969 : -20.4022
        var ge = Array(repeating: Double.nan, count: n)
        var hasData = false
        for i in 0..<n {
            let hrV = hr[i]
            let wV = w[i]
            let ee = genderFactor + 0.6309 * hrV + 0.1988 * weight + 0.2017 * age
            var pMetabolic = (ee * 1000.0) / 60.0
            if pMetabolic == 0 { pMetabolic = Double.nan }
            let geRaw = (wV / pMetabolic) * 100.0
            let mask = wV.isFinite && wV > 40 && geRaw.isFinite && geRaw > 5 && geRaw < 35
            if mask {
                ge[i] = geRaw
                hasData = true
            }
        }
        if !hasData {
            return AKPerfGrossEfficiencyData(hasColumns: true, hasData: false)
        }
        let avgGE = AKPerfMath.nanMean(ge)
        var validIndices: [Int] = []
        for i in 0..<n where ge[i].isFinite { validIndices.append(i) }
        var hasTrend = false
        var totalDrift = 0.0
        var trendTime: [Double] = []
        var trendGE: [Double] = []
        if validIndices.count > 100 {
            let vx = validIndices.map { timeAt($0) }
            let vy = validIndices.map { ge[$0] }
            let reg = AKPerfMath.linearRegression(vx, vy)
            if let first = vx.first, let last = vx.last {
                totalDrift = reg.slope * (last - first)
                hasTrend = true
                trendTime = vx
                trendGE = vx.map { reg.intercept + reg.slope * $0 }
            }
        }
        return AKPerfGrossEfficiencyData(
            hasColumns: true,
            hasData: true,
            avgGE: avgGE,
            hasTrend: hasTrend,
            totalDriftGE: totalDrift,
            timeMin: (0..<n).map { timeAt($0) },
            ge: ge,
            watts: (0..<n).map { $0 < w.count ? w[$0] : Double.nan },
            trendTime: trendTime,
            trendGE: trendGE
        )
    }
}


// MARK: - AKPerfIntervalsTabView view state
final class AKPerfIntervalsTabViewState: ObservableObject {
    @Published var cciBreakpoint: Double = 0
}

struct AKPerfIntervalsTabView: View {
    @StateObject private var state = AKPerfIntervalsTabViewState()
    let settings: Settings
    private let pulse: AKPerfPulsePowerData
    private let ge: AKPerfGrossEfficiencyData

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.pulse = AKPerfIntervalsCalculator.pulsePower(frame: session.resampled)
        self.ge = AKPerfIntervalsCalculator.grossEfficiency(
            frame: session.resampled,
            weight: settings.weight,
            age: AKPerfSettingsAccess.riderAge(settings),
            isMale: AKPerfSettingsAccess.isMale(settings)
        )
    }

    private func points(x: [Double], y: [Double], label: (Double) -> String) -> [AKPerfChartPoint] {
        var out: [AKPerfChartPoint] = []
        for i in 0..<min(x.count, y.count) {
            out.append(AKPerfChartPoint(x: x[i], y: y[i], label: label(y[i])))
        }
        return out
    }

    private var pulseChartSeries: [AKPerfChartSeries] {
        guard pulse.hasData else { return [] }
        var series: [AKPerfChartSeries] = []
        series.append(AKPerfChartSeries(
            name: "Pulse Power (W/bpm)", color: Color(akHex: "#FFD700"),
            points: points(x: pulse.timeMin, y: pulse.ppSmooth) {
                "\(AKPerfMath.formatFixed($0, 2)) W/bpm"
            },
            width: 2
        ))
        if let trend = pulse.trend {
            series.append(AKPerfChartSeries(
                name: "Trend", color: .white,
                points: points(x: pulse.timeMin, y: trend) { _ in "" },
                width: 1.5, dashed: true
            ))
        }
        series.append(AKPerfChartSeries(
            name: "Moc (tło)", color: .white.opacity(0.05),
            points: points(x: pulse.timeMin, y: pulse.wattsSmooth) { _ in "" },
            width: 0.1, fill: true, fillColor: .white.opacity(0.05),
            axis: 1, interactive: false
        ))
        return series
    }

    private var geChartSeries: [AKPerfChartSeries] {
        guard ge.hasData else { return [] }
        var series: [AKPerfChartSeries] = []
        series.append(AKPerfChartSeries(
            name: "Gross Efficiency (%)", color: AKPerfTheme.power,
            points: points(x: ge.timeMin, y: ge.ge) {
                "\(AKPerfMath.formatFixed($0, 1))%"
            },
            width: 1.5
        ))
        var trendPoints: [AKPerfChartPoint] = []
        for i in 0..<min(ge.trendTime.count, ge.trendGE.count) {
            trendPoints.append(AKPerfChartPoint(
                x: ge.trendTime[i], y: ge.trendGE[i],
                label: "\(AKPerfMath.formatFixed(ge.trendGE[i], 1))%"
            ))
        }
        if !trendPoints.isEmpty {
            series.append(AKPerfChartSeries(
                name: "Trend GE", color: .white, points: trendPoints,
                width: 2, dashed: true
            ))
        }
        series.append(AKPerfChartSeries(
            name: "Moc (Tło)", color: .white.opacity(0.1),
            points: points(x: ge.timeMin, y: ge.watts) { _ in "" },
            width: 1, fill: true, fillColor: .white.opacity(0.05),
            axis: 1, interactive: false
        ))
        return series
    }

    var body: some View {
        AKPerfPage {
            AKPerfSectionTitle(text: "🫀 Pulse Power (Moc na Uderzenie Serca)")
            pulseSection

            AKPerfDivider()
            AKPerfSectionTitle(text: "⚙️ Gross Efficiency (GE%) - Estymacja")
            Text("Stosunek mocy generowanej (Waty) do spalanej energii (Metabolizm). Typowo: 18-23%.")
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.mutedText)
            geSection
        }
    }

    @ViewBuilder
    private var pulseSection: some View {
        if pulse.hasColumns {
            if pulse.hasData {
                HStack(alignment: .top, spacing: 10) {
                    AKPerfMetricCard(
                        label: "Średnie Pulse Power",
                        value: "\(AKPerfMath.formatFixed(pulse.avgPulsePower, 2)) W/bpm",
                        help: "Ile watów generuje jedno uderzenie serca."
                    )
                    AKPerfMetricCard(
                        label: "Zmiana Efektywności (Trend)",
                        value: "\(AKPerfMath.formatFixed(pulse.totalDrop, 1))%",
                        deltaColor: pulse.totalDrop < -5 ? .inverse : .normal
                    )
                    AKPerfMetricCard(
                        label: "Interpretacja",
                        value: pulse.totalDrop > -5 ? "Stabilna Wydolność" : "Dryf / Zmęczenie"
                    )
                }
                Text("📊 Manualny próg CCI dla raportu PDF:")
                    .font(.system(size: 11))
                    .foregroundColor(AKPerfTheme.mutedText)
                Stepper(
                    "CCI Breakpoint (W): \(AKPerfMath.formatFixed(state.cciBreakpoint, 0))",
                    value: Binding(get: { state.cciBreakpoint }, set: { state.cciBreakpoint = $0 }), in: 0...600, step: 5
                )
                .frame(width: 280)
                .help("Moc przy której załamuje się Pulse Power. Wartość 0 = użyj automatycznie wykrytego.")
                AKPerfLineChart(
                    series: pulseChartSeries,
                    title: "Pulse Power: Koszt Energetyczny Serca",
                    xLabel: "Czas [min]",
                    yLabel: "Pulse Power [W / bpm]",
                    height: 450
                )
                AKPerfExpander(title: "📖 Jak czytać Pulse Power? — Teoria i Fizjologia") {
                    AKPerfMarkdownText(text: AKPerfCopy.intervalsPulsePowerGuide)
                }
            } else {
                AKPerfCallout(
                    kind: .warning,
                    text: "Zbyt mało danych (jazda poniżej 50W lub HR poniżej 90bpm), aby obliczyć wiarygodne Pulse Power."
                )
            }
        } else {
            AKPerfCallout(kind: .error, text: "Brak danych mocy lub tętna.")
        }
    }

    @ViewBuilder
    private var geSection: some View {
        if ge.hasColumns {
            if ge.hasData {
                HStack(alignment: .top, spacing: 10) {
                    AKPerfMetricCard(
                        label: "Średnie GE",
                        value: "\(AKPerfMath.formatFixed(ge.avgGE, 1))%",
                        help: "Pro: 23%+, Amator: 18-21%"
                    )
                    if ge.hasTrend {
                        AKPerfMetricCard(
                            label: "Zmiana GE (Trend)",
                            value: "\(AKPerfMath.formatFixed(ge.totalDriftGE, 1))%",
                            deltaColor: ge.totalDriftGE < 0 ? .inverse : .normal
                        )
                    } else {
                        AKPerfMetricCard(label: "Zmiana GE", value: "-")
                    }
                    AKPerfCallout(
                        kind: .info,
                        text: "Wartości powyżej 25% mogą wynikać z opóźnienia tętna względem mocy (np. krótkie interwały). Analizuj trendy na długich odcinkach."
                    )
                }
                AKPerfLineChart(
                    series: geChartSeries,
                    title: "Efektywność Brutto (GE%) w Czasie",
                    xLabel: "Czas [min]",
                    yLabel: "GE [%]",
                    y2Label: "Moc [W]",
                    yRange: 10...30,
                    height: 400
                )
                AKPerfExpander(title: "📖 Jak interpretować Gross Efficiency? — Teoria i Fizjologia") {
                    AKPerfMarkdownText(text: AKPerfCopy.intervalsGEGuide)
                }
            } else {
                AKPerfCallout(
                    kind: .warning,
                    text: "Brak wystarczających danych do obliczenia GE (zbyt krótkie odcinki stabilnej jazdy)."
                )
            }
        } else {
            AKPerfCallout(
                kind: .error,
                text: "Do obliczenia GE potrzebujesz danych Mocy (Watts) oraz Tętna (HR)."
            )
        }
    }
}
