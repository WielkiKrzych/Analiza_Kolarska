import SwiftUI
import Charts
import Foundation

struct PhysioAerobicEfficiencyTabView: View {
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "📊 Efektywność Tlenowa — Power/HR Ratio") {
            if frame.col("watts") == nil {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else if frame.col("hr") == nil {
                PhysioInfoText(text: "ℹ️ Brak danych HR w tym pliku.")
            } else {
                content(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func content(frame: PhysioFrame) -> some View {
        let watts = frame.colOrEmpty("watts")
        let hr = frame.colOrEmpty("hr")
        let timeArr: [Double] = frame.col("time") ?? (0..<watts.count).map { Double($0) }
        let timeMin = timeArr.map { $0 / 60.0 }
        let cp = settings.cp > 0 ? settings.cp : 280.0
        let eff = PhysioAerobicEfficiency.calculateSessionEfficiency(power: watts, hr: hr, time: timeArr, cp: cp)
        if eff.overallEf <= 0 {
            PhysioWarningText(text: "Brak wystarczających danych do obliczenia EF.", color: .orange)
        } else {
            PhysioMetricRow(cards: [
                PhysioMetricCard(label: "EF Ogólny", value: String(format: "%.3f W/bpm", eff.overallEf)),
                PhysioMetricCard(label: "EF Start", value: String(format: "%.3f W/bpm", eff.efStart)),
                PhysioMetricCard(label: "EF Koniec", value: String(format: "%.3f W/bpm", eff.efEnd)),
                PhysioMetricCard(label: "ΔEF", value: String(format: "%+.1f %%", eff.efDeltaPct))
            ])
            efChart(frame: frame, watts: watts, hr: hr, timeMin: timeMin, eff: eff)
            PhysioBarChart(
                title: "EF wg Strefy Mocy",
                xLabel: "Strefa",
                yLabel: "EF [W/bpm]",
                items: [
                    PhysioBarItem(label: "Z1 (<55%CP)", value: eff.zone1Ef, color: .blue),
                    PhysioBarItem(label: "Z2 (55-75%)", value: eff.zone2Ef, color: .green),
                    PhysioBarItem(label: "Z3 (75-90%)", value: eff.zone3Ef, color: .purple),
                    PhysioBarItem(label: "Z4 (90-105%)", value: eff.zone4Ef, color: .orange),
                    PhysioBarItem(label: "Z5 (>105%CP)", value: eff.zone5Ef, color: .red)
                ]
            )
            PhysioSectionTitle(text: "💊 Wskaźnik Dryfu Sercowego")
            driftIndicator(driftPct: eff.efDeltaPct)
            Text(PhysioAerobicEfficiency.interpretTrend(abs(eff.efDeltaPct) < 5 ? "stable" : (eff.efDeltaPct < -5 ? "declining" : "improving")))
                .font(.caption).foregroundStyle(.secondary)
            PhysioTheoryBox(
                title: "📖 Teoria — Efficiency Factor",
                text: "Efficiency Factor (EF) = Moc / Tętno [W/bpm]. Mierzy ile watów generujesz na każde uderzenie serca. Wyższy EF = lepsza wydajność tlenowa. EF rośnie w sezonie (adaptacja tlenowa, poprawa stroke volume) i maleje przy zmęczeniu, przeładowaniu lub dehydratacji. Spadek EF >10% w trakcie sesji = istotny dryf sercowy."
            )
        }
    }

    @ViewBuilder
    private func efChart(frame: PhysioFrame, watts: [Double], hr: [Double], timeMin: [Double], eff: PhysioSessionEfficiency) -> some View {
        let efArray = physioEfficiencySeries(watts: watts, hr: hr)
        let window = max(30, efArray.count / 60)
        let efSmooth = PhysioMath.rollingMean(efArray, window: window, minPeriods: 1, center: true)
        PhysioLineChart(
            title: "Efficiency Factor w czasie",
            xLabel: "Czas [min]",
            yLabel: "EF [W/bpm]",
            series: [PhysioChartSeries(name: "EF (rolling)", color: .green, points: physioLinePoints(x: timeMin, y: efSmooth))],
            hLines: [PhysioRefLine(value: eff.overallEf, color: .blue)]
        )
    }

    @ViewBuilder
    private func driftIndicator(driftPct: Double) -> some View {
        if driftPct < -10 {
            PhysioWarningText(text: String(format: "🔴 WYSOKI DRYF: EF spadł o %.1f%% — możliwe przegrzanie lub zmęczenie centralne", abs(driftPct)), color: .red)
        } else if driftPct < -5 {
            PhysioWarningText(text: String(format: "🟡 Umiarkowany dryf: EF spadł o %.1f%%", abs(driftPct)), color: .orange)
        } else {
            PhysioWarningText(text: String(format: "🟢 Stabilny EF: zmiana %+.1f%%", driftPct), color: .green)
        }
    }
}

struct PhysioHemoTabView: View {
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "Profil Hemodynamiczny (Mechanika vs Metabolizm)") {
            Text("Analiza relacji objętości krwi (THb) do saturacji (SmO2). Pozwala wykryć okluzję (ucisk) i limitery przepływu.")
                .font(.callout).foregroundStyle(.secondary)
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else {
                hemoContent(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func hemoContent(frame: PhysioFrame) -> some View {
        let thbCol = ["thb", "total_hemoglobin", "total_hgb"].first { frame.col($0) != nil }
        let smo2Col: String? = frame.columns["smo2_smooth"] != nil ? "smo2_smooth" : (frame.columns["smo2"] != nil ? "smo2" : nil)
        if let thbName = thbCol, let smo2Name = smo2Col {
            let thb = frame.colOrEmpty(thbName)
            let thbSmooth = PhysioMath.rollingMean(thb, window: 10, minPeriods: 10, center: true)
            let smo2 = frame.colOrEmpty(smo2Name)
            let smo2Trend: [Double] = frame.columns["smo2"].map {
                PhysioMath.rollingMean($0, window: 10, minPeriods: 10, center: true)
            } ?? smo2
            let watts = frame.colOrEmpty("watts")
            let scatter = physioScatterPoints(x: smo2, y: thbSmooth, maxPoints: 2000)
            PhysioScatterChart(
                title: "Hemo-Scatter: SmO2 (Oś X) vs THb (Oś Y)",
                xLabel: "SmO2 (Saturacja) [%]",
                yLabel: "THb (Objętość Krwi) [a.u.]",
                points: scatter,
                pointColor: .blue,
                height: 320
            )
            HStack(alignment: .top, spacing: 16) {
                Text("🟢 **Stres Metaboliczny** (Wazodylatacja): SmO2 spada, THb rośnie").font(.caption)
                Text("🔴 **OKLUZJA / UCISK** (Limit Przepływu): SmO2 spada, THb spada/płaskie").font(.caption)
                Text("🟠 **Regeneracja** (Napływ): SmO2 rośnie, THb rośnie").font(.caption)
            }
            PhysioSectionTitle(text: "Trendy w Czasie (Szukanie Rozjazdu)")
            let timeMin = physioTimeMinutes(frame: frame)
            PhysioLineChart(
                title: "SmO2 vs THb w Czasie (SmO2)",
                xLabel: "Czas [min]",
                yLabel: "SmO2 [%]",
                series: [PhysioChartSeries(name: "SmO2", color: .purple, points: physioLinePoints(x: timeMin, y: smo2Trend))]
            )
            PhysioLineChart(
                title: "SmO2 vs THb w Czasie (THb)",
                xLabel: "Czas [min]",
                yLabel: "THb [g/dL]",
                series: [PhysioChartSeries(name: "THb", color: .orange, points: physioLinePoints(x: timeMin, y: thbSmooth))],
                height: 200
            )
            if let wattsSmooth30 = frame.columns["watts_smooth_30s"] {
                PhysioLineChart(
                    title: "Moc [W] (kontekst)",
                    xLabel: "Czas [min]",
                    yLabel: "Moc [W]",
                    series: [PhysioChartSeries(name: "Moc", color: .gray, points: physioLinePoints(x: timeMin, y: wattsSmooth30))],
                    height: 120
                )
            } else if !watts.isEmpty {
                PhysioLineChart(
                    title: "Moc [W] (kontekst)",
                    xLabel: "Czas [min]",
                    yLabel: "Moc [W]",
                    series: [PhysioChartSeries(name: "Moc", color: .gray, points: physioLinePoints(x: timeMin, y: watts))],
                    height: 120
                )
            }
            PhysioTheoryBox(title: "💡 Interpretacja Hemodynamiczna (THb + SmO2)", text: "THb (Total Hemoglobin) to wskaźnik objętości krwi („pompa paliwowa”). SmO2 to wskaźnik zużycia („bak”).\n\n• Dobra praca (Wazodylatacja): SmO2 SPADA, THb ROŚNIE – zdrowy limit metaboliczny.\n• Okluzja / Limit Mechaniczny: SmO2 SPADA, THb SPADA lub płaskie – napięcie mięśnia blokuje dopływ krwi. Działanie: zwiększ kadencję, sprawdź siodełko.\n• Venous Pooling (Zastój): SmO2 ROŚNIE, THb ROŚNIE – często podczas nagłego zatrzymania po wysiłku.")
        } else {
            PhysioWarningText(text: "⚠️ Brak danych THb (Total Hemoglobin). Sensor Moxy/Train.Red powinien dostarczać tę kolumnę (często jako 'thb' lub 'total_hemoglobin'). Bez tego analiza hemodynamiczna jest niemożliwa.", color: .orange)
            Text("Dostępne kolumny w pliku: " + frame.columns.keys.sorted().joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct PhysioHeatStrainTabView: View {
    let ride: Ride
    let settings: Settings
    let frame: PhysioFrame

    init(ride: Ride, settings: Settings) {
        self.ride = ride
        self.settings = settings
        self.frame = PhysioFrame.processed(ride: ride).standardized()
    }

    var body: some View {
        return PhysioScreen(title: "🌡️ Heat Strain Index (CORE)") {
            Text("Heat Strain Index (HSI) to wskaźnik 0–10 liczony przez sensor CORE z szacowanej średniej temperatury ciała (rdzeń + skóra). Wartość 10 odpowiada rdzeniowi 40 °C i skórze 37 °C.")
                .font(.callout).foregroundStyle(.secondary)
            if frame.rowCount == 0 {
                PhysioWarningText(text: "Brak danych. Najpierw wgraj plik.", color: .red)
            } else {
                content(frame: frame)
            }
        }
    }

    @ViewBuilder
    private func content(frame: PhysioFrame) -> some View {
        if PhysioHeatStrain.findHSIColumn(frame) != nil {
            if let summary = PhysioHeatStrain.calculateHeatStrainSummary(frame) {
                PhysioMetricRow(cards: [
                    PhysioMetricCard(label: "Maks. HSI", value: String(format: "%.1f/10", summary.peakHSI), detail: "Najwyższy zarejestrowany Heat Strain Index z CORE."),
                    PhysioMetricCard(label: "Średni HSI", value: String(format: "%.1f/10", summary.meanHSI), detail: "Średnia z zarejestrowanych pomiarów HSI."),
                    PhysioMetricCard(label: "Czas HSI ≥ 1", value: String(format: "%.1f min (%.1f%%)", summary.timeAbove1Seconds / 60.0, summary.timeAbove1Pct), detail: "Czas w strefie, w której zaczyna się adaptacja cieplna."),
                    PhysioMetricCard(label: "Czas HSI ≥ 7", value: String(format: "%.1f min (%.1f%%)", summary.timeHighSeconds / 60.0, summary.timeHighPct), detail: "Czas w strefie wysokiej według skali CORE.")
                ])
                PhysioSectionTitle(text: "📈 HSI w czasie sesji")
                hsiChart(frame: frame, sparse: summary.sampleIntervalSec > PhysioConstants.sparseSampleIntervalSeconds)
                PhysioSectionTitle(text: "📊 Czas w strefach CORE")
                Text("Strefy rozłączne — suma udziałów to 100% czasu ważnych pomiarów.").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(PhysioConstants.hsiZoneLabels.enumerated()), id: \.offset) { pair in
                    let label = PhysioConstants.hsiZoneLabels[pair.offset]
                    let sec = summary.zoneSeconds[label] ?? 0.0
                    let pct = summary.zonePct[label] ?? 0.0
                    HStack {
                        Circle().fill(PhysioColor.hex(PhysioConstants.hsiZoneColors[pair.offset])).frame(width: 10, height: 10)
                        Text(label)
                        Spacer()
                        Text(String(format: "%.1f min", sec / 60.0)).frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.1f%%", pct)).frame(width: 70, alignment: .trailing)
                    }
                    .font(.callout)
                }
                PhysioSectionTitle(text: "💡 Interpretacja")
                ForEach(Array(PhysioHeatStrain.generateHeatStrainRecommendations(summary).enumerated()), id: \.offset) { pair in
                    Text("• " + PhysioHeatStrain.generateHeatStrainRecommendations(summary)[pair.offset]).font(.callout)
                }
                PhysioTheoryBox(title: "📖 Skala CORE", text: "HSI 0–0.9: Brak/niski – brak bodźca adaptacji cieplnej. HSI 1–2.9: Niski-umiarkowany – początek adaptacji cieplnej. HSI 3–6.9: Umiarkowany-wysoki – strefa treningu cieplnego. HSI 7+: Wysoki – wysokie obciążenie cieplne. HSI liczy sensor CORE; nie da się go odtworzyć wyłącznie z temperatury rdzenia i tętna. Kolumna temp to temperatura otoczenia, nie rdzenia.")
            } else {
                PhysioInfoText(text: "Kolumna Heat Strain Index z CORE nie zawiera ważnych pomiarów.")
                temperatureOnly(frame: frame)
            }
        } else {
            PhysioInfoText(text: "Brak Heat Strain Index z CORE w pliku. Nie wyliczam zastępczego wskaźnika.")
            temperatureOnly(frame: frame)
        }
    }

    @ViewBuilder
    private func hsiChart(frame: PhysioFrame, sparse: Bool) -> some View {
        let timeMin = physioTimeMinutes(frame: frame)
        let hsi = PhysioHeatStrain.validatedHSISeries(frame: frame) ?? []
        let pts = zip(timeMin, hsi).compactMap { pair -> PhysioChartPoint? in
            if pair.0.isFinite && pair.1.isFinite { return PhysioChartPoint(x: pair.0, y: pair.1) }
            return nil
        }
        PhysioLineChart(
            title: "Heat Strain Index z CORE na tle czasu",
            xLabel: "Czas [min]",
            yLabel: "HSI (0–10)",
            series: [PhysioChartSeries(name: "Heat Strain Index (CORE)", color: .red, points: pts)],
            hLines: [],
            height: 240
        )
        if sparse {
            Text("Rzadkie próbkowanie – punkty pomiarowe widoczne na linii.").font(.caption2).foregroundStyle(.secondary)
        }
        if let core = physioTemperatureValues(frame: frame, base: "core_temperature") {
            PhysioLineChart(
                title: "Temperatura rdzenia",
                xLabel: "Czas [min]",
                yLabel: "Temperatura [°C]",
                series: [PhysioChartSeries(name: "Temperatura rdzenia", color: .orange, points: physioLinePoints(x: timeMin, y: core))],
                height: 160
            )
        }
        if let skin = physioTemperatureValues(frame: frame, base: "skin_temperature") {
            PhysioLineChart(
                title: "Temperatura skóry",
                xLabel: "Czas [min]",
                yLabel: "Temperatura [°C]",
                series: [PhysioChartSeries(name: "Temperatura skóry", color: .yellow, points: physioLinePoints(x: timeMin, y: skin))],
                height: 160
            )
        }
    }

    @ViewBuilder
    private func temperatureOnly(frame: PhysioFrame) -> some View {
        let timeMin = physioTimeMinutes(frame: frame)
        let core = physioTemperatureValues(frame: frame, base: "core_temperature")
        let skin = physioTemperatureValues(frame: frame, base: "skin_temperature")
        if core == nil && skin == nil {
            Text("Brak temperatury rdzenia i skóry w pliku.").font(.caption).foregroundStyle(.secondary)
        } else {
            PhysioSectionTitle(text: "Temperatura rdzenia i skóry")
            if let core = core {
                PhysioLineChart(
                    title: "Temperatura rdzenia",
                    xLabel: "Czas [min]",
                    yLabel: "Temperatura [°C]",
                    series: [PhysioChartSeries(name: "Temperatura rdzenia", color: .orange, points: physioLinePoints(x: timeMin, y: core))]
                )
            }
            if let skin = skin {
                PhysioLineChart(
                    title: "Temperatura skóry",
                    xLabel: "Czas [min]",
                    yLabel: "Temperatura [°C]",
                    series: [PhysioChartSeries(name: "Temperatura skóry", color: .yellow, points: physioLinePoints(x: timeMin, y: skin))]
                )
            }
        }
    }
}

func physioTimeMinutes(frame: PhysioFrame) -> [Double] {
    if let tm = frame.columns["time_min"], tm.count >= frame.rowCount { return tm }
    if let t = frame.col("time"), !t.isEmpty { return t.map { $0 / 60.0 } }
    return (0..<frame.rowCount).map { Double($0) / 60.0 }
}

func physioTemperatureValues(frame: PhysioFrame, base: String) -> [Double]? {
    if let smooth = frame.columns["\(base)_smooth"] { return smooth }
    if let raw = frame.columns[base] { return raw }
    return nil
}

enum PhysioColor {
    static func hex(_ hex: String) -> Color {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
