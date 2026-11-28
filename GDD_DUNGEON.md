# GDD_DUNGEON.md — Rozszerzenie: Wielopokojowy Loch i ZombieMag

## 1. Cel iteracji
Rozbuduj istniejący PoC z pojedynczego pokoju 8x8 do wielopokojowego lochu (4 połączone pomieszczenia) z obsługą wielu przeciwników w jednej walce, nowym wrogiem dystansowym (`ZombieMag`) oraz systemem linii wzroku (Line of Sight). Zachowaj pełną kompatybilność z obecnym systemem rytmu (`BeatManager`), paskiem `RhythmBarUI` oraz podświetlaniem zasięgu na siatce.

## 2. Architektura Lochu (`DungeonGenerator` / `GridManager`)
- **Jednolita siatka:** Mapa o wymiarach `28 x 22` pól (`Vector2i`), podzielona na 4 pokoje połączone korytarzami o szerokości `1–2` pól oraz drzwiami (`DoorTile`).
- **Dane kafelka (`TileData`):**
  - `room_id: int` (`0` do `3` dla pokojów, `-1` dla korytarzy).
  - `tile_type`: `FLOOR`, `WALL`, `OBSTACLE` (kolumna), `DOOR_CLOSED`, `DOOR_OPEN`.
  - `pickup_item: String` (np. `"health_potion"`).
- **Układ 4 pokojów (deterministyczny układ w kodzie dla powtarzalnych testów):**
  1. **Pokój 0 (Start, 8x8):** Gracz startuje w lewym górnym rogu; 1x `Rat` po przeciwnej stronie.
  2. **Pokój 1 (Sala Kolumnowa, 9x9):** 3 kolumny (`OBSTACLE`) rozstawione niesymetrycznie jako osłony; 1x `Rat` + 1x `ZombieMage`; na jednym z bocznych pól leży `health_potion` (+1 ładunek mikstury po wejściu na pole w trybie `EXPLORATION`).
  3. **Pokój 2 (Korytarz Ognia Krzyżowego, 10x7):** 2 kolumny na środku; 1x `Rat` z przodu + 2x `ZombieMage` na tylnej linii.
  4. **Pokój 3 (Komnata Finałowa, 9x9):** 4 kolumny; 2x `Rat` + 2x `ZombieMage`.
- **Mgła wojny / Widoczność pokojów:**
  - Pokoje nieodkryte (`discovered == false`) mają ukrytą zawartość (wrogowie i kafelki pokoju `N` stają się widoczne dopiero w momencie, gdy gracz wejdzie do korytarza prowadzącego do pokoju `N` lub otworzy jego drzwi).
- **Drzwi i przejścia:**
  - `DOOR_CLOSED` blokuje ruch (`AStarGrid2D` traktuje je jako solidne) dopóki w poprzednim pokoju żyją przeciwnicy.
  - Po wyczyszczeniu wszystkich wrogów w aktywnym `room_id`:
    1. Drzwi prowadzące dalej zmieniają stan na `DOOR_OPEN` (odblokowanie w `AStarGrid2D` + wizualne otwarcie/zmiana koloru).
    2. Gracz otrzymuje pasywne leczenie **+6 HP** (do `Max HP = 30`) z komunikatem `"POKÓJ OCZYSZCZONY! +6 HP"`.
    3. Gra wraca do stanu `EXPLORATION`.

## 3. Kamera w Wielopokojowym Lochu (`CameraController`)
- `Camera3D` zachowuje rzut izometryczny (`Orthogonal`, `rotation_degrees = Vector3(-35.264, 45.0, 0.0)`).
- W stanie `EXPLORATION`: kamera płynnie podąża (`lerp` z prędkością `5.0`) za pozycją `Vector3` gracza.
- W stanie `COMBAT_*`: kamera płynnie centruje się na środku geometrycznym aktywnego pokoju (`active_room_center`), dostosowując lekko `size` (np. `12.5`), aby cały pokój był czytelny.

