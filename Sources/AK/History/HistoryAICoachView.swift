import SwiftUI
import Charts
import Combine

struct HistoryXYSeriesPoint: Identifiable {
    let id: String
    let x: Double
    let y: Double
    let series: String
}

struct HistoryCardiacDriftResult {
    let efFirst: Double
    let efSecond: Double
    let decouplingPct: Double
}

/// AI Coach cardiac-drift calculation (last 10+ minutes above 50 W, halves EF).
func historyCardiacDrift(_ table: HistoryTable) -> HistoryCardiacDriftResult? {
    guard table.has("heartrate_smooth"), table.has("watts") else { return nil }
    var active: [Int] = []
    for index in 0..<table.count {
        let watts = table.value("watts", at: index)
        if watts > 50.0 { active.append(index) }
    }
    if active.count <= 600 { return nil }
    let mid = active.count / 2
    let first = Array(active[..<mid])
    let second = Array(active[mid...])
    let wattsFirst = HistoryMath.nanMean(first.map { table.value("watts", at: $0) })
    let hrFirst = HistoryMath.nanMean(first.map { table.value("heartrate_smooth", at: $0) })
    let wattsSecond = HistoryMath.nanMean(second.map { table.value("watts", at: $0) })
    let hrSecond = HistoryMath.nanMean(second.map { table.value("heartrate_smooth", at: $0) })
    let efFirst = wattsFirst / max(1.0, hrFirst)
    let efSecond = wattsSecond / max(1.0, hrSecond)
    let decoupling = efFirst > 0 ? ((efFirst - efSecond) / efFirst) * 100.0 : 0.0
    return HistoryCardiacDriftResult(
        efFirst: efFirst, efSecond: efSecond, decouplingPct: decoupling
    )
}

enum HistoryAICoachErrorMapper {
    static let trainingFallback = "Nie udało się wytrenować modelu. Spróbuj ponownie."
    static let modelLoadFallback = "Nie udało się wczytać modelu. Zostanie utworzony nowy model."

    static func trainingMessage(for error: Error) -> String {
        return safeKnownMessage(for: error) ?? trainingFallback
    }

    static func modelLoadMessage(for error: Error) -> String {
        return safeKnownMessage(for: error) ?? modelLoadFallback
    }

    private static func safeKnownMessage(for error: Error) -> String? {
        let text: String?
        if let ml = error as? HistoryMLError {
            text = ml.errorDescription
        } else if let npz = error as? HistoryNPZError {
            text = npz.errorDescription
        } else {
            text = nil
        }
        guard let text, !text.isEmpty,
              !text.replacingOccurrences(of: "NPZ/NPY", with: "").contains("/"),
              !text.contains("\\") else {
            return nil
        }
        return text
    }
}

final class HistoryAICoachModel: ObservableObject {
    @Published var processed: HistoryTable?
    @Published var history: [HistoryBrainEntry] = []
    @Published var prediction: [Double]?
    @Published var status: String = ""
    @Published var progress: Double = 0
    @Published var isTraining = false
    @Published var message: String?
    @Published var errorMessage: String?

    let modelURL: URL
    let historyURL: URL

    init(modelURL: URL? = nil, historyURL: URL? = nil) {
        self.modelURL = modelURL ?? HistoryPaths.modelURL
        self.historyURL = historyURL ?? HistoryPaths.brainHistoryURL
    }

    func loadHistoryOnly() {
        let url = historyURL
        DispatchQueue.global(qos: .userInitiated).async {
            let entries = HistoryML.loadHistory(url: url)
            DispatchQueue.main.async { self.history = entries }
        }
    }

    func load(ride: Ride) {
        loadHistoryOnly()
        let rowCount = ride.columns.values.map(\.count).max() ?? 0
        guard rowCount > 0 else {
            processed = nil
            prediction = nil
            return
        }
        let modelURL = self.modelURL
        DispatchQueue.global(qos: .userInitiated).async {
            let table = HistoryProcessing.processedDisplay(from: ride)
            let prediction = HistoryML.predictOnly(table: table, modelURL: modelURL)
            DispatchQueue.main.async {
                self.processed = table
                self.prediction = prediction
            }
        }
    }

