import SwiftUI
import Charts
import UniformTypeIdentifiers
import Combine

struct HistoryCategorySeriesPoint: Identifiable {
    let id: String
    let label: String
    let value: Double
    let series: String
}

func historyFormat(_ value: Double, _ digits: Int) -> String {
    HistoryMath.formatFixed(value, digits)
}

struct HistoryMetricCard: View {
    let title: String
    let value: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3).bold()
            if let detail = detail {
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(minWidth: 130, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
    }
}

// MARK: - SQLite history tab

final class HistorySessionsModel: ObservableObject {
    @Published var showingImporter: Bool = false
    @Published var importMessage: String? = nil
    @Published var importFolderResult: String? = nil
    @Published var sessions: [HistorySessionRecord] = []
    @Published var backups: [URL] = []
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published var days: Int = 90

    let storeURL: URL

    init(storeURL: URL? = nil) {
        self.storeURL = storeURL ?? HistoryPaths.dbURL
    }

    func load() {
        let selectedDays = days
        let url = storeURL
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let store = try HistorySessionStore(dbPath: url)
                let records = try store.getSessions(days: selectedDays)
                DispatchQueue.main.async {
                    self.sessions = records
                    self.errorMessage = nil
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func setDays(_ value: Int) {
        days = value
        load()
    }

    func delete(_ record: HistorySessionRecord) {
        guard let id = record.id else { return }
        let url = storeURL
        let selectedDays = days
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let store = try HistorySessionStore(dbPath: url)
                _ = try store.deleteSession(id: id)
                let records = try store.getSessions(days: selectedDays)
                DispatchQueue.main.async {
                    self.sessions = records
                    self.errorMessage = nil
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func refreshBackups() {
        backups = HistoryBackup.listBackups(destDir: HistoryPaths.backupsDir)
    }

    func createBackup() {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let info = try HistoryBackup.createBackup()
                DispatchQueue.main.async {
                    self.infoMessage = "Kopia: \(info.path.lastPathComponent) (\(info.fileCount) plików, \(historyFormat(info.sizeMB, 2)) MB)"
                    self.refreshBackups()
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func pruneBackups() {
        _ = HistoryBackup.pruneBackups(keep: 10, destDir: HistoryPaths.backupsDir)
        refreshBackups()
    }
}

struct HistorySessionRow: View {
    let record: HistorySessionRecord
    let onDelete: () -> Void

    private var mmpText: String {
        let parts: [(String, Double?)] = [
            ("5s", record.mmp5s), ("1m", record.mmp1m),
            ("5m", record.mmp5m), ("20m", record.mmp20m),
        ]
        let values = parts.compactMap { pair -> String? in
            guard let value = pair.1, value.isFinite else { return nil }
            return "\(pair.0) \(historyFormat(value, 0))W"
        }
        return values.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(record.date) — \(record.filename)").font(.subheadline).bold()
                Spacer()
                Button("Usuń", role: .destructive, action: onDelete)
            }
            Text("Czas: \(record.durationSec) s · TSS: \(historyFormat(record.tss, 0)) · NP: \(historyFormat(record.np, 0)) W · IF: \(historyFormat(record.ifFactor, 2))")
                .font(.caption)
            Text("Śr. moc: \(historyFormat(record.avgWatts, 0)) W · Śr. HR: \(historyFormat(record.avgHr, 0)) · Kadencja: \(historyFormat(record.avgCadence, 0)) · Praca: \(historyFormat(record.workKj, 0)) kJ")
                .font(.caption)
            if !mmpText.isEmpty {
                Text("MMP: \(mmpText)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
    }
}

struct HistoryHistoricalTrendsSection: View {
    let sessions: [HistorySessionRecord]
    let days: Int

    private var data: HistoryHistoricalTrendsData {
        HistoryTrends.historicalTrends(sessions: sessions, days: days)
    }

    private var weeklyTssPoints: [HistoryCategorySeriesPoint] {
        data.weekly.map {
            HistoryCategorySeriesPoint(id: "tss-\($0.id)", label: String($0.id.suffix(5)), value: $0.tss, series: "Weekly TSS")
        }
    }

    private var weeklyNPPoints: [HistoryCategorySeriesPoint] {
        var points: [HistoryCategorySeriesPoint] = []
        for item in data.weekly {
            if let np = item.avgNP {
                points.append(HistoryCategorySeriesPoint(id: "np-\(item.id)", label: String(item.id.suffix(5)), value: np, series: "Avg NP"))
            }
            if let trend = item.trendNP {
                points.append(HistoryCategorySeriesPoint(id: "trend-\(item.id)", label: String(item.id.suffix(5)), value: trend, series: "Trend"))
            }
        }
        return points
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("📈 Trendy historyczne").font(.headline)
            if sessions.count < 3 {
                Text("Potrzebujesz więcej danych. Masz \(sessions.count) zapisanych sesji. Wgraj więcej plików treningowych aby zobaczyć trendy. Minimalna wymagana ilość: 3 sesje.")
                    .foregroundStyle(.secondary)
            } else if sessions.isEmpty {
                Text("Brak sesji w wybranym okresie.").foregroundStyle(.secondary)
            } else {
                if !weeklyTssPoints.isEmpty {
                    Text("📊 Power Progression").font(.subheadline)
                    Chart {
                        ForEach(weeklyTssPoints) { point in
                            BarMark(
                                x: .value("Tydzień", point.label),
                                y: .value("Weekly TSS", point.value)
                            )
                        }
                    }
                    .frame(height: 180)
                    Chart {
                        ForEach(weeklyNPPoints) { point in
                            LineMark(
                                x: .value("Tydzień", point.label),
                                y: .value("Avg NP (W)", point.value)
                            )
                            .symbol(.circle)
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 180)
                }

                Text("🏆 MMP Evolution").font(.subheadline)
                Text("5-min MMP").font(.caption)
                if data.hasMmp5m {
                    Chart {
                        ForEach(data.mmp5m) { point in
                            LineMark(x: .value("Data", point.date), y: .value("Watts", point.value))
                            PointMark(x: .value("Data", point.date), y: .value("Watts", point.value))
                        }
                    }
                    .frame(height: 170)
                } else {
                    Text("Za mało danych dla 5min MMP").font(.caption).foregroundStyle(.secondary)
                }
                Text("20-min MMP (≈FTP)").font(.caption)
                if data.hasMmp20m {
                    Chart {
                        ForEach(data.mmp20m) { point in
                            LineMark(x: .value("Data", point.date), y: .value("Watts", point.value))
                            PointMark(x: .value("Data", point.date), y: .value("Watts", point.value))
                        }
                    }
                    .frame(height: 170)
                } else {
                    Text("Za mało danych dla 20min MMP").font(.caption).foregroundStyle(.secondary)
                }

                if data.hasHrv {
                    Text("💓 HRV Trend").font(.subheadline)
                    Chart {
                        ForEach(data.hrv) { point in
                            LineMark(x: .value("Data", point.date), y: .value("RMSSD (ms)", point.value))
                                .foregroundStyle(by: .value("Seria", point.series))
                            PointMark(x: .value("Data", point.date), y: .value("RMSSD (ms)", point.value))
                                .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 170)
                }

                HStack(spacing: 8) {
                    HistoryMetricCard(title: "Total Sessions", value: "\(data.totalSessions)")
                    HistoryMetricCard(title: "Total TSS", value: historyFormat(data.totalTSS, 0))
                    HistoryMetricCard(title: "Total Hours", value: historyFormat(data.totalHours, 1))
                    HistoryMetricCard(title: "Avg Weekly TSS", value: historyFormat(data.avgWeeklyTSS, 0))
                }
            }
        }
    }
}

struct HistorySessionsView: View {
    let ride: Ride
    let settings: Settings
    let onLoad: (Ride) -> Void

    @StateObject private var model = HistorySessionsModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("📂 Historia treningów (SQLite)").font(.title2)
                HStack {
                    Picker("Zakres", selection: Binding(
                        get: { model.days },
                        set: { model.setDays($0) }
                    )) {
                        ForEach([30, 60, 90, 180, 365], id: \.self) { value in
                            Text("\(value) dni").tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("Odśwież") { model.load() }
                    Button("Wczytaj plik CSV") { model.showingImporter = true }
                    Button("Importuj folder CSV") { importFolder() }
                }
                Text("Baza: \(model.storeURL.path)").font(.caption2).foregroundStyle(.secondary)
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                if let message = model.importMessage {
                    Text(message).font(.callout)
                }
                if let message = model.importFolderResult {
                    Text(message).font(.callout)
                }

                Text("Sesje: \(model.sessions.count)").font(.headline)
                if model.sessions.isEmpty {
                    Text("Brak sesji w wybranym okresie.").foregroundStyle(.secondary)
                } else {
                    ForEach(model.sessions, id: \.id) { record in
                        HistorySessionRow(record: record) { model.delete(record) }
                    }
                }

                Divider()
                HistoryHistoricalTrendsSection(sessions: model.sessions, days: model.days)

                Divider()
                Text("💾 Kopia zapasowa danych").font(.headline)
                Text("Kopia zapisuje dane z katalogu \(HistoryPaths.baseDir.path) do archiwum ZIP.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Utwórz kopię zapasową") { model.createBackup() }
                    Button("Usuń starsze (zostaw 10)") { model.pruneBackups() }
                }
                if let info = model.infoMessage {
                    Text(info).font(.callout)
                }
                if model.backups.isEmpty {
                    Text("Brak kopii zapasowych.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(model.backups.prefix(10), id: \.self) { url in
                        Text(url.lastPathComponent).font(.caption)
                    }
                }
            }
            .padding()
        }
        .onAppear {
            model.load()
            model.refreshBackups()
        }
        .fileImporter(
            isPresented: $model.showingImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let loaded = try RideImporter.load(url)
                    onLoad(loaded)
                    model.importMessage = "Wczytano: \(loaded.name)"
                } catch {
                    model.importMessage = "Błąd wczytania: \(error.localizedDescription)"
                }
            case .failure(let error):
                model.importMessage = "Błąd: \(error.localizedDescription)"
            }
        }
    }

    private func importFolder() {
        DispatchQueue.global(qos: .userInitiated).async {
            let (success, fail, messages) = HistoryImport.importTrainingFolder(cp: settings.cp)
            DispatchQueue.main.async {
                var text = "Zaimportowano: \(success), nieudane: \(fail)"
                if let first = messages.first, success == 0 && fail == 0 {
                    text = first
                }
                model.importFolderResult = text
                model.load()
            }
        }
    }
}

// MARK: - Power trends tab (MMP over the season)

final class HistoryPowerTrendsModel: ObservableObject {
    @Published var sessions: [HistorySessionRecord] = []
    @Published var days: Int = 180
    @Published var errorMessage: String?

    private let storeURL: URL

    init(storeURL: URL? = nil) {
        self.storeURL = storeURL ?? HistoryPaths.dbURL
    }

    func load() {
        let selectedDays = days
        let url = storeURL
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let store = try HistorySessionStore(dbPath: url)
                let records = try store.getSessions(days: selectedDays)
                DispatchQueue.main.async {
                    self.sessions = records
                    self.errorMessage = nil
                }
            } catch {
                DispatchQueue.main.async { self.errorMessage = error.localizedDescription }
            }
        }
    }

    func setDays(_ value: Int) {
        days = value
        load()
    }
}

struct HistoryPowerTrendsView: View {
    @StateObject private var model = HistoryPowerTrendsModel()

    private static let dayOptions: [Int] = [90, 180, 365, 3650]

    private var data: HistoryPowerTrendsData {
        HistoryTrends.powerTrends(sessions: model.sessions)
    }

    private func dayLabel(_ value: Int) -> String {
        switch value {
        case 90: return "90 dni"
        case 180: return "6 miesięcy"
        case 365: return "1 rok"
        default: return "Całość"
        }
    }

    private func recordDetail(for item: HistoryPowerTrendMetric) -> String? {
        if let latest = item.latest, let best = item.best {
            let delta = latest - best
            return abs(delta) > 1 ? "rekord \(historyFormat(best, 0)) W" : "rekord"
        }
        if let best = item.best {
            return "rekord \(historyFormat(best, 0)) W"
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("📈 Krzywa mocy w czasie (MMP)").font(.title2)
                Text("Najlepsza średnia moc dla 5 s / 1 min / 5 min / 20 min z zapisanych sesji. Rosnące linie = poprawa formy w danym zakresie.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Zakres", selection: Binding(
                    get: { model.days },
                    set: { model.setDays($0) }
                )) {
                    ForEach(HistoryPowerTrendsView.dayOptions, id: \.self) { value in
                        Text(dayLabel(value)).tag(value)
                    }
                }
                .pickerStyle(.menu)
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                if data.isEmpty {
                    Text("Za mało danych. Wgraj co najmniej 2 sesje z mocą — najlepsze wysiłki (5 s / 1 / 5 / 20 min) zapisują się automatycznie i pojawią się tutaj.")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ForEach(data.metrics) { item in
                            let valueText: String = item.latest != nil ? "\(historyFormat(item.latest ?? 0, 0)) W" : "—"
                            HistoryMetricCard(
                                title: item.label,
                                value: valueText,
                                detail: recordDetail(for: item)
                            )
                        }
                    }
                    Chart {
                        ForEach(data.points) { point in
                            LineMark(
                                x: .value("Data", point.date),
                                y: .value("Moc [W]", point.value)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                            PointMark(
                                x: .value("Data", point.date),
                                y: .value("Moc [W]", point.value)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 320)
                }
                DisclosureGroup("ℹ️ Jak czytać") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• 5 s — moc neuromięśniowa / sprint.")
                        Text("• 1 min — pojemność beztlenowa.")
                        Text("• 5 min — VO₂max / moc tlenowa maksymalna.")
                        Text("• 20 min — proxy FTP (≈95% z 20-min).")
                        Text("Rekord = najlepszy wynik w wybranym zakresie; wartość = ostatnia sesja.")
                    }
                    .font(.caption)
                }
            }
            .padding()
        }
        .onAppear { model.load() }
    }
}

// MARK: - Notes tab

final class HistoryNotesModel: ObservableObject {
    let notesStore: HistoryTrainingNotes
    @Published var trainingFile: String = ""
    @Published var notes: [[String: Any]] = []
    @Published var timeMinuteText: String = "0"
    @Published var metric: String = "smo2"
    @Published var noteText: String = ""
    @Published var message: String?

