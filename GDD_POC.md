# GDD_POC.md — Specyfikacja Techniczna Proof of Concept

## 1. Koncepcja i Widok (Izometria Voxelowa)
- **Gatunek:** Muzyczny Tactical Roguelike.
- **Widok:** Prawdziwe 3D w rzucie izometrycznym.
- **Konfiguracja kamery (`Camera3D`):**
  - `projection`: `Orthogonal`
  - `size`: `11.0`
  - `rotation_degrees`: `Vector3(-35.264, 45.0, 0.0)`
  - Pozycja ustawiona nad środkiem siatki 8x8 z lekkim marginesem na UI.
- **Oświetlenie:** `DirectionalLight3D` z włączonymi miękkimi cieniami + subtelne `WorldEnvironment` (ambient light dopasowany do klimatu lochu).

---

## 2. Siatka i Arena PoC (`GridManager`)
- **Wymiary pokoju:** $8 \times 8$ pól (`Vector2i(0, 0)` do `Vector2i(7, 7)`).
- **Rozmiar kafelka w świecie 3D:** `1.0 x 1.0` jednostki (`Vector2i(x, y)` mapuje się na `Vector3(x, 0.0, y)`).
- **Układ przeszkód w PoC:**
  - Ściany obwodowe na zewnątrz siatki (wizualne obramowanie).
  - Dwie nieprzechodnie kolumny/przeszkody wewnątrz pokoju na polach `Vector2i(3, 3)` oraz `Vector2i(4, 4)`.
- **Nawigacja:** `AStarGrid2D` bez ruchu po skosie (`diagonal_mode = DIAGONAL_MODE_NEVER`), dynamicznie aktualizujący zajętość pól przez przeszkody i żywe encje.

---

## 3. Encje i Statystyki

### A. Wojownik (Gracz)
- **Pozycja startowa:** `Vector2i(1, 1)`
- **Statystyki:**
  - `Max HP`: `30`
  - `Max AP`: `4` (odnawiane na początku każdej tury gracza)
  - `Limit zwrotów AP`: maksymalnie `2` zwroty `+1 AP` na jedną turę gracza.
- **Dostępne akcje:**
  1. **Ruch (`MOVE`):**
     - Koszt w walce: `1 AP` za 1 kratkę (ruch na sąsiednie wolne pole ortogonalne).
     - Koszt w eksploracji: `0 AP` (swobodny ruch bez paska rytmu).
  2. **Atak Mieczem (`ATTACK`, skrót `1`):**
     - Koszt bazowy: `2 AP` (z bonusem rytmu efektywnie `1 AP`).
     - Zasięg: `1` kratka (ortogonalnie).
     - Efekt: `6 DMG` fizycznych w cel.
  3. **Obrona / Garda (`DEFEND`, skrót `2`):**
     - Koszt bazowy: `1 AP` (z bonusem rytmu efektywnie `0 AP`).
     - Zasięg: `0` (cel: sam gracz).
     - Efekt: Nakłada status `GUARDED` do początku następnej tury gracza (redukuje otrzymywane obrażenia o `50%`, zaokrąglane w dół).
  4. **Zaklęcie: Akord Mocy (`SPELL`, skrót `3`):**
     - Koszt bazowy: `3 AP` (z bonusem rytmu efektywnie `2 AP`).
     - Zasięg: `1–3` kratki (odległość Manhattan $\le 3$, nie wymaga linii prostej).
     - Efekt: `10 DMG` magicznych w cel.
  5. **Przedmiot: Mikstura Zdrowia (`ITEM`, skrót `4`):**
     - Koszt bazowy: `1 AP` (z bonusem rytmu efektywnie `0 AP`).
     - Ładunki w PoC: `1` sztuka.
     - Efekt: Przywraca `+12 HP` (nie przekraczając `Max HP = 30`).

