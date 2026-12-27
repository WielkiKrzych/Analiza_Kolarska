import Foundation
import SwiftUI

struct AKPerfPowerTabView: View {
    let settings: Settings
    private let data: AKPerfSessionData
    private let pdc: AKPerfPDC
    private let zoneRows: [AKPerfBarRow]
    private let durability: AKPerfDurabilityResult

    init(ride: Ride, settings: Settings) {
        self.settings = settings
        let session = AKPerfSessionData(ride: ride, settings: settings)
        self.data = session
        let pdc = AKPerfPowerAnalytics.powerDurationCurve(frame: session.plot)
        self.pdc = pdc
        self.durability = AKPerfDurability.calculateDurabilityIndex(frame: session.plot, minDurationMin: 20, method: "half")

        if session.plot.has("watts"), settings.cp > 0 {
            let cp = settings.cp
            let labels = [
                "Z1: Regeneracja", "Z2: Wytrzymałość", "Z3: Tempo",
                "Z4: Próg", "Z5: VO2Max", "Z6: Beztlenowa",
            ]
            let colors = ["#A0A0A0", "#32CD32", "#FFD700", "#FF8C00", "#FF4500", "#8B0000"]
            let bins = [0.0, 0.55 * cp, 0.75 * cp, 0.90 * cp, 1.05 * cp, 1.20 * cp, 10000.0]
            let watts = session.plot.values("watts")
            let total = session.plot.count
            var rows: [AKPerfBarRow] = []
            for idx in 0..<labels.count {
                var count = 0
                for w in watts where w.isFinite && w >= bins[idx] && w < bins[idx + 1] {
                    count += 1
                }
                let pct = total > 0 ? Double(count) / Double(total) * 100.0 : 0.0
                let rounded = AKPerfMath.pyRound(pct, 1)
                rows.append(AKPerfBarRow(
                    label: labels[idx],
                    value: rounded,
                    color: Color(akHex: colors[idx]),
                    text: "\(AKPerfMath.formatFixed(rounded, 1))%"
                ))
            }
            self.zoneRows = rows
        } else {
            self.zoneRows = []
        }
    }

    private func mmpCard(title: String, duration: Int, unit: String) -> AKPerfMetricCard {
        let mmp = pdc[duration]
        if let value = mmp, value != 0 {
            let weight = settings.weight
            let delta = weight > 0
                ? "\(AKPerfMath.formatFixed(value / weight, 1)) W/kg" : nil
            let tte = AKPerfPowerAnalytics.estimateTTE(
                targetPower: value, cp: settings.cp, wPrime: settings.wPrime
            )
            return AKPerfMetricCard(
                label: title,
                value: "\(AKPerfMath.formatFixed(value, 0)) W",
                delta: delta,
                deltaColor: .off,
                caption: "TTE: \(AKPerfMath.formatTTEShort(tte))"
            )
        }
        return AKPerfMetricCard(label: title, value: "—")
    }

    private func powerSeries() -> [AKPerfChartSeries] {
        let x = data.resampled.values("time_min")
        let watts = data.resampled.values("watts_smooth")
        let balance = data.resampled.values("w_prime_balance")
        var series: [AKPerfChartSeries] = []
        var powerPoints: [AKPerfChartPoint] = []
        for i in 0..<x.count where i < watts.count {
            powerPoints.append(AKPerfChartPoint(
                x: x[i], y: watts[i],
                label: "\(AKPerfMath.formatFixed(watts[i], 0)) W"
            ))
        }
        if !powerPoints.isEmpty {
            series.append(AKPerfChartSeries(
                name: "Moc", color: AKPerfTheme.power, points: powerPoints,
                width: 1, fill: true, fillColor: AKPerfTheme.power.opacity(0.25)
            ))
        }
        var balancePoints: [AKPerfChartPoint] = []
        for i in 0..<x.count where i < balance.count {
            balancePoints.append(AKPerfChartPoint(
                x: x[i], y: balance[i],
                label: "\(AKPerfMath.formatFixed(balance[i], 0)) J"
            ))
        }
        if !balancePoints.isEmpty {
            series.append(AKPerfChartSeries(
                name: "W' Bal", color: AKPerfTheme.hr, points: balancePoints,
                width: 2, axis: 1
            ))
        }
        return series
    }

