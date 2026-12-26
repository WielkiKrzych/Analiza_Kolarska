import SwiftUI

/// "📋 Raport z KPI" tab (modules/ui/report.py).
struct AKDReportTabView: View {
    let data: AKDReportData

    private let kpiColumns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    init(data: AKDReportData) {
        self.data = data
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AKDSectionHeader(title: "📋 Raport i Kluczowe Wskaźniki Wydajności (KPI)")

                AKDSubHeader(title: "📊 Kluczowe Wskaźniki Wydajności (KPI)")
                LazyVGrid(columns: kpiColumns, spacing: 10) {
                    AKDStatCard(title: "Średnia Moc", value: AKDFmt.metric(data.avgWatts, 0, "W"))
                    AKDStatCard(title: "Średnie Tętno", value: AKDFmt.metric(data.avgHR, 0, "BPM"))
                    AKDStatCard(title: "Średnie SmO2", value: "\(AKDFmt.f1(data.avgSmo2)) %")
                    AKDStatCard(title: "Kadencja", value: AKDFmt.metric(data.avgCadence, 0, "RPM"))
                    AKDStatCard(
                        title: "Szac. VO2max",
                        value: AKDFmt.f1(data.vo2maxEstimate),
                        caption: "Estymowane na podstawie mocy 5-minutowej (ACSM)."
                    )
                    AKDStatCard(title: "Power/HR", value: AKDFmt.f2(data.powerHR))
                    AKDStatCard(title: "Efficiency (EF)", value: AKDFmt.f2(data.efFactor))
                    AKDStatCard(title: "Praca > CP", value: AKDFmt.metric(data.workAboveCP, 0, "kJ"))
                    AKDStatCard(title: "Wentylacja (VE)", value: AKDFmt.metric(data.avgVent, 1, "L/min"))
                    AKDStatCard(title: "Dryf (Pa:Hr)", value: "\(AKDFmt.f1(data.decoupling)) %")
                    AKDStatCard(title: "Dryf Z2", value: "\(AKDFmt.f1(data.driftZ2)) %")
                    AKDStatCard(
                        title: "Max HSI",
                        value: data.maxHSI != nil ? AKDFmt.f1(data.maxHSI!) : "brak"
                    )
                    AKDStatCard(title: "Oddechy (RR)", value: AKDFmt.metric(data.avgRR, 1, "/min"))
                }

                AKDDivider()

                AKDSubHeader(title: "Przebieg Treningu")
                if let chart = data.mainChart {
                    AKDLineChartView(spec: chart, height: 300)
                } else {
                    AKDInfoBox(text: "Brak danych do wykresu przebiegu treningu.", icon: "ℹ️")
                }

                AKDDivider()

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "Czas w Strefach (Moc)")
                        if data.hasWatts {
                            AKDZoneBarsView(zones: data.zones)
                        } else {
                            AKDInfoBox(text: "Brak danych mocy w tym pliku.", icon: "ℹ️")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "Rozkład Tętna")
                        if data.hasHeartrate && !data.hrHistogram.isEmpty {
                            AKDHistogramView(bins: data.hrHistogram)
                        } else {
                            AKDInfoBox(text: "Brak danych tętna w tym pliku.", icon: "ℹ️")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }

                AKDDivider()

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "🏆 Peak Power")
                        if data.hasWatts {
                            HStack(spacing: 8) {
                                ForEach(data.mmp) { item in
                                    AKDStatCard(
                                        title: item.label,
                                        value: item.watts != nil ? AKDFmt.metric(item.watts!, 0, "W") : "--",
                                        caption: item.wPerKg != nil ? AKDFmt.metric(item.wPerKg!, 1, "W/kg") : nil
                                    )
                                }
                            }
                        } else {
                            AKDInfoBox(text: "Brak danych mocy w tym pliku.", icon: "ℹ️")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "🎯 Strefy (wg CP)")
                        AKDInfoBox(
                            text: "Z2 (Baza): \(data.zoneZ2.0)-\(data.zoneZ2.1) W | Z3 (Tempo): \(data.zoneZ3.0)-\(data.zoneZ3.1) W | Z4 (Próg): \(data.zoneZ4.0)-\(data.zoneZ4.1) W",
                            color: AKDColors.accent, icon: "🎯"
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }

                AKDDivider()

                AKDSubHeader(title: "📈 Wizualizacja Dryfu i Zmienności")
                if let chart = data.driftChart {
                    AKDLineChartView(spec: chart, height: 280)
                    AKDInfoBox(text: AKDPolishTexts.driftTriad, color: AKDColors.accent, icon: "💡")
                } else {
                    AKDInfoBox(text: "Brak danych do wizualizacji dryfu.", icon: "ℹ️")
                }

                AKDDivider()

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "SmO2")
                        if let chart = data.smo2Chart {
                            AKDLineChartView(spec: chart, height: 240)
                            AKDInfoBox(text: AKDPolishTexts.smo2, color: AKDColors.accent, icon: "💡")
                        } else {
                            AKDInfoBox(text: "Brak danych SmO2", icon: "ℹ️")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 8) {
                        AKDSubHeader(title: "Tętno")
                        if let chart = data.hrChart {
                            AKDLineChartView(spec: chart, height: 240)
                            AKDInfoBox(text: AKDPolishTexts.hr, color: AKDColors.accent, icon: "💡")
                        } else {
                            AKDInfoBox(text: "Brak danych tętna.", icon: "ℹ️")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }

                AKDDivider()

                AKDSubHeader(title: "Wentylacja (VE) i Oddechy (RR)")
                if let chart = data.veChart, !chart.series.isEmpty {
                    AKDLineChartView(spec: chart, height: 280)
                    AKDInfoBox(text: AKDPolishTexts.ventilation, color: AKDColors.accent, icon: "💡")
                } else {
                    AKDInfoBox(text: "Brak danych wentylacji (VE) w tym pliku.", icon: "ℹ️")
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AKDColors.background)
    }
}