### B. Szczur (Przeciwnik)
- **Pozycja startowa:** `Vector2i(6, 6)`
- **Statystyki:**
  - `Max HP`: `18`
  - `Zasięg ruchu`: `2` kratki na turę
  - `Atak`: `4 DMG` (zasięg `1` kratka ortogonalnie)
  - `Zasięg wykrycia (Aggro)`: odległość Manhattan $\le 5$ pól.
- **Logika AI (`ENEMY_TURN`):**
  1. Sprawdź odległość Manhattan do gracza. Jeśli `== 1`, przejdź od razu do kroku 3.
  2. Wyznacz najkrótszą ścieżkę przez `AStarGrid2D` do sąsiedniego pola obok gracza i przesuń szczura o maksymalnie `2` pola (z animacją skoku dla każdego pola).
  3. Jeśli po ruchu szczur znajduje się na polu sąsiadującym z graczem (`Manhattan == 1`), wykonaj atak za `4 DMG` (uwzględniając status `GUARDED` gracza).
  4. Zakończ turę przeciwnika.

---

## 4. Przepływ Rozgrywki i Maszyna Stanów (`CombatManager`)

### Stany gry:
1. `EXPLORATION`:
   - Gracz porusza się swobodnie po siatce (WASD / strzałki lub kliknięcie sąsiedniego pola).
   - Po każdym kroku sprawdzany jest warunek wykrycia: `manhattan_distance(player, rat) <= 5`.
   - Gdy warunek jest spełniony, gra przełącza się w stan `COMBAT_PLAYER_TURN` (z wyraźnym komunikatem `"WALKA!"` i aktywacją metronomu bojowego).
2. `COMBAT_PLAYER_TURN` — **Dwuetapowe wykonywanie akcji:**
   - **Etap 1: Wybór akcji i celu (`SELECTING_ACTION` -> `SELECTING_TARGET`)**
     - Gracz wybiera akcję z paska UI lub klawiszem `1`–`4` (albo klika sąsiednie wolne pole, co wybiera akcję `MOVE` z już wskazanym celem).
     - Dla `ATTACK` i `SPELL` na siatce podświetlają się pola w zasięgu. Kliknięcie pola z przeciwnikiem blokuje cel.
     - Dla `DEFEND` i `ITEM` celem jest gracz — kliknięcie gracza lub ponowne wciśnięcie klawisza akcji blokuje cel.
     - Klawisz `ESC` lub Prawy Przycisk Myszy w dowolnym momencie przed zatwierdzeniem cofa wybór do `SELECTING_ACTION`.
   - **Etap 2: Rytmiczne zatwierdzenie (`AWAITING_BEAT_CONFIRM`)**
     - Aktywuje się centralny **Pasek Rytmu** (znaczniki zbiegają się z obu stron do punktu uderzenia w takt `110 BPM`).
     - Gracz naciska `Spację` (lub Lewy Przycisk Myszy na pasku rytmu), aby wykonać zaplanowaną akcję w takt muzyki.
     - Po rozstrzygnięciu uderzenia (wykonaniu akcji lub anulowaniu przy pudle), jeśli gracz ma `current_ap > 0` i wróg żyje, stan wraca do `SELECTING_ACTION`. Gracz może też w każdej chwili kliknąć **"Zakończ turę"** (`E` / przycisk UI).
3. `COMBAT_ENEMY_TURN`:
   - Szczur wykonuje ruch i ewentualny atak. Po zakończeniu animacji gra wraca do `COMBAT_PLAYER_TURN` (resetując `current_ap = 4` i `refunds_used = 0`).
4. `VICTORY` / `DEFEAT`:
   - Gdy HP szczura $\le 0 \rightarrow$ `VICTORY`.
   - Gdy HP gracza $\le 0 \rightarrow$ `DEFEAT`.
   - Wyświetla panel podsumowania z przyciskiem **"Zagraj ponownie"** (`get_tree().reload_current_scene()`).

---

## 5. System Rytmu i Okna Oceny (`BeatManager`)

- **Tempo bazowe:** `110 BPM` (`beat_interval = 60.0 / 110.0 ≈ 0.5454 s`).
- **Pomiar precyzji:** Obliczamy absolutną różnicę czasu $|\Delta t|$ (w milisekundach) między momentem wciśnięcia `rhythm_confirm` a najbliższym idealnym uderzeniem beatu (zarówno tuż przed, jak i tuż po bicie).

