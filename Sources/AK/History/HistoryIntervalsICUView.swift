import SwiftUI
import Charts
import Combine

final class HistoryIntervalsModel: ObservableObject {
    let provider: HistoryIntervalsDataProvider
    let client: HistoryIntervalsClient?

    @Published var selection: Int = 0
    @Published var wellness: HistoryWellnessResult?
    @Published var power: HistoryPowerProgressionResult?
    @Published var compliance: HistoryComplianceResult?
    @Published var intervals: HistoryIntervalProgressionResult?
    @Published var race: HistoryRaceReadinessResult?
    @Published var heat: HistoryHeatResult?
    @Published var loading = false

    init(provider: HistoryIntervalsDataProvider? = nil) {
        if let provider {
            self.provider = provider
            self.client = provider as? HistoryIntervalsClient
        } else {
            let created = HistoryIntervalsClient()
            self.provider = created
            self.client = created
        }
    }

    func select(_ index: Int) {
        selection = index
        loadIfNeeded()
    }

    func refresh() {
        client?.bypassCache = true
        wellness = nil
        power = nil
        compliance = nil
        intervals = nil
        race = nil
        heat = nil
        loadIfNeeded()
    }

    func loadIfNeeded() {
        guard !loading else { return }
        let index = selection
        let provider = self.provider

        switch index {
        case 0:
            if wellness != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.wellnessPerformance(provider: provider)
                DispatchQueue.main.async {
                    self.wellness = value
                    self.loading = false
                }
            }
        case 1:
            if power != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.powerProgression(provider: provider)
                DispatchQueue.main.async {
                    self.power = value
                    self.loading = false
                }
            }
        case 2:
            if compliance != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.compliance(provider: provider)
                DispatchQueue.main.async {
                    self.compliance = value
                    self.loading = false
                }
            }
        case 3:
            if intervals != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.intervalProgression(provider: provider)
                DispatchQueue.main.async {
                    self.intervals = value
                    self.loading = false
                }
            }
        case 4:
            if race != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.raceReadiness(provider: provider)
                DispatchQueue.main.async {
                    self.race = value
                    self.loading = false
                }
            }
        case 5:
            if heat != nil { return }
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let value = HistoryIntervalsAnalyses.heatAdaptation(provider: provider)
                DispatchQueue.main.async {
                    self.heat = value
                    self.loading = false
                }
            }
        default:
            return
        }
    }
}

struct HistoryIntervalsICUView: View {
    @StateObject private var model = HistoryIntervalsModel()

    private static let tabTitles: [String] = [
        "🏥 Wellness → Wydajność",
        "📈 Progresja Mocy",
        "📋 Compliance",
        "🔍 Interwały",
        "🏁 Race Readiness",
        "🌡️ Heat Adapt",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("🌐 Intervals.ICU — Analiza Danych Online").font(.title2)
                Text("Dane pobierane bezpośrednio z Twojego konta Intervals.icu. Odświeżanie co 5 minut dla danych bieżących, co 1h dla historycznych.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Picker("Analiza", selection: Binding(
                        get: { model.selection },
                        set: { model.select($0) }
                    )) {
                        ForEach(0..<HistoryIntervalsICUView.tabTitles.count, id: \.self) { index in
                            Text(HistoryIntervalsICUView.tabTitles[index]).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("🔄 Odśwież dane") { model.refresh() }
                    if model.loading {
                        ProgressView().scaleEffect(0.7)
                    }
                }

                Group {
                    switch model.selection {
                    case 0:
                        HistoryICUWellnessView(result: model.wellness)
                    case 1:
                        HistoryICUPowerView(result: model.power)
                    case 2:
                        HistoryICUComplianceView(result: model.compliance)
                    case 3:
                        HistoryICUIntervalsView(result: model.intervals)
                    case 4:
                        HistoryICURaceView(result: model.race)
                    default:
                        HistoryICUHeatView(result: model.heat)
                    }
                }

                Divider()
                Text("💡 Dane z Intervals.icu API. Cache: 5 min (dane bieżące) / 1h (historyczne). Rate limit: 5000 req/dzień.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
        }
        .onAppear { model.loadIfNeeded() }
    }
}