    func train(ride: Ride) {
        guard !isTraining else { return }
        let rowCount = ride.columns.values.map(\.count).max() ?? 0
        guard rowCount > 0 else {
            errorMessage = "Najpierw wgraj plik treningowy."
            return
        }
        isTraining = true
        progress = 0
        status = "Przygotowanie..."
        message = nil
        errorMessage = nil

        let modelURL = self.modelURL
        let historyURL = self.historyURL
        DispatchQueue.global(qos: .userInitiated).async {
            let table = HistoryProcessing.processedDisplay(from: ride)
            var callback = HistoryTrainingCallback()
            callback.onStatus = { [weak self] text in
                DispatchQueue.main.async { self?.status = text }
            }
            callback.onProgress = { [weak self] current, total in
                DispatchQueue.main.async {
                    self?.progress = total > 0 ? min(Double(current) / Double(total), 1.0) : 0.0
                }
            }
            callback.onError = { [weak self] error in
                DispatchQueue.main.async {
                    self?.errorMessage = HistoryAICoachErrorMapper.modelLoadMessage(for: error)
                }
            }
            do {
                let result = try HistoryML.trainCyclingBrain(
                    table: table,
                    epochs: 200,
                    callback: callback,
                    modelURL: modelURL,
                    historyURL: historyURL
                )
                let prediction = HistoryML.predictOnly(table: table, modelURL: modelURL)
                DispatchQueue.main.async {
                    self.processed = table
                    self.history = result.history
                    self.prediction = prediction
                    self.isTraining = false
                    self.status = ""
                    self.progress = 1.0
                    let baseText = result.hrBase.map { historyFormat($0, 1) } ?? "N/A"
                    let threshText = result.hrThresh.map { historyFormat($0, 1) } ?? "N/A"
                    self.message = "✅ Trening Zakończony! Baza: \(baseText), Próg: \(threshText)"
                    self.errorMessage = nil
                }
            } catch {
                DispatchQueue.main.async {
                    self.isTraining = false
                    self.status = ""
                    self.errorMessage = HistoryAICoachErrorMapper.trainingMessage(for: error)
                }
            }
        }
    }
}

struct HistoryAICoachView: View {
    static let title = "🧠 AI Neural Coach (CPU Swift)"

    let ride: Ride
    let settings: Settings

    @StateObject private var model = HistoryAICoachModel()

    private var basePower: Int {
        settings.cp > 0 ? Int(settings.cp * 0.75) : 280
    }

    private var thresholdPower: Int {
        settings.cp > 0 ? Int(settings.cp * 0.95) : 360
    }

    private var hasRide: Bool {
        (ride.columns.values.map(\.count).max() ?? 0) > 0
    }

    private var lastValues: (base: Double?, thresh: Double?) {
        HistoryML.lastHistoryValues(model.history)
    }

    private var historyPoints: [HistoryXYSeriesPoint] {
        var points: [HistoryXYSeriesPoint] = []
        for (index, entry) in model.history.enumerated() {
            let x = Double(index + 1)
            if let base = entry.hrBase {
                points.append(HistoryXYSeriesPoint(
                    id: "base-\(index)", x: x, y: base, series: "Baza (\(basePower)W)"
                ))
            }
            if let thresh = entry.hrThresh {
                points.append(HistoryXYSeriesPoint(
                    id: "thresh-\(index)", x: x, y: thresh, series: "Próg (\(thresholdPower)W)"
                ))
            }
        }
        return points
    }

