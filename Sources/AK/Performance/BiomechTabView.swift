import Foundation
import SwiftUI

struct AKPerfBiomechTabView: View {
    let settings: Settings
    private let data: AKPerfSessionData
    private let bins: AKPerfTorqueSmO2Bins?
    private let pulse: AKPerfPulsePowerData
    private let ge: AKPerfGrossEfficiencyData

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.data = session
        self.bins = AKPerfBiomechCalculator.torqueSmO2Bins(frame: session.plot)
        self.pulse = AKPerfBiomechCalculator.pulsePower(frame: session.resampled)
        self.ge = AKPerfBiomechCalculator.grossEfficiency(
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

    private var torqueSeries: [AKPerfChartSeries] {
        let time = data.resampled.values("time_min")
        var series: [AKPerfChartSeries] = []
        if data.resampled.has("torque_smooth") {
            let torque = data.resampled.values("torque_smooth")
            series.append(AKPerfChartSeries(
                name: "Moment (Torque)", color: Color(akHex: "#e377c2"),
                points: points(x: time, y: torque) { "\(AKPerfMath.formatFixed($0, 1)) Nm" },
                width: 1.5
            ))
        }
        if data.resampled.has("cadence_smooth") {
            let cadence = data.resampled.values("cadence_smooth")
            series.append(AKPerfChartSeries(
                name: "Kadencja", color: Color(akHex: "#19d3f3"),
                points: points(x: time, y: cadence) { "\(AKPerfMath.formatFixed($0, 0)) RPM" },
                width: 1.5, axis: 1
            ))
        }
        return series
    }

    private var bandSeries: [AKPerfChartBandSeries] {
        guard let bins = bins else { return [] }
        var upper: [AKPerfChartPoint] = []
        var lower: [AKPerfChartPoint] = []
        for i in 0..<bins.bins.count {
            upper.append(AKPerfChartPoint(x: bins.bins[i], y: bins.upper[i]))
            lower.append(AKPerfChartPoint(x: bins.bins[i], y: bins.lower[i]))
        }
        return [AKPerfChartBandSeries(
            upper: upper, lower: lower,
            color: Color(akHex: "#FF4B4B").opacity(0.15),
            name: "Zakres ±1SD"
        )]
    }

    private var meanSeries: [AKPerfChartSeries] {
        guard let bins = bins else { return [] }
        var pts: [AKPerfChartPoint] = []
        for i in 0..<bins.bins.count {
            pts.append(AKPerfChartPoint(
                x: bins.bins[i], y: bins.means[i],
                label: "\(AKPerfMath.formatFixed(bins.means[i], 1))%"
            ))
        }
        return [AKPerfChartSeries(
            name: "Średnie SmO2", color: Color(akHex: "#FF4B4B"),
            points: pts, width: 3, mode: .lineMarkers
        )]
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
                points: points(x: pulse.timeMin, y: trend) { "\(AKPerfMath.formatFixed($0, 2))" },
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
            AKPerfHeader(text: "Biomechaniczny Stres")

            if data.resampled.has("torque_smooth") {
                AKPerfLineChart(
                    series: torqueSeries,
                    title: "Analiza Generowania Mocy (Siła vs Szybkość)",
                    xLabel: "Czas [min]",
                    yLabel: "Moment [Nm]",
                    y2Label: "Kadencja [RPM]",
                    height: 450
                )
                AKPerfCallout(kind: .info, text: AKPerfCopy.biomechTorqueGuide)
            }

            AKPerfDivider()
            AKPerfSectionTitle(text: "Wpływ Momentu na Oksydację (Torque vs SmO2)")

            if data.plot.has("torque"), data.plot.has("smo2") {
                AKPerfLineChart(
                    series: meanSeries,
                    bandSeries: bandSeries,
                    title: "Agregacja: Jak Siła (Moment) wpływa na Tlen (SmO2)?",
                    xLabel: "Moment Obrotowy [Nm]",
                    yLabel: "SmO2 [%]",
                    height: 450
                )
                AKPerfCallout(kind: .info, text: AKPerfCopy.biomechOcclusionGuide)
            }

            AKPerfDivider()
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
                AKPerfLineChart(
                    series: pulseChartSeries,
                    title: "Pulse Power: Koszt Energetyczny Serca",
                    xLabel: "Czas [min]",
                    yLabel: "Pulse Power [W / bpm]",
                    height: 450
                )
                AKPerfCallout(kind: .info, text: AKPerfCopy.biomechPulsePowerGuide)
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
                AKPerfExpander(title: "🧠 Jak interpretować GE?") {
                    AKPerfMarkdownText(text: AKPerfCopy.biomechGEGuide)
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
