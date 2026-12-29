import Foundation
import SwiftUI


// MARK: - AKPerfDriftMapsTabView view state
final class AKPerfDriftMapsTabViewState: ObservableObject {
    @Published var selectedSegment: Int = 0
    @Published var tolerance: Double = 10.0
    @Published var manualPower: Double = 200.0
}

struct AKPerfDriftMapsTabView: View {
    private let frame: AKPerfFrame
    private let hasHR: Bool
    private let hasSmo2: Bool
    private let segments: [AKPerfPowerSegment]
    private let scatterHR: AKPerfScatterData?
    private let scatterSmo2: AKPerfScatterData?
    private let overallDrift: AKPerfOverallDrift
    private let overallJSON: String

    @StateObject private var state: AKPerfDriftMapsTabViewState

    init(ride: Ride, settings: Settings) {
        let session = AKPerfSessionData(ride: ride, settings: settings)
        let frame = session.plot
        self.frame = frame
        self.hasHR = frame.has("heartrate") || frame.has("hr") || frame.has("heart_rate") || frame.has("HeartRate")
        self.hasSmo2 = frame.has("smo2") || frame.has("SmO2") || frame.has("muscle_oxygen")
        self.segments = AKPerfDriftMaps.detectConstantPowerSegments(
            frame: frame, tolerancePct: 10, minDurationSec: 120
        )
        self.scatterHR = AKPerfDriftMaps.scatterPowerHR(frame: frame, title: "Power vs HR")
        self.scatterSmo2 = AKPerfDriftMaps.scatterPowerSmo2(frame: frame, title: "Power vs SmO₂")
        let overall = AKPerfDriftMaps.calculateDriftMetrics(frame: frame)
        self.overallDrift = overall
        self.overallJSON = AKPerfJSON.pretty(overall.toJSONValue())
        var defaultPower = 200.0
        if frame.has("watts") {
            let median = AKPerfMath.median(frame.values("watts"))
            if median.isFinite {
                defaultPower = min(500.0, max(50.0, Double(Int(median))))
            }
        }
        let initial = AKPerfDriftMapsTabViewState()
        initial.manualPower = defaultPower
        _state = StateObject(wrappedValue: initial)
    }

    private func segmentOption(_ index: Int) -> String {
        let seg = segments[index]
        let mmss = AKPerfMath.formatDecimalMinutesToMMSS(Double(seg.duration) / 60.0)
        return "\(index + 1). \(AKPerfMath.formatFixed(seg.avgPower, 0))W (\(mmss))"
    }

    private var trendResult: AKPerfTrendAtPower? {
        if segments.isEmpty {
            let target = min(500.0, max(50.0, state.manualPower))
            return AKPerfDriftMaps.trendAtConstantPower(
                frame: frame, powerTarget: target, tolerancePct: state.tolerance
            )
        }
        let idx = min(max(0, state.selectedSegment), segments.count - 1)
        return AKPerfDriftMaps.trendAtConstantPower(
            frame: frame, powerTarget: segments[idx].avgPower, tolerancePct: state.tolerance
        )
    }

