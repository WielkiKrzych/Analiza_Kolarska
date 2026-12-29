import SwiftUI
import Charts
import Foundation


// MARK: - PhysioNutritionTabView view state
final class PhysioNutritionTabViewState: ObservableObject {
    @Published var carbIntake: Double = 60
    @Published var initialGlycogen: Double = 450
    @Published var efficiencyInput: Double = 22.0
}

struct PhysioNutritionTabView: View {
    @StateObject private var state = PhysioNutritionTabViewState()
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "⚡ Kalkulator Spalania Glikogenu (The Bonk Prediction)") {
            HStack(spacing: 12) {
                PhysioNumberInput(label: "Spożycie Węglowodanów [g/h]", value: Binding(get: { state.carbIntake }, set: { state.carbIntake = $0 }), width: 90)
                PhysioNumberInput(label: "Początkowy Zapas Glikogenu [g]", value: Binding(get: { state.initialGlycogen }, set: { state.initialGlycogen = $0 }), width: 90)
                PhysioNumberInput(label: "Sprawność Mechaniczna [%]", value: Binding(get: { state.efficiencyInput }, set: { state.efficiencyInput = $0 }), width: 90)
            }
            menuBox
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else if frame.col("watts") == nil {
                PhysioWarningText(text: "Brak danych mocy (Watts) do obliczenia wydatku energetycznego.", color: .orange)
            } else {
                simulationContent(frame: frame)
            }
            theoryBox
        }
    }

    @ViewBuilder
    private func simulationContent(frame: PhysioFrame) -> some View {
        let cp = settings.cp > 0 ? settings.cp : 280.0
        let sim = PhysioNutrition.simulateNutrition(frame, cp: cp, carbIntakeGPH: state.carbIntake, initialGlycogen: state.initialGlycogen)
        if sim.timeMin.isEmpty {
            PhysioWarningText(text: "Brak danych mocy (Watts) do obliczenia wydatku energetycznego.", color: .orange)
        } else {
            let minBalance = sim.glycogenBalance.min() ?? 0
            let lineColor: Color = minBalance > 0 ? .green : .red
            PhysioLineChart(
                title: String(format: "Symulacja Baku Paliwa (Start: %.0fg, Intake: %.0fg/h)", state.initialGlycogen, state.carbIntake),
                xLabel: "Czas [min]",
                yLabel: "Glikogen [g]",
                series: [PhysioChartSeries(name: "Zapas Glikogenu", color: lineColor, points: physioLinePoints(x: sim.timeMin, y: sim.glycogenBalance))],
                hLines: [PhysioRefLine(value: 0, color: .red)],
                height: 230
            )
            PhysioSectionTitle(text: "🔥 Tempo Spalania (Burn Rate)")
            PhysioLineChart(
                title: "Zapotrzebowanie na Węglowodany",
                xLabel: "Czas [min]",
                yLabel: "Burn Rate [g/h]",
                series: [PhysioChartSeries(name: "Spalanie", color: .orange, points: physioLinePoints(x: sim.timeMin, y: sim.burnRateSmooth))],
                hLines: [PhysioRefLine(value: state.carbIntake, color: .green), PhysioRefLine(value: 90, color: .yellow)],
                height: 220
            )
            let totalBurn = sim.cumulativeBurn.last ?? 0
            let totalIntake = sim.cumulativeIntake.last ?? 0
            let finalBalance = sim.glycogenBalance.last ?? 0
            let avgBurnRate = PhysioMath.npMean(sim.burnRateGH)
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Spalone Węgle", value: String(format: "%.0f g", totalBurn), detail: "Suma węglowodanów zużytych na wysiłek"),
                PhysioMetricCard(label: "Spożyte Węgle", value: String(format: "%.0f g", totalIntake), detail: "Suma węglowodanów dostarczonych z jedzenia/napojów"),
                PhysioMetricCard(label: "Wynik Końcowy", value: String(format: "%.0f g", finalBalance), detail: String(format: "%+.0f g", finalBalance - state.initialGlycogen)),
                PhysioMetricCard(label: "Śr. Spalanie", value: String(format: "%.0f g/h", avgBurnRate), detail: "Średnie tempo spalania węgli podczas treningu")
            ])
            if finalBalance < 0 {
                if let bonkIdx = sim.glycogenBalance.firstIndex(where: { $0 < 0 }) {
                    let bonkTime = sim.timeMin[bonkIdx]
                    PhysioWarningText(text: String(format: "⚠️ UWAGA: Według symulacji, Twoje zapasy glikogenu wyczerpały się w okolicach %.0f minuty! To oznacza ryzyko 'odcięcia' (bonk).", bonkTime), color: .red)
                } else {
                    PhysioWarningText(text: "⚠️ UWAGA: Według symulacji zapasy glikogenu wyczerpały się w trakcie treningu.", color: .red)
                }
            } else {
                PhysioWarningText(text: String(format: "✅ OK: Zakończyłeś trening z zapasem %.0fg glikogenu. Strategia żywieniowa wystarczająca dla tej intensywności.", finalBalance), color: .green)
            }
            PhysioInfoText(text: String(format: "Model fizyczny XERT/INSCYD: praca mechaniczna (kJ) → energia całkowita (kcal) × udział węglowodanów (%FTP) / 4 kcal/g. Wprowadzona sprawność mechaniczna (%.1f%%) jest tylko informacyjna – w tym modelu konwersja kJ≈kcal już ją uwzględnia.", state.efficiencyInput))
        }
    }

    private var menuBox: some View {
        DisclosureGroup("🍬 Menu Kolarskie (Ile to węglowodanów?)") {
            Text("""
            Produkt | CHO [g] | Szybkość wchłaniania
            Żel energetyczny (1 szt.) | 25-30 | Bardzo szybka
            Baton energetyczny | 40-50 | Średnia
            Banan | 25-30 | Średnia
            Izotonik (500ml) | 30-40 | Szybka
            Żelki (100g) | ~75 | Szybka
            Rodzynki (50g) | 35 | Średnia
            Miód (1 łyżka) | 20 | Szybka
            Cola (330ml) | 35 | Szybka
            Daktyle (3 szt.) | 45 | Średnia
            Ryż kleisty (100g) | 80 | Średnia-wolna
            Syrop klonowy (50ml) | 50 | Szybka

            Pro Tip: Glukoza + Fruktoza (2:1) – jelita mają oddzielne transportery SGLT1 i GLUT5; łącząc oba cukry można wchłonąć 90-120 g/h. Trening jelita jest równie ważny jak trening nóg – nie testuj 90 g/h pierwszy raz na zawodach.
            """)
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(6)
    }

    private var theoryBox: some View {
        PhysioTheoryBox(
            title: "🔬 Fizjologia Spalania Węglowodanów (Model INSCYD)",
            text: "VO2max określa maksymalną zdolność tlenową; VLaMax określa zdolność glikolityczną (wysoki >0.6 – sprinterzy, niski <0.4 – climbers). Strefy spalania (FTP ~280W): Z1 <55% ~30% CHO; Z2 55-75% 30-60%; Z3 76-90% 60-80%; Z4 91-105% 80-95%; Z5+ >105% 95-100%. FatMax ok. 55-65% FTP. Limity jelitowe: glukoza ~60 g/h; glukoza+fruktoza 2:1 do 90-120 g/h. Strategie: Train Low, Train High, periodyzacja, Sleep Low."
        )
    }
}