enum AKDPolishTexts {
    static let driftTriad = """
    💡 Interpretacja: Fizjologia Zmęczenia (Triada: Moc - HR - SmO2)

    Ten wykres pokazuje "koszt fizjologiczny" utrzymania zadanej mocy w czasie.

    1. Stan Idealny (Brak Dryfu):
    • Moc (Zielony): Linia płaska (stałe obciążenie).
    • Tętno (Czerwony): Linia płaska (równoległa do mocy).
    • SmO2 (Fiolet): Stabilne.
    • Wniosek: Jesteś w pełnej równowadze tlenowej. Możesz tak jechać godzinami.

    2. Dryf Sercowo-Naczyniowy (Cardiac Drift):
    • Moc: Stała.
    • Tętno: Powoli rośnie (rozjeżdża się z linią mocy).
    • SmO2: Stabilne.
    • Przyczyna: Odwodnienie (spadek objętości osocza) lub przegrzanie (krew ucieka do skóry). Serce musi bić szybciej, by pompować tę samą ilość tlenu.

    3. Zmęczenie Metaboliczne (Metabolic Fatigue):
    • Moc: Stała.
    • Tętno: Stabilne lub lekko rośnie.
    • SmO2: Zaczyna spadać.
    • Przyczyna: Mięśnie tracą wydajność (rekrutacja włókien szybkokurczliwych II typu, które zużywają więcej tlenu). To pierwszy sygnał nadchodzącego "odcięcia".

    4. "Zgon" (Bonking/Failure):
    • Moc: Zaczyna spadać (nie jesteś w stanie jej utrzymać).
    • Tętno: Może paradoksalnie spadać (zmęczenie układu nerwowego) lub rosnąć (panika organizmu).
    • SmO2: Gwałtowny spadek lub chaotyczne skoki.
    """

    static let smo2 = """
    💡 Hemodynamika Mięśniowa (SmO2) - Lokalny Monitoring:

    SmO2 to "wskaźnik paliwa" bezpośrednio w pracującym mięśniu (zazwyczaj czworogłowym uda).
    • Równowaga (Linia Płaska): Podaż tlenu = Zapotrzebowanie. To stan zrównoważony (Steady State).
    • Desaturacja (Spadek): Popyt > Podaż. Wchodzisz w dług tlenowy. Jeśli dzieje się to przy stałej mocy -> zmęczenie metaboliczne.
    • Reoksygenacja (Wzrost): Odpoczynek. Szybkość powrotu do normy to doskonały wskaźnik wytrenowania (regeneracji).
    """

    static let hr = """
    💡 Reakcja Sercowo-Naczyniowa (HR) - Globalny System:

    Serce to pompa centralna. Jego reakcja jest opóźniona względem wysiłku.
    • Lag (Opóźnienie): W krótkich interwałach (np. 30s) tętno nie zdąży wzrosnąć, mimo że moc jest max. Nie steruj sprintami na tętno!
    • Decoupling (Rozjazd): Jeśli moc jest stała, a tętno rośnie (dryfuje) -> organizm walczy z przegrzaniem lub odwodnieniem.
    • Recovery HR: Jak szybko tętno spada po wysiłku? Szybki spadek = sprawne przywspółczulne układu nerwowego (dobra forma).
    """

    static let ventilation = """
    💡 Interpretacja: Mechanika Oddychania

    • Wzorzec Prawidłowy (Efektywność): Wentylacja (VE) rośnie liniowo wraz z mocą, a częstość (RR) jest stabilna. Oznacza to głęboki, spokojny oddech.
    • Wzorzec Niekorzystny (Płytki Oddech): Bardzo wysokie RR (>40-50) przy stosunkowo niskim VE. Oznacza to "dyszenie" - powietrze wchodzi tylko do "martwej strefy" płuc, nie biorąc udziału w wymianie gazowej.
    • Dryf Wentylacyjny: Jeśli przy stałej mocy VE ciągle rośnie (rosnący trend pomarańczowej linii), oznacza to narastającą kwasicę (organizm próbuje wydmuchać CO2) lub zmęczenie mięśni oddechowych.
    • Próg VT2 (RCP): Punkt załamania, gdzie VE wystrzeliwuje pionowo w górę. To Twoja "czerwona linia" metaboliczna.
    """
}
