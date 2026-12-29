import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Tab catalog (mirrors modules/ui/tab_config.py + tab_layout.py labels)

enum AKDTabCatalog {
    static let labels: [String: String] = [
        "report": "📋 Raport z KPI",
        "summary": "📊 Podsumowanie",
        "power": "🔋 Power",
        "biomech": "🦵 Biomech",
        "model": "📐 Model",
        "heart_rate": "❤️ HR",
        "hemo": "🧬 Hematology",
        "drift_maps": "📈 Drift Maps",
        "tte": "⏱️ TTE",
        "power_trends": "📈 Moc w czasie",
        "nutrition": "🍎 Nutrition",
        "training_distribution": "📊 Training Distribution",
        "intervals": "🔁 Intervals",
        "fueling": "🍎 Fueling",
        "ai_coach": "🤖 AI Coach",
        "hrv": "💓 HRV",
        "smo2": "🩸 SmO2",
        "vent": "🫁 Ventilation",
        "thermal": "🌡️ Thermal",
        "heat_strain": "🔥 Heat Strain",
        "aerobic_efficiency": "♻️ Aerobic Efficiency",
        "history": "📚 Historia sesji",
        "notes": "📝 Notatki",
        "intervals_icu": "🔗 Intervals.icu",
        "social": "👥 Porównanie"
    ]

    static let intelligenceIds: Set<String> = [
        "nutrition", "training_distribution", "intervals", "fueling", "ai_coach"
    ]

    static let performanceIds: Set<String> = [
        "power", "biomech", "model", "heart_rate", "hemo", "drift_maps", "tte", "power_trends"
    ]

    static let physiologyIds: Set<String> = [
        "hrv", "smo2", "vent", "thermal", "heat_strain", "aerobic_efficiency"
    ]

    static func label(_ id: String) -> String {
        return labels[id] ?? id
    }