    private var comparisonPoints: [HistoryXYSeriesPoint] {
        guard let prediction = model.prediction,
              let table = model.processed,
              table.has("heartrate_smooth"),
              table.has("time_min") else { return [] }
        var points: [HistoryXYSeriesPoint] = []
        let n = min(table.count, prediction.count)
        for i in 0..<n {
            let x = table.value("time_min", at: i)
            let actual = table.value("heartrate_smooth", at: i)
            if x.isFinite && actual.isFinite {
                points.append(HistoryXYSeriesPoint(
                    id: "actual-\(i)", x: x, y: actual, series: "Rzeczywiste HR"
                ))
            }
            let predicted = prediction[i]
            if x.isFinite && predicted.isFinite {
                points.append(HistoryXYSeriesPoint(
                    id: "ai-\(i)", x: x, y: predicted, series: "AI Model HR (Oczekiwane)"
                ))
            }
        }
        return points
    }

    private var averageDiff: Double? {
        guard let prediction = model.prediction,
              let table = model.processed,
              table.has("heartrate_smooth") else { return nil }
        let n = min(table.count, prediction.count)
        var diffs: [Double] = []
        for i in 0..<n {
            let actual = table.value("heartrate_smooth", at: i)
            if actual.isFinite && prediction[i].isFinite {
                diffs.append(actual - prediction[i])
            }
        }
        let mean = HistoryMath.nanMean(diffs)
        return mean.isNaN ? nil : mean
    }

    private var driftResult: HistoryCardiacDriftResult? {
        guard let table = model.processed else { return nil }
        return historyCardiacDrift(table)
    }

    private func diffAssessment(_ averageDiff: Double) -> (text: String, color: Color) {
        if averageDiff > 3 {
            return (
                "⚠️ Wysoki Dryf Dnia (+\(historyFormat(averageDiff, 1)) bpm): Twoje tętno było wyższe niż model oczekiwał dla tej mocy. Możliwe zmęczenie, choroba lub upał.",
                .orange
            )
        }
        if averageDiff < -3 {
            return (
                "✅ Dzień Konia (\(historyFormat(averageDiff, 1)) bpm): Tętno niższe niż zazwyczaj. Świetna dyspozycja!",
                .green
            )
        }
        return (
            "🆗 Norma (\(historyFormat(averageDiff, 1)) bpm): Reakcja serca zgodna z Twoim profilem historycznym.",
            .blue
        )
    }