// MARK: - PhysioFuelingTabView view state
final class PhysioFuelingTabViewState: ObservableObject {
    @Published var heat: Bool = false
    @Published var altitude: Bool = false
    @Published var durationHours: Double = 3.0
    @Published var targetPctPercent: Double = 70.0
    @Published var weight: Double = 75.0
}

struct PhysioFuelingTabView: View {
    // Local widget defaults from modules/ui/fueling_ui.py.
    static let defaultDurationHours = 3.0
    static let defaultIntensityPct = 70.0
    static let defaultWeightKg = 75.0

    let ride: Ride
    let settings: Settings
    @StateObject private var state: PhysioFuelingTabViewState

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        let initial = PhysioFuelingTabViewState()
        initial.durationHours = Self.defaultDurationHours
        initial.targetPctPercent = Self.defaultIntensityPct
        initial.weight = Self.defaultWeightKg
        _state = StateObject(wrappedValue: initial)
    }

    var body: some View {
        PhysioScreen(title: "🍕 Plan Odżywiania — Fueling Engine") {
            HStack(spacing: 12) {
                PhysioNumberInput(label: "Czas trwania [h]", value: Binding(get: { state.durationHours }, set: { state.durationHours = $0 }), width: 90)
                PhysioNumberInput(label: "Intensywność [%FTP]", value: Binding(get: { state.targetPctPercent }, set: { state.targetPctPercent = $0 }), width: 90)
                PhysioNumberInput(label: "Waga [kg]", value: Binding(get: { state.weight }, set: { state.weight = $0 }), width: 90)
            }
            HStack(spacing: 16) {
                Toggle("Warunki upalne (>30°C)", isOn: $state.heat)
                Toggle("Wysokość (>1500m)", isOn: $state.altitude)
                Button("↩️ Wstaw wagę z ustawień") {
                    state.weight = settings.weight > 0 ? settings.weight : Self.defaultWeightKg
                }
            }
            fuelingContent
            theoryBox
        }
    }

    @ViewBuilder
    private var fuelingContent: some View {
        let cp = settings.cp > 0 ? settings.cp : 280.0
        let targetPct = state.targetPctPercent / 100.0
        let targetPower = cp * targetPct
        let plan = PhysioFueling.calculateFuelingPlan(
            durationHours: state.durationHours, targetPowerW: targetPower,
            weightKg: state.weight, intensityPctFTP: targetPct, heat: state.heat, altitude: state.altitude
        )
        let burn = PhysioFueling.estimateCarbBurnRate(powerW: targetPower, weightKg: state.weight, intensityPctFTP: targetPct)
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Spalanie CHO", value: String(format: "%.0f g/h", burn)),
            PhysioMetricCard(label: "Polecane spożycie CHO", value: String(format: "%.0f g/h", plan.carbIntakeGH)),
            PhysioMetricCard(label: "Płyny", value: String(format: "%.0f ml/h", plan.fluidMlH)),
            PhysioMetricCard(label: "Sód", value: String(format: "%.0f mg/h", plan.sodiumMgH))
        ])
        let times = plan.planSteps.map { $0.timeMin }
        let glycogen = plan.planSteps.map { $0.glycogenBalance }
        PhysioLineChart(
            title: "Bilans Glikogenu",
            xLabel: "Czas [min]",
            yLabel: "Glikogen [g]",
            series: [PhysioChartSeries(name: "Glikogen", color: .green, points: physioLinePoints(x: times, y: glycogen))],
            hLines: [PhysioRefLine(value: 0, color: .red), PhysioRefLine(value: 100, color: .yellow)],
            height: 230
        )
        PhysioSectionTitle(text: "📋 Plan Godzinowy")
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Czas [min]").frame(width: 70, alignment: .leading)
                Text("Akcja").frame(width: 190, alignment: .leading)
                Text("CHO [g]").frame(width: 60, alignment: .trailing)
                Text("Płyny [ml]").frame(width: 70, alignment: .trailing)
                Text("Sód [mg]").frame(width: 70, alignment: .trailing)
                Text("Glikogen [g]").frame(width: 80, alignment: .trailing)
                Text("Uwagi").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption).bold()
            ForEach(Array(plan.planSteps.enumerated()), id: \.offset) { pair in
                let s = plan.planSteps[pair.offset]
                HStack(spacing: 8) {
                    Text(String(format: "%.0f", s.timeMin)).frame(width: 70, alignment: .leading)
                    Text(s.action).frame(width: 190, alignment: .leading)
                    Text(String(format: "%.0f", s.carbG)).frame(width: 60, alignment: .trailing)
                    Text(String(format: "%.0f", s.fluidMl)).frame(width: 70, alignment: .trailing)
                    Text(String(format: "%.0f", s.sodiumMg)).frame(width: 70, alignment: .trailing)
                    Text(String(format: "%.0f", s.glycogenBalance)).frame(width: 80, alignment: .trailing)
                    Text(s.notes).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption)
            }
        }
        let totalCarb = plan.planSteps.reduce(0) { $0 + $1.carbG }
        let totalFluid = plan.planSteps.reduce(0) { $0 + $1.fluidMl }
        let totalSodium = plan.planSteps.reduce(0) { $0 + $1.sodiumMg }
        PhysioSectionTitle(text: "📦 Podsumowanie")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Węglowodany łącznie", value: String(format: "%.0f g", totalCarb)),
            PhysioMetricCard(label: "Płyny łącznie", value: String(format: "%.0f ml", totalFluid)),
            PhysioMetricCard(label: "Sód łącznie", value: String(format: "%.0f mg", totalSodium))
        ])
        PhysioSectionTitle(text: "🔥 Spalanie CHO wg Strefy")
        let zonesPct = [0.50, 0.65, 0.82, 0.95, 1.10]
        let zoneNames = ["Z1", "Z2", "Z3", "Z4", "Z5"]
        let burnRates = zonesPct.map { PhysioFueling.estimateCarbBurnRate(powerW: cp * $0, weightKg: state.weight, intensityPctFTP: $0) }
        PhysioBarChart(
            title: "Spalanie CHO wg Strefy Intensywności",
            xLabel: "Strefa",
            yLabel: "Spalanie CHO [g/h]",
            items: zoneNames.enumerated().map { pair in
                PhysioBarItem(label: pair.element, value: burnRates[pair.offset], color: zoneColors(pair.offset))
            },
            hLines: [PhysioRefLine(value: 90, color: .yellow)],
            height: 220
        )
    }

    private func zoneColors(_ index: Int) -> Color {
        let colors: [Color] = [.blue, .green, .purple, .orange, .red]
        return colors[min(index, colors.count - 1)]
    }

    private var theoryBox: some View {
        PhysioTheoryBox(
            title: "📖 Teoria — Fueling Engine",
            text: "Plan Odżywiania oparty na modelu spalania węglowodanów wg intensywności (%FTP) i konwersji mocy → energia. Zasady: spożycie CHO 30-60 g/h (zwykłe), do 90 g/h (maltodekstryna+fruktoza 2:1); płyny 500-800 ml/h (chłodne), do 1000 ml/h (upał); sód 500-1200 mg/L potu; zapas glikogenu startowy ~400-500 g. Bibliografia: Jeukendrup AE (2014) Sports Med; Sawka MN et al. (2007) ACSM position stand."
        )
    }
}