    /// Stable identity of a screen, regardless of whether the packet exposes an
    /// English tab id (Performance) or a Polish label (Physiology).
    static func canonicalKey(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("smo2") { return "smo2" }
        if lower.contains("wentyl") || lower.contains("vent") { return "vent" }
        if lower.contains("heat") { return "heat_strain" }
        if lower.contains("term") || lower.contains("thermal") { return "thermal" }
        if lower.contains("hrv") { return "hrv" }
        if lower.contains("efektywn") || lower.contains("aerobic") { return "aerobic_efficiency" }
        if lower.contains("hemat") || lower.contains("hemo") { return "hemo" }
        if lower.contains("odżyw") || lower.contains("odzyw") || lower.contains("nutrition") { return "nutrition" }
        if lower.contains("fueling") { return "fueling" }
        if lower.contains("test") || lower.contains("prog") || lower.contains("próg") || lower.contains("threshold") { return "thresholds" }
        if lower == "intervals_icu" || lower.contains("intervals.icu") { return "intervals_icu" }
        if lower.contains("intervals") { return "intervals" }
        if lower.contains("ai coach") { return "ai_coach" }
        if lower.contains("moc w czasie") || lower.contains("power trends") || lower == "power_trends" { return "power_trends" }
        if lower.contains("power") || lower.contains("moc") { return "power" }
        if lower.contains("biomech") { return "biomech" }
        if lower.contains("model") { return "model" }
        if lower == "heart_rate" || lower.contains("❤️ hr") || lower.contains("heart rate") || lower.contains("tętno") { return "heart_rate" }
        if lower.contains("drift") { return "drift_maps" }
        if lower.contains("tte") { return "tte" }
        if lower.contains("distribution") { return "training_distribution" }
        if lower == "hrv" { return "hrv" }
        if lower == "history" { return "history" }
        if lower == "notes" { return "notes" }
        if lower == "social" { return "social" }
        return lower.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func group(for raw: String, owner: String) -> String {
        let lower = raw.lowercased()
        let key = canonicalKey(raw)
        if key == "training_distribution" || key == "nutrition" || key == "fueling"
            || key == "intervals" || key == "ai_coach" {
            return "intelligence"
        }
        if key == "smo2" || key == "vent" || key == "thermal" || key == "heat_strain"
            || key == "hrv" || key == "aerobic_efficiency" || key == "thresholds" {
            return "physiology"
        }
        if key == "power" || key == "biomech" || key == "model" || key == "heart_rate"
            || key == "hemo" || key == "drift_maps" || key == "tte" || key == "power_trends" {
            return "performance"
        }
        if lower.contains("odżyw") || lower.contains("odzyw") { return "intelligence" }
        if lower.contains("hemat") || lower.contains("hemo") { return "performance" }
        return owner
    }

    struct RoutedTab {
        var rawId: String
        var routeId: String
        var group: String // "performance" | "intelligence" | "physiology"
    }

    static func routedTabs() -> [RoutedTab] {
        var routes: [String: RoutedTab] = [:]
        var seen = Set<String>()
        let physKeys = Set(Physiology.tabs.map { canonicalKey($0) })

        for raw in Performance.tabs {
            let key = canonicalKey(raw)
            let targetGroup = group(for: raw, owner: "performance")
            // Physiology implements HRV and aerobic efficiency; avoid duplicate screens.
            if targetGroup == "physiology" && physKeys.contains(key) { continue }
            if seen.contains(key) { continue }
            seen.insert(key)
            routes[key] = RoutedTab(rawId: raw, routeId: "perf:\(raw)", group: targetGroup)
        }
        for raw in Physiology.tabs {
            let key = canonicalKey(raw)
            if seen.contains(key) { continue }
            seen.insert(key)
            let targetGroup = group(for: raw, owner: "physiology")
            routes[key] = RoutedTab(rawId: raw, routeId: "phys:\(raw)", group: targetGroup)
        }
        for raw in History.tabs {
            let key = canonicalKey(raw)
            if seen.contains(key) { continue }
            let targetGroup = group(for: raw, owner: "history")
            guard ["performance", "intelligence", "physiology"].contains(targetGroup) else { continue }
            seen.insert(key)
            routes[key] = RoutedTab(rawId: raw, routeId: "hist:\(raw)", group: targetGroup)
        }

        // Python `modules/ui/tab_layout.py` baseline order (4 groups, 21 tabs).
        let groups: [(String, [String])] = [
            ("performance", [
                "power", "biomech", "model", "heart_rate", "hemo",
                "drift_maps", "tte", "power_trends",
            ]),
            ("intelligence", [
                "nutrition", "training_distribution", "intervals", "fueling", "ai_coach",
            ]),
            ("physiology", [
                "hrv", "smo2", "vent", "thermal", "heat_strain", "aerobic_efficiency",
            ]),
        ]
        var out: [RoutedTab] = []
        for (group, order) in groups {
            for key in order {
                if let route = routes[key], route.group == group {
                    out.append(route)
                }
            }
        }
        return out
    }

    static func sidebarSections() -> [AKDSidebarSection] {
        let routed = routedTabs()
        func items(for group: String) -> [AKDSidebarItem] {
            return routed.filter { $0.group == group }
                .map {
                    AKDSidebarItem(
                        id: $0.routeId,
                        label: label(canonicalKey($0.rawId))
                    )
                }
        }
        return [
            AKDSidebarSection(title: "📊 Overview", items: [
                AKDSidebarItem(id: "report", label: label("report")),
                AKDSidebarItem(id: "summary", label: label("summary"))
            ]),
            AKDSidebarSection(title: "⚡ Performance", items: items(for: "performance")),
            AKDSidebarSection(title: "🧠 Intelligence", items: items(for: "intelligence")),
            AKDSidebarSection(title: "🫀 Physiology", items: items(for: "physiology"))
        ]
    }
}

// MARK: - Session model (state + cached computations)

final class AKDSessionModel: ObservableObject {
    @Published var settings: Settings = Settings()
    @Published var ride: Ride = Ride(columns: [:], name: "")
    @Published var hasRide: Bool = false
    @Published var selection: String = "report"
    @Published var showSettings: Bool = false
    @Published var statusMessage: String? = nil
    @Published var statusIsError: Bool = false

    private var cacheValid = false
    private var cachedRide: Ride? = nil
    private var cachedSettings: Settings? = nil
    private var cachedPipeline: AKDPipelineResult = .empty
    private var cachedReport: AKDReportData? = nil
    private var cachedSummary: AKDSummaryData? = nil

    private let historyStore: HistorySessionStore?
    private let modelURL: URL?
    private var defaultHistoryStore: HistorySessionStore? = nil
    private var currentFileHash: String = ""
    private var autosavedKey: String? = nil

    init(historyStore: HistorySessionStore? = nil, modelURL: URL? = nil) {
        self.historyStore = historyStore
        self.modelURL = modelURL
    }