    private func driftAssessment(_ decoupling: Double) -> (text: String, color: Color) {
        if decoupling > 10 {
            return (
                "⚠️ Wysoki cardiac drift (\(historyFormat(decoupling, 1))%): Możliwe przyczyny: odwodnienie, stress termiczny, wyczerpanie glikogenu lub zbyt wysoka intensywność. (Sperlich et al. 2025: 93.1% accuracy CV drift → fitness prediction)",
                .red
            )
        }
        if decoupling > 5 {
            return (
                "🟡 Umiarkowany drift (\(historyFormat(decoupling, 1))%): Decoupling >5% sugeruje, że baza aerobowa wymaga pracy. Rozważ więcej Z2. (Papini et al. 2024)",
                .orange
            )
        }
        if decoupling <= 2 {
            return (
                "✅ Świetna stabilność (\(historyFormat(decoupling, 1))%): Minimalne decoupling — dobra baza aerobowa.",
                .green
            )
        }
        return (
            "🆗 Normalny drift (\(historyFormat(decoupling, 1))%): W granicach normy dla sesji treningowej.",
            .blue
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(HistoryAICoachView.title).font(.title2)
                Text("Analiza 'Bazy Tlenowej' (\(basePower)W, 75% CP) oraz 'Silnika' (\(thresholdPower)W, 95% CP) [\(settings.cp > 0 ? "CP" : "domyślne")]")
                    .font(.caption).foregroundStyle(.secondary)

                if !hasRide {
                    Text("Wgraj plik treningowy, aby trenować model, predykcję HR i analizę cardiac drift. Historia modelu jest dostępna poniżej.")
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button("🚀 Trenuj Mózg (Aktualizuj)") {
                        model.train(ride: ride)
                    }
                    .disabled(!hasRide || model.isTraining)
                    if model.isTraining {
                        ProgressView(value: model.progress, total: 1.0)
                            .frame(width: 180)
                        Text(model.status).font(.caption)
                    }
                }
                if let message = model.message {
                    Text(message).foregroundStyle(.green)
                }
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }

                Text("System Neuralny Gotowy.").font(.subheadline)

                Text("Aktualna Forma").font(.headline)
                HStack(spacing: 8) {
                    HistoryMetricCard(
                        title: "Baza (\(basePower)W)",
                        value: "\(lastValues.base != nil ? historyFormat(lastValues.base ?? 0, 1) : "-") bpm",
                        detail: "Oczekiwane tętno przy \(basePower)W (75% CP) @ 80rpm"
                    )
                    HistoryMetricCard(
                        title: "Próg (\(thresholdPower)W)",
                        value: "\(lastValues.thresh != nil ? historyFormat(lastValues.thresh ?? 0, 1) : "-") bpm",
                        detail: "Oczekiwane tętno przy \(thresholdPower)W (95% CP) @ 80rpm"
                    )
                }

                if !historyPoints.isEmpty {
                    Text("Ewolucja Formy: Baza vs Próg").font(.headline)
                    Chart {
                        ForEach(historyPoints) { point in
                            LineMark(
                                x: .value("Sesja", point.x),
                                y: .value("HR [bpm]", point.y)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                            PointMark(
                                x: .value("Sesja", point.x),
                                y: .value("HR [bpm]", point.y)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 260)
                    Text("Kolejne Treningi (Sesja #) — HR [bpm] (Im niżej tym lepiej)")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Divider()
                Text("📉 Cardiac Drift (HR:Power Decoupling)").font(.headline)
                if let drift = driftResult {
                    HStack(spacing: 8) {
                        HistoryMetricCard(title: "EF 1. połowa", value: "\(historyFormat(drift.efFirst, 2)) W/bpm")
                        HistoryMetricCard(title: "EF 2. połowa", value: "\(historyFormat(drift.efSecond, 2)) W/bpm")
                        HistoryMetricCard(title: "Decoupling", value: "\(historyFormat(drift.decouplingPct, 1))%")
                    }
                    let assessment = driftAssessment(drift.decouplingPct)
                    Text(assessment.text).foregroundStyle(assessment.color)
                } else {
                    Text("Za mało danych aktywnych (min. 10 min >50W) dla analizy cardiac drift.")
                        .foregroundStyle(.secondary)
                }

                if !comparisonPoints.isEmpty {
                    Divider()
                    Text("Analiza: Rzeczywistość vs AI").font(.headline)
                    Chart {
                        ForEach(comparisonPoints) { point in
                            LineMark(
                                x: .value("Czas [min]", point.x),
                                y: .value("HR [bpm]", point.y)
                            )
                            .foregroundStyle(by: .value("Seria", point.series))
                        }
                    }
                    .frame(height: 260)
                    Text("Czy serce reagowało zgodnie z planem?").font(.caption2).foregroundStyle(.secondary)
                    if let diff = averageDiff {
                        let assessment = diffAssessment(diff)
                        Text(assessment.text).foregroundStyle(assessment.color)
                    }
                }

                Divider()
                Text("🧠 Model ML").font(.headline)
                Text("Wagi: \(model.modelURL.path) — \(FileManager.default.fileExists(atPath: model.modelURL.path) ? "dostępne" : "brak pliku")")
                    .font(.caption)
                Text("Architektura: 3 → 64 → 64 → 1 (ReLU), Adam lr 0.02, 100 epok ogólnych + 200 epok/strefę")
                    .font(.caption)
                Text("Historia: \(model.historyURL.path) — \(model.history.count) wpisów")
                    .font(.caption)
            }
            .padding()
        }
        .onAppear {
            model.load(ride: ride)
        }
        .onChange(of: ride.name) { _, _ in
            model.load(ride: ride)
        }
    }
}
