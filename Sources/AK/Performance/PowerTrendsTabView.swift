import Foundation
import SwiftUI


// MARK: - AKPerfPowerTrendsTabView view state
final class AKPerfPowerTrendsTabViewState: ObservableObject {
    @Published var selectedDays: Int = 180
}

struct AKPerfPowerTrendsTabView: View {
    @StateObject private var state = AKPerfPowerTrendsTabViewState()
    let settings: Settings
    let onLoad: (Ride) -> Void

    init(ride: Ride, settings: Settings, onLoad: @escaping (Ride) -> Void) {
        _ = ride
        self.settings = settings
        self.onLoad = onLoad
    }

    private struct TrendField {
        let name: String
        let label: String
        let colorHex: String
        let value: (AKPerfTrendSession) -> Double?
    }

    private var fields: [TrendField] {
        return [
            TrendField(name: "mmp_5s", label: "5 s (sprint)", colorHex: "#FF6B6B", value: { $0.mmp5s }),
            TrendField(name: "mmp_1m", label: "1 min (VO₂)", colorHex: "#FFC83D", value: { $0.mmp1m }),
            TrendField(name: "mmp_5m", label: "5 min (VO₂max)", colorHex: "#4ECDC4", value: { $0.mmp5m }),
            TrendField(name: "mmp_20m", label: "20 min (FTP)", colorHex: "#8A7DFF", value: { $0.mmp20m }),
        ]
    }

    private func parseDate(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let dateOnly = DateFormatter()
        dateOnly.locale = Locale(identifier: "en_US_POSIX")
        dateOnly.dateFormat = "yyyy-MM-dd"
        if let d = dateOnly.date(from: trimmed) { return d }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        let isoNoFrac = ISO8601DateFormatter()
        isoNoFrac.formatOptions = [.withInternetDateTime]
        if let d = isoNoFrac.date(from: trimmed) { return d }
        let dateTime = DateFormatter()
        dateTime.locale = Locale(identifier: "en_US_POSIX")
        dateTime.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return dateTime.date(from: trimmed)
    }

    private func label(for days: Int) -> String {
        switch days {
        case 90: return "90 dni"
        case 180: return "6 miesięcy"
        case 365: return "1 rok"
        case 3650: return "Całość"
        default: return "\(days) dni"
        }
    }

    var body: some View {
        AKPerfPage {
            AKPerfSectionTitle(text: "📈 Krzywa mocy w czasie (MMP)")
            Text("Najlepsza średnia moc dla 5 s / 1 min / 5 min / 20 min z zapisanych sesji. Rosnące linie = poprawa formy w danym zakresie.")
                .font(.system(size: 11))
                .foregroundColor(AKPerfTheme.mutedText)

            HStack(spacing: 8) {
                Text("Zakres")
                    .font(.system(size: 12))
                    .foregroundColor(AKPerfTheme.mutedText)
                Picker("Zakres", selection: Binding(get: { state.selectedDays }, set: { state.selectedDays = $0 })) {
                    ForEach([90, 180, 365, 3650], id: \.self) { days in
                        Text(label(for: days)).tag(days)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 160)
            }

            content
        }
    }

    private func loadResult() -> Result<[AKPerfTrendSession], Error> {
        return Result {
            try AKPerfPowerTrendsStore.loadSessions(days: state.selectedDays)
        }
    }

    private func dateTickLabel(_ value: Double) -> String {
        let tickFormatter = DateFormatter()
        tickFormatter.locale = Locale(identifier: "en_US_POSIX")
        tickFormatter.dateFormat = "yyyy-MM-dd"
        return tickFormatter.string(from: Date(timeIntervalSince1970: value))
    }

    private func makeChartSeries(parsed: [(Date, AKPerfTrendSession)]) -> [AKPerfChartSeries] {
        var chartSeries: [AKPerfChartSeries] = []
        for field in fields {
            var pts: [AKPerfChartPoint] = []
            for pair in parsed {
                if let value = field.value(pair.1), value.isFinite {
                    pts.append(AKPerfChartPoint(
                        x: pair.0.timeIntervalSince1970,
                        y: value,
                        label: "\(AKPerfMath.formatFixed(value, 0)) W"
                    ))
                }
            }
            if pts.isEmpty { continue }
            chartSeries.append(AKPerfChartSeries(
                name: field.label,
                color: Color(akHex: field.colorHex),
                points: pts,
                width: 2,
                mode: .lineMarkers
            ))
        }
        return chartSeries
    }

    @ViewBuilder
    private var content: some View {
        let loaded = loadResult()
        switch loaded {
        case .failure:
            AKPerfCallout(kind: .info, text: "Brak dostępu do historii sesji.")
        case .success(let sessions):
            let hasAny = sessions.contains { s in
                fields.contains { field in
                    if let v = field.value(s), v.isFinite { return true }
                    return false
                }
            }
            if sessions.isEmpty || !hasAny {
                AKPerfCallout(
                    kind: .info,
                    text: "Za mało danych. Wgraj co najmniej 2 sesje z mocą — najlepsze wysiłki (5 s / 1 / 5 / 20 min) zapisują się automatycznie i pojawią się tutaj."
                )
            } else {
                let parsed: [(Date, AKPerfTrendSession)] = sessions.compactMap { session -> (Date, AKPerfTrendSession)? in
                    guard let date = parseDate(session.date) else { return nil }
                    return (date, session)
                }.sorted { $0.0 < $1.0 }

                HStack(alignment: .top, spacing: 10) {
                    ForEach(fields.indices, id: \.self) { idx in
                        let field = fields[idx]
                        let values = parsed.compactMap { pair -> Double? in
                            if let v = field.value(pair.1), v.isFinite { return v }
                            return nil
                        }
                        if values.isEmpty {
                            AKPerfMetricCard(label: field.label, value: "—")
                        } else {
                            let best = values.max() ?? 0
                            let latest = values.last ?? 0
                            let delta = best != 0 ? latest - best : 0
                            let deltaText = abs(delta) > 1
                                ? "rekord \(AKPerfMath.formatFixed(best, 0)) W" : "rekord"
                            AKPerfMetricCard(
                                label: field.label,
                                value: "\(AKPerfMath.formatFixed(latest, 0)) W",
                                delta: deltaText,
                                deltaColor: .off
                            )
                        }
                    }
                }

                AKPerfLineChart(
                    series: makeChartSeries(parsed: parsed),
                    title: "Mean-Maximal Power — trend sezonowy",
                    xLabel: "Data",
                    yLabel: "Moc [W]",
                    xFormat: { value in dateTickLabel(value) },
                    height: 550
                )
                AKPerfExpander(title: "ℹ️ Jak czytać") {
                    AKPerfMarkdownText(text: AKPerfCopy.powerTrendsGuide)
                }
            }
        }
    }
}