    private func ensureCache() {
        if cacheValid, let cr = cachedRide, let cs = cachedSettings, cr == ride, cs == settings {
            return
        }
        let pipeline = AKDPipeline.run(
            ride: ride, hasRide: hasRide, settings: settings, modelURL: modelURL
        )
        cachedPipeline = pipeline
        cachedReport = nil
        cachedSummary = nil
        cachedRide = ride
        cachedSettings = settings
        cacheValid = true
        autosaveIfNeeded(pipeline)
    }

    private func autosaveIfNeeded(_ pipeline: AKDPipelineResult) {
        guard hasRide, !currentFileHash.isEmpty, pipeline.processed.n > 0 else { return }
        guard CoreDataValidation.validate(ride).isValid else { return }
        let key = [
            currentFileHash,
            String(settings.cp),
            String(settings.wPrime),
            String(settings.weight),
            String(settings.extra["vt1_watts"] ?? 0),
            String(settings.extra["vt2_watts"] ?? 0)
        ].joined(separator: "|")
        if autosavedKey == key { return }
        do {
            let record = AKDSessionAutosave.record(
                fileName: ride.name, fileHash: currentFileHash, pipeline: pipeline
            )
            let store: HistorySessionStore
            if let historyStore {
                store = historyStore
            } else if let existing = defaultHistoryStore {
                store = existing
            } else {
                let created = try HistorySessionStore()
                defaultHistoryStore = created
                store = created
            }
            try store.addSession(record)
            autosavedKey = key
        } catch {
            // app.py logs auto-save failures and keeps the imported session loaded.
        }
    }

    private func invalidate() {
        cacheValid = false
        cachedReport = nil
        cachedSummary = nil
    }

    var pipeline: AKDPipelineResult {
        ensureCache()
        return cachedPipeline
    }

    var reportData: AKDReportData {
        ensureCache()
        if let r = cachedReport { return r }
        let r = AKDReportBuilder.build(pipeline: cachedPipeline, settings: settings)
        cachedReport = r
        return r
    }

    var summaryData: AKDSummaryData {
        ensureCache()
        if let s = cachedSummary { return s }
        let s = AKDSummaryBuilder.build(pipeline: cachedPipeline, settings: settings)
        cachedSummary = s
        return s
    }

    // MARK: Import

    func openImportPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .data]
        if panel.runModal() == .OK, let url = panel.url {
            load(url: url)
        }
    }

    func load(url: URL) {
        do {
            var loaded = try RideImporter.load(url)
            if loaded.name.isEmpty {
                loaded.name = url.lastPathComponent
            }
            let validation = CoreDataValidation.validate(loaded)
            guard validation.isValid else {
                self.statusMessage = "Błąd analizy: \(validation.message)"
                self.statusIsError = true
                return
            }
            let data = try Data(contentsOf: url)
            self.ride = loaded
            self.hasRide = true
            self.currentFileHash = AKDSessionAutosave.md5Hex(data)
            self.autosavedKey = nil
            self.selection = "report"
            self.statusMessage = "Wczytano: \(loaded.name)"
            self.statusIsError = false
            invalidate()
            _ = pipeline
        } catch {
            self.statusMessage = "Nie udało się wczytać pliku: \(error.localizedDescription)"
            self.statusIsError = true
        }
    }

    func setRide(_ r: Ride) {
        if r.columns.isEmpty && r.name.isEmpty { return }
        self.ride = r
        self.hasRide = true
        self.currentFileHash = ""
        self.autosavedKey = nil
        self.statusMessage = "Załadowano sesję: \(r.name)"
        self.statusIsError = false
        invalidate()
        if self.selection == "report" || self.selection == "summary" { return }
        // keep the current tab (onLoad usually comes from History or a tab action)
    }

    /// Data for a Physiology tab: Python passes `df_plot` (processed, 1 s resampled)
    /// to every physiology screen except HRV, which gets raw `df_raw`.
    func rideForPhysiologyTab(_ tab: String) -> Ride {
        if AKDTabCatalog.canonicalKey(tab) == "hrv" {
            return ride
        }
        return pipeline.physiologyRide
    }

    // MARK: Export

    func exportPDF() {
        ensureCache()
        let summary = summaryData
        let bytes = AKDPDF.buildSummaryPDF(
            pipeline: cachedPipeline, summary: summary, settings: settings, fileName: ride.name
        )
        if bytes.isEmpty {
            statusMessage = "Nie udało się wygenerować PDF."
            statusIsError = true
            return
        }
        let base = ride.name.isEmpty ? "raport" : "raport_\(ride.name)"
        let name = base.lowercased().hasSuffix(".pdf") ? base : "\(base).pdf"
        let saved = AKDPDF.save(data: bytes, defaultName: name)
        statusMessage = saved ? "Zapisano \(name)." : "Anulowano eksport PDF."
        statusIsError = false
    }

    func exportCSV() {
        let keys = ride.columns.keys.sorted()
        if keys.isEmpty {
            statusMessage = "Brak danych do eksportu."
            statusIsError = true
            return
        }
        var lines: [String] = [keys.joined(separator: ",")]
        let rowCount = ride.columns.values.map { $0.count }.max() ?? 0
        for i in 0..<rowCount {
            var row: [String] = []
            for k in keys {
                let vals = ride.columns[k] ?? []
                if i < vals.count {
                    let v = vals[i]
                    row.append(v.isNaN ? "" : String(v))
                } else {
                    row.append("")
                }
            }
            lines.append(row.joined(separator: ","))
        }
        let data = Data(lines.joined(separator: "\n").utf8)
        let base = ride.name.isEmpty ? "dane" : "dane_\(ride.name)"
        let name = base.lowercased().hasSuffix(".csv") ? base : "\(base).csv"
        let saved = AKDPDF.save(data: data, defaultName: name)
        statusMessage = saved ? "Zapisano \(name)." : "Anulowano eksport CSV."
        statusIsError = false
    }
}

