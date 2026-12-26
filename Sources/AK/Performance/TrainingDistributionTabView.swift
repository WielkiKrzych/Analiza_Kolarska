import Foundation
import SwiftUI

struct AKPerfTrainingDistributionTabView: View {
    private let frame: AKPerfFrame
    private let distribution: AKPerfTrainingDistribution
    private let hrMaxUsed: Double?

    init(ride: Ride, settings: Settings, hrMax: Double? = nil, hrRest: Double? = nil) {
        let session = AKPerfSessionData(ride: ride, settings: settings)
        let frame = session.plot
        self.frame = frame
        var distFrame = frame
        if !distFrame.has("hr"), distFrame.has("heartrate") {
            distFrame.set("hr", distFrame.values("heartrate"))
        }
        var smo2Min: Double?
        var smo2Max: Double?
        if frame.has("smo2") {
            let values = frame.values("smo2")
            let minV = AKPerfMath.nanMin(values)
            let maxV = AKPerfMath.nanMax(values)
            if minV.isFinite && maxV.isFinite {
                smo2Min = minV
                smo2Max = maxV
            }
        }
        self.hrMaxUsed = hrMax
        self.distribution = AKPerfTrainingDistributionCalculator.calculateTrainingDistribution(
            frame: distFrame,
            cp: settings.cp,
            hrMax: hrMax,
            hrRest: hrRest,
            smo2Min: smo2Min,
            smo2Max: smo2Max
        )
    }

    private func slices(from zones: [AKPerfZoneCount]) -> [AKPerfPieSlice] {
        return zones.map { zone in
            let hex = AKPerfTrainingDistributionCalculator.zoneColors[zone.name] ?? "#CCCCCC"
            return AKPerfPieSlice(
                label: zone.name,
                value: Double(zone.seconds),
                color: Color(akHex: hex)
            )
        }
    }