    private func driftChartSeries(_ trend: AKPerfTrendAtPower) -> [AKPerfChartSeries] {
        var series: [AKPerfChartSeries] = []
        var hrPts: [AKPerfChartPoint] = []
        for i in 0..<min(trend.timeMin.count, trend.hrSmooth.count) {
            hrPts.append(AKPerfChartPoint(
                x: trend.timeMin[i], y: trend.hrSmooth[i],
                label: "\(AKPerfMath.formatFixed(trend.hrSmooth[i], 1)) bpm"
            ))
        }
        series.append(AKPerfChartSeries(
            name: "HR (30s avg)", color: Color(akHex: "#FF6B6B"), points: hrPts, width: 2
        ))
        var hrTrendPts: [AKPerfChartPoint] = []
        for i in 0..<min(trend.timeMin.count, trend.hrTrend.count) {
            hrTrendPts.append(AKPerfChartPoint(
                x: trend.timeMin[i], y: trend.hrTrend[i],
                label: "\(AKPerfMath.formatFixed(trend.hrTrend[i], 1)) bpm"
            ))
        }
        series.append(AKPerfChartSeries(
            name: "Trend HR: \(AKPerfMath.formatFixed(trend.metrics.hrDriftSlope ?? Double.nan, 2))",
            color: Color(akHex: "#FF6B6B"), points: hrTrendPts, width: 2, dashed: true
        ))
        if let smo2Smooth = trend.smo2Smooth, let smo2Trend = trend.smo2Trend {
            var sPts: [AKPerfChartPoint] = []
            for i in 0..<min(trend.timeMin.count, smo2Smooth.count) {
                sPts.append(AKPerfChartPoint(
                    x: trend.timeMin[i], y: smo2Smooth[i],
                    label: "\(AKPerfMath.formatFixed(smo2Smooth[i], 1)) %"
                ))
            }
            series.append(AKPerfChartSeries(
                name: "SmO₂ (30s avg)", color: Color(akHex: "#4ECDC4"), points: sPts,
                width: 2, axis: 1
            ))
            var tPts: [AKPerfChartPoint] = []
            for i in 0..<min(trend.timeMin.count, smo2Trend.count) {
                tPts.append(AKPerfChartPoint(
                    x: trend.timeMin[i], y: smo2Trend[i],
                    label: "Trend: \(AKPerfMath.formatFixed(smo2Trend[i], 1)) %"
                ))
            }
            series.append(AKPerfChartSeries(
                name: "Trend SmO₂: \(AKPerfMath.formatFixed(trend.metrics.smo2Slope ?? Double.nan, 2))",
                color: Color(akHex: "#4ECDC4"), points: tPts, width: 2, dashed: true, axis: 1
            ))
        }
        return series
    }

