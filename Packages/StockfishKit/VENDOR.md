# Stockfish (vendored)

- Wydanie: **Stockfish 19** (tag `sf_19`, opublikowany 2026-09-05), źródło: https://github.com/official-stockfish/Stockfish/archive/refs/tags/sf_19.tar.gz
- Skopiowany katalog `src/` → `Sources/CStockfish/stockfish/` bez zmian.
- Licencja: GPLv3 (`Copying.txt`), autorzy: `AUTHORS`.
- Sieć NNUE: `nn-1a298aa575a0.nnue` (SHA-256 zaczyna się od `1a298aa575a0`), pobrana z https://tests.stockfishchess.org/api/nn/nn-1a298aa575a0.nnue, leży w `Assets-private/nets/` (poza repo), ładowana opcją UCI `EvalFile`. SF19 ma jedną sieć (brak `EvalFileSmall`).

## Integracja SwiftPM

- `Package.swift`: Swift tools 6.0, Swift 6, macOS 14 / iOS 26, C++17. Kompilowane są wszystkie źródła silnika `.cpp`, w tym `nnue/` i `syzygy/`, poza `main.cpp` oraz `universal/`.
- Odstępstwo od dosłownego „wszystkie `.cpp` poza `main.cpp`”: `universal/entry_*.cpp` zawierają kolejne funkcje `main`, wymagają osobno zbudowanych wariantów ISA, a wersje ARM/RISC-V mają zależności linuksowe. `universal/nnue_embed.cpp` służy wyłącznie osadzaniu sieci w takim programie. Te pliki nie należą do biblioteki bez osadzonej NNUE; pozostają niezmienione w vendored źródłach.
- Definicje: `NNUE_EMBEDDING_OFF`, `NDEBUG`, `IS_64BIT`, `USE_POPCNT`. Clang używa `__builtin_popcountll` (stockfish/bitboard.h), więc wybiera instrukcje zgodne z architekturą docelową. Nie ma `-march=native`, `-mpopcnt`, AVX ani innych flag x86; kompilacja arm64 nie zależy od architektury Maca budującego pakiet. `-O3` zachowuje wydajność NNUE również przy budowaniu aplikacji w Debug.
- `module.modulemap` eksportuje tylko C API z `bridge.h`; Swift nie importuje prywatnych nagłówków C++.
- `bridge.cpp` wykonuje inicjalizację z oryginalnego `main.cpp` i uruchamia `UCIEngine::loop()` w wątku C++. Dwa potoki obsługują polecenia i odpowiedzi. Bufory `std::cin` / `std::cout` należą do tego pojedynczego runtime przez cały czas jego działania; deskryptory stdin/stdout hosta nie są przekierowywane. Przy zakończeniu procesu mostek wysyła `quit`, czeka na wątek i przywraca bufory. Nie należy równolegle korzystać z tych strumieni w innym kodzie C++ aplikacji.
- Aktory `Engine` korzystają z jednej sesji UCI i jednego konsumenta odpowiedzi. Równoczesne wyszukiwanie zwraca `EngineError.busy`; inny katalog sieci po inicjalizacji zwraca `networkAlreadyConfigured`. `stop()` oraz anulowanie zadania Swift opróżniają odpowiedź `bestmove` przed następnym wyszukiwaniem. Anulowane wyszukiwanie zgłasza `CancellationError`; zatrzymanie bez aktywnego wyszukiwania nie zamyka silnika.
- Konfiguracja: `Threads = max(1, activeProcessorCount - 2)`, `Hash = 64` MB, `EvalFile` = pełna ścieżka do jednej sieci. Poziomy ograniczone ustawiają `UCI_LimitStrength` i `UCI_Elo`; `.full` i `evaluate` wyłączają limit. Ocena (cp / mate) jest z perspektywy strony na ruchu, zgodnie z UCI.

## Pamięć współdzielona i piaskownica iOS

SF19 nie udostępnia opcji UCI ani definicji kompilatora wyłączającej shm. `stockfish/shm_unix.h` próbuje użyć katalogu `/tmp`, pliku tymczasowego i gniazda Unix; błędy są zwracane do `stockfish/shm.h`, który automatycznie wybiera `SharedMemoryBackendFallback` (pamięć lokalna). Korzystamy z tego istniejącego mechanizmu również w piaskownicy iOS, bez zmieniania `stockfish/`, podszywania się pod inną platformę ani wymyślonych flag. Działanie na fizycznym iPhonie oraz faktyczny wybór backendu trzeba potwierdzić przy integracji aplikacji (Task 5).

## Testy

`npm test` w root uruchamia ChessCore, a następnie `run-tests.mjs` tego pakietu. Testy korzystają z `SF_NETS_DIR`, jeżeli ustawiono tę zmienną; domyślnie szukają `../../../../Assets-private/nets` względem katalogu `Tests/StockfishKitTests`. Sieć nie jest kopiowana do pakietu ani osadzana w kodzie. Skrypt testowy trzyma cache SwiftPM/Clang w `.build/`, sprawdza liczbę testów XCTest i zwraca błąd również wtedy, gdy XCTest nie wykona żadnego testu.