    init(notesDir: URL? = nil) {
        self.notesStore = HistoryTrainingNotes(notesDir: notesDir)
    }

    func selectFile(_ name: String) {
        trainingFile = name
        reload()
    }

    func reload() {
        guard !trainingFile.isEmpty else { notes = []; return }
        notes = notesStore.notesList(trainingFile)
    }

    func addNote() {
        guard !trainingFile.isEmpty else { message = "Podaj nazwę pliku treningowego."; return }
        guard let minute = Double(timeMinuteText.replacingOccurrences(of: ",", with: ".")) else {
            message = "Nieprawidłowy czas (minuty)."
            return
        }
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            message = "Notatka nie może być pusta."
            return
        }
        _ = notesStore.addNote(trainingFile, timeMinute: minute, metric: metric, text: trimmed)
        noteText = ""
        message = nil
        reload()
    }

    func deleteNote(at index: Int) {
        _ = notesStore.deleteNote(trainingFile, noteIndex: index)
        reload()
    }
}

struct HistoryNotesView: View {
    let rideName: String
    @StateObject private var model = HistoryNotesModel()

    private static let metrics = ["smo2", "ventilation", "ogólne"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("📝 Notatki treningowe").font(.title2)
                Text("Pliki: \(model.notesStore.notesDir.path)").font(.caption2).foregroundStyle(.secondary)
                HStack {
                    Text("Plik treningowy:")
                    TextField("np. RampTest.csv", text: Binding(
                        get: { model.trainingFile },
                        set: { model.trainingFile = $0 }
                    ))
                    .frame(width: 260)
                    Button("Załaduj") { model.reload() }
                }
                Divider()
                Text("Dodaj notatkę").font(.headline)
                HStack {
                    Text("Czas [min]:")
                    TextField("0", text: $model.timeMinuteText).frame(width: 70)
                    Picker("Metryka", selection: $model.metric) {
                        ForEach(HistoryNotesView.metrics, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                    .frame(width: 160)
                    TextField("Treść notatki", text: $model.noteText).frame(minWidth: 220)
                    Button("Dodaj") { model.addNote() }
                }
                if let message = model.message {
                    Text(message).font(.caption).foregroundStyle(.orange)
                }
                Divider()
                Text("Notatki (\(model.notes.count))").font(.headline)
                if model.notes.isEmpty {
                    Text("Brak notatek dla tego pliku.").foregroundStyle(.secondary)
                } else {
                    ForEach(0..<model.notes.count, id: \.self) { index in
                        let note = model.notes[index]
                        let timeValue = HistoryJSON.double(note["time_minute"]) ?? 0
                        let metricValue = (note["metric"] as? String) ?? ""
                        let textValue = (note["text"] as? String) ?? ""
                        let stampValue = (note["timestamp"] as? String) ?? ""
                        HStack(alignment: .top) {
                            Text("\(historyFormat(timeValue, 1)) min · \(metricValue) · \(textValue)")
                            Spacer()
                            Text(stampValue).font(.caption2).foregroundStyle(.secondary)
                            Button("Usuń", role: .destructive) { model.deleteNote(at: index) }
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                    }
                }
            }
            .padding()
        }
        .onAppear {
            let name = rideName.trimmingCharacters(in: .whitespacesAndNewlines)
            model.selectFile(name.isEmpty ? "trening.csv" : name)
        }
    }
}

// MARK: - Social comparison tab

struct HistorySocialView: View {
    let settings: Settings