// MARK: - App entry point

@main
struct AKDesktopApp: App {
    @StateObject private var model = AKDSessionModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Analiza Kolarska") {
            AKDRootView(model: model)
        }
        .defaultSize(width: 1360, height: 900)
    }
}

// MARK: - App delegate — naprawia ponowne otwarcie okna po zamknięciu krzyżykiem i kliknięciu w ikonę Dock.

/// Singleton przechowujący referencję do głównego okna aplikacji.
@MainActor
final class WindowManager: ObservableObject, @unchecked Sendable {
    static let shared = WindowManager()
    var mainWindow: NSWindow?
}

/// Delegat aplikacji macOS — przywraca okno po ponownym kliknięciu w Dock i unika zakończenia aplikacji po zamknięciu ostatniego okna.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.windows.first?.isReleasedWhenClosed = false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = WindowManager.shared.mainWindow {
            window.makeKeyAndOrderFront(nil)
            return true
        } else if !flag {
            return true
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

// MARK: - Root layout

@MainActor
struct AKDRootView: View {
    @ObservedObject var model: AKDSessionModel

    var body: some View {
        HStack(spacing: 0) {
            AKDSidebarView(model: model)
            Rectangle()
                .fill(AKDColors.border)
                .frame(width: 1)
            VStack(spacing: 0) {
                if model.hasRide {
                    AKDStickyHeaderView(pipeline: model.pipeline)
                    Rectangle()
                        .fill(AKDColors.border)
                        .frame(height: 1)
                }
                detailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(AKDColors.background)
        }
        .onAppear {
            // Zapisz referencję do głównego okna, aby można je było przywrócić
            // po zamknięciu krzyżykiem i ponownym kliknięciu w ikonę Dock.
            WindowManager.shared.mainWindow = NSApp.windows.first
            WindowManager.shared.mainWindow?.isReleasedWhenClosed = false
        }
        .frame(minWidth: 1080, minHeight: 720)
        .background(AKDColors.background)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showSettings) {
            AKDSettingsSheet(model: model)
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
            handleDrop(providers)
        }
    }

    @ViewBuilder
    private var detailView: some View {
        let sel = model.selection
        if sel == "report" {
            if model.hasRide {
                AKDReportTabView(data: model.reportData)
            } else {
                AKDDropEmptyView(model: model, message: "Wgraj plik CSV / TXT, aby zobaczyć raport KPI.")
            }
        } else if sel == "summary" {
            if model.hasRide {
                AKDSummaryTabView(
                    data: model.summaryData,
                    pipeline: model.pipeline,
                    settings: model.settings,
                    fileName: model.ride.name
                )
            } else {
                AKDDropEmptyView(model: model, message: "Wgraj plik CSV / TXT, aby zobaczyć podsumowanie.")
            }
        } else if sel.hasPrefix("perf:") {
            let tab = String(sel.dropFirst("perf:".count))
            if model.hasRide {
                Performance.view(tab, ride: model.ride, settings: model.settings, onLoad: { r in
                    model.setRide(r)
                })
                .id(model.ride.name)
            } else {
                AKDDropEmptyView(model: model, message: "Wgraj plik CSV / TXT, aby zobaczyć zakładkę \(AKDTabCatalog.label(tab)).")
            }
        } else if sel.hasPrefix("phys:") {
            let tab = String(sel.dropFirst("phys:".count))
            if model.hasRide {
                Physiology.view(tab, ride: model.rideForPhysiologyTab(tab), settings: model.settings, onLoad: { r in
                    model.setRide(r)
                })
                .id(model.ride.name)
            } else {
                AKDDropEmptyView(model: model, message: "Wgraj plik CSV / TXT, aby zobaczyć zakładkę \(AKDTabCatalog.label(tab)).")
            }
        } else if sel.hasPrefix("hist:") {
            let tab = String(sel.dropFirst("hist:".count))
            History.view(
                tab,
                ride: model.hasRide ? model.ride : Ride(columns: [:], name: ""),
                settings: model.settings,
                onLoad: { r in model.setRide(r) }
            )
        } else {
            AKDDropEmptyView(model: model, message: "Wgraj plik CSV / TXT, aby rozpocząć analizę.")
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data = data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async {
                    model.load(url: url)
                }
            }
            return true
        }
        return false
    }
}

