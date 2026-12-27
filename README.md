<img src="icon.png" width="100" alt="" align="right">

# Analiza Kolarska

Natywna aplikacja na Maca do analizy treningów kolarskich. Wczytaj plik CSV lub TXT, zaznacz fragment wysiłku na wykresie i porównaj zmiany mocy, tętna oraz natlenienia mięśni. Wyniki możesz zapisać jako raport PDF lub dane CSV.

Interfejs i obliczenia działają lokalnie w Swift. Do analizy plików nie potrzebujesz konta, Pythona ani serwera.

## Uruchomienie na macOS

Wymagany jest **macOS 14 lub nowszy** oraz narzędzia programistyczne Apple z obsługą Swift tools 5.10. Wersję lokalną sprawdzono na Apple Silicon z Apple Swift 6.4.4 i SDK macOS 26.5.

```bash
git clone https://github.com/WielkiKrzych/Analiza_Kolarska.git
cd Analiza_Kolarska
bash build.sh
open .build/AnalizaKolarska.app
```

[Skrypt budowania](build.sh) kompiluje wersję release, dodaje ikonę i podpisuje aplikację lokalnie (ad hoc). Gotowy pakiet `AnalizaKolarska.app` znajdziesz w ukrytym katalogu `.build`.

## Pierwszy trening

1. Wybierz **Wgraj plik (CSV / TXT)** lub przeciągnij plik na okno aplikacji.
2. Sprawdź ustawienia zawodnika i progi używane do wyznaczania stref.
3. Otwórz **Podsumowanie** lub **Raport z KPI**. Na wykresach zaznacz zakres czasu, aby przyjrzeć się wybranemu interwałowi.
4. Wybierz **Raport PDF** lub **Dane CSV**, aby zapisać wyniki.

| Obszar | Co możesz sprawdzić |
| --- | --- |
| Moc | Moc znormalizowana, krzywa mocy, strefy i czas do wyczerpania (TTE) |
| Tętno i biomechanika | Dryf tętna, efektywność tlenowa i kadencja |
| Fizjologia | HRV, SmO₂, wentylacja i obciążenie cieplne |
| Przebieg treningu | Interwały, rozkład intensywności i zapotrzebowanie na energię |

Zakres analizy zależy od kolumn w pliku. Przykładowo do analizy HRV potrzebne są odstępy R–R. Sam zapis tętna nie zawiera tych pomiarów.

## Dane i prywatność

Historia sesji korzysta z SQLite. Domyślny [katalog danych](Sources/AK/History/HistorySupport.swift) to `~/Library/Application Support/AnalizaKolarska/`. Przechowuj kopie swoich treningów poza katalogiem projektu. Klucze API, lokalne wagi modelu i baza treningów nie są dołączone do tej wersji.

## Rozwój i testy

[Package.swift](Package.swift) definiuje aplikację i testy. Kod interfejsu znajduje się w [Desktop](Sources/AK/Desktop), a obliczenia w [Core](Sources/AK/Core), [Performance](Sources/AK/Performance) i [Physiology](Sources/AK/Physiology). Za zapis sesji odpowiada [History](Sources/AK/History).

Uruchom [testy](Tests/AKTests) z katalogu głównego projektu. [Skrypt](Checks/run.sh) działa z Command Line Tools bez pełnej instalacji Xcode.

```bash
bash Checks/run.sh
```

## Poprzednia wersja

[Ostatnia wersja Streamlit](https://github.com/WielkiKrzych/Analiza_Kolarska/tree/0d1b4f49f259e841f1dcd55df0561f00cda284ed) jest dostępna w historii Git wraz z ówczesną dokumentacją.

[Licencja MIT](LICENSE)