## 4. Kolejka Wielu Przeciwników (`CombatManager`)
- Zastąp pojedynczą referencję `rat` listą `active_enemies: Array[EnemyEntity]` obejmującą wszystkich żywych wrogów przypisanych do `active_room_id`.
- **Wyzwalanie walki:** Gdy gracz postawi pierwszy krok wewnątrz nieoczyszczonego pokoju (`room_id >= 0` z żywymi wrogami), aktywują się wszyscy wrogowie z tego pokoju, wyświetla się komunikat `"WALKA!"` i startuje `COMBAT_PLAYER_TURN`.
- **Tura wrogów (`COMBAT_ENEMY_TURN`):**
  - Wrogowie wykonują swoje akcje sekwencyjnie jeden po drugim (najpierw jednostki walczące wręcz `Rat`, następnie dystansowe `ZombieMage`).
  - Między akcjami poszczególnych wrogów zachowaj krótki odstęp (np. `1` takt beatu = `0.545 s`), aby gracz mógł śledzić każdy ruch i atak.
  - Jeśli w trakcie tury wrogów HP gracza spadnie do `<= 0`, natychmiast przerwij kolejkę i przejdź do `DEFEAT`.
- **Warunek zwycięstwa (`VICTORY`):** Dopiero po oczyszczeniu ostatniego pokoju (`Pokój 3`, brak żywych wrogów w całym lochu).

## 5. Nowy Przeciwnik: `ZombieMage`
- **Model 3D:** `res://assets/models/zombie_mage.glb` (jeśli brak pliku, wygeneruj proceduralny fallback z `MeshInstance3D`: fioletowa szata z kapsuły/cylindra oraz stożkowy kapelusz maga).
- **Statystyki bazowe:**
  - `Max HP`: `16`
  - `Move Range`: `1` kratka na turę
  - `Primary Attack (Mroczny Pocisk)`: `5 DMG`, zasięg Manhattan `2..4` kratek, wymaga **Line of Sight**.
  - `Fallback Melee Attack (Uderzenie Kosturem)`: `2 DMG`, zasięg Manhattan `1` kratka (gdy nie może odskoczyć).
- **Line of Sight (`GridManager.has_line_of_sight(from: Vector2i, to: Vector2i) -> bool`):**
  - Implementacja siatkowego raycastu (algorytm Bresenhama / supercover) między `from` a `to`.
  - Zwraca `false`, jeśli którykolwiek pośredni kafelek ma typ `WALL`, `OBSTACLE` lub `DOOR_CLOSED`. (Inne jednostki nie blokują linii strzału).
  - *Dodatkowo:* Zastosuj ten sam `has_line_of_sight` lub wyraźny wskaźnik dla zaklęcia gracza *Akord Mocy* (jeśli zgodnie z `GDD_POC.md` *Akord Mocy* ignoruje przeszkody, pozostaw jego działanie bez zmian, aby gracz miał przewagę taktyczną nad magiem).
- **Algorytm AI (`ZombieMageAI`):**
  1. Oblicz `dist = manhattan_distance(self_pos, player_pos)`.
  2. **Krok Kitingu:** Jeśli `dist == 1`, przeszukaj sąsiednie wolne kafelki (w obrębie tego samego pokoju) i wybierz ten, który maksymalizuje `manhattan_distance` do gracza (preferując pola z czystym LoS). Wykonaj ruch o 1 pole. Przelicz `dist`.
  3. **Krok Ataku lub Zbliżenia:**
     - Jeśli `dist >= 2 and dist <= 4` oraz `has_line_of_sight(self_pos, player_pos)`: wystrzel *Mroczny Pocisk* (`5 DMG` z uwzględnieniem statusu `GUARDED` gracza). Odtwórz animację fioletowego pocisku (`Node3D` z `SphereMesh` lecący po paraboli/linii do gracza przez `0.35 s`).
     - Else if `dist == 1`: wykonaj *Uderzenie Kosturem* (`2 DMG`).
     - Else (`dist > 4` lub brak LoS): znajdź najbliższy wolny kafelek w pokoju, z którego `dist in 2..4` i `has_line_of_sight == true`, wyznacz ścieżkę przez `AStarGrid2D` i przesuń się o `1` pole w jego kierunku.

## 6. Aktualizacja UI (`CombatHUD`)
- **Panel wrogów:** Zamiast pojedynczego paska HP szczura wyświetlaj dynamiczną listę/karty wszystkich żywych wrogów w aktywnym pokoju (np. `Szczur: 18/18 HP`, `ZombieMag: 16/16 HP`), podświetlając aktualnie celowanego lub wykonującego turę przeciwnika.
- **Wskaźnik postępu lochu:** Na górnym pasku dodaj informację `Pokój: 1/4`.
- **Podgląd zasięgu wroga (opcjonalny hover):** Najechanie myszką na `ZombieMaga` podczas tury gracza może subtelnie podświetlić pola w jego zasięgu strzału (z uwzględnieniem LoS), ułatwiając planowanie krycia się za kolumnami.