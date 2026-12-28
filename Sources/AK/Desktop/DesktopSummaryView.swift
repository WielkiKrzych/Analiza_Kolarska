import SwiftUI

/// "📊 Podsumowanie" tab (modules/ui/summary.py) + summary PDF export (app.py).

// MARK: - AKDSummaryTabView view state
final class AKDSummaryTabViewState: ObservableObject {
    @Published var pdfData: Data? = nil
    @Published var pdfMessage: String? = nil
    @Published var pdfIsError: Bool = false
}

struct AKDSummaryTabView: View {
    @StateObject private var state = AKDSummaryTabViewState()
    let data: AKDSummaryData
    let pipeline: AKDPipelineResult
    let settings: Settings
    let fileName: String


    private let gridColumns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    init(data: AKDSummaryData, pipeline: AKDPipelineResult, settings: Settings, fileName: String) {
        self.data = data
        self.pipeline = pipeline
        self.settings = settings
        self.fileName = fileName
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AKDSectionHeader(
                    title: "📊 Podsumowanie Treningu",
                    subtitle: "Wszystkie kluczowe wykresy i metryki w jednym miejscu."
                )

                // 1. Training timeline
                AKDSubHeader(title: "1️⃣ Przebieg Treningu")
                if let chart = data.timelineChart {
                    AKDLineChartView(spec: chart, height: 300)
                } else {
                    AKDInfoBox(text: "Brak danych do wykresu przebiegu treningu.", icon: "ℹ️")
                }
                metricsPanel

                AKDDivider()

                // 2. VE and BR
                AKDSubHeader(title: "2️⃣ Wentylacja (VE) i Oddechy (BR)")
                if data.hasVE {
                    if let chart = data.veChart {
                        AKDLineChartView(spec: chart, height: 260)
                    }
                    if let ve = data.veStats {
                        HStack(alignment: .top, spacing: 12) {
                            statBox(
                                title: "🫁 VE (Wentylacja)",
                                color: Color(akdHex: "#ffa15a"),
                                lines: [
                                    ("Min:", AKDFmt.metric(ve.min, 1, "L/min")),
                                    ("Max:", AKDFmt.metric(ve.max, 1, "L/min")),
                                    ("Śr:", AKDFmt.metric(ve.avg, 1, "L/min"))
                                ]
                            )
                            if let br = data.brStats {
                                statBox(
                                    title: "🌬️ BR (Oddechy)",
                                    color: Color(akdHex: "#00cc96"),
                                    lines: [
                                        ("Min:", AKDFmt.metric(br.min, 0, "/min")),
                                        ("Max:", AKDFmt.metric(br.max, 0, "/min")),
                                        ("Śr:", AKDFmt.metric(br.avg, 0, "/min"))
                                    ]
                                )
                            }
                        }
                    }
                } else {
                    AKDInfoBox(text: "Brak danych wentylacji (VE/BR) w tym pliku.", icon: "ℹ️")
                }

                AKDDivider()

                // 3. SmO2 vs THb
                AKDSubHeader(title: "3️⃣ SmO2 vs THb w czasie")
                if data.hasSmo2 {
                    if let chart = data.smo2Chart {
                        AKDLineChartView(spec: chart, height: 260)
                    }
                    if !data.hasTHB {
                        Text("ℹ️ Brak danych THb w pliku.")
                            .font(.caption)
                            .foregroundStyle(AKDColors.textSecondary)
                    }
                    if let smo2Stats = data.smo2Stats {
                        HStack(alignment: .top, spacing: 12) {
                            statBox(
                                title: "🩸 SmO2",
                                color: Color(akdHex: "#2ca02c"),
                                lines: [
                                    ("Min:", "\(AKDFmt.f1(smo2Stats.min))%"),
                                    ("Max:", "\(AKDFmt.f1(smo2Stats.max))%"),
                                    ("Śr:", "\(AKDFmt.f1(smo2Stats.avg))%")
                                ]
                            )
                            if data.hasTHB, let thb = pipeline.processed.col("thb") {
                                let mn = AKDMath.minValid(thb)
                                let mx = AKDMath.maxValid(thb)
                                let avg = AKDMath.meanValid(thb)
                                statBox(
                                    title: "💉 THb",
                                    color: Color(akdHex: "#9467bd"),
                                    lines: [
                                        ("Min:", "\(AKDFmt.f2(mn)) g/dL"),
                                        ("Max:", "\(AKDFmt.f2(mx)) g/dL"),
                                        ("Śr:", "\(AKDFmt.f2(avg)) g/dL")
                                    ]
                                )
                            }
                        }
                    }
                } else {
                    AKDInfoBox(text: "Brak danych SmO2 w tym pliku.", icon: "ℹ️")
                }

                AKDDivider()

                // 4. TDI
                AKDSubHeader(title: "4️⃣ Threshold Discordance Index (TDI)")
                tdiSection

                AKDDivider()

                // 5. VO2max uncertainty
                AKDSubHeader(title: "5️⃣ Estymacja VO2max z Niepewnością (CI95%)")
                vo2Section

                AKDDivider()

                // 6. Validation + confidence
                if data.threshold.validationReport != nil || data.threshold.vt1Zone != nil || data.threshold.vt2Zone != nil {
                    AKDSubHeader(title: "6️⃣ Walidacja Danych i Pewność Progów")
                    if let report = data.threshold.validationReport {
                        validationSection(report)
                    }
                    if data.threshold.vt1Zone != nil || data.threshold.vt2Zone != nil {
                        confidenceSection
                    }
                }

                AKDDivider()

                // PDF export panel
                pdfExportPanel
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AKDColors.background)
    }

    // MARK: Metrics panel

    private var metricsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            AKDSubHeader(title: "📈 Metryki Treningowe")
            LazyVGrid(columns: gridColumns, spacing: 10) {
                AKDStatCard(title: "⏱️ Czas", value: AKDFmt.metric(data.durationMin, 1, "min"))
                AKDStatCard(title: "⚡ AVG Power", value: AKDFmt.metric(data.avgPower, 0, "W"))
                AKDStatCard(title: "📊 NP", value: AKDFmt.metric(data.npPower, 0, "W"))
                AKDStatCard(title: "🔋 Praca", value: AKDFmt.metric(data.workKj, 0, "kJ"))

                AKDStatCard(title: "❤️ AVG HR", value: hrValue(data.hrStats?.avg, 0, "bpm"))
                AKDStatCard(title: "❤️ MIN HR", value: hrValue(data.hrStats?.min, 0, "bpm"))
                AKDStatCard(title: "❤️ MAX HR", value: hrValue(data.hrStats?.max, 0, "bpm"))

                AKDStatCard(title: "🩸 AVG SmO2", value: nonZero(data.smo2Stats?.avg, 1, "%"))
                AKDStatCard(title: "🩸 MIN SmO2", value: nonZero(data.smo2Stats?.min, 1, "%"))
                AKDStatCard(title: "🩸 MAX SmO2", value: nonZero(data.smo2Stats?.max, 1, "%"))

                AKDStatCard(title: "🫁 AVG VE", value: nonZero(data.veStats?.avg, 1, "L/min"))
                AKDStatCard(title: "🫁 MIN VE", value: nonZero(data.veStats?.min, 1, "L/min"))
                AKDStatCard(title: "🫁 MAX VE", value: nonZero(data.veStats?.max, 1, "L/min"))

                AKDStatCard(title: "💨 AVG BR", value: nonZero(data.brStats?.avg, 0, "/min"))
                AKDStatCard(title: "💨 MIN BR", value: nonZero(data.brStats?.min, 0, "/min"))
                AKDStatCard(title: "💨 MAX BR", value: nonZero(data.brStats?.max, 0, "/min"))

                AKDStatCard(title: "🎯 Est. VO2max", value: data.estVO2Max != 0 ? AKDFmt.metric(data.estVO2Max, 1, "ml/kg/min") : "--")
                AKDStatCard(title: "🧬 Est. VLamax", value: vlValue(data.estVLamax))
                AKDStatCard(title: "⚡ Est. CP", value: data.estCP != 0 ? AKDFmt.metric(data.estCP, 0, "W") : "--")
                AKDStatCard(title: "🔋 Est. W'", value: data.estWPrime != 0 ? AKDFmt.metric(data.estWPrime, 0, "J") : "--")
            }
        }
    }

    private func hrValue(_ v: Double?, _ digits: Int, _ unit: String) -> String {
        guard let v = v, !v.isNaN, v != 0 else { return "--" }
        return AKDFmt.metric(v, digits, unit)
    }

    private func nonZero(_ v: Double?, _ digits: Int, _ unit: String) -> String {
        guard let v = v, !v.isNaN, v != 0 else { return "--" }
        return AKDFmt.metric(v, digits, unit)
    }

    private func vlValue(_ v: Double?) -> String {
        guard let v = v, !v.isNaN, v != 0 else { return "--" }
        return AKDFmt.metric(v, 2, "mmol/L/s")
    }

    private func statBox(title: String, color: Color, lines: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
                .foregroundStyle(color)
            ForEach(0..<lines.count, id: \.self) { i in
                HStack(spacing: 4) {
                    Text(lines[i].0).font(.callout.bold()).foregroundStyle(AKDColors.textSecondary)
                    Text(lines[i].1).font(.callout).foregroundStyle(AKDColors.textPrimary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AKDColors.panelAlt)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.7), lineWidth: 2))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: TDI section

    @ViewBuilder
    private var tdiSection: some View {
        switch data.tdi {
        case .missingVT1:
            AKDInfoBox(text: "⚠️ Brak danych VT1 (wentylacyjny) — nie można obliczyć TDI.", color: AKDColors.warn, icon: "⚠️")
        case .missingLT1:
            AKDInfoBox(text: "⚠️ Brak danych LT1 (SmO2) — nie można obliczyć TDI.", color: AKDColors.warn, icon: "⚠️")
        case .computed(let t):
            let color = Color(akdHex: t.colorHex)
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 4) {
                    Text("TDI: \(AKDFmt.f1(t.tdi))%")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                    Text(t.classification)
                        .font(.headline)
                        .foregroundStyle(color)
                    Text("VT1 (VE): \(AKDFmt.f0(t.vt1)) W | LT1 (SmO2): \(AKDFmt.f0(t.lt1)) W | Δ = \(AKDFmt.signed(t.delta, 0)) W")
                        .font(.caption)
                        .foregroundStyle(AKDColors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(AKDColors.panelAlt)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, lineWidth: 2))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                AKDInfoBox(text: "Interpretacja: \(t.interpretation)", color: color, icon: nil)
                AKDInfoBox(text: t.recommendation, color: AKDColors.accent, icon: "ℹ️")
                AKDDisclosure(title: "📖 Co to jest TDI?") {
                    Text(AKDPolishTexts.tdiTheory)
                        .font(.callout)
                        .foregroundStyle(AKDColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: VO2max uncertainty

    @ViewBuilder
    private var vo2Section: some View {
        switch data.vo2 {
        case .missingPower:
            AKDInfoBox(text: "⚠️ Brak danych mocy — nie można estymować VO2max.", color: AKDColors.warn, icon: "⚠️")
        case .invalidWeight:
            AKDInfoBox(text: "⚠️ Nieprawidłowa waga zawodnika — nie można estymować VO2max.", color: AKDColors.warn, icon: "⚠️")
        case .tooShort:
            AKDInfoBox(text: "⚠️ Za mało danych (wymagane min. 5 minut) — nie można estymować VO2max.", color: AKDColors.warn, icon: "⚠️")
        case .computed(let u):
            let confColor = Color(akdHex: u.confColorHex)
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 4) {
                    Text("VO₂max = \(AKDFmt.f1(u.vo2max)) ± \(AKDFmt.f1(u.ci95Total)) ml/kg/min")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(akdHex: "#17a2b8"))
                    Text("(CI95%: \(AKDFmt.f1(u.lower)) – \(AKDFmt.f1(u.upper)) ml/kg/min)")
                        .font(.caption)
                        .foregroundStyle(AKDColors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(AKDColors.panelAlt)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(akdHex: "#17a2b8"), lineWidth: 2))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text("📌 Źródło: Estymacja modelowa (Sitko et al. 2021), nie pomiar bezpośredni. Używać orientacyjnie.")
                    .font(.caption)
                    .foregroundStyle(AKDColors.textSecondary)

                VStack(spacing: 4) {
                    Text("Waga Pewności (Confidence Weight)")
                        .font(.caption)
                        .foregroundStyle(AKDColors.textSecondary)
                    Text("\(AKDFmt.f0(u.confidencePct))% — \(u.confLabel)")
                        .font(.headline)
                        .foregroundStyle(confColor)
                }
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(AKDColors.panelAlt)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(confColor, lineWidth: 2))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                AKDDisclosure(title: "📊 Szczegóły obliczeń") {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVGrid(columns: gridColumns, spacing: 10) {
                            AKDStatCard(title: "MMP5 (najlepsze 5 min)", value: AKDFmt.metric(u.mmp5, 0, "W"))
                            AKDStatCard(title: "SD mocy", value: AKDFmt.metric(u.powerSD, 1, "W"))
                            AKDStatCard(title: "CV mocy", value: "\(AKDFmt.f1(u.powerCV))%")
                            if u.hasHR {
                                AKDStatCard(title: "Średnie HR", value: AKDFmt.metric(u.hrMean, 0, "bpm"))
                                AKDStatCard(title: "SD HR", value: AKDFmt.metric(u.hrSD, 1, "bpm"))
                                AKDStatCard(title: "CV HR", value: "\(AKDFmt.f1(u.hrCV))%")
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            detailRow("SE mocy", "\(AKDFmt.f2(u.sePower)) W")
                            detailRow("SE VO₂max", "\(AKDFmt.f2(u.seVO2)) ml/kg/min")
                            detailRow("CI95% (moc)", "±\(AKDFmt.f2(u.ci95VO2)) ml/kg/min")
                            detailRow("Korekta HR", "+\(AKDFmt.f2(u.hrPenalty)) ml/kg/min")
                            detailRow("CI95% całkowity", "±\(AKDFmt.f2(u.ci95Total)) ml/kg/min")
                        }
                        .padding(10)
                        .background(AKDColors.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                AKDDisclosure(title: "📖 Metodologia estymacji VO2max") {
                    Text(AKDPolishTexts.vo2Methodology)
                        .font(.callout)
                        .foregroundStyle(AKDColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.callout).foregroundStyle(AKDColors.textSecondary)
            Spacer()
            Text(value).font(.callout.monospacedDigit()).foregroundStyle(AKDColors.textPrimary)
        }
    }

    // MARK: Validation report

    private func validationSection(_ report: AKDTestValidityReport) -> some View {
        let color: Color
        let icon: String
        let label: String
        if report.status == "valid" {
            color = Color(akdHex: "#00cc96")
            icon = "✅"
            label = "WYSOKA"
        } else if report.status == "conditional" {
            color = Color(akdHex: "#ffa15a")
            icon = "⚠️"
            label = "ŚREDNIA"
        } else {
            color = Color(akdHex: "#ef553b")
            icon = "❌"
            label = "NISKA"
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("\(icon) Jakość Danych: \(label) (\(AKDFmt.f0(report.qualityScore))%)")
                    .font(.headline)
                    .foregroundStyle(color)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.12))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            if !report.criteriaOrder.isEmpty {
                AKDDisclosure(title: "📋 Szczegóły walidacji") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(report.criteriaOrder, id: \.self) { key in
                            let passed = report.criteria[key] ?? false
                            let iconC = passed ? "✅" : "❌"
                            let detail = report.details[key]
                            if let d = detail, let display = d.valueDisplay {
                                Text("\(iconC) \(key): \(display) (oczekiwano: \(d.expected ?? "N/A"))")
                                    .font(.callout)
                                    .foregroundStyle(AKDColors.textPrimary)
                            } else if let d = detail, let err = d.error {
                                Text("❌ \(key): \(err)")
                                    .font(.callout)
                                    .foregroundStyle(AKDColors.textPrimary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !report.recommendations.isEmpty {
                AKDInfoBox(
                    text: "💡 Rekomendacje:\n" + report.recommendations.map { "- \($0)" }.joined(separator: "\n"),
                    color: AKDColors.warn, icon: nil
                )
            }
        }
    }

    // MARK: Confidence meters

    private var confidenceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AKDSubHeader(title: "🎯 Pewność Detekcji Progów")
            HStack(alignment: .top, spacing: 12) {
                confidenceColumn(label: "VT1 (Wentylacyjny)", zone: data.threshold.vt1Zone, watts: data.threshold.vt1Watts)
                confidenceColumn(label: "VT2 (Próg Beztlenowy)", zone: data.threshold.vt2Zone, watts: data.threshold.vt2Watts)
            }
        }
    }

    private func confidenceColumn(label: String, zone: AKDTransitionZone?, watts: Double?) -> AnyView {
        if let z = zone {
            var color = Color(akdHex: "#ef553b")
            var icon = "❌"
            var level = "Niska"
            if z.confidence >= 0.8 {
                color = Color(akdHex: "#00cc96")
                icon = "✅"
                level = "Wysoka"
            } else if z.confidence >= 0.6 {
                color = Color(akdHex: "#ffa15a")
                icon = "⚠️"
                level = "Średnia"
            }
            let pct = z.confidence * 100.0
            return AnyView(VStack(alignment: .leading, spacing: 5) {
                Text("\(icon) \(label)").font(.headline).foregroundStyle(color)
                Text("Zakres: \(AKDFmt.f0(z.rangeWatts.0))–\(AKDFmt.f0(z.rangeWatts.1)) W")
                    .font(.callout).foregroundStyle(AKDColors.textSecondary)
                Text("Środek: \(AKDFmt.f0(z.midpointWatts)) W")
                    .font(.callout).foregroundStyle(AKDColors.textSecondary)
                Text("Pewność: \(AKDFmt.f0(pct))% (\(level))")
                    .font(.callout).foregroundStyle(AKDColors.textSecondary)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4).fill(AKDColors.panelAlt)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(color)
                            .frame(width: max(2, geo.size.width * CGFloat(min(1.0, max(0.0, z.confidence)))))
                    }
                }
                .frame(height: 8)
                Text("Metoda: \(z.method)")
                    .font(.caption2)
                    .foregroundStyle(AKDColors.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AKDColors.panelAlt)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 8)))
        } else if let watts = watts {
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                AKDStatCard(title: label, value: AKDFmt.metric(watts, 0, "W"))
                Text("⚠️ Brak danych confidence")
                    .font(.caption)
                    .foregroundStyle(AKDColors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading))
        }
        return AnyView(EmptyView())
    }

    // MARK: PDF export

    private var pdfExportPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            AKDDisclosure(title: "📄 Eksport raportu PDF") {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        generatePDF()
                    } label: {
                        Label("Generuj raport PDF", systemImage: "doc.richtext")
                    }
                    .buttonStyle(.borderedProminent)

                    if let message = state.pdfMessage {
                        AKDInfoBox(
                            text: message,
                            color: state.pdfIsError ? AKDColors.bad : AKDColors.good,
                            icon: state.pdfIsError ? "❌" : "✅"
                        )
                    }

                    if let data = state.pdfData {
                        Button {
                            let base = fileName.isEmpty ? "raport" : "raport_\(fileName)"
                            let name = base.lowercased().hasSuffix(".pdf") ? base : "\(base).pdf"
                            let saved = AKDPDF.save(data: data, defaultName: name)
                            state.pdfMessage = saved ? "Zapisano PDF." : "Anulowano zapis PDF."
                            state.pdfIsError = false
                        } label: {
                            Label("⬇️ Pobierz PDF", systemImage: "arrow.down.doc")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func generatePDF() {
        let bytes = AKDPDF.buildSummaryPDF(
            pipeline: pipeline, summary: data, settings: settings, fileName: fileName
        )
        if bytes.isEmpty {
            state.pdfData = nil
            state.pdfMessage = "Nie udało się wygenerować PDF."
            state.pdfIsError = true
        } else {
            state.pdfData = bytes
            state.pdfMessage = "Wygenerowano PDF (\(bytes.count) B)."
            state.pdfIsError = false
        }
    }
}

extension AKDPolishTexts {
    static let tdiTheory = """
    Threshold Discordance Index (TDI)

    TDI mierzy rozbieżność między dwoma kluczowymi progami metabolicznymi:

    • VT1 (Ventilatory) — Wentylacja (VE): punkt, w którym układ oddechowy zaczyna kompensować narastającą kwasicę.
    • LT1 (SmO2) — Oksygenacja mięśniowa: punkt, w którym ekstrakcja tlenu w mięśniu zaczyna przewyższać dostawę.

    Wzór: TDI = |VT1 - LT1| / VT1 × 100%

    Interpretacja kliniczna:
    • < 5% — Zgodny: systemy centralny i obwodowy doskonale zsynchronizowane.
    • 5–10% — Heterogeniczny: różne tempo adaptacji — centralny vs obwodowy.
    • > 10% — Konflikt: potencjalny problem z transportem O2 lub błąd pomiaru.

    Przyczyny rozbieżności:
    1. LT1 > VT1 (SmO2 wyżej): mięśnie dobrze ukrwione, ale wentylacja za wolna; częste u osób z wysokim VO2max ale niską wydolnością oddechową.
    2. VT1 > LT1 (VE wyżej): układ oddechowy sprawny, ale perfuzja mięśniowa ograniczona; może wskazywać na problemy z mikrokrążeniem lub niedopasowanie kadencji.

    Źródło: Adaptacja modelu NIRS-CPET integration (Feldmann et al., 2020)
    """

    static let vo2Methodology = """
    Formuła Sitko et al. 2021
    VO₂max = 16.61 + 8.87 × 5' max power (W/kg)

    Gdzie:
    • 5' max power (W/kg) = maksymalna moc 5-minutowa na kg masy ciała [W/kg]
    • kg = masa ciała zawodnika [kg]

    Przedział ufności (CI95%) jest obliczany na podstawie:
    1. Zmienność mocy (SD): SE = SD / √n; CI = 1.96 × SE × 8.87 / kg
    2. Stabilność HR: CV HR > 5% → dodatkowa korekta +20% CI

    Waga Pewności (Confidence Weight): Weight = 1 / (1 + CI/VO₂max)
    • ≥80% = Wysoka pewność, wyniki wiarygodne
    • 60-80% = Umiarkowana pewność, interpretować ostrożnie
    • <60% = Niska pewność, traktować orientacyjnie

    Uwaga: Jest to estymacja modelowa, nie zastępuje bezpośredniego pomiaru VO₂max w laboratorium.
    """
}
