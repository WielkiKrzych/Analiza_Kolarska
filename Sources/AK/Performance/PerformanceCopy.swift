import Foundation

/// Static explanatory copy ported from the Streamlit UI modules.
enum AKPerfCopy {

    static let powerWPrimeInfo = #"""
    **💡 Interpretacja: Energia Beztlenowa (W' Balance)**

    Ten wykres pokazuje, ile "zapałek" masz jeszcze w pudełku.

    * **Czerwona Linia (W' Bal):** Poziom energii beztlenowej w Dżulach [J].
    * **Moc Krytyczna (CP):** To Twoja granica tlenowa (jak FTP, ale fizjologicznie precyzyjniejsza).

    **Jak to działa?**
    * **Moc < CP (Strefa Tlenowa):** Nie spalasz W'. Jeśli jechałeś mocno wcześniej, bateria się ładuje (czerwona linia rośnie).
    * **Moc > CP (Strefa Beztlenowa):** Zaczynasz "palić zapałki". Czerwona linia spada. Im mocniej depczesz, tym szybciej spada.
    * **W' = 0 J (Wyczerpanie):** "Odcina prąd". Nie jesteś w stanie utrzymać mocy powyżej CP ani sekundy dłużej. Musisz zwolnić, żeby zregenerować.

    **Scenariusze:**
    1.  **Interwały:** W' powinno spadać w trakcie powtórzenia (wysiłek) i rosnąć w przerwie (regeneracja). Jeśli nie wraca do 100% przed kolejnym startem, kumulujesz zmęczenie.
    2.  **Finisz:** Idealnie rozegrany wyścig to taki, gdzie W' spada do zera dokładnie na linii mety. Jeśli zostało Ci 10kJ, mogłeś finiszować mocniej. Jeśli spadło do zera 500m przed metą - przeszarżowałeś.
    3.  **Błędne CP:** Jeśli podczas spokojnej jazdy W' ciągle spada, Twoje CP jest ustawione za wysoko. Jeśli finiszujesz "w trupa", a W' pokazuje wciąż 50% - Twoje CP lub W' są niedoszacowane.
    """#

    static let powerZonesInfo = #"""
    **💡 Interpretacja Treningowa:**
    * **Polaryzacja:** Dobry plan często ma dużo Z1/Z2 (baza) i trochę Z5/Z6 (bodziec), a mało "śmieciowych kilometrów" w Z3. Strefa Z3 to "szara strefa", która męczy, ale nie daje dużych korzyści adaptacyjnych, jednakże zużywa dużo glikogenu. Mimo tego, w triathlonie Z3 ma swoje miejsce (jazda na czas) i warto ją stosować taktycznie.
    * **Długie Wyścigi (Triathlon):** Większość czasu powinna być w Z2, z akcentami w Z4 (próg mleczanowy) i Z5 (VO2Max) dla poprawy wydolności. Spędzanie czasu w Z3 powinno być ograniczone ale taktyczne (np. jazda na czas).
    * **Sprinty i Criterium:** Więcej czasu w Z4/Z5/Z6, ale z odpowiednią regeneracją w Z1. Dużo interwałów wysokiej intensywności. Ważne jest, aby nie zaniedbywać Z2 dla budowy bazy tlenowej.
    * **Regeneracja:** Z1 to strefa regeneracyjna, idealna na dni odpoczynku lub bardzo lekkie sesje. Może pomóc w usuwaniu metabolitów i poprawie krążenia bez dodatkowego stresu. "Nie trenować" to też trening.
    * **Adaptacje Fizjologiczne:**
    * **Z1 (Szary):** Regeneracja i krążenie.
    * **Z2 (Zielony):** Kluczowe dla budowania mitochondriów i spalania tłuszczu. Podstawa wytrzymałości.
    * **Z3 (Żółty):** Mieszana strefa, poprawia ekonomię jazdy i tolerancję na wysiłek, ale może prowadzić do zmęczenia bez odpowiedniej regeneracji.
    * **Z4/Z5 (Pomarańczowy/Czerwony):** Budują tolerancję na mleczan i VO2Max, ale wymagają długiej regeneracji. Nie powinny dominować w planie treningowym.
    """#

    static let powerZoneFundament = #"""
    * **Metabolizm:** Dominacja Wolnych Kwasów Tłuszczowych (WKT). RER ~0.7-0.85. Oszczędność glikogenu.
    * **Fizjologia:**
        * Biogeneza mitochondriów (więcej "pieców" energetycznych).
        * Angiogeneza (tworzenie nowych naczyń włosowatych).
        * Wzrost aktywności enzymów oksydacyjnych.
    * **Biomechanika:** Rekrutacja głównie włókien wolnokurczliwych (Typ I).
    * **SmO2:** Stabilne, wysokie wartości (Równowaga Podaż=Popyt).
    * **Oddech (VT):** Poniżej VT1. Pełna konwersacja.
    * **Typowy Czas:** 1.5h - 6h+.
    """#

    static let powerZoneTempo = #"""
    * **Metabolizm:** Miks węglowodanów i tłuszczów (RER ~0.85-0.95). Zaczyna się znaczne zużycie glikogenu.
    * **Fizjologia:** "Strefa Szara". Bodziec tlenowy, ale już z narastającym zmęczeniem.
    * **Zastosowanie:** Trening specyficzny pod 70.3 / Ironman (długie utrzymanie mocy).
    * **SmO2:** Stabilne, ale niższe niż w Z2. Możliwy powolny trend spadkowy.
    * **Oddech (VT):** Okolice VT1. Głęboki, rytmiczny oddech.
    * **Typowy Czas:** 45 min - 2.5h.
    """#

    static let powerZoneThreshold = #"""
    * **Metabolizm:** Dominacja glikogenu (RER ~1.0). Produkcja mleczanu równa się jego utylizacji (MLSS).
    * **Fizjologia:** Poprawa tolerancji na kwasicę. Zwiększenie magazynów glikogenu.
    * **Biomechanika:** Rekrutacja włókien pośrednich (Typ IIa).
    * **SmO2:** Granica równowagi. Utrzymuje się na stałym, niskim poziomie.
    * **Oddech (VT):** Pomiędzy VT1 a VT2. Oddech mocny, utrudniona mowa.
    * **Typowy Czas:** Interwały 8-30 min (łącznie do 60-90 min w sesji).
    """#

    static let powerZoneVO2 = #"""
    * **Metabolizm:** Wyłącznie glikogen + Fosfokreatyna (PCr). RER > 1.1.
    * **Fizjologia:** Maksymalny pobór tlenu (pułap tlenowy). Szybkie narastanie długu tlenowego.
    * **Biomechanika:** Pełna rekrutacja wszystkich włókien (Typ IIx). Duży moment siły.
    * **SmO2:** Gwałtowny spadek (Desaturacja).
    * **Oddech (VT):** Powyżej VT2 (RCP). Hiperwentylacja.
    * **Typowy Czas:** Z5: 3-8 min. Z6: < 2 min.
    """#

    static let powerStaminaGuide = #"""
    ### Stamina Score (0-100)
    Composite metric łącząca wydolność tlenową, zdolność do utrzymania mocy i moc względną.

    | Score | Poziom |
    |-------|--------|
    | 80+ | World Tour / Pro Continental |
    | 65-80 | Elitarny amator |
    | 50-65 | Wytrenowany kolarz klubowy |
    | 35-50 | Amator średni |
    | <35 | Początkujący |

    ### Fatigue Resistance Index (FRI)
    Stosunek MMP20 do MMP5. Im bliżej 1.0, tym lepiej utrzymujesz moc w czasie.

    - **0.95+**: Wyjątkowa wytrzymałość (diesele jak Froome)
    - **0.90-0.95**: Poziom Pro
    - **0.85-0.90**: Dobrze wytrenowany amator
    - **<0.80**: Profil sprinterski

    ### VLamax (Estimated)
    Maksymalna szybkość produkcji mleczanu. Niższa wartość = lepsza wydolność tlenowa.

    - **>0.9**: Sprinter - wysoka glikoliza
    - **0.5-0.7**: All-rounder
    - **<0.4**: Climber/TT specialist
    """#

    static let biomechTorqueGuide = #"""
    **💡 Kompendium: Moment Obrotowy (Siła) vs Kadencja (Szybkość)**

    Wykres pokazuje, w jaki sposób generujesz moc.
    Pamiętaj: `Moc = Moment x Kadencja`. Tę samą moc (np. 200W) możesz uzyskać "siłowo" (50 RPM) lub "szybkościowo" (100 RPM).

    **1. Interpretacja Stylu Jazdy:**
    * **Grinding (Niska Kadencja < 70, Wysoki Moment):**
        * **Fizjologia:** Dominacja włókien szybkokurczliwych (beztlenowych). Szybkie zużycie glikogenu.
        * **Skutek:** "Betonowe nogi" na biegu.
        * **Ryzyko:** Przeciążenie stawu rzepkowo-udowego (ból kolan) i odcinka lędźwiowego.
    * **Spinning (Wysoka Kadencja > 90, Niski Moment):**
        * **Fizjologia:** Przeniesienie obciążenia na układ krążenia (serce i płuca). Lepsze ukrwienie mięśni (pompa mięśniowa).
        * **Skutek:** Świeższe nogi do biegu (T2).
        * **Wyzwanie:** Wymaga dobrej koordynacji nerwowo-mięśniowej (żeby nie podskakiwać na siodełku).

    **2. Praktyczne Przykłady (Kiedy co stosować?):**
    * **Podjazd:** Naturalna tendencja do spadku kadencji. **Błąd:** "Przepychanie" na twardym biegu. **Korekta:** Zredukuj bieg, utrzymaj 80+ RPM, nawet jeśli prędkość spadnie. Oszczędzisz mięśnie.
    * **Płaski odcinek (TT):** Utrzymuj "Sweet Spot" kadencji (zazwyczaj 85-95 RPM). To balans między zmęczeniem mięśniowym a sercowym.
    * **Finisz / Atak:** Chwilowe wejście w wysoki moment I wysoką kadencję. Kosztowne energetycznie, ale daje max prędkość.

    **3. Możliwe Komplikacje i Sygnały Ostrzegawcze:**
    * **Ból przodu kolana:** Zbyt duży moment obrotowy (za twarde przełożenia). -> Zwiększ kadencję.
    * **Ból bioder / "skakanie":** Zbyt wysoka kadencja przy słabej stabilizacji (core). -> Wzmocnij brzuch lub nieco zwolnij obroty.
    * **Drętwienie stóp:** Często wynik ciągłego nacisku przy niskiej kadencji. Wyższa kadencja poprawia krążenie (faza luzu w obrocie).
    """#

    static let biomechOcclusionGuide = #"""
    **💡 Fizjologia Okluzji (Analiza Koszykowa):**

    **Mechanizm Okluzji:** Kiedy mocno napinasz mięsień (wysoki moment), ciśnienie wewnątrzmięśniowe przewyższa ciśnienie w naczyniach włosowatych. Krew przestaje płynąć, tlen nie dociera, a metabolity (kwas mlekowy) nie są usuwane. To "duszenie" mięśnia od środka.

    **Punkt Krytyczny:** Szukaj momentu (na osi X), gdzie czerwona linia gwałtownie opada w dół. To Twój limit siłowy. Powyżej tej wartości generujesz waty 'na kredyt' beztlenowy.

    **Praktyczny Wniosek (Scenario):** * Masz do wygenerowania 300W. Możesz to zrobić siłowo (70 RPM, wysoki moment) lub kadencyjnie (90 RPM, niższy moment).
    * Spójrz na wykres: Jeśli przy momencie odpowiadającym 70 RPM Twoje SmO2 spada do 30%, a przy momencie dla 90 RPM wynosi 50% -> **Wybierz wyższą kadencję!** Oszczędzasz nogi (glikogen) kosztem nieco wyższego tętna.
    """#

    static let biomechPulsePowerGuide = #"""
    **💡 Jak to czytać?**

    * **Pulse Power (W/bpm)** mówi nam o objętości wyrzutowej serca i ekstrakcji tlenu. Im wyżej, tym lepiej.
    * **Trend Płaski:** Idealnie. Twoje serce pracuje tak samo wydajnie w 1. minucie jak w 60. minucie. Jesteś dobrze nawodniony i chłodzony.
    * **Trend Spadkowy (Dryf):** Serce musi bić coraz szybciej, żeby utrzymać te same waty.
        * **Spadek < 5%:** Norma fizjologiczna.
        * **Spadek > 10%:** Odwodnienie, przegrzanie lub wyczerpanie zapasów glikogenu w mięśniach. Czas zjeść i pić!
    """#

    static let biomechGEGuide = #"""
    **Fizjologia GE:**
    * **< 18%:** Niska wydajność. Dużo energii tracisz na ciepło i nieskoordynowane ruchy (kołysanie biodrami). Częste u początkujących.
    * **19-21%:** Standard amatorski. Dobrze wytrenowany kolarz klubowy.
    * **22-24%:** Poziom ELITE / PRO. Twoje mięśnie to maszyny.
    * **> 25%:** Podejrzane (chyba że jesteś zwycięzcą Tour de France). Często wynika z błędów pomiaru (np. miernik mocy zawyża, tętno zaniżone, jazda w dół).

    **Dlaczego GE spada w czasie?**
    Gdy się męczysz, rekrutujesz włókna mięśniowe typu II (szybkokurczliwe), które są mniej wydajne tlenowo. Dodatkowo rośnie temperatura ciała (Core Temp), co kosztuje energię. Spadek GE pod koniec długiego treningu to doskonały wskaźnik zmęczenia metabolicznego.
    """#

    static let modelIntro = "Estymacja Twojego CP i W' na podstawie krzywej mocy (MMP) z tego treningu. Używamy modelu liniowego: `Praca = CP * t + W'`."

    static let driftMapsDescription = #"""
    Analiza relacji między mocą, tętnem i saturacją mięśniową (SmO₂).
    **Drift HR** wskazuje na zmęczenie sercowo-naczyniowe,
    **spadek SmO₂** sugeruje narastający deficyt tlenowy.
    """#

    static let driftMapsInterpretation = #"""
    ### HR Drift Slope (bpm/min)
    - **> 0.5 bpm/min**: Znaczący drift - pogarszająca się wydolność sercowo-naczyniowa
    - **0.2 - 0.5 bpm/min**: Umiarkowany drift - normalne zmęczenie
    - **< 0.2 bpm/min**: Minimalny drift - dobra kondycja aerobowa

    ### SmO₂ Slope (%/min)
    - **< -0.3 %/min**: Postępujący deficyt tlenowy - przekroczenie progu
    - **-0.1 do -0.3 %/min**: Umiarkowany spadek - praca na granicy wydolności
    - **> -0.1 %/min**: Stabilna saturacja - praca w strefie tlenowej

    ### Korelacja Power-HR
    - **r > 0.7**: Silna zależność - typowa odpowiedź fizjologiczna
    - **r 0.4-0.7**: Umiarkowana zależność
    - **r < 0.4**: Słaba zależność - może wskazywać na problemy z danymi
    """#

    static let tteIntro = #"""
    Analiza maksymalnego czasu, przez który utrzymałeś zadaną moc.
    TTE mierzy Twoją zdolność do utrzymania intensywności na poziomie progu (FTP).
    """#

    static let tteTheory = #"""
    ### Definicja: Time-to-Exhaustion

    **TTE** (Time-to-Exhaustion) to maksymalny czas, przez który sportowiec może utrzymać zadaną intensywność wysiłku przed wyczerpaniem. W kontekście kolarstwa, TTE przy 100% FTP mierzy **wytrzymałość progową** — jak długo potrafisz pracować na granicy metabolizmu tlenowego i beztlenowego (Wilber et al., 2022).

    ---

    ### Tabela Interpretacji TTE przy 100% FTP

    | Poziom | TTE | Interpretacja |
    |---|---|---|
    | **Początkujący** | 20-40 min | Słaba wytrzymałość progowa. Dominacja metabolizmu beztlenowego, szybka akumulacja metabolitów |
    | **Amator** | 40-60 min | Typowy zakres dla rekreatyjnych kolarzy. Baza aerobowa w budowie |
    | **Zaawansowany** | 60-75 min | Dobra wytrzymałość progowa. Efektywny klirens mleczanu, wysoka ekonomia |
    | **Elitarny** | 75+ min | Wysoka tolerancja na intensywność progową. Typowe dla zawodników krajowych/elitarnych |
    | **Światowy** | 90+ min | Ekstremalna wytrzymałość. TTE >90 min przy 100% FTP to poziom WorldTour |

    ---

    ### 4 Mechanizmy Fizjologiczne Ograniczające TTE

    **1. Wyczerpanie W' (Work Capacity above CP)**
    TTE jest bezpośrednio powiązany z modelem CP/W'. Każdy wysiłek powyżej CP zużywa W' — skończoną pojemność pracy beztlenowej. Gdy W' się wyczerpie, organizm nie jest w stanie utrzymać zadanej mocy. Klimstra (2024) pokazał że W' jest kluczowym predyktorem TTE przy intensywnościach >CP.

    **2. Akumulacja Metabolitów i Zakwaszenie**
    Powyżej progu, produkcja H⁺ przekracza zdolność buforową mięśnia. Spadek pH hamuje enzymy glikolityczne (PFK) i interferuje z wiązaniem Ca²⁺ w sarkomerze → spadek siły skurczu. Lipková et al. (2022) wykazali że TTE koreluje z progiem mleczanowym (LT2) — im wyżej LT2 względem FTP, tym dłuższe TTE.

    **3. Zaburzenie Homeostazy Tlenowej**
    Goulding & Marwood (2023) pokazali że powyżej CP organizm nie utrzymuje homeostazy metabolicznej — VO2 rośnie do VO2max (VO2 slow component), a SmO2 spada do minimum. Punkt, w którym VO2 osiąga VO2max, wyznacza fizjologiczny limit TTE.

    **4. Zmęczenie Centralne (CNS Fatigue)**
    Przedłużony wysiłek na wysokim procencie FTP powoduje spadek rekrutacji jednostek motorycznych z powodu zmian w neurotransmisji (serotonina, dopamina, amoniak). Mózg "odcina" mięśnie aby chronić organizm przed uszkodzeniem.

    ---

    ### TTE a Critical Power vs FTP

    **FTP** (Functional Threshold Power) to estymacja mocy przy LT2 — zwykle ~95-100% CP. **CP** (Critical Power) to fizjologiczny próg homeostazy. TTE jest bardziej precyzyjny gdy odniesiony do CP niż FTP, ponieważ:
    - CP ma silniejszą podstawę fizjologiczną (Goulding & Marwood, 2023)
    - FTP jest estymacją subiektywną (test 20-minutowy × 0.95)
    - TTE @ 100% CP ≈ 20-30 min, podczas gdy TTE @ 100% FTP ≈ 40-75 min

    ---

    ### Wpływ Treningu na TTE

    Badania pokazują że TTE można poprawić o 15-30% w ciągu 8-12 tygodni:

    | Typ Treningu | Mechanizm | Efekt na TTE |
    |---|---|---|
    | **Interwały VO2max** (4-8 × 3-5min @ 110-120% FTP) | Zwiększenie VO2max, poprawa kinetyki VO2 | +10-20% |
    | **Tempo/SST** (2 × 20min @ 88-94% FTP) | Podniesienie progu mleczanowego, poprawa ekonomii | +15-25% |
    | **Jazda Z2** (3-5h @ 60-75% FTP) | Kapilaryzacja, mitochondria, oksydacja tłuszczów | +5-15% |
    | **Interwały powyżej CP** (5 × 3min @ 120% FTP) | Zwiększenie W', poprawa tolerancji na metabolity | +10-20% |

    ---

    ### TTE w Praktyce Wyścigowej

    - **Jazda indywidualna na czas:** TTE @ 105-110% FTP determinuje czy utrzymasz tempo do mety
    - **Podjazdy:** TTE @ 110-130% FTP decyduje czy "odjedziesz" czy "odpadniesz"
    - **Ataki:** Po każdym ataku powyżej CP, TTE mówi ile masz "paliwa" w baku W'
    - **Wyścigi kryterialne:** Wielokrotne wyczerpania i częściowe regeneracje W' — kluczowa jest szybkość rekonstytucji (Chorley et al., 2022)

    ---

    ### Bibliografia

    - Wilber et al. (2022). Time to exhaustion at estimated functional threshold power in road cyclists of different performance levels. *Journal of Science and Medicine in Sport*, 25(9), 740-745.
    - Goulding & Marwood (2023). Interaction of factors determining critical power. *Sports Medicine*, 53, 595–613.
    - Klimstra (2024). Estimate anaerobic work capacity and critical power with constant-power all-out test. *J. Funct. Morphol. Kinesiol.*, 9(4), 202.
    - Lipková et al. (2022). Determination of critical power using different possible approaches among endurance athletes: A review. *Int. J. Environ. Res. Public Health*, 19, 7589.
    - Chorley et al. (2022). Bi-exponential modelling of W′ reconstitution kinetics in trained cyclists. *European Journal of Applied Physiology*, 122, 677–689.
    """#

    static let trainingDistributionDescription = #"""
    Analiza czasu spędzonego w różnych strefach intensywności dla mocy, tętna i nasycenia tlenem mięśni (SmO2).
    Pozwala na ocenę struktury treningu i dostosowanie jej do celów przygotowawczych.
    """#

    static let trainingDistributionTheory = #"""
    ### Definicja i Znaczenie

    Rozkład treningowy (Time-in-Zone Analysis) to analiza czasu spędzonego w różnych
    strefach intensywności podczas treningu. Jest to kluczowe narzędzie do oceny
    jakości i struktury treningu oraz dostosowywania jej do konkretnych celów przygotowawczych.

    ### Fizjologiczne Podstawy Stref Intensywności

    Każda strefa intensywności wywołuje specyficzne adaptacje fizjologiczne:

    **Strefa Z1 - Regeneracyjna (<55% CP):**
    - Aktywacja metabolizmu tlenowego
    - Regeneracja i usuwanie metabolitów zmęczenia
    - Poprawa krążenia i przepływu krwi do mięśni
    - Dominuje metabolizm tłuszczowy

    **Strefa Z2 - Wytrzymałościowa (55-75% CP):**
    - Rozwój podstawy tlenowej
    - Zwiększenie liczby mitochondriów
    - Poprawa wykorzystania tłuszczów jako paliwa
    - Optymalna dla treningów podstawowych i regeneracji aktywnej

    **Strefa Z3 - Tempo (75-90% CP):**
    - Próg mleczanowy (LT1)
    - Zwiększona tolerancja na kwas mlekowy
    - Poprawa efektywności gospodarki węglowodanowej
    - Charakterystyczna dla tempów maratonowych

    **Strefa Z4 - Progowa (90-105% CP):**
    - Przedział około progu mleczanowego
    - Zwiększona buforowanie kwasu mlekowego
    - Adaptacje do wysokiego poziomu laktatu we krwi
    - Kluczowa dla poprawy progu mleczanowego

    **Strefa Z5 - VO2max (105-120% CP):**
    - Maksymalne pobranie tlenu
    - Rozwój maksymalnej wydolności tlenowej
    - Zwiększona pojemność sercowo-naczyniowa
    - Typowa dla interwałów poprawiających VO2max

    **Strefa Z6 - Beztlenowa (>120% CP):**
    - Maksymalna produkcja laktatu
    - Rozwój pojemności glycolitycznej
    - Adaptacje do wysokiego stężenia jonów wodoru
    - Charakterystyczna dla sprintów i powtórzeń supraprogowych

    ### Modele Rozkładu Treningowego

    W zależności od celów przygotowawczych stosuje się różne modele rozkładu:

    **Polaryzowany model (80/20):**
    - 80% czasu w strefach Z1-Z2 (łagodna intensywność)
    - 20% czasu w strefach Z5-Z6 (wysoka intensywność)
    - Minimalny czas w strefie Z3-Z4 (umiarkowana intensywność)
    - Skuteczny dla poprawy zarówno podstawy tlenowej jak i VO2max
    - Popularny wśród elitarnych biegaczy i kolarzy

    **Tradycyjny model:**
    - Równomierny rozkład między wszystkimi strefami
    - Wyższy procent czasu w strefach Z3-Z4
    - Dobry dla rozwoju uniwersalnej wydolności
    - Wymaga uważnej kontroli regeneracji

    **Hipertensyjny model:**
    - Dominacja stref Z4-Z5
    - Skupienie na podnoszeniu progu mleczanowego
    - Typowy dla przygotowań do jazdy na czas i triathlonu

    ### Wytyczne dotyczące Rozkładu w Zależności od Celu

    **Podstawowy okres przygotowawczy:**
    - Z1-Z2: 70-80%
    - Z3-Z4: 15-20%
    - Z5-Z6: 10-15%
    - Celem: rozwój podstawy tlenowej i efektywności metabolizmu tłuszczowego

    **Okres budowania formy:**
    - Z1-Z2: 50-60%
    - Z3-Z4: 25-35%
    - Z5-Z6: 15-25%
    - Celem: zwiększenie progu mleczanowego i VO2max

    **Okres szczytowy/przedstartowy:**
    - Z1-Z2: 30-40%
    - Z3-Z4: 30-40%
    - Z5-Z6: 20-30%
    - Celem: specyficzna przygotowanie do wymagań wyścigu

    **Regeneracja aktywna:**
    - Z1-Z2: 80-95%
    - Z3-Z6: 5-20%
    - Celem: przyspieszenie regeneracji bez całkowitego odpoczynku

    ### Monitorowanie i Adaptacja

    Regularna analiza rozkładu treningowego pozwala na:

    1. **Identyfikację niedoborów i nadmiarów**: Czy za dużo czasu spędzamy w "martwej strefie" Z3-Z4?
    2. **Ocena odpowiedzi treningowej**: Czy nasz organizm adaptuje się zgodnie z oczekiwaniami?
    3. **Indywidualizację planu**: Różni zawodnicy potrzebują różnych proporcji stref
    4. **Zapobieganie przetrenowaniu**: Wczesne wykrycie niezdrowego akumulowania się intensywności
    5. **Optymalizację okresowania**: Dostosowanie proporcji do fazy przygotowawczej

    ### Bibliografia (wybrane publikacje 2020-2026)

    1. Seiler, S., et al. (2021). "What is best practice for training intensity and duration distribution in endurance athletes?" *International Journal of Sports Physiology and Performance*, 16(1): 95-102.
    2. Neal, C.M., et al. (2022). "Training intensity distribution and performance in world-class endurance athletes." *Sports Medicine*, 52(4): 613-628.
    3. Stenling, A., et al. (2023). "Polarization vs. threshold training: Effects on endurance performance in well-trained cyclists." *European Journal of Applied Physiology*, 123(5): 1021-1034.
    4. Buchheit, M., et al. (2024). "High-intensity interval training solutions for endurance training: Sport-specific applications." *International Journal of Sports Physiology and Performance*, 19(2): 189-201.
    5. Laursen, P.B., et al. (2022). "Scientific foundations and practical applications of periodization in endurance sports." *Sports Medicine*, 52(8): 1833-1848.
    6. Snyder, A.C., et al. (2023). "Individualized training intensity distribution in elite endurance athletes: A case series approach." *International Journal of Sports Performance*, 18(4): 456-467.
    7. Murphy, M.M., et al. (2024). "Application of training intensity distribution models in Paralympic endurance sports." *International Journal of Sports Physiology and Performance*, 19(5): 678-690.
    8. Gibala, M.J., et al. (2022). "Time-efficient exercise interventions to improve cardiorespiratory fitness: A review." *Journal of Physiology*, 600(11): 2601-2614.
    """#

    static let aerobicEfficiencyTheory = #"""
    **Efficiency Factor (EF)** = Moc / Tętno [W/bpm]

    EF mierzy ile watów generujesz na każde uderzenie serca.
    Wyższy EF = lepsza wydajność tlenowa.

    **Interpretacja:**
    - EF rośnie w sezonie: adaptacja tlenowa, poprawa stroke volume
    - EF maleje: zmęczenie, przeładowanie, dehydration
    - Spadek EF >10% w trakcie sesji = istotny dryf sercowy

    **Strefy EF:**
    - Z1-Z2: EF powinien być stabilny i relatywnie wysoki
    - Z3-Z4: EF nieznacznie niższy ze względu na wyższe HR
    - Z5: EF może być zmienny (anaerobowy udział)

    **Bibliografia:**
    - Coggan AR (2003). Training zones and EF.
    - Sanders D et al. (2022). Cardiac drift quantification. IJSPP.
    """#

    static let hrvTheory = #"""
    ### Czym jest DFA Alpha-1?
    **Detrended Fluctuation Analysis ($\alpha_1$)** to zaawansowana metoda analizy zmienności rytmu serca, która mierzy tzw. **korelacje fraktalne**. W przeciwieństwie do prostych metryk (jak RMSSD), DFA bada strukturę czasową uderzeń serca.

    #### 🔍 Skala Alpha-1:
    *   **$\alpha_1 \approx 1.0$ (Szum Różowy / 1/f):** Optymalny stan. Rytm serca jest złożony i "zdrowo chaotyczny". Dominuje układ przywspółczulny (regeneracja).
    *   **$\alpha_1 \approx 0.75$ (Próg Aerobowy - VT1):** Punkt, w którym korelacje zaczynają zanikać. Układ nerwowy przechodzi w stan większego pobudzenia (stres metaboliczny).
    *   **$\alpha_1 \approx 0.50$ (Szum Biały / Losowy):** Całkowity brak korelacji. Serce bije "losowo" pod wpływem silnego stresu współczulnego. To moment **Progu Beztlenowego (VT2)**.

    ---

    ### 📈 Zastosowanie w WKO5 i INSCYD
    Nowoczesne systemy analityczne wykorzystują DFA Alpha-1 jako "cyfrowy kwas mlekowy". Pozwala to na:
    1.  **Bezkrwawe wyznaczanie progów**: Zamiast kłucia palca, analizujemy geometrię uderzeń serca.
    2.  **Monitorowanie kosztu metabolicznego**: Jeśli przy tej samej mocy Alpha-1 spada z czasem, oznacza to narastające zmęczenie centralne (dryf HRV).
    3.  **Indywidualną periodyzację**: Niskie Alpha-1 rano lub na początku treningu sugeruje niedostateczną regenerację.

    ---

    ### ⚠️ Uwagi Techniczne
    Analiza DFA jest niezwykle czuła na artefakty. Nawet 1-2 "zgubione" uderzenia serca mogą drastycznie zmienić wynik.
    *   **Wymagany sprzęt**: Pas piersiowy o wysokiej precyzji (np. Polar H10).
    *   **Stabilizacja**: Algorytm potrzebuje około 2 minut stabilnego wysiłku, aby poprawnie wyliczyć okno fraktalne.
    """#

    static let hrvMissingDataWarning = #"""
    ⚠️ **Brak wystarczających danych R-R (Inter-Beat Intervals).**

    Aby analiza DFA zadziałała, plik musi zawierać surowe dane o każdym uderzeniu serca, a nie tylko uśrednione tętno.
    * Sprawdź, czy Twój pas HR obsługuje HRV (np. Polar H10, Garmin HRM-Pro).
    * Upewnij się, że włączyłeś zapis zmienności tętna w zegarku/komputerze (często opcja "Log HRV").
    * Wymagane jest minimum 300 próbek z interwałami R-R > 0.
    """#

    static let hrvInfo = #"""
    💡 Analiza DFA Alpha-1 wymaga zaawansowanych obliczeń fraktalnych.
    Kliknij przycisk poniżej, aby uruchomić algorytm. Jeśli poprzednia próba się nie udała, upewnij się że dane są poprawne.
    """#

    static func hrvPoincareInterpretation(sd1: Double, sd2: Double) -> String {
        return """
        **📊 Interpretacja Kliniczna:**

        * **Kształt "Komety" / "Rakiety":** Fizjologiczna norma u sportowca. Długa oś (SD2) to ogólna zmienność, krótka oś (SD1) to nagłe zmiany (parasympatyka).
        * **Kształt "Kulisty":** Wysoki stres, dominacja współczulna (Fight or Flight) lub... bardzo równe tempo (metronom).
        * **SD1 (\(AKPerfMath.formatFixed(sd1, 1)) ms):** Czysta aktywność nerwu błędnego (regeneracja). Im więcej, tym lepiej.
        * **SD2 (\(AKPerfMath.formatFixed(sd2, 1)) ms):** Długotrwała zmienność (rytm dobowy + termoregulacja).

        *Punkty daleko od głównej chmury to zazwyczaj ektopie (dodatkowe skurcze) lub błędy pomiaru.*
        """
    }

    static let hemoInterpretation = #"""
    **💡 Interpretacja Hemodynamiczna (THb + SmO2):**

    THb (Total Hemoglobin) to wskaźnik objętości krwi ("tHb = pompa paliwowa"). SmO2 to wskaźnik zużycia ("SmO2 = bak").

    * **Scenariusz 1: Dobra praca (Wazodylatacja)**
        * **SmO2 SPADA 📉 | THb ROŚNIE 📈**
        * *Co to znaczy:* Mięsień pracuje mocno, metabolizm zużywa tlen, ale układ krążenia reaguje prawidłowo, rozszerzając naczynia i pompując więcej krwi. To zdrowy limit metaboliczny.

    * **Scenariusz 2: Okluzja / Limit Mechaniczny (UWAGA!)**
        * **SmO2 SPADA 📉 | THb SPADA 📉 (lub płaskie)**
        * *Co to znaczy:* "Wyżymanie gąbki". Napięcie mięśnia jest tak duże (lub kadencja za niska), że ciśnienie wewnątrzmięśniowe blokuje dopływ świeżej krwi.
        * *Działanie:* Zwiększ kadencję, sprawdź siodełko (czy nie uciska tętnic), popraw fit.

    * **Scenariusz 3: Venous Pooling (Zastój)**
        * **SmO2 ROŚNIE 📈 | THb ROŚNIE 📈**
        * *Kiedy:* Często podczas nagłego zatrzymania po wysiłku. Krew napływa, ale pompa mięśniowa nie odprowadza jej z powrotem.
    """#

    static let powerTrendsGuide = #"""
    - **5 s** — moc neuromięśniowa / sprint.
    - **1 min** — pojemność beztlenowa.
    - **5 min** — VO₂max / moc tlenowa maksymalna.
    - **20 min** — proxy FTP (≈95% z 20-min).

    Rekord = najlepszy wynik w wybranym zakresie; wartość = ostatnia sesja.
    """#

    static let intervalsPulsePowerGuide = #"""
    ### 🔬 Czym jest Pulse Power?

    **Pulse Power (PP)** to stosunek mocy mechanicznej do tętna — **W/bpm**. Mierzy, ile watów generujesz
    na każde uderzenie serca. To wskaźnik **efektywności krążeniowo-oddechowej**, który łączy w sobie:

    - **Objętość wyrzutową serca (SV)** — ile krwi serce tłoczy na uderzenie
    - **Ekstrakcję tlenu (a-vO₂ diff)** — ile tlenu mięśnie pobierają z krwi
    - **Efektywność mechaniczną (GE)** — ile energii metabolicznej zamieniasz na waty

    Z fizjologii: **Moc = HR × SV × a-vO₂ diff × GE**, więc PP = **SV × a-vO₂ diff × GE**.
    Im wyższe PP, tym bardziej wydajny Twój „silnik" tlenowy.

    ---

    ### 📊 Jak interpretować wykres?

    | Trend PP | Interpretacja | Co się dzieje |
    |---|---|---|
    | **Stabilny (±3%)** | ✅ Optymalny stan | Serce i mięśnie pracują stabilnie. Dobry stan nawodnienia i termoregulacji. |
    | **Spadek 3–5%** | ⚠️ Fizjologiczna norma | Typowy **cardiovascular drift** — wzrost HR z powodu wzrostu temperatury ciała i utraty osocza (Coates & Burr, 2018). |
    | **Spadek 5–10%** | 🔴 Wczesne zmęczenie | Odwodnienie ≥2% masy ciała, wyczerpanie glikogenu lub kumulacja ciepła. Czas na nawodnienie i węglowodany. |
    | **Spadek >10%** | 🛑 Znaczące zmęczenie | Poważny dryf kardiowaskularny. Ryzyko „zawału mocy" — drastyczny spadek wydolności. |

    ---

    ### 🧠 Fizjologia: Dlaczego PP spada w czasie?

    **1. Cardiovascular Drift (CV Drift)**
    Podczas długotrwałego wysiłku tętno rośnie mimo stałej mocy. To nie jest „poprawa wydolności" —
    to **kompensacja spadku objętości wyrzutowej serca**. Gdy tracisz potem osocze (nawet 10–15% objętości krwi),
    mniej krwi wraca do serca (↓ preload), więc serce musi bić szybciej, żeby utrzymać rzut serka
    (Walters & Cox, 2022; Barsumyan et al., 2025).

    **2. Temperatura ciała (Core Temp)**
    Wzrost temperatury rdzeniowej powyżej 38.5°C aktywuje termoregulację — krew kierowana jest do skóry
    w celu chłodzenia, co „krzywdzi" mięśnie. To tzw. **cardiovascular strain** — serce bije szybciej,
    ale dostarcza mniej O₂ do pracujących mięśni (Frontiers in Physiology, 2025).

    **3. Deplecja glikogenu**
    Gdy zapasy glikogenu w mięśniach i wątrobie maleją, organizm musi korzystać z mniej wydajnych
    źródeł energii (tłuszcze), co wymaga więcej O₂ na jednostkę mocy (↓ GE).
    Dodatkowo spadek glikogenu upośledza zdolność buforowania kwasu mlekowego,
    co przyspiesza rekrutację włókien typu II (mniej wydajnych tlenowo).

    **4. Rekrutacja włókien mięśniowych typu II**
    Gdy włókna typu I (wolnokurczliwe, wysoce wydajne tlenowo) się męczą,
    organizm rekrutuje włókna typu II (szybkokurczliwe), które zużywają więcej energii
    na jednostkę mocy → **GE spada** → **PP spada** (Dunst et al., 2023).

    ---

    ### 📈 Pulse Power jako wskaźnik zmęczenia

    Badanie Nuuttila et al. (2024, *European Journal of Sport Science*) pokazało, że
    **HR-power index** (odpowiednik PP) jest jednym z najwcześniejszych wskaźników overreachingu —
    różnice między grupami pojawiały się już po **6 dniach** overloadu,
    wcześniej niż subiektywne odczucia sportowców (gotowość do treningu, ból nóg).

    Barsumyan et al. (2025, *Frontiers in AI*) zastosowali machine learning do detekcji
    cardiovascular drift w oparciu o dane z power metera i HR — model trafnie
    klasyfikował zmęczenie na podstawie trendów podobnych do PP.

    ---

    ### 💡 Praktyczne wskazówki

    - **Porównuj PP między treningami**, nie tylko wewnątrz jednej jazdy.
      Trend PP w podobnych treningach z tygodnia na tydzień = najlepszy wskaźnik adaptacji.
    - **PP w Z2/Z3 jest najbardziej miarodajne.** Przy mocy >FTP HR lag zniekształca wynik.
    - **Spadek PP >5% + wysoki HR spoczynkowy** = silny sygnał niewystarczającej regeneracji.
    - **Wzrost PP w kolejnych tygodniach** = pozytywna adaptacja: wzrost SV i/lub GE.

    ---

    **Bibliografia:**
    - Nuuttila et al. (2024). Monitoring fatigue state with HR-based and subjective methods. *Eur J Sport Sci*, 24(7), 857–869.
    - Barsumyan et al. (2025). Quantifying training response in cycling based on cardiovascular drift using ML. *Frontiers in AI*, 8, 1623384.
    - Dunst et al. (2023). Time- and Fatigue-Dependent Efficiency during Maximal Cycling Sprints. *Sports*, 11, 29.
    - Walters & Cox (2022). Prolonged cycling reduces power output at the moderate-to-heavy intensity transition. *Eur J Appl Physiol*, 122, 2673–2682.
    - Coates, Millar & Burr (2018). Blunted Cardiac Output from Overtraining Is Related to Increased Arterial Stiffness. *Med Sci Sports Exerc*, 50(12), 2459–2464.
    - Gejl et al. (2024). Substrate utilization and durability during prolonged intermittent exercise in elite road cyclists. *Eur J Appl Physiol*, 124, 1801–1815.
    """#

    static let intervalsGEGuide = #"""
    ### 🔬 Czym jest Gross Efficiency?

    **Gross Efficiency (GE)** to stosunek mocy mechanicznej (watów na pedałach) do całkowitej mocy
    metabolicznej (energii z utleniania) — wyrażony w procentach. Mierzy, **ile procent energii z
    jedzenia i tlenu zamieniasz na użyteczną pracę**, a ile tracisz na ciepło.

    Wzór: **GE (%) = (Moc Mechaniczna / Moc Metaboliczna) × 100**

    Moc metaboliczną estymujemy z tętna za pomocą wzoru Keytela (Keytel et al., 1972),
    który jest standardem w monitorowaniu wydatku energetycznego w warunkach polowych.

    > ⚠️ **Uwaga:** Estymacja GE z HR ma ograniczenia. Wzór Keytela najlepiej działa
    > przy HR > 110 bpm i mocy > 100 W. Poniżej tych wartości wyniki są zawyżone.

    ---

    ### 📊 Tabela interpretacji GE

    | Zakres GE | Poziom | Co oznacza |
    |---|---|---|
    | **< 17%** | 🔴 Niska wydajność | Typowe dla początkujących. Dużo energii traconej na koordynację, napięcie izometryczne i produkcję ciepła. |
    | **17–19%** | 🟡 Poniżej średniej | Osoby rekreacyjnie aktywne. Rozwijalna technika pedałowania może podnieść GE o 2-3%. |
    | **19–21%** | ✅ Standard amatorski | Dobrze wytrenowany kolarz klubowy. Solidna baza tlenowa. |
    | **21–23%** | 🟢 Dobry poziom | Zaawansowany amator / zawodnik regionalny. Wysoki udział włókien typu I. |
    | **23–25%** | 🔵 ELITE / PRO | Kolarze zawodowi. Wedle badań Joyner & Coyle (2008), topowi endurance athletes osiągają GE ~23-25%. |
    | **> 25%** | ⚠️ Podejrzane | Prawdopodobnie błąd pomiaru: HR lag (tętno nie nadąża za mocą), jazda w dół, lub miernik mocy zawyża. Teoretyczny limit GE to ~27% (Mogensen et al., 2006). |

    ---

    ### 🧠 Czynniki determinujące GE

    **1. Typ włókien mięśniowych**
    GE jest silnie skorelowane z procentowym udziałem włókien typu I (wolnokurczliwych).
    Coyle et al. (1992) wykazali, że kolarze z >55% włókien I mieli GE ~23%,
    podczas gdy osoby z <45% — zaledwie ~19%. Włókna typu I zużywają mniej ATP
    na jednostkę siły (niższy ATPCOST) i mają wyższą efektywność mitochondrialną
    (Mogensen et al., 2006; Zoladz et al., 2025).

    **2. Kadens (Częstotliwość pedałowania)**
    Kamba et al. (2023) wykazali, że GE zmienia się z kadensem — **optymalny kadens dla GE
    wynosi zazwyczaj 70–90 rpm** przy umiarkowanej intensywności. Zbyt wysoki kadens (>100 rpm)
    zwiększa koszt energetyczny rekrutacji mięśni, Przekrocznie niski (<60 rpm) wymaga większej siły
    na pedał, co rekrutuje więcej włókien II (mniej wydajnych).

    **3. Trening i adaptacja**
    Wieloletni trening endurance zwiększa GE przez:
    - Hipertrofię włókien typu I i zwiększenie ich udziału
    - Wzrost gęstości mitochondrialnej (lepsze wykorzystanie O₂)
    - Poprawę koordynacji nerwowo-mięśniowej (mniej „przecieków" motorycznych)
    - Zmniejszenie niepotrzebnego napięcia izometrycznego (np. kołysanie biodrami)
    Zoladz et al. (2012) wykazali, że trening endurance zmniejsza nieliniowość relacji V̇O₂–moc.

    **4. Masa mięśniowa**
    Zoladz et al. (2025, *Scientific Reports*) wykazali paradoksalnie, że **większa masa mięśni nóg
    obniża GE** podczas jazdy o umiarkowanej intensywności. Powód: większa masa = wyższy
    „internal work" (koszt utrzymania i ruchu samej masy mięśniowej). To częściowo tłumaczy,
    dlaczego lekko zbudowani kolarze mogą mieć lepsze GE niż silnie umięśnieni.

    ---

    ### 📉 Dlaczego GE spada w czasie?

    Spadek GE w trakcie długotrwałego wysiłku to jeden z najdokładniejszych wskaźników **zmęczenia
    metabolicznego**. Mechanizmy:

    **1. Rekrutacja włókien typu II**
    Gdy włókna I są wyczerpane (deplekcja glikogenu), organizm rekrutuje włókna II
    (szybkokurczliwe), które zużywają ~2x więcej ATP na jednostkę mocy → GE spada
    (Zoladz et al., 2008; Cannon et al., 2014).

    **2. Deplecja glikogenu**
    Gejl et al. (2024, *Eur J Appl Physiol*) wykazali w badaniu na elitarnych kolarzach,
    że mimo wysokiego spożycia węglowodanów (~90g/h), kumulacyjna oksydacja CHO wyniosła ~630g
    podczas 4h jazdy — z czego ~270g pochodziło z glikogenu mięśniowego i wątrobowego.
    Gdy glikogen maleje, organizm przełącza się na tłuszcze (niższa wydajność tlenowa/ATP) → GE spada.

    **3. Termoregulacja**
    Wzrost temperatury rdzeniowej >38.5°C wymaga przesunięcia krwi do skóry w celu chłodzenia.
    To „okrada" mięśnie z O₂ i zwiększa koszt sercowo-naczyniowy, który nie przekłada się na moc
    mechaniczną → GE spada (tzw. cardiovascular strain).

    **4. Zmęczenie nerwowo-mięśniowe**
    Prolongowany wysiłek upośledza wzorzec rekrutacji jednostek motorycznych — mniej
    ekonomiczna sekwencja aktywacji mięśni, więcej „przecieków" siły, gorsza koordynacja
    mięśni agonistów/antagonistów (Fares et al., 2025).

    ---

    ### 📈 GE jako wskaźnik adaptacji do treningu

    - **Wzrost GE w kolejnych tygodniach** = jedna z najważniejszych adaptacji do treningu endurance.
      Zwiększenie GE z 20% na 22% oznacza, że przy tej samej mocy metabolicznej generujesz **10% więcej watów**.
    - **Porównuj GE w podobnych treningach** (ta sama intensywność, podobny kadens).
      GE jest czułe na kadens — porównywanie GE przy 70 rpm z GE przy 100 rpm jest mylące.
    - **GE w Z2/Z3 jest najbardziej miarodajne.** Przy mocy >FTP, anaerobic contribution zniekształca wynik.
    - **Najlepszy trend:** GE stabilne lub rosnące w Z2 przy rosnącej mocy = adaptacja.

    ---

    **Bibliografia:**
    - Zoladz et al. (2025). Higher legs muscle mass reduces gross mechanical efficiency. *Scientific Reports*, 15, 16469.
    - Zoladz et al. (2012). Endurance training decreases the non-linearity in the VO₂-power output relationship. *Exp Physiol*, 97(3), 386–399.
    - Gejl et al. (2024). Substrate utilization and durability during prolonged intermittent exercise in elite road cyclists. *Eur J Appl Physiol*, 124, 1801–1815.
    - Kamba et al. (2023). Effect of Gear Ratio and Cadence on Gross Efficiency. *Sports*, 11, 5.
    - Carlsson et al. (2020). Gross and delta efficiencies during uphill running and cycling among elite triathletes. *Eur J Appl Physiol*, 120, 1749–1761.
    - Coyle et al. (1992). Cycling efficiency is related to the percentage of type I muscle fibers. *Med Sci Sports Exerc*, 24(7), 782–788.
    - Joyner & Coyle (2008). Endurance exercise performance: the physiology of champions. *J Physiol*, 586(1), 35–44.
    - Mogensen et al. (2006). Cycling efficiency is related to low UCP3 content and to type I fibres. *J Physiol*, 571(3), 669–681.
    - Fares et al. (2025). Cycling exercise efficiency and economy: Exploring the role of phase angle. *J Elec Bioimpedance*, 16(1), 129–134.
    """#
}