    private func zoneTable(_ zones: [AKPerfZoneCount], totalSeconds: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Strefa").frame(width: 130, alignment: .leading)
                Text("Czas").frame(width: 70, alignment: .leading)
                Text("Procent").frame(width: 70, alignment: .leading)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(AKPerfTheme.mutedText)
            ForEach(zones.indices, id: \.self) { idx in
                let zone = zones[idx]
                let minutes = zone.seconds / 60
                let rem = zone.seconds % 60
                let timeStr = minutes > 0
                    ? "\(minutes):\(AKPerfMath.formatIntWidth(rem, 2))"
                    : "\(rem)s"
                let pct = totalSeconds > 0
                    ? Double(zone.seconds) / Double(totalSeconds) * 100.0 : 0.0
                HStack {
                    Text(zone.name).frame(width: 130, alignment: .leading)
                    Text(timeStr).frame(width: 70, alignment: .leading)
                    Text("\(AKPerfMath.formatFixed(pct, 1))%").frame(width: 70, alignment: .leading)
                }
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.text)
            }
        }
    }

    var body: some View {
        AKPerfPage {
            if frame.count == 0 {
                AKPerfCallout(kind: .error, text: "Brak danych. Najpierw wgraj plik w sidebar.")
            } else {
                AKPerfHeader(text: "📊 Rozkład Treningowy (Time-in-Zone Analysis)")
                AKPerfMarkdownText(text: AKPerfCopy.trainingDistributionDescription)

                powerSection
                hrSection
                smo2Section
                summarySection

                AKPerfExpander(title: "📖 Teoria i Fizjologia Rozkładu Treningowego") {
                    AKPerfMarkdownText(text: AKPerfCopy.trainingDistributionTheory)
                }
            }
        }
    }

    @ViewBuilder
    private var powerSection: some View {
        if !distribution.power.zones.isEmpty, let total = distribution.power.totalSeconds, total > 0 {
            AKPerfSectionTitle(text: "💓 Rozkład Stref Mocy")
            AKPerfPieChart(
                title: "Czas w Strefach Mocy (\(total / 60) min łącznie)",
                slices: slices(from: distribution.power.zones),
                centerText: "Moc",
                height: 260
            )
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    AKPerfMarkdownText(text: "**Czas w poszczególnych strefach:**")
                    zoneTable(distribution.power.zones, totalSeconds: total)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    AKPerfMarkdownText(text: "**Rozkład intensywności:**")
                    if let intensity = distribution.summary.intensityDistribution {
                        AKPerfVerticalBarChart(
                            title: "Procent czasu w poszczególnych zakresach intensywności",
                            labels: ["Łatwa (Z1-Z2)", "Umiarkowana (Z3-Z4)", "Trudna (Z5-Z6)"],
                            values: [intensity.easyPercent, intensity.moderatePercent, intensity.hardPercent],
                            colors: [Color(akHex: "#E8F4FD"), Color(akHex: "#90CAF9"), Color(akHex: "#42A5F5")],
                            yLabel: "Procent czasu [%]",
                            yRange: 0...100,
                            height: 300
                        )
                        AKPerfMarkdownText(text: """
                        - **Łatwa intensywność (Z1-Z2)**: \(AKPerfMath.formatFixed(intensity.easyPercent, 1))%
                        - **Umiarkowana intensywność (Z3-Z4)**: \(AKPerfMath.formatFixed(intensity.moderatePercent, 1))%
                        - **Trudna intensywność (Z5-Z6)**: \(AKPerfMath.formatFixed(intensity.hardPercent, 1))%
                        """)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var hrSection: some View {
        if !distribution.heartRate.zones.isEmpty, hrMaxUsed != nil {
            let total = distribution.heartRate.totalSeconds ?? 0
            if total > 0 {
                AKPerfSectionTitle(text: "❤️ Rozkład Stref Tętna")
                AKPerfPieChart(
                    title: "Czas w Strefach Tętna (\(total / 60) min łącznie)",
                    slices: slices(from: distribution.heartRate.zones),
                    centerText: "HR",
                    height: 260
                )
            }
        }
    }

    @ViewBuilder
    private var smo2Section: some View {
        if !distribution.smO2.zones.isEmpty, frame.has("smo2") {
            let total = distribution.smO2.totalSeconds ?? 0
            if total > 0 {
                AKPerfSectionTitle(text: "🫁 Rozkład Stref SmO2")
                AKPerfPieChart(
                    title: "Czas w Strefach SmO2 (\(total / 60) min łącznie)",
                    slices: slices(from: distribution.smO2.zones),
                    centerText: "SmO2",
                    height: 260
                )
            }
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        let summary = distribution.summary
        AKPerfSectionTitle(text: "📈 Podsumowanie i Rekomendacje")
        HStack(alignment: .top, spacing: 10) {
            AKPerfMetricCard(
                label: "Czas treningu",
                value: "\(AKPerfMath.formatFixed(summary.totalWorkoutTimeMin, 1)) min"
            )
            AKPerfMetricCard(
                label: "Score równowagi stref",
                value: "\(AKPerfMath.formatFixed(summary.zoneBalanceScore, 0))/100",
                help: "100 = idealnie równomierny rozkład, 0 = ekstremalnie nierównomierny"
            )
            if let primary = summary.primaryZones["power"] {
                AKPerfMetricCard(
                    label: "Dominująca strefa mocy",
                    value: primary.zone,
                    delta: "\(AKPerfMath.formatFixed(primary.percentage, 1))% czasu",
                    deltaColor: .normal
                )
            }
        }
        if !summary.recommendations.isEmpty {
            AKPerfMarkdownText(text: "**💡 Rekomendacje treningowe:**")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(summary.recommendations.indices, id: \.self) { idx in
                    AKPerfMarkdownText(text: "- \(summary.recommendations[idx])")
                }
            }
        }
    }
}
