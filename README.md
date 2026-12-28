<img src="icon.png" width="100" alt="" align="right">

# Analiza Kolarska

Natywna aplikacja na Maca do analizy treningów kolarskich. Wczytaj plik CSV lub TXT, zaznacz fragment wysiłku na wykresie i porównaj zmiany mocy, tętna oraz natlenienia mięśni. Wyniki możesz zapisać jako raport PDF lub dane CSV.

Interfejs (SwiftUI) działa natywnie na macOS. Ciężkie obliczenia analityczne (statystyki, preprocessing, import CSV, filtry fizjologiczne, regresje, curve fitting) zostały przepisane na **Rust** i udostępnione Swift przez warstwę FFI (C ABI) w formie biblioteki dynamicznej `cdylib`, ładowanej w czasie uruchomienia przez `dlopen`/`dlsym`. Do analizy plików nie potrzebujesz konta, Pythona ani serwera.

## Wymagania

- **macOS 14 lub nowszy**
- Narzędzia programistyczne Apple (Swift tools 5.10, Xcode Command Line Tools)
- **Rust** (cargo 1.70+) — budowanie biblioteki `ak_core` jako `cdylib`

Sprawdzono na Apple Silicon z Apple Swift 6.4.4, SDK macOS 26.5 i Rust 1.100.1.

## Uruchomienie na macOS

```bash
git clone https://github.com/WielkiKrzych/Analiza_Kolarska.git
cd Analiza_Kolarska
bash build.sh
open .build/AnalizaKolarska.app
```

[Skrypt budowania](build.sh) najpierw kompiluje bibliotekę Rust (`cargo build --release` w katalogu `rust/`), kopiuje powstałą bibliotekę dynamiczną `libak_core.dylib` do `Sources/AK/Resources/`, a potem kompiluje pakiet Swift w trybie release, dodaje ikonę i podpisuje aplikację lokalnie (ad hoc). Gotowy pakiet `AnalizaKolarska.app` znajdziesz w ukrytym katalogu `.build`.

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

## Architektura (Swift + Rust przez FFI)

Aplikacja podzielona jest na dwa osobne pakiety, na wzór projektu [Analiza Biegowa](https://github.com/WielkiKrzych/Analiza_Biegowa):

| Warstwa | Język | Forma | Odpowiedzialność |
|--------|-------|-------|------------------|
| Interfejs (UI) | Swift / SwiftUI | Pakiet SPM (aplikacja) | Widoki, wykresy, nawigacja, raporty PDF |
| Logika analityczna | Rust (crate `ak_core`) | `cdylib` (`libak_core.dylib`) | Statystyki, preprocessing, import CSV, filtry, regresje, curve fitting |
| Most (FFI) | C ABI | `dlopen`/`dlsym` (RustBridge) | Wywołania Rust z Swift w czasie uruchomienia |

Kod Rust znajduje się w katalogu [`rust/`](rust/):
- `stats.rs` — statystyki NaN-aware, korelacja, regresja liniowa
- `series.rs` — rolling mean, interpolacje, ffill/bfill
- `preprocess.rs` — preprocessing 1 Hz (sort, wykrywanie przerw, resamplowanie, wygładzanie)
- `import.rs` — importer CSV/TXT (dekodowanie, parsowanie, czyszczenie HRV/RR)
- `performance.rs` — TTE, regresja, np.interp
- `physiology.rs` — filtry Butterworth/filtfilt, Savitzky-Golay, curve fitting, find_peaks, gradienty

Most FFI jest realizowany przez `RustBridge.swift` (singleton ładujący `libak_core.dylib` przez `dlopen`/`dlsym`) oraz `AKCoreFFI.swift` (funkcje pomocnicze delegujące do mostu). Wszystkie wywołania obliczeniowe w kodzie Swift idą przez FFI — widoki i logika UI pozostają niezmienione.

## Rozwój i testy

[Package.swift](Package.swift) definiuje aplikację i testy. Kod interfejsu znajduje się w [Desktop](Sources/AK/Desktop), a obliczenia w [Core](Sources/AK/Core), [Performance](Sources/AK/Performance) i [Physiology](Sources/AK/Physiology). Za zapis sesji odpowiada [History](Sources/AK/History).

Uruchom testy Swift z katalogu głównego projektu. [Skrypt](Checks/run.sh) działa z Command Line Tools bez pełnej instalacji Xcode:

```bash
bash Checks/run.sh
```

Uruchom testy Rust:

```bash
cd rust
cargo test --release
```

## Poprzednia wersja

[Ostatnia wersja Streamlit](https://github.com/WielkiKrzych/Analiza_Kolarska/tree/0d1b4f49f259e841f1dcd55df0561f00cda284ed) jest dostępna w historii Git wraz z ówczesną dokumentacją.

[Licencja MIT](LICENSE)