    @ViewBuilder
    private func driftMetricsCards(_ metrics: AKPerfDriftMetrics) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let hrSlope = metrics.hrDriftSlope {
                AKPerfMetricCard(
                    label: "HR Drift",
                    value: "\(AKPerfMath.formatFixed(hrSlope, 2)) bpm/min",
                    delta: hrSlope > 0.5 ? "znaczący" : "normalny",
                    deltaColor: hrSlope > 0.5 ? .inverse : .normal
                )
            } else {
                AKPerfMetricCard(label: "HR Drift", value: "—")
            }
            if let smo2Slope = metrics.smo2Slope {
                AKPerfMetricCard(
                    label: "SmO₂ Slope",
                    value: "\(AKPerfMath.formatFixed(smo2Slope, 2)) %/min",
                    delta: smo2Slope < -0.1 ? "spadek" : "stabilny",
                    deltaColor: smo2Slope < -0.3 ? .inverse : .normal
                )
            } else {
                AKPerfMetricCard(label: "SmO₂ Slope", value: "—")
            }
            AKPerfMetricCard(
                label: "Czas segmentu",
                value: AKPerfMath.formatDecimalMinutesToMMSS(metrics.segmentDurationMin)
            )
            AKPerfMetricCard(
                label: "Śr. moc",
                value: "\(AKPerfMath.formatFixed(metrics.avgPower, 0)) W"
            )
        }
    }

    var body: some View {
        AKPerfPage {
            AKPerfHeader(text: "📊 Drift Maps: Power-HR-SmO₂")
            AKPerfMarkdownText(text: AKPerfCopy.driftMapsDescription)
            if !hasHR {
                AKPerfCallout(kind: .warning, text: "Brak danych HR - nie można wygenerować wykresów.")
            } else {
                AKPerfSectionTitle(text: "🔵 Scatter Plots")
                HStack(alignment: .top, spacing: 10) {
                    Group {
                        if let scatter = scatterHR {
                            AKPerfScatterChart(
                                data: scatter, height: 450, trendColor: Color(akHex: "#ef553b"),
                                xFormat: { AKPerfMath.formatFixed($0, 0) },
                                yFormat: { AKPerfMath.formatFixed($0, 0) },
                                colorLabel: "Czas [min]"
                            )
                        } else {
                            AKPerfCallout(kind: .info, text: "Za mało danych do wygenerowania wykresu Power vs HR.")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Group {
                        if hasSmo2 {
                            if let scatter = scatterSmo2 {
                                AKPerfScatterChart(
                                    data: scatter, height: 450, trendColor: Color(akHex: "#19d3f3"),
                                    xFormat: { AKPerfMath.formatFixed($0, 0) },
                                    yFormat: { AKPerfMath.formatFixed($0, 1) },
                                    colorLabel: "Czas [min]"
                                )
                            } else {
                                AKPerfCallout(kind: .info, text: "Za mało danych SmO₂ do wygenerowania wykresu.")
                            }
                        } else {
                            AKPerfCallout(kind: .info, text: "📉 Brak danych SmO₂ - wykres niedostępny.")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                AKPerfDivider()
                AKPerfSectionTitle(text: "📏 Analiza Dryfu przy Stałej Mocy")

                if segments.isEmpty {
                    AKPerfCallout(kind: .info, text: "Nie wykryto segmentów stałej mocy (min. 2 minuty, ±10%).")
                    AKPerfMarkdownText(text: "**Ręczny wybór mocy:**")
                    HStack(alignment: .center, spacing: 16) {
                        Stepper(
                            "Docelowa moc [W]: \(AKPerfMath.formatFixed(min(500.0, max(50.0, state.manualPower)), 0))",
                            value: Binding(get: { Int(state.manualPower) }, set: { state.manualPower = Double($0) }), in: 50...500, step: 10
                        )
                        .frame(width: 260)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tolerancja [%]: \(AKPerfMath.formatFixed(state.tolerance, 0))")
                                .font(.system(size: 11))
                                .foregroundColor(AKPerfTheme.mutedText)
                            Slider(value: $state.tolerance, in: 5...20, step: 1)
                                .frame(width: 220)
                        }
                    }
                    if let trend = trendResult {
                        AKPerfLineChart(
                            series: driftChartSeries(trend),
                            title: "Drift Analysis @ \(AKPerfMath.formatFixed(trend.powerTarget, 0))W (±\(AKPerfMath.formatFixed(trend.tolerancePct, 0))%)",
                            xLabel: "Czas [min]",
                            yLabel: "HR [bpm]",
                            y2Label: trend.smo2Column != nil ? "SmO₂ [%]" : nil,
                            height: 400
                        )
                        driftMetricsCards(trend.metrics)
                    } else {
                        let target = min(500.0, max(50.0, state.manualPower))
                        AKPerfCallout(
                            kind: .warning,
                            text: "Brak danych w zakresie \(AKPerfMath.formatFixed(target, 0))W ±\(AKPerfMath.formatFixed(state.tolerance, 0))%."
                        )
                    }
                } else {
                    HStack(alignment: .center, spacing: 16) {
                        Picker("Wybierz segment stałej mocy:", selection: $state.selectedSegment) {
                            ForEach(segments.indices, id: \.self) { idx in
                                Text(segmentOption(idx)).tag(idx)
                            }
                        }
                        .frame(maxWidth: 380)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tolerancja [%]: \(AKPerfMath.formatFixed(state.tolerance, 0))")
                                .font(.system(size: 11))
                                .foregroundColor(AKPerfTheme.mutedText)
                            Slider(value: $state.tolerance, in: 5...20, step: 1)
                                .frame(width: 220)
                        }
                    }
                    if let trend = trendResult {
                        AKPerfLineChart(
                            series: driftChartSeries(trend),
                            title: "Drift Analysis @ \(AKPerfMath.formatFixed(trend.powerTarget, 0))W (±\(AKPerfMath.formatFixed(trend.tolerancePct, 0))%)",
                            xLabel: "Czas [min]",
                            yLabel: "HR [bpm]",
                            y2Label: trend.smo2Column != nil ? "SmO₂ [%]" : nil,
                            height: 400
                        )
                        driftMetricsCards(trend.metrics)
                    } else {
                        AKPerfCallout(kind: .warning, text: "Nie można obliczyć dryfu dla wybranego segmentu.")
                    }
                }

                AKPerfDivider()
                AKPerfExpander(title: "📋 Metryki Sesji (JSON)") {
                    Text(overallJSON)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(AKPerfTheme.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Button("📥 Pobierz JSON") {
                            AKPerfSavePanel.save(text: overallJSON, defaultName: "drift_metrics.json")
                        }
                        Button("Kopiuj JSON") {
                            AKPerfSavePanel.copyToPasteboard(overallJSON)
                        }
                    }
                }
                AKPerfExpander(title: "📚 Interpretacja metryk") {
                    AKPerfMarkdownText(text: AKPerfCopy.driftMapsInterpretation)
                }
            }
        }
    }
}