    private var ftp: Double {
        settings.ftp > 0 ? settings.ftp : settings.cp
    }

    private var vo2max: Double {
        settings.extra["vo2max"] ?? 0.0
    }

    private var age: Int {
        Int(settings.extra["rider_age"] ?? settings.extra["age"] ?? 30.0)
    }

    private var gender: String {
        let flag = settings.extra["is_male"] ?? 1.0
        return flag > 0.5 ? "M" : "F"
    }

    private var rankings: [HistoryPercentileRanking] {
        guard settings.weight > 0, ftp > 0 else { return [] }
        let service = HistoryComparisonService()
        return service.getSummaryRankings(
            ftp: ftp, weight: settings.weight, vo2max: vo2max, age: age, gender: gender
        )
    }

    private func percentColor(_ percentile: Double) -> Color {
        if percentile >= 90 { return Color(red: 0.0, green: 0.8, blue: 0.59) }
        if percentile >= 75 { return Color(red: 0.0, green: 0.83, blue: 1.0) }
        if percentile >= 50 { return Color(red: 1.0, green: 0.84, blue: 0.0) }
        if percentile >= 25 { return Color(red: 1.0, green: 0.55, blue: 0.0) }
        return Color(red: 1.0, green: 0.27, blue: 0.27)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("👥 Community Comparison").font(.title2)
                if settings.weight <= 0 || ftp <= 0 {
                    Text("Uzupełnij wagę i FTP w panelu bocznym aby zobaczyć porównanie.")
                } else if rankings.isEmpty {
                    Text("Brak danych do porównania.")
                } else {
                    ForEach(0..<rankings.count, id: \.self) { index in
                        let ranking = rankings[index]
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(ranking.metric): \(historyFormat(ranking.value, 2))").font(.headline)
                            ProgressView(value: min(max(ranking.percentile, 0), 100), total: 100)
                                .tint(percentColor(ranking.percentile))
                            Text("🏆 Kategoria: \(ranking.category)")
                            Text("📊 Lepszy od \(historyFormat(ranking.percentile, 0))% zawodników")
                            Text("Próba: n=\(ranking.sampleSize)").font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
                    }
                }
                Divider()
                Text("🏅 Kategorie Kolarskie").font(.headline)
                let ftpWkg = settings.weight > 0 ? ftp / settings.weight : 0
                ForEach(0..<HistoryComparisonService.cyclingCategories.count, id: \.self) { index in
                    let item = HistoryComparisonService.cyclingCategories[index]
                    let threshold = item.0
                    let name = item.1
                    let isCurrent = ftpWkg >= threshold
                    Text("\(isCurrent ? "✅" : "•") \(name) (≥\(historyFormat(threshold, 1)) W/kg)")
                        .foregroundStyle(isCurrent ? Color.green : Color.primary)
                }
                Divider()
                Text("ℹ️ Prywatność: Wszystkie porównania są wykonywane lokalnie. Twoje dane nie są wysyłane na zewnętrzne serwery. Percentyle oparte są na opublikowanych badaniach naukowych.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