// MARK: - Wellness → Performance

struct HistoryICUWellnessView: View {
    let result: HistoryWellnessResult?

    private var sleepPoints: [HistoryCategorySeriesPoint] {
        guard let result = result else { return [] }
        var points: [HistoryCategorySeriesPoint] = []
        for item in result.weekly {
            if let sleep = item.avgSleep {
                points.append(HistoryCategorySeriesPoint(
                    id: "sleep-\(item.week)", label: "\(item.week)", value: sleep, series: "Sen (h)"
                ))
            }
        }
        return points
    }

    private var intensityPoints: [HistoryCategorySeriesPoint] {
        guard let result = result else { return [] }
        var points: [HistoryCategorySeriesPoint] = []
        for item in result.weekly {
            if let ifValue = item.avgIf {
                points.append(HistoryCategorySeriesPoint(
                    id: "if-\(item.week)", label: "\(item.week)", value: ifValue, series: "Średnia IF"
                ))
            }
        }
        return points
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak wystarczających danych do analizy.").foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 12) {
                Text("🏥 Wellness → Wydajność Treningowa").font(.headline)
                Text("Korelacja danych wellness z dnia POPRZEDNIEGO z wynikami treningu")
                    .font(.caption).foregroundStyle(.secondary)

                if !result.correlations.isEmpty {
                    Text("📊 Korelacje (Pearson r)").font(.subheadline)
                    ForEach(result.correlations) { item in
                        let emoji = abs(item.value) > 0.3 ? "🟢" : (abs(item.value) > 0.1 ? "🟡" : "⚪")
                        Text("\(emoji) \(item.name): \(HistoryMath.formatSigned(item.value, 3))").font(.caption)
                    }
                }

                if let sleep = result.sleepComparison {
                    Text("😴 Wpływ snu na intensywność").font(.subheadline)
                    HStack(spacing: 8) {
                        HistoryMetricCard(
                            title: "IF przy śnie <6h",
                            value: historyFormat(sleep.badAvgIf, 2),
                            detail: "n=\(sleep.badCount)"
                        )
                        HistoryMetricCard(
                            title: "IF przy śnie >7h",
                            value: historyFormat(sleep.goodAvgIf, 2),
                            detail: "n=\(sleep.goodCount)"
                        )
                        HistoryMetricCard(
                            title: "Spadek wydajności",
                            value: "\(historyFormat(sleep.ifDropPct, 1))%",
                            detail: "\(sleep.ifDropPct > 0 ? "-" : "+")\(historyFormat(abs(sleep.ifDropPct), 1))%"
                        )
                    }
                }

                if !sleepPoints.isEmpty {
                    Text("📈 Trend tygodniowy: Sen vs Intensywność").font(.subheadline)
                    Chart {
                        ForEach(sleepPoints) { point in
                            BarMark(
                                x: .value("Tydzień", point.label),
                                y: .value("Sen (h)", point.value)
                            )
                        }
                    }
                    .frame(height: 160)
                    Chart {
                        ForEach(intensityPoints) { point in
                            LineMark(
                                x: .value("Tydzień", point.label),
                                y: .value("Intensity Factor", point.value)
                            )
                            .symbol(.circle)
                        }
                    }
                    .frame(height: 160)
                }

                DisclosureGroup("📋 Dane szczegółowe") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(result.rows.suffix(30)) { row in
                            let hrText = row.hrv.map { historyFormat($0, 1) } ?? "-"
                            let sleepText = row.sleepHours.map { historyFormat($0, 1) } ?? "-"
                            let intensityText = row.intensity.map { historyFormat($0, 2) } ?? "-"
                            let loadText = row.trainingLoad.map { historyFormat($0, 0) } ?? "-"
                            let restText = row.restingHr.map { historyFormat($0, 0) } ?? "-"
                            Text("\(row.activityDateText) · \(row.type) · sen \(sleepText) h · HRV \(hrText) · RHR \(restText) · IF \(intensityText) · TSS \(loadText)")
                                .font(.caption2)
                        }
                    }
                }
            }
        } else {
            Text("Pobieranie danych wellness...").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Power / Pace progression

struct HistoryICUPowerView: View {
    let result: HistoryPowerProgressionResult?

    private func durationSections(_ points: [HistoryCurvePoint], unit: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(HistoryIntervalsAnalyses.keyDurations, id: \.self) { duration in
                let series = HistoryIntervalsAnalyses.monthlySeries(points: points, duration: duration)
                if !series.months.isEmpty {
                    let label = HistoryIntervalsAnalyses.durationLabels[duration] ?? "\(duration)s"
                    Text("\(label) — najlepsza wartość [\(unit)]").font(.caption).bold()
                    Chart {
                        ForEach(0..<series.months.count, id: \.self) { index in
                            BarMark(
                                x: .value("Miesiąc", series.months[index]),
                                y: .value("Wartość", index < series.values.count ? series.values[index] : 0)
                            )
                        }
                    }
                    .frame(height: 140)
                }
            }
        }
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak danych krzywych mocy/tempa.").foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 12) {
                Text("📈 Progresja Krzywych Mocy i Tempa").font(.headline)
                Text("Najlepsze wartości na kluczowych dystansach — miesiąc do miesiąca")
                    .font(.caption).foregroundStyle(.secondary)

                if let scoreInfo = HistoryIntervalsAnalyses.progressionScore(power: result.power) {
                    HistoryMetricCard(
                        title: "📊 Fitness Progression Score",
                        value: "\(historyFormat(scoreInfo.score, 0))/100",
                        detail: "\(HistoryMath.formatSigned(scoreInfo.delta, 1))%"
                    )
                }

                if !result.power.isEmpty {
                    Text("🚴 Moc (Watts)").font(.subheadline)
                    durationSections(result.power, unit: "W")
                }
                if !result.pace.isEmpty {
                    Text("🏃 Tempo (min/km)").font(.subheadline)
                    durationSections(result.pace, unit: "min/km")
                }

                DisclosureGroup("📋 Dane szczegółowe") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Punkty mocy: \(result.power.count), punkty tempa: \(result.pace.count)").font(.caption2)
                    }
                }
            }
        } else {
            Text("Pobieranie krzywych mocy...").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Compliance

struct HistoryICUComplianceView: View {
    let result: HistoryComplianceResult?

    private var weeklyPoints: [HistoryCategorySeriesPoint] {
        guard let result = result else { return [] }
        return result.weekly.map {
            HistoryCategorySeriesPoint(
                id: "week-\($0.week)", label: "\($0.week)", value: $0.avgCompliance, series: "Compliance"
            )
        }
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak danych compliance.").foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 12) {
                Text("📋 Compliance Treningowy").font(.headline)
                Text("Porównanie zaplanowanych treningów z wykonanymi (ostatnie 30 dni)")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    HistoryMetricCard(title: "Zaplanowane", value: "\(result.totalPlanned)")
                    HistoryMetricCard(title: "Wykonane", value: "\(result.totalCompleted)")
                    HistoryMetricCard(
                        title: "Opuszczone",
                        value: "\(result.totalMissed)",
                        detail: "\(-result.totalMissed)"
                    )
                    let badge = result.overallPct > 80 ? "✅" : (result.overallPct > 60 ? "⚠️" : "🔴")
                    HistoryMetricCard(
                        title: "Compliance",
                        value: "\(historyFormat(result.overallPct, 1))%",
                        detail: badge
                    )
                }

                if !weeklyPoints.isEmpty {
                    Text("📊 Compliance tygodniowe").font(.subheadline)
                    Chart {
                        ForEach(weeklyPoints) { point in
                            BarMark(
                                x: .value("Tydzień", point.label),
                                y: .value("Compliance", point.value)
                            )
                            .foregroundStyle(Color.blue)
                        }
                        RuleMark(y: .value("Cel", 80.0))
                            .foregroundStyle(Color.green)
                    }
                    .chartYScale(domain: 0.0...105.0)
                    .frame(height: 200)
                }

                if !result.missed.isEmpty {
                    Text("⚠️ Opuszczone treningi").font(.subheadline)
                    ForEach(result.missed) { item in
                        Text("\(item.planDateText) · \(item.planName) · \(item.planType) · TSS \(historyFormat(item.planTss, 0))")
                            .font(.caption)
                    }
                }

                DisclosureGroup("📋 Szczegóły compliance") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(result.rows) { row in
                            let actualIf = row.actualIf.map { historyFormat($0, 2) } ?? "-"
                            Text("\(row.planDateText) · \(row.planName) · \(row.planType) · plan TSS \(historyFormat(row.planTss, 0)) · wykonane \(historyFormat(row.actualTss, 0)) · \(historyFormat(row.complianceTss, 1))% · IF \(actualIf)")
                                .font(.caption2)
                        }
                    }
                }
            }
        } else {
            Text("Pobieranie danych compliance...").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Interval progression

struct HistoryICUIntervalsView: View {
    let result: HistoryIntervalProgressionResult?

    private func wattsPoints(_ records: [HistoryIntervalRecord]) -> [HistoryXYSeriesPoint] {
        records.enumerated().map { index, rec in
            let x: Double
            if let date = rec.date {
                x = date.timeIntervalSince1970
            } else {
                x = Double(index)
            }
            return HistoryXYSeriesPoint(
                id: "w-\(index)", x: x, y: rec.avgWatts, series: "Moc (W)"
            )
        }
    }

    private func hrPoints(_ records: [HistoryIntervalRecord]) -> [HistoryXYSeriesPoint] {
        var points: [HistoryXYSeriesPoint] = []
        for (index, rec) in records.enumerated() where rec.avgHr.isFinite && rec.avgHr > 0 {
            let x: Double
            if let date = rec.date {
                x = date.timeIntervalSince1970
            } else {
                x = Double(index)
            }
            points.append(HistoryXYSeriesPoint(
                id: "hr-\(index)", x: x, y: rec.avgHr, series: "HR (bpm)"
            ))
        }
        return points
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak wystarczających danych interwałowych (potrzeba min. 3 sesje z danym wzorcem).")
                .foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 14) {
                Text("🔍 Progresja Interwałów").font(.headline)
                Text("Te same wzorce interwałowe na przestrzeni czasu — czy rośnie moc? Czy spada tętno?")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(result.patterns) { pattern in
                    let label = HistoryIntervalsAnalyses.intervalPatternLabel(pattern.key)
                    Text(label).font(.subheadline).bold()
                    Text("Liczba wystąpień: \(pattern.records.count)").font(.caption)
                    Chart {
                        ForEach(wattsPoints(pattern.records)) { point in
                            LineMark(
                                x: .value("Sesja", point.x),
                                y: .value("Moc (W)", point.y)
                            )
                            .symbol(.circle)
                        }
                    }
                    .frame(height: 140)
                    if !hrPoints(pattern.records).isEmpty {
                        Chart {
                            ForEach(hrPoints(pattern.records)) { point in
                                LineMark(
                                    x: .value("Sesja", point.x),
                                    y: .value("HR (bpm)", point.y)
                                )
                                .symbol(.circle)
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                            }
                        }
                        .frame(height: 120)
                    }
                    if let delta = HistoryIntervalsAnalyses.intervalProgressDelta(pattern.records) {
                        HistoryMetricCard(
                            title: "Zmiana mocy",
                            value: "\(historyFormat(delta.lastHalfMean, 0)) W",
                            detail: "\(HistoryMath.formatSigned(delta.delta, 0)) W"
                        )
                    }
                }
                DisclosureGroup("📋 Wszystkie dane interwałowe") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(result.patterns) { pattern in
                            Text(pattern.key).font(.caption).bold()
                            ForEach(pattern.records) { rec in
                                Text("\(rec.dateText) · \(historyFormat(rec.avgWatts, 0)) W · HR \(historyFormat(rec.avgHr, 0)) · \(historyFormat(rec.duration, 0)) s")
                                    .font(.caption2)
                            }
                        }
                    }
                }
            }
        } else {
            Text("Analiza interwałów między aktywnościami...").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Race readiness

struct HistoryICURaceView: View {
    let result: HistoryRaceReadinessResult?

    private var fitnessPoints: [HistoryXYSeriesPoint] {
        guard let result = result else { return [] }
        let recent = Array(result.fitness.suffix(42))
        var points: [HistoryXYSeriesPoint] = []
        for (index, item) in recent.enumerated() {
            let x: Double
            if let date = item.date {
                x = date.timeIntervalSince1970
            } else {
                x = Double(index)
            }
            points.append(HistoryXYSeriesPoint(id: "ctl-\(index)", x: x, y: item.ctl, series: "CTL"))
            points.append(HistoryXYSeriesPoint(id: "atl-\(index)", x: x, y: item.atl, series: "ATL"))
        }
        return points
    }

    private var tsbPoints: [HistoryCategorySeriesPoint] {
        guard let result = result else { return [] }
        let recent = Array(result.fitness.suffix(42))
        return recent.enumerated().map { index, item in
            HistoryCategorySeriesPoint(
                id: "tsb-\(index)", label: item.dateText, value: item.tsb, series: "TSB"
            )
        }
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak danych fitness.").foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 12) {
                Text("🏁 Race Readiness Dashboard").font(.headline)
                Text("🎯 \(result.raceName)").font(.subheadline).bold()
                HistoryMetricCard(
                    title: "Dni do startu",
                    value: result.daysToRace > 0 ? "\(result.daysToRace) dni" : "START!"
                )
                HStack(spacing: 8) {
                    HistoryMetricCard(title: "CTL (Fitness)", value: historyFormat(result.ctl, 1))
                    HistoryMetricCard(title: "ATL (Zmęczenie)", value: historyFormat(result.atl, 1))
                    let tsbEmoji = result.tsb > 0 ? "🟢" : (result.tsb < -10 ? "🔴" : "🟡")
                    HistoryMetricCard(title: "TSB (Forma)", value: historyFormat(result.tsb, 1), detail: tsbEmoji)
                }

                Text("🎚️ Wskaźnik Formy (TSB)").font(.subheadline)
                ProgressView(value: min(max(result.tsb + 30.0, 0.0), 55.0), total: 55.0)
                Text("TSB: \(historyFormat(result.tsb, 1)) (skala -30…25)").font(.caption2)

                if let taper = result.taper {
                    Text("📉 Jakość Taperu").font(.subheadline)
                    HistoryMetricCard(
                        title: "Taper Score",
                        value: "\(taper.score)/100",
                        detail: taper.quality
                    )
                    Text("CTL trend: \(HistoryMath.formatSigned(taper.ctlTrend, 1)) | TSB trend: \(HistoryMath.formatSigned(taper.tsbTrend, 1))")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if !fitnessPoints.isEmpty {
                    Text("📈 Historia Formy (42 dni)").font(.subheadline)
                    Chart {
                        ForEach(fitnessPoints) { point in
                            LineMark(
                                x: .value("Data", point.x),
                                y: .value("CTL/ATL", point.y)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 220)
                    Chart {
                        ForEach(tsbPoints) { point in
                            BarMark(
                                x: .value("Data", point.label),
                                y: .value("TSB", point.value)
                            )
                            .foregroundStyle(point.value > 0 ? Color.green : Color.red)
                        }
                    }
                    .frame(height: 150)
                }
            }
        } else {
            Text("Pobieranie danych fitness...").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Heat adaptation

struct HistoryICUHeatView: View {
    let result: HistoryHeatResult?

    private var heatPoints: [HistoryXYSeriesPoint] {
        guard let result = result else { return [] }
        return result.records.enumerated().map { index, rec in
            HistoryXYSeriesPoint(
                id: "heat-\(index)", x: rec.temperature, y: rec.intensity, series: "Trening"
            )
        }
    }

    private var trendPoints: [HistoryXYSeriesPoint] {
        guard let result = result, result.records.count >= 5 else { return [] }
        let xs = result.records.map { $0.temperature }
        let ys = result.records.map { $0.intensity }
        guard let fit = HistoryMath.linearRegression(xs, ys) else { return [] }
        let xmin = HistoryMath.nanMin(xs)
        let xmax = HistoryMath.nanMax(xs)
        guard xmin.isFinite, xmax.isFinite else { return [] }
        return [
            HistoryXYSeriesPoint(
                id: "trend-a", x: xmin, y: fit.intercept + fit.slope * xmin, series: "Trend"
            ),
            HistoryXYSeriesPoint(
                id: "trend-b", x: xmax, y: fit.intercept + fit.slope * xmax, series: "Trend"
            ),
        ]
    }

    private var hrCategoryPoints: [HistoryCategorySeriesPoint] {
        guard let result = result else { return [] }
        return result.stats.filter { $0.count > 0 }.map { stat in
            HistoryCategorySeriesPoint(
                id: "hr-\(stat.range)", label: stat.range, value: stat.avgHr, series: "HR (bpm)"
            )
        }
    }

    var body: some View {
        if let result = result, let error = result.error {
            Text("⚠️ \(error)").foregroundStyle(.orange)
        } else if let result = result, !result.hasData {
            Text("Brak danych temperatury.").foregroundStyle(.secondary)
        } else if let result = result {
            VStack(alignment: .leading, spacing: 12) {
                Text("🌡️ Adaptacja do Ciepła").font(.headline)
                Text("Wpływ temperatury zewnętrznej na intensywność i wydajność treningową")
                    .font(.caption).foregroundStyle(.secondary)

                if !result.stats.isEmpty {
                    Text("📊 Wydajność wg temperatury").font(.subheadline)
                    HStack(spacing: 6) {
                        ForEach(result.stats) { stat in
                            HistoryMetricCard(
                                title: stat.range,
                                value: "IF: \(historyFormat(stat.avgIntensity, 2))",
                                detail: stat.count > 0 ? "n=\(stat.count)" : "brak danych"
                            )
                        }
                    }
                }

                if !heatPoints.isEmpty {
                    Text("📈 Temperatura vs Intensywność").font(.subheadline)
                    Chart {
                        ForEach(heatPoints) { point in
                            PointMark(
                                x: .value("Temperatura (°C)", point.x),
                                y: .value("Intensity Factor (IF)", point.y)
                            )
                        }
                        ForEach(trendPoints) { point in
                            LineMark(
                                x: .value("Temperatura (°C)", point.x),
                                y: .value("Intensity Factor (IF)", point.y)
                            )
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 240)

                    Text("❤️ Średnie tętno wg temperatury").font(.subheadline)
                    Chart {
                        ForEach(hrCategoryPoints) { point in
                            BarMark(
                                x: .value("Zakres", point.label),
                                y: .value("HR (bpm)", point.value)
                            )
                        }
                    }
                    .frame(height: 160)
                }

                if let threshold = result.heatThreshold {
                    Text("⚠️ Próg cieplny: przy \(threshold) wydajność spada o >5%. Rozważ obniżenie mocy docelowej w upały.")
                        .foregroundStyle(.orange)
                } else {
                    Text("Nie wykryto znaczącego spadku wydajności w dostępnym zakresie temperatur.")
                        .foregroundStyle(.secondary)
                }

                DisclosureGroup("📋 Dane szczegółowe") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(result.records) { rec in
                            Text("\(rec.dateText) · \(rec.type) · \(historyFormat(rec.temperature, 1))°C · IF \(historyFormat(rec.intensity, 2)) · HR \(historyFormat(rec.hrAvg, 0))")
                                .font(.caption2)
                        }
                    }
                }
            }
        } else {
            Text("Analiza danych temperaturowych...").foregroundStyle(.secondary)
        }
    }
}