| Ocena trafienia | Okno czasowe ($|\Delta t|$) | Efekt akcji | Koszt AP | Feedback wizualny |
| :--- | :--- | :--- | :--- | :--- |
| **PERFECT (W rytm)** | $\le 110\text{ ms}$ | Akcja wykonuje się z **100% skutecznością** | Pełny koszt, a następnie **zwrot +1 AP** *(jeśli `refunds_used < 2`)* | Złoty błysk, tekst `"PERFECT! +1 AP"`, mikro-wstrząs kamery |
| **GOOD (Lekki rozjazd)** | $111\text{ ms} – 220\text{ ms}$ | Akcja wykonuje się z **100% skutecznością** | **Pełny koszt AP** (brak zwrotu) | Biało-błękitny błysk, tekst `"GOOD"` |
| **MISS (Krytyczne pudło)** | $> 220\text{ ms}$ | **ANULACJA AKCJI** *(brak obrażeń, ruchu, leczenia ani gardy; mikstura nie przepada)* | **Kara -1 AP** *(potknięcie; jeśli AP spadnie do 0, tura kończy się)* | Czerwony błysk, tekst `"MISS! -1 AP"`, animacja potknięcia |

---

## 6. Wytyczne dla modeli 3D z Meshy (`res://assets/models/`)

Aby wygenerowane w Meshy modele voxelowe pasowały bez ręcznych poprawek w edytorze:
- **Format eksportu:** `.glb` (Binary glTF).
- **Nazwy plików oczekiwane przez kod:**
  - `res://assets/models/warrior.glb` — Wojownik (postać gracza)
  - `res://assets/models/rat.glb` — Szczur (przeciwnik)
  - `res://assets/models/tile_floor.glb` *(opcjonalny)* — Kafelek podłogi `1.0 x 0.2 x 1.0`
  - `res://assets/models/obstacle.glb` *(opcjonalny)* — Kolumna/przeszkoda `0.9 x 1.5 x 0.9`
- **Skala i Pivot:**
  - Wysokość postaci: ok. `1.2 – 1.5` jednostki (szerokość podstawy max `0.8` jednostki, aby mieściła się na kafelku `1.0 x 1.0`).
  - Punkt *pivot* (`(0, 0, 0)`) umieszczony dokładnie **na środku podstawy (stóp)** modelu.
  - Orientacja: przód postaci skierowany wzdłuż osi `-Z` (standard Godot `look_at()`).

---

## 7. Wymagania dla UI (`CombatHUD`)
- **Górny pasek:** Licznik tury, aktualny tryb (`EKSPLORACJA` / `TURA GRACZA` / `TURA WROGA`), wskaźnik BPM (`110 BPM`).
- **Lewy panel:** Karta Wojownika (pasek HP `30/30`, ikony/kropki dostępnych AP `4/4`, aktywny status `GARDA`).
- **Prawy panel (widoczny po wykryciu wroga):** Karta Szczura (pasek HP `18/18`).
- **Dolny panel akcji:**
  - Przyciski z podpisem kosztu AP i skrótem klawiszowym: `[1] Atak (2 AP)`, `[2] Obrona (1 AP)`, `[3] Akord Mocy (3 AP)`, `[4] Mikstura (1 AP, x1)`, `[E] Koniec tury`.
  - Podpowiedź kontekstowa (np. *"Wybierz cel na siatce"* $\rightarrow$ *"Wciśnij SPACJĘ w rytm!"*).
- **Centralny Pasek Rytmu (`RhythmBarUI`):**
  - Zawsze widoczny w trakcie walki (pulsujący delikatnie w takt), a po przejściu do Etapu 2 (`AWAITING_BEAT_CONFIRM`) rozjaśniony z wyraźną strefą `PERFECT` (złota), `GOOD` (jasna) i znacznikami zbiegającymi się do środka.