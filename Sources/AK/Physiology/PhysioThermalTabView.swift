import SwiftUI
import Charts
import Foundation


// MARK: - PhysioThermalTabView view state
final class PhysioThermalTabViewState: ObservableObject {
    @Published var cpInput: Double = 280.0
    @Published var ftpInput: Double = 275.0
    @Published var wPrimeInput: Double = 20.0
    @Published var hrThreshold: Double = 165.0
    @Published var decayPct: Double = -3.0
    @Published var hrIncrease: Double = 3.0
    @Published var targetTemp: Double = 39.0
}

struct PhysioThermalTabView: View {
    // Local widget defaults from modules/ui/thermal.py.
    static let defaultCP = 280.0
    static let defaultFTP = 275.0
    static let defaultWPrimeKJ = 20.0
    static let defaultHRThreshold = 165.0
    static let defaultHRIncreasePerC = 3.0
    static let defaultTargetTemp = 39.0

    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame
    @StateObject private var state: PhysioThermalTabViewState

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        let processed = PhysioFrame.processed(ride: ride).standardized()
        self.frame = processed
        let decay = PhysioThermal.calculateThermalDecay(processed)
        let initialDecay = decay.isSignificant ? decay.decayPctPerC : -3.0
        let initial = PhysioThermalTabViewState()
        initial.cpInput = Self.defaultCP
        initial.ftpInput = Self.defaultFTP
        initial.wPrimeInput = Self.defaultWPrimeKJ
        initial.hrThreshold = Self.defaultHRThreshold
        initial.decayPct = initialDecay
        initial.hrIncrease = Self.defaultHRIncreasePerC
        initial.targetTemp = Self.defaultTargetTemp
        _state = StateObject(wrappedValue: initial)
    }

    var body: some View {
        return PhysioScreen(title: "Wydajność Chłodzenia i Koszt Termiczny") {
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else {
                content(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func content(frame: PhysioFrame) -> some View {
        let decayRes = PhysioThermal.calculateThermalDecay(frame)
        if decayRes.rSquared > 0 {
            let status: String = decayRes.decayPctPerC < -6 ? "🔴 Wysoki"
                : (decayRes.decayPctPerC < -3 ? "🟡 Średni" : "🟢 Niski")
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Koszt Termiczny", value: String(format: "%.2f%% / 1°C", decayRes.decayPctPerC), detail: "O ile procent spada wydajność (W/HR) na każdy 1°C wzrostu temperatury głębokiej."),
                PhysioMetricCard(label: "Pewność Statystyczna (R²)", value: String(format: "%.2f", decayRes.rSquared), detail: ">0.5 oznacza wysoką wiarygodność."),
                PhysioMetricCard(label: "Status Adaptacji", value: status)
            ])
        } else {
            PhysioInfoText(text: "💡 " + decayRes.message)
        }
        thermalChart(frame: frame)
        PhysioTheoryBox(
            title: "🌡️ Teoria: Koszt Termiczny Wydajności (WKO5/INSCYD)",
            text: "WKO5/INSCYD: temperatura to „podatek metaboliczny” za każdy wat mocy.\n\n1. Mechanizm VLaMax: wysoka temperatura podnosi katecholaminy, stymuluje glikolizę – VLaMax rośnie, spalasz więcej glikogenu.\n2. Cardiac Drift: krew trafia do skóry (chłodzenie) zamiast do mięśni; EF (W/HR) spada. Spadek >5% jest znaczący.\n3. Strefy: 37.5–38.4°C strefa wydajności; >38.5°C strefa krytyczna – nagły spadek rekrutacji jednostek motorycznych.\n\nStrategia: pre-cooling, per-cooling (nadgarstki, kark), nawodnienie z elektrolitami."
        )
        driftSection(frame: frame)
        predictionSection(frame: frame, decayRes: decayRes)
        thermoregulationSection(frame: frame)
    }

    @ViewBuilder
    private func thermalChart(frame: PhysioFrame) -> some View {
        let timeMin = physioTimeMinutes(frame: frame)
        if let core = frame.columns["core_temperature_smooth"] {
            PhysioLineChart(
                title: "Termoregulacja: Temperatura Głęboka vs Indeks Zmęczenia (HSI)",
                xLabel: "Czas [min]",
                yLabel: "Core Temp [°C]",
                series: [PhysioChartSeries(name: "Core Temp", color: .orange, points: physioLinePoints(x: timeMin, y: core))],
                hLines: [PhysioRefLine(value: 38.5, color: .red), PhysioRefLine(value: 37.5, color: .green)],
                height: 250
            )
        }
        if let hsi = frame.columns["hsi"] {
            let pts = zip(timeMin, hsi).compactMap { pair -> PhysioChartPoint? in
                if pair.0.isFinite && pair.1.isFinite { return PhysioChartPoint(x: pair.0, y: pair.1) }
                return nil
            }
            PhysioLineChart(
                title: "Heat Strain Index (HSI 0–10)",
                xLabel: "Czas [min]",
                yLabel: "HSI [0-10]",
                series: [PhysioChartSeries(name: "HSI", color: .red, points: pts)],
                height: 170
            )
        }
    }

    @ViewBuilder
    private func driftSection(frame: PhysioFrame) -> some View {
        PhysioSectionTitle(text: "Cardiac Drift vs Temperatura")
        let tempCol = ["core_temperature_smooth", "core_temperature", "core_temp", "core temp"].first { frame.col($0) != nil }
        let hrCol = ["heartrate", "heartrate_smooth", "heart_rate", "hr", "heart rate", "bpm", "pulse"].first { frame.col($0) != nil }
        let pwrCol = ["watts", "watts_smooth", "power", "pwr", "moc"].first { frame.col($0) != nil }
        if let tc = tempCol, let hc = hrCol, let pc = pwrCol {
            let temp = frame.colOrEmpty(tc)
            let hr = frame.colOrEmpty(hc)
            let pwr = frame.colOrEmpty(pc)
            let scatterData = physioDriftScatterData(temp: temp, hr: hr, power: pwr)
            let xs = scatterData.xs
            let ys = scatterData.ys
            if xs.isEmpty {
                PhysioWarningText(text: "Zbyt mało danych do analizy dryfu.", color: .orange)
            } else {
                PhysioScatterChart(
                    title: "Spadek Efektywności (W/HR) vs Temperatura",
                    xLabel: "Core Temperature [°C]",
                    yLabel: "Efficiency Factor [W/bpm]",
                    points: physioScatterPoints(x: xs, y: ys, maxPoints: 1500),
                    pointColor: .blue
                )
                PhysioInfoText(text: "ℹ️ Interpretacja WKO5: wykres pokazuje, ile watów generujesz z jednego uderzenia serca wraz ze wzrostem temperatury. Jeśli linia opada stromo, Twój koszt termiczny jest wysoki.")
            }
        } else {
            PhysioWarningText(text: "Brak danych (Moc, HR lub Core Temp) do pełnej analizy.", color: .red)
        }
    }

    @ViewBuilder
    private func predictionSection(frame: PhysioFrame, decayRes: PhysioThermalDecayResult) -> some View {
        Divider()
        PhysioSectionTitle(text: "🌡️ Predykcja Strat Mocy w Cieple")
        Text("Model predykcji strat wydajnościowych na podstawie dEF/dT, dHR/dT i HSI (szacunek modelowy, nie odczyt sensora CORE).")
            .font(.callout).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                PhysioNumberInput(label: "CP [W]", value: Binding(get: { state.cpInput }, set: { state.cpInput = $0 }))
                PhysioNumberInput(label: "FTP [W]", value: Binding(get: { state.ftpInput }, set: { state.ftpInput = $0 }))
                PhysioNumberInput(label: "W' [kJ]", value: Binding(get: { state.wPrimeInput }, set: { state.wPrimeInput = $0 }))
                PhysioNumberInput(label: "HR @ próg [bpm]", value: Binding(get: { state.hrThreshold }, set: { state.hrThreshold = $0 }))
            }
            HStack(spacing: 12) {
                PhysioNumberInput(label: "Spadek wydajności [%/°C]", value: Binding(get: { state.decayPct }, set: { state.decayPct = $0 }), width: 110)
                PhysioNumberInput(label: "Wzrost HR [bpm/°C]", value: Binding(get: { state.hrIncrease }, set: { state.hrIncrease = $0 }), width: 110)
                PhysioNumberInput(label: "Temperatura rdzenia [°C]", value: Binding(get: { state.targetTemp }, set: { state.targetTemp = $0 }), width: 110)
            }
            Button("↩️ Wstaw CP/FTP/W' z ustawień") {
                state.cpInput = settings.cp > 0 ? settings.cp : Self.defaultCP
                state.ftpInput = settings.ftp > 0 ? settings.ftp : Self.defaultFTP
                state.wPrimeInput = (settings.wPrime > 0 ? settings.wPrime : Self.defaultWPrimeKJ * 1000.0) / 1000.0
            }
        }
        let prediction = PhysioThermal.predictThermalPerformance(
            cp: state.cpInput, ftp: state.ftpInput, wPrime: state.wPrimeInput,
            baselineHR: state.hrThreshold, targetTemp: state.targetTemp,
            decayPctPerC: state.decayPct, hrIncreasePerC: state.hrIncrease
        )
        PhysioSectionTitle(text: "📉 Prognoza Degradacji Wydajności")
        PhysioMetricRow(cards: [
            PhysioMetricCard(label: "Critical Power", value: String(format: "%.0f W", prediction.cpDegraded), detail: String(format: "↓ %.1f%% (baseline: %.0f W)", prediction.cpLossPct, prediction.cpBaseline)),
            PhysioMetricCard(label: "FTP", value: String(format: "%.0f W", prediction.ftpDegraded), detail: String(format: "↓ %.1f%% (baseline: %.0f W)", prediction.ftpLossPct, prediction.ftpBaseline)),
            PhysioMetricCard(label: "W' (Anaerobic)", value: String(format: "%.1f kJ", prediction.wPrimeDegraded), detail: String(format: "↓ %.1f%% (baseline: %.1f kJ)", prediction.wPrimeLossPct, prediction.wPrimeBaseline)),
            PhysioMetricCard(label: "Koszt HR (przy tej samej mocy)", value: String(format: "+%.0f bpm", prediction.hrCostIncrease), detail: String(format: "%.0f → %.0f bpm", prediction.hrBaseline, prediction.hrAtThreshold)),
            PhysioMetricCard(label: "Skrócenie TTE @ FTP", value: String(format: "-%.0f%%", prediction.tteReductionPct), detail: String(format: "%.0f → %.0f min", prediction.tteBaselineMin, prediction.tteDegradedMin)),
            PhysioMetricCard(label: "Szacowane obciążenie cieplne (model, nie CORE)", value: String(format: "%.1f / 10", prediction.hsiEstimated), detail: String(format: "Ryzyko: %@", prediction.riskLabel))
        ])
        PhysioSectionTitle(text: "📊 Krzywa Degradacji CP vs Temperatura")
        let temps = physioThermalTempGrid()
        let cpVals = temps.map { PhysioThermal.predictThermalPerformance(cp: state.cpInput, ftp: state.ftpInput, wPrime: state.wPrimeInput, baselineHR: state.hrThreshold, targetTemp: $0, decayPctPerC: state.decayPct, hrIncreasePerC: state.hrIncrease).cpDegraded }
        let ftpVals = temps.map { PhysioThermal.predictThermalPerformance(cp: state.cpInput, ftp: state.ftpInput, wPrime: state.wPrimeInput, baselineHR: state.hrThreshold, targetTemp: $0, decayPctPerC: state.decayPct, hrIncreasePerC: state.hrIncrease).ftpDegraded }
        PhysioLineChart(
            title: "Degradacja Mocy Krytycznej i FTP w Funkcji Temperatury",
            xLabel: "Temperatura Rdzenia [°C]",
            yLabel: "Moc [W]",
            series: [
                PhysioChartSeries(name: "CP [W]", color: .blue, points: physioLinePoints(x: temps, y: cpVals)),
                PhysioChartSeries(name: "FTP [W]", color: .orange, points: physioLinePoints(x: temps, y: ftpVals))
            ],
            vLines: [state.targetTemp],
            height: 230
        )
        conclusions(prediction: prediction, targetTemp: state.targetTemp, decayRes: decayRes, decayPct: state.decayPct, hrIncrease: state.hrIncrease)
    }

    @ViewBuilder
    private func conclusions(prediction: PhysioThermalPrediction, targetTemp: Double, decayRes: PhysioThermalDecayResult, decayPct: Double, hrIncrease: Double) -> some View {
        if prediction.tempDelta > 1.5 {
            PhysioWarningText(
                text: String(
                    format: "🔴 Wysoki koszt termiczny przy %.1f°C:\n• CP spada o %.0f%% (z %.0f do %.0f W)\n• HR rośnie o +%.0f bpm przy tej samej mocy\n• Czas do wyczerpania skraca się o %.0f%%\nRekomendacja: Pre-cooling, aktywne chłodzenie, redukcja tempa o %.0f%%",
                    state.targetTemp, prediction.cpLossPct, prediction.cpBaseline, prediction.cpDegraded,
                    prediction.hrCostIncrease, prediction.tteReductionPct, prediction.cpLossPct
                ),
                color: .red
            )
        } else if prediction.tempDelta > 0.5 {
            PhysioWarningText(
                text: String(
                    format: "⚠️ Umiarkowany koszt termiczny przy %.1f°C:\n• Spadek mocy: %.1f%%\n• Wzrost HR: +%.0f bpm\nRekomendacja: Nawadnianie, chłodzenie nadgarstków, monitorowanie HSI",
                    state.targetTemp, prediction.cpLossPct, prediction.hrCostIncrease
                ),
                color: .orange
            )
        } else {
            PhysioWarningText(
                text: String(format: "✅ Niski koszt termiczny przy %.1f°C — wydajność zbliżona do optymalnej.", state.targetTemp),
                color: .green
            )
        }
        PhysioTheoryBox(
            title: "📖 Model i Metodologia",
            text: String(
                format: "CP_degraded = CP × (1 + dEF/dT × ΔT), gdzie dEF/dT = %.1f%%/°C (wykryty: %.2f), ΔT = %.1f°C.\nW'_degraded = W' × (1 + dEF/dT × 1.5 × ΔT) – W' degraduje szybciej, bo ciepło zwiększa koszt glikolityczny.\nHR_at_threshold = HR_baseline + %.1f × ΔT.\nTTE_reduction = 5%% × ΔT.\nŹródła: WKO5 Thermal Decay Model, INSCYD VLaMax × Temperature, Périard et al. (2015).",
                state.decayPct, decayRes.decayPctPerC, prediction.tempDelta, state.hrIncrease
            )
        )
    }

    @ViewBuilder
    private func thermoregulationSection(frame: PhysioFrame) -> some View {
        if let core = frame.columns["core_temperature_smooth"] ?? frame.columns["core_temperature"], let time = frame.col("time"), core.count >= 30 {
            PhysioSectionTitle(text: "Tolerancja cieplna (analiza termoregulacji)")
            let hsi = PhysioHeatStrain.validatedHSISeries(frame: frame)
            let pwr = frame.colOrEmpty("watts")
            let hr = frame.colOrEmpty("hr")
            let drift = PhysioCardiacDrift.analyzeCardiacDrift(power: pwr, hr: hr, timeSeconds: time, coreTemp: core, smo2: frame.col("smo2"), hsi: hsi)
            let profile = PhysioThermoregulation.analyzeThermoregulation(
                coreTemp: core, timeSeconds: time, hr: hr, power: pwr, hsi: hsi,
                cardiacDriftPct: drift.hrDriftPct, efDropPct: drift.deltaEfPct
            )
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "Maks. temp. rdzenia", value: String(format: "%.2f °C", profile.maxCoreTemp)),
                PhysioMetricCard(label: "Δ Core Temp", value: String(format: "%.2f °C", profile.deltaCoreTemp)),
                PhysioMetricCard(label: "Tempo narastania", value: String(format: "%.2f °C/10min", profile.deltaPer10min)),
                PhysioMetricCard(label: "Tolerancja cieplna", value: profile.heatTolerance, detail: profile.timeTo38_5 != nil ? String(format: "38.5°C po %.1f min", profile.timeTo38_5!) : nil)
            ])
            if !profile.mechanismDescription.isEmpty {
                Text(profile.mechanismDescription).font(.callout)
            }
            if !profile.hrEfConnection.isEmpty {
                Text(profile.hrEfConnection).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(profile.recommendations.enumerated()), id: \.offset) { pair in
                Text("• " + profile.recommendations[pair.offset]).font(.caption)
            }
        }
    }
}