    var body: some View {
        AKPerfPage {
            AKPerfSectionTitle(text: "Wykres Mocy i W'")
            AKPerfLineChart(
                series: powerSeries(),
                title: "Zarządzanie Energią (Moc vs W')",
                xLabel: "Czas [min]",
                yLabel: "Moc [W]",
                y2Label: "W' Balance [J]",
                height: 450
            )
            AKPerfCallout(kind: .info, text: AKPerfCopy.powerWPrimeInfo)

            AKPerfSectionTitle(text: "Czas w Strefach Mocy (Time in Zones)")
            if data.plot.has("watts"), settings.cp > 0 {
                AKPerfHorizontalBarChart(
                    title: nil,
                    rows: zoneRows,
                    height: CGFloat(zoneRows.count) * 34 + 44
                )
                AKPerfCallout(kind: .info, text: AKPerfCopy.powerZonesInfo)
                Text("### 📚 Kompendium Fizjologii Stref (Deep Dive)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AKPerfTheme.text)
                AKPerfExpander(title: "🟩 Z1/Z2: Fundament Tlenowy (< 75% CP)", initiallyExpanded: true) {
                    AKPerfMarkdownText(text: AKPerfCopy.powerZoneFundament)
                }
                AKPerfExpander(title: "🟨 Z3: Tempo / Sweet Spot (76-90% CP)") {
                    AKPerfMarkdownText(text: AKPerfCopy.powerZoneTempo)
                }
                AKPerfExpander(title: "🟧 Z4: Próg Mleczanowy (91-105% CP)") {
                    AKPerfMarkdownText(text: AKPerfCopy.powerZoneThreshold)
                }
                AKPerfExpander(title: "🟥 Z5/Z6: VO2Max i Beztlenowa (> 106% CP)") {
                    AKPerfMarkdownText(text: AKPerfCopy.powerZoneVO2)
                }
            }

            AKPerfSectionTitle(text: "📈 Kluczowe Metryki & Time to Exhaustion")
            HStack(alignment: .top, spacing: 10) {
                mmpCard(title: "⚡ MMP 5s", duration: 5, unit: "W")
                mmpCard(title: "🔥 MMP 1min", duration: 60, unit: "W")
                mmpCard(title: "💪 MMP 5min", duration: 300, unit: "W")
                mmpCard(title: "🏔️ MMP 20min", duration: 1200, unit: "W")
            }
            AKPerfDivider()

            AKPerfSectionTitle(text: "🛡️ Durability Index")
            if durability.isAvailable {
                let di = durability.index
                HStack(alignment: .top, spacing: 10) {
                    AKPerfMetricCard(
                        label: "Durability Index",
                        value: "\(AKPerfMath.formatFixed(di, 1))%",
                        delta: di < 100
                            ? "\(AKPerfMath.formatFixed(di - 100.0, 1))%"
                            : "+0%",
                        deltaColor: di >= 90 ? .normal : .inverse,
                        help: "Stosunek średniej mocy w 2. połowie do 1. połowy treningu"
                    )
                    AKPerfMetricCard(
                        label: "Śr. Moc (1. połowa)",
                        value: "\(AKPerfMath.formatFixed(durability.earlyAvg, 0)) W"
                    )
                    AKPerfMetricCard(
                        label: "Śr. Moc (2. połowa)",
                        value: "\(AKPerfMath.formatFixed(durability.lateAvg, 0)) W"
                    )
                }
                AKPerfCallout(
                    kind: .info,
                    text: "**Interpretacja:** \(AKPerfDurability.interpretation(di))"
                )
            } else {
                AKPerfCallout(kind: .info, text: "Potrzeba minimum 20 minut treningu do obliczenia Durability Index.")
            }
            AKPerfDivider()

            AKPerfSectionTitle(text: "🏆 Stamina Score")
            staminaSection
        }
    }

    private struct StaminaModel {
        let vo2: Double
        let stamina: Double
        let staminaInterp: String
        let vlamax: Double?
        let vlamaxInterp: String
    }

    private func staminaModel() -> StaminaModel? {
        guard let m5 = pdc[300], let m20 = pdc[1200], m5 != 0, m20 != 0,
              settings.weight > 0, settings.cp > 0 else { return nil }
        let fri = AKPerfPowerAnalytics.fatigueResistanceIndex(mmp5min: m5, mmp20min: m20)
        var vo2 = data.metrics.vo2MaxEst
        if vo2 <= 0 {
            vo2 = 16.61 + 8.87 * (m5 / settings.weight)
        }
        let stamina = AKPerfStamina.calculateStaminaScore(
            vo2max: vo2, fri: fri, wPrime: settings.wPrime,
            cp: settings.cp, weight: settings.weight
        )
        let staminaInterp = AKPerfStamina.staminaInterpretation(stamina)
        let vlamax = AKPerfStamina.estimateVlamaxFromPDC(pdc: pdc, weight: settings.weight)
        let vlamaxInterp: String
        if let vl = vlamax, vl != 0 {
            vlamaxInterp = AKPerfStamina.vlamaxInterpretation(vl)
        } else {
            vlamaxInterp = "Niewystarczające dane"
        }
        return StaminaModel(
            vo2: vo2, stamina: stamina, staminaInterp: staminaInterp,
            vlamax: vlamax, vlamaxInterp: vlamaxInterp
        )
    }

    @ViewBuilder
    private var staminaSection: some View {
        if let model = staminaModel() {
            HStack(alignment: .top, spacing: 10) {
                AKPerfMetricCard(
                    label: "Stamina Score",
                    value: "\(AKPerfMath.formatFixed(model.stamina, 0))/100",
                    help: "Composite metric: VO2max + FRI + CP/kg",
                    caption: model.staminaInterp
                )
                AKPerfMetricCard(
                    label: "Est. VO2max",
                    value: "\(AKPerfMath.formatFixed(model.vo2, 1)) ml/kg/min",
                    help: "Szacowane z 5-minutowej mocy max"
                )
                if let vl = model.vlamax, vl != 0 {
                    AKPerfMetricCard(
                        label: "Est. VLamax",
                        value: "\(AKPerfMath.formatFixed(vl, 2)) mmol/L/s",
                        help: "Szacowane z kształtu krzywej mocy",
                        caption: model.vlamaxInterp
                    )
                } else {
                    AKPerfMetricCard(label: "Est. VLamax", value: "—")
                }
            }
            AKPerfExpander(title: "📚 Jak interpretować te metryki?") {
                AKPerfMarkdownText(text: AKPerfCopy.powerStaminaGuide)
            }
        } else {
            AKPerfCallout(
                kind: .info,
                text: "Potrzeba danych CP, wagi i minimum 20 minut treningu do obliczenia Stamina Score."
            )
        }
    }
}
