# CLAUDE.md — Instrukcje dla Claude Code (Isometric Rhythm Roguelike PoC)

## 1. Cel projektu
Zaimplementuj grywalny Proof of Concept (PoC) turowo-rytmicznego roguelike'a w rzucie izometrycznym 3D w silniku **Godot 4.x** (GDScript). Pełna specyfikacja mechaniki, statystyk i struktury scen znajduje się w pliku `GDD_POC.md`.

## 2. Inicjalizacja środowiska i Skills (OBOWIĄZKOWE NA START)
1. Przed napisaniem jakiegokolwiek kodu sprawdź dostępne w środowisku narzędzia i aktywuj odpowiednie **skills** oraz serwery MCP związane z **Godot Engine** (np. tworzenie scen `.tscn`, walidacja GDScript, podgląd drzewa węzłów), jeśli są dostępne w Twoim rejestrze narzędzi.
2. Zweryfikuj zainstalowaną wersję binarnego silnika w terminalu (`godot --version` lub odpowiednik w PATH), aby dostosować składnię do konkretnej wersji Godot 4.x.
3. Po każdej większej iteracji uruchamiaj bezgłową walidację projektu (np. `godot --headless --quit` lub uruchomienie głównej sceny testowej), aby wyłapać błędy parsowania GDScript i uszkodzone referencje węzłów.

## 3. Standardy techniczne i architektura (Godot 4)
- **Język i typowanie:** Używaj wyłącznie **GDScript ze ścisłym typowaniem statycznym** (`class_name`, jawne typy zmiennych, parametrów i wartości zwracanych `-> void`, `-> bool`, `-> Vector2i`). Unikaj dynamicznego `Variant`, chyba że wymaga tego API silnika.
- **Separacja logiki od widoku:**
  - Cała logika poruszania się, zasięgów i kolizji operuje na dyskretnej siatce 2D (`Vector2i` oraz `AStarGrid2D`).
  - Pozycje 3D (`Vector3`) węzłów są wyłącznie wizualną reprezentacją sterowaną przez `Tween`.
- **Synchronizacja rytmu (KRYTYCZNE):**
  - Nie opieraj detekcji rytmu wyłącznie na akumulacji `delta` w `_process()`.
  - Synchronizuj zegar muzyczny z buforem sprzętowym audio przy użyciu `AudioServer.get_time_since_last_mix()` oraz `AudioServer.get_output_latency()` względem pozycji odtwarzania `AudioStreamPlayer`.
  - Dostarcz proceduralny generator kliknięcia metronomu (`AudioStreamGenerator`), aby PoC działał rytmicznie od razu bez zewnętrznych plików `.ogg`/`.wav`.
- **Komunikacja:** Używaj sygnałów (`signal`) do komunikacji między menedżerami (`BeatManager`, `GridManager`, `CombatManager`) a warstwą UI (`CombatHUD`).

## 4. Obsługa assetów 3D (Meshy `.glb` + Procedural Fallback)
- Projekty modeli 3D będą dostarczane jako pliki `.glb` z **Meshy** do katalogu `res://assets/models/`.
- Każdy węzeł encji/kafelka musi sprawdzać istnienie docelowego pliku `.glb` (`ResourceLoader.exists(...)`).
  - **Jeśli plik `.glb` istnieje:** załaduj go jako scenę podrzędną.
  - **Jeśli pliku `.glb` jeszcze brak:** wygeneruj estetyczny placeholder voxelowy z prymitywów `MeshInstance3D` (`BoxMesh` / `CapsuleMesh` z odpowiednim `StandardMaterial3D`), aby projekt był w 100% uruchamialny od pierwszego commita.
- **Animacje proceduralne:** Modele z Meshy mogą być statyczne lub w pozie T-pose. Zaimplementuj reużywalny komponent `ProceduralAnimator` (`Node`), który realizuje:
  - pulsowanie skali w rytm BPM (`on_beat`),
  - skok po paraboli przy zmianie pola na siatce,
  - szybki wypad do przodu (lunge) przy ataku,
  - zachwianie i czerwony błysk materiału przy otrzymaniu obrażeń lub krytycznym pudle rytmicznym.

## 5. Struktura katalogów projektu
Utrzymuj czystą strukturę katalogów:
```text
res://
├── assets/
│   └── models/          # Docelowe pliki .glb z Meshy (warrior.glb, rat.glb, itp.)
├── scenes/
│   ├── main.tscn        # Główna scena testowa (kamera izometryczna, oświetlenie, pokój)
│   ├── entities/        # Sceny gracza i przeciwników
│   └── ui/              # HUD walki i pasek rytmu
├── scripts/
│   ├── core/            # BeatManager, GridManager, CombatManager, GameTypes
│   ├── entities/        # GridEntity, PlayerController, EnemyAI, ProceduralAnimator
│   └── ui/              # CombatHUD, RhythmBarUI
├── CLAUDE.md
└── GDD_POC.md
```

## 6. Kolejność implementacji
1. Konfiguracja `project.godot` (akcje wejściowe: `move_up`, `move_down`, `move_left`, `move_right`, `action_1`..`action_4`, `rhythm_confirm`, `cancel_action`).
2. `BeatManager` (zegar 110 BPM + syntezator kliknięcia metronomu + obliczanie odchylenia czasowego).
3. `GridManager` + scena `main.tscn` (siatka 8x8, `Camera3D` izometryczna, nawigacja `AStarGrid2D`, podświetlanie pól).
4. `GridEntity`, `ProceduralAnimator`, `PlayerController` oraz `EnemyAI` (szczur).
5. `CombatManager` (maszyna stanów, dwuetapowy wybór akcji + celu i zatwierdzenie rytmiczne).
6. `CombatHUD` i `RhythmBarUI` (paski HP, AP, przyciski akcji, wizualny pasek zbiegania się nut, komunikaty `PERFECT` / `GOOD` / `MISS` i ekran końca gry).

## 7. GitHub Workflow

Praca nad każdym GitHub Issue (zob. Milestones `M1`–`M4` w repozytorium) odbywa się wyłącznie według poniższego przepływu — nigdy bezpośrednio na `main`:

1. **Branch:** Dla każdego issue utwórz dedykowaną gałąź z `main` o nazwie `feat/<numer-issue>-<slug>` (np. `feat/1-point-and-click-movement`).
2. **Implementacja:** Zaimplementuj zakres issue na tej gałęzi, commitując inkrementalnie.
3. **Weryfikacja:** Przed otwarciem PR uruchom pełny headless pakiet testów (`godot --headless --script res://tests/<nazwa>.gd` dla każdego pliku testowego) oraz bezgłowy boot projektu (`godot --headless --quit`) — wszystkie testy muszą przejść czysto (exit code 0, bez błędów parsowania/referencji) przed przejściem dalej.
4. **Push:** Wypchnij gałąź do `origin` (`git push -u origin feat/<numer-issue>-<slug>`).
5. **Pull Request:** Otwórz PR do `main` za pomocą `gh pr create`, z opisem zawierającym `Closes #<numer-issue>` (automatyczne zamknięcie issue po scaleniu).
6. **Merge:** Po potwierdzeniu zielonych testów scal PR za pomocą `gh pr merge --squash --delete-branch` (squash merge + automatyczne usunięcie gałęzi zdalnej i lokalnej).

Nigdy nie pomijaj kroku 3 (weryfikacja headless) i nigdy nie scalaj PR z niezielonym pakietem testów.