// MARK: - Sidebar

struct AKDSidebarItem: Identifiable {
    let id: String
    let label: String
}

struct AKDSidebarSection: Identifiable {
    let title: String
    let items: [AKDSidebarItem]
    var id: String { title }
}

struct AKDSidebarView: View {
    @ObservedObject var model: AKDSessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    brand
                    importSection
                    ForEach(AKDTabCatalog.sidebarSections()) { sec in
                        self.section(title: sec.title, items: sec.items)
                    }
                }
                .padding(14)
            }
            Rectangle().fill(AKDColors.border).frame(height: 1)
            bottomBar
        }
        .frame(width: 264)
        .background(AKDColors.sidebar)
    }

    private var brand: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("🚴 Analiza Kolarska")
                .font(.title3.bold())
                .foregroundStyle(AKDColors.textPrimary)
            Text("Port macOS")
                .font(.caption)
                .foregroundStyle(AKDColors.textSecondary)
        }
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                model.openImportPanel()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.badge.plus")
                    Text("Wgraj plik (CSV / TXT)")
                        .lineLimit(1)
                }
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AKDColors.accent.opacity(0.18))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AKDColors.accent.opacity(0.6), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(AKDColors.textPrimary)
            }
            .buttonStyle(.plain)

            if model.hasRide {
                Text("📄 \(model.ride.name)")
                    .font(.caption)
                    .foregroundStyle(AKDColors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let msg = model.statusMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(model.statusIsError ? AKDColors.bad : AKDColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func section(title: String, items: [AKDSidebarItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(AKDColors.textSecondary)
                .padding(.leading, 4)
            if items.isEmpty {
                Text("Brak zakładek")
                    .font(.caption2)
                    .foregroundStyle(AKDColors.textSecondary.opacity(0.7))
                    .padding(.leading, 10)
            }
            ForEach(items) { item in
                Button {
                    model.selection = item.id
                } label: {
                    sidebarRow(item)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sidebarRow(_ item: AKDSidebarItem) -> some View {
        let isSelected: Bool = model.selection == item.id
        let background: Color = isSelected ? AKDColors.accent.opacity(0.28) : Color.clear
        let border: Color = isSelected ? AKDColors.accent.opacity(0.7) : Color.clear
        let foreground: Color = isSelected ? AKDColors.textPrimary : AKDColors.textSecondary
        return HStack {
            Text(item.label)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(foreground)
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                model.showSettings = true
            } label: {
                Label("Ustawienia", systemImage: "gearshape")
                    .font(.callout)
            }
            .buttonStyle(.plain)
            .foregroundStyle(AKDColors.textPrimary)

            Spacer()

            Menu {
                Button("📄 Raport PDF") { model.exportPDF() }
                    .disabled(!model.hasRide)
                Button("📊 Dane CSV") { model.exportCSV() }
                    .disabled(!model.hasRide)
            } label: {
                Label("Eksport", systemImage: "square.and.arrow.up")
                    .font(.callout)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(!model.hasRide)
            .foregroundStyle(model.hasRide ? AKDColors.textPrimary : AKDColors.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Sticky header (app.py header + services/session_orchestrator.py)

struct AKDStickyHeaderView: View {
    let pipeline: AKDPipelineResult

    private var avgSmo2: Double {
        let v = pipeline.processed.col("smo2")
        return AKDCalculations.meanOrZero(v)
    }

    private var durationMin: Double {
        return Double(pipeline.processed.n) / 60.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                chip("NP (Norm. Power)", "\(AKDFmt.f0(pipeline.header.np)) W")
                chip("TSS", "\(AKDFmt.f0(pipeline.header.tss))", caption: "IF: \(AKDFmt.f2(pipeline.header.ifFactor))")
                chip("Praca [kJ]", AKDFmt.f0(pipeline.header.workKj))
                Rectangle().fill(AKDColors.border).frame(width: 1, height: 26)
                chip("Śr. moc", "\(AKDFmt.f0(pipeline.metrics.avgWatts)) W")
                chip("Śr. HR", "\(AKDFmt.f0(pipeline.metrics.avgHR)) bpm")
                chip("Śr. SmO2", "\(AKDFmt.f1(avgSmo2))%")
                chip("Kadencja", "\(AKDFmt.f0(pipeline.metrics.avgCadence)) RPM")
                chip("VE", "\(AKDFmt.f1(pipeline.metrics.avgVent)) L/min")
                chip("Czas", "\(AKDFmt.f1(durationMin)) min")
                Spacer(minLength: 0)
            }
            sessionBadge
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AKDColors.sidebar)
    }

    private func chip(_ title: String, _ value: String, caption: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(AKDColors.textSecondary)
            HStack(spacing: 4) {
                Text(value)
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AKDColors.textPrimary)
                if let c = caption {
                    Text(c)
                        .font(.caption2)
                        .foregroundStyle(AKDColors.textSecondary)
                }
            }
        }
    }

    private var sessionBadge: some View {
        let type = pipeline.sessionType
        let cls = pipeline.rampClassification
        let text: String
        let colorHex: String
        switch type {
        case .rampTest:
            if let c = cls {
                text = "Rozpoznano: Ramp Test (confidence: \(AKDFmt.f2(c.confidence)))"
            } else {
                text = "Rozpoznano: Ramp Test"
            }
            colorHex = "#2ecc71"
        case .rampTestConditional:
            if let c = cls {
                text = "Rozpoznano: Ramp Test (warunkowo) (confidence: \(AKDFmt.f2(c.confidence)))"
            } else {
                text = "Rozpoznano: Ramp Test (warunkowo)"
            }
            colorHex = "#f1c40f"
        case .training:
            if let c = cls, !c.isRamp {
                text = "Sesja treningowa – analiza badawcza pominięta"
            } else {
                text = "Rozpoznano: Sesja treningowa"
            }
            colorHex = "#3498db"
        case .unknown:
            text = "Typ sesji: \(type.displayName)"
            colorHex = "#95a5a6"
        }
        let color = Color(akdHex: colorHex)
        return HStack(spacing: 6) {
            Text(type.emoji)
            Text(text)
                .font(.callout.weight(.medium))
                .foregroundStyle(AKDColors.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(color.opacity(0.22))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.5), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Empty / drop state

struct AKDDropEmptyView: View {
    @ObservedObject var model: AKDSessionModel
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Text("🚴")
                .font(.system(size: 56))
            Text("Analiza Kolarska")
                .font(.largeTitle.bold())
                .foregroundStyle(AKDColors.textPrimary)
            Text(message)
                .font(.title3)
                .foregroundStyle(AKDColors.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                model.openImportPanel()
            } label: {
                Label("Wgraj plik (CSV / TXT)", systemImage: "folder.badge.plus")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            Text("Możesz też przeciągnąć plik CSV / TXT na okno.")
                .font(.callout)
                .foregroundStyle(AKDColors.textSecondary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AKDColors.background)
    }
}

// MARK: - Settings sheet (Core SettingsView)

struct AKDSettingsSheet: View {
    @ObservedObject var model: AKDSessionModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("⚙️ Ustawienia Zawodnika")
                    .font(.title2.bold())
                    .foregroundStyle(AKDColors.textPrimary)
                Spacer()
                Button("Zamknij") {
                    model.showSettings = false
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Rectangle().fill(AKDColors.border).frame(height: 1)
            SettingsView(settings: $model.settings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 540, minHeight: 480)
        .background(AKDColors.background)
        .preferredColorScheme(.dark)
    }
}
