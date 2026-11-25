# Isometric Rhythm Roguelike PoC Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a fully playable Godot 4.x PoC of a turn-based/rhythm tactical roguelike: an 8x8 isometric arena where a Warrior fights a Rat, confirming every combat action on a 110 BPM beat.

**Architecture:** Strict logic/view separation. Pure `Vector2i` grid state and `AStarGrid2D` pathfinding drive all game logic; `Vector3` node transforms are purely visual and animated by `Tween`. Three signal-driven managers (`BeatManager`, `GridManager`, `CombatManager`) own all state; `CombatHUD`/`RhythmBarUI` only listen to their signals, never poll. Every 3D entity/tile checks `ResourceLoader.exists()` for a Meshy `.glb` and falls back to a procedural voxel placeholder, so the project runs with zero external assets.

**Tech Stack:** Godot 4.7.1 (installed at `/Users/dave/.local/bin/godot`), GDScript with strict static typing only. No third-party test addon is installed (no GUT), so this plan uses a tiny custom headless test harness (Task 1) run via `godot --headless --script res://tests/<name>.gd`.

**Spec:** `/Users/dave/Documents/Repositories/dadadadunnnn/GDD_POC.md` (mechanics, stats, state machine, rhythm windows, UI requirements) and `/Users/dave/Documents/Repositories/dadadadunnnn/CLAUDE.md` (architecture rules, directory layout, implementation order) — both travel with this plan; executors read all three documents.

## Global Constraints

- Godot version: 4.7.1 stable, binary at `/Users/dave/.local/bin/godot` (CLAUDE.md §2.2).
- GDScript only, strict static typing everywhere: `class_name`, explicit types on every variable/parameter/return (`-> void`, `-> bool`, `-> Vector2i`, etc.); avoid `Variant` except where engine API forces it (CLAUDE.md §3).
- All movement/range/collision logic operates on `Vector2i` + `AStarGrid2D`; node `Vector3` positions are visual-only, driven by `Tween` (CLAUDE.md §3).
- The beat clock must sync to the audio hardware via `AudioServer.get_time_since_last_mix()` and `AudioServer.get_output_latency()` against an `AudioStreamPlayer`'s playback position — never rely on `_process(delta)` accumulation alone (CLAUDE.md §3, GDD §5).
- Procedural metronome click via `AudioStreamGenerator` — the PoC must run with zero external `.ogg`/`.wav` files (CLAUDE.md §3).
- Managers (`BeatManager`, `GridManager`, `CombatManager`) talk to the UI layer only through `signal`, never via polling (CLAUDE.md §3).
- Every entity/tile node checks `ResourceLoader.exists("res://assets/models/<name>.glb")`; if missing, it builds a procedural voxel placeholder from `MeshInstance3D` (`BoxMesh`/`CapsuleMesh` + `StandardMaterial3D`) so the project is 100% runnable from the first commit (CLAUDE.md §4).
- Fixed directory layout (CLAUDE.md §5): `assets/models/`, `scenes/{main.tscn,entities/,ui/}`, `scripts/{core/,entities/,ui/}`. This plan additionally uses a top-level `tests/` directory for the headless test harness (not in CLAUDE.md's list, but required for TDD and does not conflict with it).
- Input actions required in `project.godot`: `move_up`, `move_down`, `move_left`, `move_right`, `action_1`..`action_4`, `rhythm_confirm`, `cancel_action` (CLAUDE.md §6.1).
- Tempo: 110 BPM, `beat_interval = 60.0 / 110.0 ≈ 0.5454s` (GDD §5).
- Grid: 8x8, `Vector2i(0,0)`..`Vector2i(7,7)`; static obstacles at `Vector2i(3,3)` and `Vector2i(4,4)`; no diagonal movement (`diagonal_mode = DIAGONAL_MODE_NEVER`) (GDD §2).
- Camera: `Camera3D` orthogonal, `size = 11.0`, `rotation_degrees = Vector3(-35.264, 45.0, 0.0)` (GDD §1).
- Warrior stats: `max_hp=30`, `max_ap=4`, max 2 `+1 AP` refunds per player turn, action costs `MOVE=1`(combat)/`0`(exploration), `ATTACK=2` (range 1, 6 dmg), `DEFEND=1` (GUARDED: -50% dmg, floor, until start of next player turn), `SPELL=3` (Manhattan range 1-3, 10 dmg), `ITEM=1` (1 charge, +12 HP capped at max) (GDD §3A).
- Rat stats: `max_hp=18`, move range 2/turn, attack 4 dmg (range 1), aggro range Manhattan ≤5 (GDD §3B).
- Rhythm windows (GDD §5): `PERFECT` ≤110ms → full effect, full AP cost, then `+1 AP` refund if `refunds_used<2`; `GOOD` 111-220ms → full effect, full AP cost, no refund; `MISS` >220ms → action cancelled entirely (no dmg/move/heal/guard, item not consumed), flat `-1 AP` stumble penalty, turn ends if AP hits 0.
- After each task, run the project headless (`godot --headless --quit` from the project root, plus the task's own test script) to catch GDScript parse errors and broken node references before moving on (CLAUDE.md §2.3).

## Review Focus

- **MISS must truly no-op.** A missed rhythm confirm must not consume the single potion charge, change HP, apply GUARDED, or move any entity — only the flat -1 AP stumble applies (GDD §5). Task 10 tests this explicitly for the `ITEM` action.
- **Refund cap is per-turn, not per-action.** A third `PERFECT` in the same player turn must grant no further `+1 AP` once `refunds_used == 2` (GDD §3A). Task 10 tests the boundary at exactly 2 prior refunds.
- **GUARDED rounds down and survives the whole enemy turn.** Damage reduction is `floor(dmg * 0.5)`, and the status is only cleared at the start of the *next* player turn, not immediately after one hit is absorbed (GDD §3A/§4). Task 8 tests a non-trivial (odd) damage value and that GUARDED is still active after `take_damage` is called once.
- **Pathfinding never cuts a diagonal and respects live occupancy.** `AStarGrid2D` must detour around `Vector2i(3,3)`/`Vector2i(4,4)` and around any cell currently occupied by a live entity, never stepping diagonally (GDD §2). Task 5 tests a path between two diagonally-adjacent-only cells.
- **Aggro boundary and capped rat movement.** The exploration→combat trigger must fire at Manhattan distance exactly `5` and stay in `EXPLORATION` at `6`; the rat must stop after at most 2 tiles of movement even when the shortest path to a cell adjacent to the player is longer than 2 (GDD §3B/§4). Tasks 9 and 11 test both boundaries.

---

## File Structure

```
project.godot
tests/
  test_harness.gd           # tiny assert-and-report base (extends SceneTree)
  test_beat_manager.gd
  test_grid_manager.gd
  test_player_controller.gd
  test_enemy_ai.gd
  test_combat_manager.gd
scripts/core/
  game_types.gd              # class_name GameTypes — enums + tuning constants
  beat_manager.gd            # class_name BeatManager extends Node
  grid_manager.gd            # class_name GridManager extends Node
  combat_manager.gd          # class_name CombatManager extends Node
scripts/entities/
  model_loader.gd            # class_name ModelLoader — glb-or-placeholder helper
  grid_entity.gd             # class_name GridEntity extends Node3D
  procedural_animator.gd     # class_name ProceduralAnimator extends Node
  player_controller.gd       # class_name PlayerController extends GridEntity
  enemy_ai.gd                # class_name EnemyAI extends GridEntity
scripts/ui/
  combat_hud.gd              # class_name CombatHUD extends Control
  rhythm_bar_ui.gd           # class_name RhythmBarUI extends Control
scenes/
  main.tscn
  entities/player.tscn
  entities/rat.tscn
  ui/combat_hud.tscn
  ui/rhythm_bar_ui.tscn
assets/models/                # left empty; placeholder fallback covers the PoC
```

---

### Task 1: Project Setup, Input Map, Test Harness

**Files:**
- Create: `project.godot`
- Create: `tests/test_harness.gd`
- Create: directory skeleton (`assets/models/`, `scenes/entities/`, `scenes/ui/`, `scripts/core/`, `scripts/entities/`, `scripts/ui/`)

**Interfaces:**
- Produces: `TestHarness` base class (`extends SceneTree`) with `func check(cond: bool, msg: String) -> void` (prints `"PASS: msg"` or `"FAIL: msg"` and tracks a failure count) and `func finish() -> void` (prints a summary and calls `quit(1 if failures > 0 else 0)`). Every later test script extends this pattern by composition (call `check`/`finish` from its own `extends SceneTree` script that `preload`s the harness).

- [ ] **Step 1: Initialize git and create the directory skeleton**

```bash
cd /Users/dave/Documents/Repositories/dadadadunnnn
git init
mkdir -p assets/models scenes/entities scenes/ui scripts/core scripts/entities scripts/ui tests
```

- [ ] **Step 2: Write `project.godot`**

Godot 4.7 project file, `config/name="Isometric Rhythm Roguelike PoC"`, `run/main_scene="res://scenes/main.tscn"`, and an `[input]` section defining exactly: `move_up`/`move_down`/`move_left`/`move_right` (WASD + arrow keys), `action_1`..`action_4` (keys `1`-`4`), `rhythm_confirm` (`Space` + mouse left click), `cancel_action` (`Escape` + mouse right click). `main_scene` will 404 until Task 13 creates it — that's expected for this step.

- [ ] **Step 3: Write `tests/test_harness.gd`**

```gdscript
class_name TestHarness
extends RefCounted
var failures: int = 0
func check(cond: bool, msg: String) -> void: ...
func finish() -> int: ...
```

- [ ] **Step 4: Verify headless boot**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: engine boots and exits with the "main scene not found" warning only (no parse errors) — confirms `project.godot` itself is valid.

- [ ] **Step 5: Commit**

```bash
git add project.godot tests/test_harness.gd assets scenes scripts
git commit -m "chore: project skeleton, input map, test harness"
```

---

### Task 2: GameTypes (core enums and tuning constants)

**Files:**
- Create: `scripts/core/game_types.gd`

**Interfaces:**
- Produces: `class_name GameTypes` with enums `ActionType { MOVE, ATTACK, DEFEND, SPELL, ITEM }`, `GameState { EXPLORATION, COMBAT_PLAYER_TURN, COMBAT_ENEMY_TURN, VICTORY, DEFEAT }`, `PlayerTurnPhase { SELECTING_ACTION, SELECTING_TARGET, AWAITING_BEAT_CONFIRM }`, `HitRating { PERFECT, GOOD, MISS }`; constants `GRID_SIZE: int = 8`, `BPM: float = 110.0`, `BEAT_INTERVAL: float = 60.0 / 110.0`, `PERFECT_WINDOW_MS: float = 110.0`, `GOOD_WINDOW_MS: float = 220.0`, `AGGRO_RANGE: int = 5`.

- [ ] **Step 1: Write `scripts/core/game_types.gd`** with the enums and constants above (exact values from Global Constraints).

- [ ] **Step 2: Verify parse**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --check-only scripts/core/game_types.gd` (or `--quit` boot) — Expected: no parse errors.

- [ ] **Step 3: Commit**

```bash
git add scripts/core/game_types.gd
git commit -m "feat: add GameTypes enums and tuning constants"
```

---

### Task 3: BeatManager — pure timing logic

**Files:**
- Create: `scripts/core/beat_manager.gd` (this task only fills the pure-math methods; Task 4 adds the audio runtime)
- Test: `tests/test_beat_manager.gd`

**Interfaces:**
- Consumes: `GameTypes.BEAT_INTERVAL`, `GameTypes.PERFECT_WINDOW_MS`, `GameTypes.GOOD_WINDOW_MS`, `GameTypes.HitRating`.
- Produces: `class_name BeatManager extends Node` with `func get_deviation_to_nearest_beat_ms(song_position_sec: float) -> float` (distance in ms from `song_position_sec` to the nearest multiple of `BEAT_INTERVAL`, always `>= 0`) and `func evaluate_hit(deviation_ms: float) -> GameTypes.HitRating` (`<=110` → `PERFECT`, `<=220` → `GOOD`, else `MISS`). Signals `signal beat_hit(beat_index: int)` and `signal hit_evaluated(rating: GameTypes.HitRating, deviation_ms: float)` are declared now for Task 4/11 to emit.

- [ ] **Step 1: Write the failing tests**

```gdscript
# tests/test_beat_manager.gd (extends SceneTree)
var bm := BeatManager.new()
h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(0.0), 0.0), "on-beat at t=0 has 0 deviation")
h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(GameTypes.BEAT_INTERVAL), 0.0), "on-beat at t=interval has 0 deviation")
h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(GameTypes.BEAT_INTERVAL / 2.0), (GameTypes.BEAT_INTERVAL / 2.0) * 1000.0), "halfway between beats is max deviation")
h.check(bm.evaluate_hit(0.0) == GameTypes.HitRating.PERFECT, "0ms is PERFECT")
h.check(bm.evaluate_hit(110.0) == GameTypes.HitRating.PERFECT, "110ms boundary is PERFECT")
h.check(bm.evaluate_hit(110.1) == GameTypes.HitRating.GOOD, "110.1ms is GOOD")
h.check(bm.evaluate_hit(220.0) == GameTypes.HitRating.GOOD, "220ms boundary is GOOD")
h.check(bm.evaluate_hit(220.1) == GameTypes.HitRating.MISS, "220.1ms is MISS")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_beat_manager.gd`
Expected: FAIL — `Could not find type "BeatManager"` (class not yet defined with these methods).

- [ ] **Step 3: Implement `get_deviation_to_nearest_beat_ms` and `evaluate_hit` in `scripts/core/beat_manager.gd`**

`get_deviation_to_nearest_beat_ms`: compute `fmod(song_position_sec, BEAT_INTERVAL)`, take the smaller of that and `BEAT_INTERVAL - that`, convert to ms. `evaluate_hit`: straightforward threshold chain using `GameTypes.PERFECT_WINDOW_MS` / `GOOD_WINDOW_MS`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_beat_manager.gd`
Expected: PASS on all checks, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/beat_manager.gd tests/test_beat_manager.gd
git commit -m "feat: add BeatManager beat-deviation and hit-rating math"
```

---

### Task 4: BeatManager — audio-synced clock and procedural metronome

**Files:**
- Modify: `scripts/core/beat_manager.gd`

**Interfaces:**
- Consumes: Task 3's `get_deviation_to_nearest_beat_ms`, `evaluate_hit`, `beat_hit`/`hit_evaluated` signals.
- Produces: `func start() -> void` (builds an `AudioStreamGenerator` + `AudioStreamPlayer`, starts playback, begins emitting `beat_hit`), `func stop() -> void`, `func get_song_position_ms() -> float` (audio-hardware-synced: `AudioStreamPlayer.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()`, converted to ms), `func confirm_beat() -> GameTypes.HitRating` (reads `get_song_position_ms()`, calls `get_deviation_to_nearest_beat_ms`/`evaluate_hit`, emits `hit_evaluated`, returns the rating — this is what `CombatManager` calls on `rhythm_confirm` input).

- [ ] **Step 1: Implement the `AudioStreamGenerator`-based metronome**

In `start()`, build an `AudioStreamPlayer` with an `AudioStreamGenerator` (44100Hz), connect its `mix_rate`-driven `_fill_buffer` to push a short click waveform once per `BEAT_INTERVAL` using `AudioStreamGeneratorPlayback.push_frame`, and `play()` it. Emit `beat_hit(beat_index)` from `_process(_delta: float) -> void` by comparing the previous frame's `get_song_position_ms()` beat-index floor to the current one (not delta accumulation — only used to detect a boundary crossing of the audio-derived clock, per the Global Constraints).

- [ ] **Step 2: Implement `get_song_position_ms()` and `confirm_beat()`** exactly per the Interfaces signatures above.

- [ ] **Step 3: Verify headless boot with the metronome running**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit` after temporarily instancing a `BeatManager` + calling `start()` in a throwaway test scene (or defer full verification to Task 13's end-to-end smoke test if no scene exists yet) — Expected: no errors/warnings about audio bus or generator underruns.

- [ ] **Step 4: Commit**

```bash
git add scripts/core/beat_manager.gd
git commit -m "feat: add BeatManager audio-synced clock and procedural metronome"
```

---

### Task 5: GridManager — grid math, AStarGrid2D pathfinding, and `main.tscn` skeleton

**Files:**
- Create: `scripts/core/grid_manager.gd`
- Create: `scenes/main.tscn` (camera, lighting, floor tiles, obstacle visuals — no entities/UI yet, those arrive in later tasks)
- Test: `tests/test_grid_manager.gd`

**Interfaces:**
- Consumes: `GameTypes.GRID_SIZE`.
- Produces: `class_name GridManager extends Node` with `func manhattan_distance(a: Vector2i, b: Vector2i) -> int`, `func grid_to_world(cell: Vector2i) -> Vector3` (`Vector3(cell.x, 0.0, cell.y)`), `func is_in_bounds(cell: Vector2i) -> bool`, `func set_obstacle(cell: Vector2i, blocked: bool) -> void`, `func set_occupied(cell: Vector2i, occupied: bool) -> void`, `func is_cell_walkable(cell: Vector2i) -> bool` (in-bounds AND not an obstacle AND not occupied), `func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]` (wraps an internal `AStarGrid2D` with `diagonal_mode = DIAGONAL_MODE_NEVER`, size `8x8`, obstacles pre-set at `Vector2i(3,3)`/`Vector2i(4,4)` in `_ready()`), `signal cell_highlighted(cell: Vector2i)` / `signal highlight_cleared()` (for Task 12's UI).

- [ ] **Step 1: Write the failing tests**

```gdscript
# tests/test_grid_manager.gd
var gm := GridManager.new()
gm._ready() # or call an explicit init() if _ready isn't invoked outside the tree
h.check(gm.manhattan_distance(Vector2i(1,1), Vector2i(6,6)) == 10, "manhattan distance warrior-to-rat start")
h.check(gm.grid_to_world(Vector2i(2,3)) == Vector3(2.0, 0.0, 3.0), "grid_to_world mapping")
h.check(not gm.is_cell_walkable(Vector2i(3,3)), "static obstacle blocks (3,3)")
h.check(not gm.is_cell_walkable(Vector2i(4,4)), "static obstacle blocks (4,4)")
var path: Array[Vector2i] = gm.find_path(Vector2i(2,2), Vector2i(3,3))
h.check(path.is_empty() or not path.has(Vector2i(3,3)), "path never enters an obstacle cell")
# diagonal-adjacency-only pair: (2,2) and (3,3) share no orthogonal step without detour
var path2: Array[Vector2i] = gm.find_path(Vector2i(2,3), Vector2i(3,2))
for i in range(path2.size() - 1):
    var step: Vector2i = path2[i+1] - path2[i]
    h.check(abs(step.x) + abs(step.y) == 1, "every path step is orthogonal, never diagonal")
gm.set_occupied(Vector2i(5,5), true)
h.check(not gm.is_cell_walkable(Vector2i(5,5)), "occupied cell blocks pathing")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_grid_manager.gd`
Expected: FAIL — `GridManager` undefined.

- [ ] **Step 3: Implement `scripts/core/grid_manager.gd`**

`AStarGrid2D`: `region = Rect2i(0, 0, 8, 8)`, `cell_size = Vector2(1,1)`, `diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER`, `update()` after setup. `set_obstacle`/`set_occupied` both call `astar_grid.set_point_solid(cell, blocked)` against the same grid (a cell is solid if either flag is set — track both in a local `Dictionary[Vector2i, bool]` per flag so clearing one doesn't clobber the other). `find_path` returns `astar_grid.get_id_path(from, to)` mapped to `Array[Vector2i]` (empty array if no path or `from == to`).

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_grid_manager.gd`
Expected: PASS, exit code 0.

- [ ] **Step 5: Build `scenes/main.tscn`**

Root `Node3D`, child `Camera3D` (`projection = PROJECTION_ORTHOGONAL`, `size = 11.0`, `rotation_degrees = Vector3(-35.264, 45.0, 0.0)`, positioned above the grid center `Vector3(3.5, 8, 3.5)` offset back along its rotated -Z), `DirectionalLight3D` (shadows enabled), `WorldEnvironment` with a dim dungeon-toned ambient color, an 8x8 floor of `MeshInstance3D` `BoxMesh` tiles (or a single tiled `MeshInstance3D`) at `y=0`, two obstacle `MeshInstance3D` columns at `grid_to_world(Vector2i(3,3))`/`(4,4)`, and a `GridManager` node.

- [ ] **Step 6: Verify headless boot**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: no parse/reference errors (main scene still isn't set as `run/main_scene` target for play, just must load cleanly if opened).

- [ ] **Step 7: Commit**

```bash
git add scripts/core/grid_manager.gd scenes/main.tscn tests/test_grid_manager.gd
git commit -m "feat: add GridManager pathfinding and main.tscn arena skeleton"
```

---

### Task 6: ModelLoader — Meshy `.glb` or procedural placeholder

**Files:**
- Create: `scripts/entities/model_loader.gd`

**Interfaces:**
- Produces: `class_name ModelLoader` with static `func load_or_placeholder(glb_path: String, placeholder_factory: Callable) -> Node3D` — if `ResourceLoader.exists(glb_path)`, `load(glb_path).instantiate()`; otherwise calls `placeholder_factory.call()` (expected to return a `Node3D`) and returns that. No test file: this task's only testable branch without real `.glb` assets in the repo is the "missing" path, which Tasks 7-9 exercise implicitly by calling it with `res://assets/models/warrior.glb` etc. (none of which exist yet) and asserting they get back a non-null `Node3D`.

- [ ] **Step 1: Implement `scripts/entities/model_loader.gd`** per the signature above.

- [ ] **Step 2: Verify parse**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: no errors.

- [ ] **Step 3: Commit**

```bash
git add scripts/entities/model_loader.gd
git commit -m "feat: add ModelLoader glb-or-placeholder helper"
```

---

### Task 7: GridEntity and ProceduralAnimator

**Files:**
- Create: `scripts/entities/grid_entity.gd`
- Create: `scripts/entities/procedural_animator.gd`
- Test: appended to `tests/test_player_controller.gd` (grid_entity's logic is exercised through `PlayerController` in Task 8; `ProceduralAnimator`'s one pure helper is tested here directly)

**Interfaces:**
- Consumes: `GridManager.grid_to_world`, `ModelLoader.load_or_placeholder`.
- Produces: `class_name GridEntity extends Node3D` with `var grid_position: Vector2i` (plain state, set instantly — no animation coupling), `func move_to(target_cell: Vector2i, grid_manager: GridManager, duration: float = 0.3) -> void` (sets `grid_position = target_cell` immediately, then `Tween`s the node's `position` to `grid_manager.grid_to_world(target_cell)` over `duration` — the two are decoupled on purpose per the Global Constraints). `class_name ProceduralAnimator extends Node` with `func pulse_on_beat(target: Node3D, scale_amount: float = 0.08) -> void`, `func jump_arc(target: Node3D, from: Vector3, to: Vector3, duration: float = 0.3) -> void` (uses a pure helper `func _arc_height(t: float, peak: float) -> float` returning `peak * 4.0 * t * (1.0 - t)`, a parabola that is 0 at `t=0/1` and `peak` at `t=0.5`), `func lunge(target: Node3D, direction: Vector3, distance: float = 0.3, duration: float = 0.15) -> void`, `func damage_flash(mesh: MeshInstance3D, flash_color: Color = Color.RED) -> void`.

- [ ] **Step 1: Write the failing test for `_arc_height`**

```gdscript
var anim := ProceduralAnimator.new()
h.check(is_equal_approx(anim._arc_height(0.0, 1.0), 0.0), "arc height is 0 at t=0")
h.check(is_equal_approx(anim._arc_height(1.0, 1.0), 0.0), "arc height is 0 at t=1")
h.check(is_equal_approx(anim._arc_height(0.5, 1.0), 1.0), "arc height is peak at t=0.5")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_player_controller.gd`
Expected: FAIL — `ProceduralAnimator` undefined (this test file is created fully in Task 8; for this task, run it as a standalone temporary script if Task 8 hasn't landed yet, or add this block first and extend it in Task 8).

- [ ] **Step 3: Implement `grid_entity.gd` and `procedural_animator.gd`** per the Interfaces signatures. `move_to`'s immediate `grid_position` write plus deferred visual tween is the key decision — do not wait for the tween to finish before updating `grid_position`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_player_controller.gd`
Expected: PASS on the three `_arc_height` checks.

- [ ] **Step 5: Commit**

```bash
git add scripts/entities/grid_entity.gd scripts/entities/procedural_animator.gd tests/test_player_controller.gd
git commit -m "feat: add GridEntity and ProceduralAnimator"
```

---

### Task 8: PlayerController

**Files:**
- Create: `scripts/entities/player_controller.gd`
- Create: `scenes/entities/player.tscn`
- Modify: `tests/test_player_controller.gd` (append to the file started in Task 7)

**Interfaces:**
- Consumes: `GridEntity` (extends it), `ModelLoader.load_or_placeholder`, `GameTypes.ActionType`.
- Produces: `class_name PlayerController extends GridEntity` with `var max_hp: int = 30`, `var current_hp: int = 30`, `var max_ap: int = 4`, `var current_ap: int = 4`, `var refunds_used: int = 0`, `var guarded: bool = false`, `var potion_charges: int = 1`, `func reset_turn() -> void` (`current_ap = max_ap`, `refunds_used = 0` — does **not** touch `guarded`), `func clear_guard() -> void` (sets `guarded = false`; `CombatManager` calls this explicitly at the *start* of the player's turn, i.e. one call site before `reset_turn()`, so GUARDED visibly survives the enemy turn), `func take_damage(amount: int) -> void` (`var final: int = int(floor(amount * 0.5)) if guarded else amount; current_hp = max(0, current_hp - final)`), `func heal(amount: int) -> void` (`current_hp = min(max_hp, current_hp + amount)`), `func spend_ap(amount: int) -> void` (`current_ap = max(0, current_ap - amount)`), `func gain_ap(amount: int) -> void` (`current_ap = min(max_ap, current_ap + amount)`).

- [ ] **Step 1: Write the failing tests** (appended to `tests/test_player_controller.gd`)

```gdscript
var pc := PlayerController.new()
pc.guarded = true
pc.current_hp = 30
pc.take_damage(5) # odd value exercises floor()
h.check(pc.current_hp == 28, "GUARDED halves odd damage rounded down: 5 -> 2 taken")
h.check(pc.guarded, "GUARDED is still active immediately after absorbing one hit")
pc.take_damage(4) # simulate a second hit later in the same enemy turn, still guarded
h.check(pc.current_hp == 26, "GUARDED still applies to a second hit in the same enemy turn")
pc.clear_guard()
h.check(not pc.guarded, "clear_guard only runs at the explicit start-of-player-turn call site")
var pc2 := PlayerController.new()
pc2.current_hp = 25
pc2.heal(12)
h.check(pc2.current_hp == 30, "heal clamps to max_hp")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_player_controller.gd`
Expected: FAIL — `PlayerController` undefined.

- [ ] **Step 3: Implement `scripts/entities/player_controller.gd`** per the Interfaces signatures, loading its visual via `ModelLoader.load_or_placeholder("res://assets/models/warrior.glb", <capsule placeholder factory>)` in `_ready()`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_player_controller.gd`
Expected: PASS, exit code 0.

- [ ] **Step 5: Build `scenes/entities/player.tscn`** — root `PlayerController` (script attached), starting `grid_position = Vector2i(1,1)`, a `ProceduralAnimator` child.

- [ ] **Step 6: Commit**

```bash
git add scripts/entities/player_controller.gd scenes/entities/player.tscn tests/test_player_controller.gd
git commit -m "feat: add PlayerController stats, damage/heal/AP logic"
```

---

### Task 9: EnemyAI (Rat)

**Files:**
- Create: `scripts/entities/enemy_ai.gd`
- Create: `scenes/entities/rat.tscn`
- Test: `tests/test_enemy_ai.gd`

**Interfaces:**
- Consumes: `GridEntity` (extends it), `GridManager.find_path`/`manhattan_distance`, `GameTypes.AGGRO_RANGE`.
- Produces: `class_name EnemyAI extends GridEntity` with `var max_hp: int = 18`, `var current_hp: int = 18`, `const MOVE_RANGE: int = 2`, `const ATTACK_DAMAGE: int = 4`, `const ATTACK_RANGE: int = 1`, `func is_aggro(player_cell: Vector2i) -> bool` (`manhattan_distance(grid_position, player_cell) <= GameTypes.AGGRO_RANGE`), `func plan_turn(player_cell: Vector2i, grid_manager: GridManager) -> Dictionary` — returns `{"path": Array[Vector2i], "will_attack": bool}`: if already Manhattan `== 1` from `player_cell`, `path = []` and `will_attack = true`; otherwise find the shortest path to a cell orthogonally adjacent to `player_cell`, truncate it to at most `MOVE_RANGE` steps, and set `will_attack = true` only if the *truncated* path's final cell ends Manhattan `== 1` from `player_cell`, `func compute_attack_damage(target_guarded: bool) -> int` (`int(floor(ATTACK_DAMAGE * 0.5)) if target_guarded else ATTACK_DAMAGE`).

- [ ] **Step 1: Write the failing tests**

```gdscript
var gm := GridManager.new(); gm._ready()
var rat := EnemyAI.new()
rat.grid_position = Vector2i(6,6)
h.check(rat.is_aggro(Vector2i(1,1)) == false, "manhattan 10 is out of aggro range")
h.check(rat.is_aggro(Vector2i(2,6)) == true, "manhattan 4 is in aggro range")
h.check(rat.is_aggro(Vector2i(1,6)) == true, "manhattan exactly 5 (rat at (6,6)) triggers aggro (boundary)")
h.check(rat.is_aggro(Vector2i(0,6)) == false, "manhattan exactly 6 (rat at (6,6)) does not trigger aggro")
var plan: Dictionary = rat.plan_turn(Vector2i(1,1), gm) # far away, path longer than MOVE_RANGE
h.check(plan["path"].size() <= EnemyAI.MOVE_RANGE, "rat never moves more than 2 tiles in one plan")
h.check(plan["will_attack"] == false, "rat does not attack if still not adjacent after capped move")
rat.grid_position = Vector2i(2,1)
var plan2: Dictionary = rat.plan_turn(Vector2i(1,1), gm) # already adjacent
h.check(plan2["path"].is_empty(), "no movement needed when already adjacent")
h.check(plan2["will_attack"] == true, "rat attacks immediately when already adjacent")
h.check(rat.compute_attack_damage(false) == 4, "unguarded damage is full 4")
h.check(rat.compute_attack_damage(true) == 2, "guarded damage is floored half, 2")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_enemy_ai.gd`
Expected: FAIL — `EnemyAI` undefined.

- [ ] **Step 3: Implement `scripts/entities/enemy_ai.gd`** per the Interfaces signatures, loading its visual via `ModelLoader.load_or_placeholder("res://assets/models/rat.glb", <box placeholder factory>)`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_enemy_ai.gd`
Expected: PASS, exit code 0.

- [ ] **Step 5: Build `scenes/entities/rat.tscn`** — root `EnemyAI` (script attached), starting `grid_position = Vector2i(6,6)`, a `ProceduralAnimator` child.

- [ ] **Step 6: Commit**

```bash
git add scripts/entities/enemy_ai.gd scenes/entities/rat.tscn tests/test_enemy_ai.gd
git commit -m "feat: add EnemyAI aggro, capped movement, and attack logic"
```

---

### Task 10: CombatManager — rhythm outcome resolution (pure logic)

**Files:**
- Create: `scripts/core/combat_manager.gd` (this task fills only the pure resolution function; Task 11 adds the full state machine)
- Test: `tests/test_combat_manager.gd`

**Interfaces:**
- Consumes: `GameTypes.HitRating`.
- Produces: `class_name CombatManager extends Node` with `func resolve_beat_outcome(action_ap_cost: int, hit_rating: GameTypes.HitRating, refunds_used: int) -> Dictionary` — pure function, returns `{"ap_delta": int, "refunds_used": int, "cancelled": bool}`:
  - `PERFECT`: `cancelled=false`; if `refunds_used < 2`: `ap_delta = -action_ap_cost + 1`, `refunds_used += 1`; else `ap_delta = -action_ap_cost`, `refunds_used` unchanged.
  - `GOOD`: `cancelled=false`, `ap_delta = -action_ap_cost`, `refunds_used` unchanged.
  - `MISS`: `cancelled=true`, `ap_delta = -1`, `refunds_used` unchanged.

- [ ] **Step 1: Write the failing tests**

```gdscript
var cm := CombatManager.new()
var r1: Dictionary = cm.resolve_beat_outcome(2, GameTypes.HitRating.PERFECT, 0)
h.check(r1["ap_delta"] == -1 and r1["refunds_used"] == 1 and not r1["cancelled"], "PERFECT attack: base 2 AP, refund +1, net -1, refunds_used -> 1")
var r2: Dictionary = cm.resolve_beat_outcome(1, GameTypes.HitRating.PERFECT, 2)
h.check(r2["ap_delta"] == -1 and r2["refunds_used"] == 2 and not r2["cancelled"], "3rd PERFECT in turn: refund cap hit, no bonus, refunds_used stays 2")
var r3: Dictionary = cm.resolve_beat_outcome(3, GameTypes.HitRating.GOOD, 0)
h.check(r3["ap_delta"] == -3 and r3["refunds_used"] == 0 and not r3["cancelled"], "GOOD spell: full 3 AP cost, no refund")
var r4: Dictionary = cm.resolve_beat_outcome(1, GameTypes.HitRating.MISS, 1)
h.check(r4["ap_delta"] == -1 and r4["refunds_used"] == 1 and r4["cancelled"], "MISS item: cancelled, flat -1 AP stumble, refunds_used untouched")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: FAIL — `CombatManager` undefined.

- [ ] **Step 3: Implement `resolve_beat_outcome` in `scripts/core/combat_manager.gd`** exactly per the Interfaces spec above.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/combat_manager.gd tests/test_combat_manager.gd
git commit -m "feat: add CombatManager rhythm-outcome AP/refund resolution"
```

---

### Task 11: CombatManager — full state machine and turn flow

**Files:**
- Modify: `scripts/core/combat_manager.gd`
- Modify: `tests/test_combat_manager.gd`

**Interfaces:**
- Consumes: `GameTypes.GameState`/`PlayerTurnPhase`/`ActionType`, `GridManager`, `PlayerController`, `EnemyAI`, `BeatManager.confirm_beat`, Task 10's `resolve_beat_outcome`.
- Produces: `var state: GameTypes.GameState = GameTypes.GameState.EXPLORATION`, `var turn_phase: GameTypes.PlayerTurnPhase`, `var pending_action: GameTypes.ActionType`, `var pending_target: Vector2i` (both set by `select_action`/`select_target`, consumed by `confirm_rhythm`), `signal state_changed(new_state: GameTypes.GameState)`, `signal turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase)`, `signal action_resolved(rating: GameTypes.HitRating, action: GameTypes.ActionType)`, `signal combat_ended(victory: bool)`, `func check_aggro(player_cell: Vector2i, rat_cell: Vector2i) -> bool` (delegates to `GridManager.manhattan_distance(...) <= GameTypes.AGGRO_RANGE`, triggers `state = COMBAT_PLAYER_TURN` and emits `state_changed` when true from `EXPLORATION`), `func select_action(action: GameTypes.ActionType) -> void` (`SELECTING_ACTION` → `SELECTING_TARGET`), `func select_target(cell: Vector2i) -> void` (`SELECTING_TARGET` → `AWAITING_BEAT_CONFIRM`), `func cancel_selection() -> void` (back to `SELECTING_ACTION` from either later phase), `func confirm_rhythm(hit_rating: GameTypes.HitRating) -> void` (applies `resolve_beat_outcome`, applies the action's game effect unless `cancelled`, emits `action_resolved`, then if `current_ap > 0` and rat alive → back to `SELECTING_ACTION`, else → `COMBAT_ENEMY_TURN`), `func run_enemy_turn() -> void` (calls `EnemyAI.plan_turn`, applies movement/attack, then calls player's `clear_guard()` then `reset_turn()` and transitions to `COMBAT_PLAYER_TURN`), `func check_victory_defeat() -> void` (rat `current_hp <= 0` → `VICTORY`; player `current_hp <= 0` → `DEFEAT`; emits `combat_ended`).

- [ ] **Step 1: Write the failing tests** (appended to `tests/test_combat_manager.gd`)

```gdscript
var gm := GridManager.new(); gm._ready()
var cm := CombatManager.new()
cm.grid_manager = gm
h.check(cm.check_aggro(Vector2i(1,1), Vector2i(3,1)) == true, "manhattan 2 is in range, aggro fires")
h.check(cm.state == GameTypes.GameState.COMBAT_PLAYER_TURN, "aggro moves state to COMBAT_PLAYER_TURN")

var cm2 := CombatManager.new(); cm2.grid_manager = gm
h.check(cm2.check_aggro(Vector2i(1,6), Vector2i(6,6)) == true, "manhattan exactly 5 triggers (boundary)")
var cm3 := CombatManager.new(); cm3.grid_manager = gm
h.check(cm3.check_aggro(Vector2i(0,6), Vector2i(6,6)) == false, "manhattan exactly 6 does not trigger")

var cm4 := CombatManager.new(); cm4.grid_manager = gm
cm4.player = PlayerController.new(); cm4.rat = EnemyAI.new()
cm4.player.current_ap = 4; cm4.player.potion_charges = 1; cm4.player.current_hp = 20
cm4.state = GameTypes.GameState.COMBAT_PLAYER_TURN
cm4.turn_phase = GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
cm4.pending_action = GameTypes.ActionType.ITEM
cm4.confirm_rhythm(GameTypes.HitRating.MISS)
h.check(cm4.player.potion_charges == 1, "MISS on ITEM does not consume the potion")
h.check(cm4.player.current_hp == 20, "MISS on ITEM does not heal")
h.check(cm4.player.current_ap == 3, "MISS applies flat -1 AP stumble only")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: FAIL — new members (`grid_manager`, `check_aggro`, `player`, `rat`, `pending_action`, `confirm_rhythm`, etc.) undefined.

- [ ] **Step 3: Implement the state machine in `scripts/core/combat_manager.gd`** per the Interfaces block. `confirm_rhythm`'s action-effect dispatch (the part gated on `not cancelled`) applies exactly the GDD §3A effects: `MOVE` → `player.move_to(pending_target, grid_manager)`; `ATTACK` → `rat.current_hp -= 6`; `DEFEND` → `player.guarded = true`; `SPELL` → `rat.current_hp -= 10`; `ITEM` → `player.heal(12); player.potion_charges -= 1`. Call `check_victory_defeat()` after any HP change.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/combat_manager.gd tests/test_combat_manager.gd
git commit -m "feat: add CombatManager full turn state machine"
```

---

### Task 12: CombatHUD and RhythmBarUI

**Files:**
- Create: `scripts/ui/combat_hud.gd`
- Create: `scripts/ui/rhythm_bar_ui.gd`
- Create: `scenes/ui/combat_hud.tscn`
- Create: `scenes/ui/rhythm_bar_ui.tscn`

**Interfaces:**
- Consumes: `CombatManager.state_changed`/`turn_phase_changed`/`action_resolved`/`combat_ended` signals, `PlayerController`/`EnemyAI` HP/AP fields, `BeatManager.beat_hit`/`hit_evaluated` signals.
- Produces: `class_name CombatHUD extends Control` with `func connect_to_managers(combat_manager: CombatManager, beat_manager: BeatManager) -> void` (wires every signal above to internal `_on_*` handlers that update labels/bars — no polling), exposing child controls for: top bar (turn counter, mode label, "110 BPM"), left panel (HP bar `current/max`, AP pips, GUARDED indicator), right panel (rat HP bar, hidden until combat starts), bottom action bar (4 buttons labeled `[1] Atak (2 AP)` / `[2] Obrona (1 AP)` / `[3] Akord Mocy (3 AP)` / `[4] Mikstura (1 AP, x1)` plus `[E] Koniec tury`), a context-hint `Label`, and victory/defeat panel with a "Zagraj ponownie" button calling `get_tree().reload_current_scene()`. `class_name RhythmBarUI extends Control` with `func connect_to_beat_manager(beat_manager: BeatManager) -> void`, always-visible beat-synced pulse, and on `AWAITING_BEAT_CONFIRM` (driven by `CombatManager.turn_phase_changed`) brightens with a gold `PERFECT` zone and a lighter `GOOD` zone sized from `GameTypes.PERFECT_WINDOW_MS`/`GOOD_WINDOW_MS`, showing `"PERFECT"`/`"GOOD"`/`"MISS"` text on `BeatManager.hit_evaluated`.

- [ ] **Step 1: Implement `scripts/ui/combat_hud.gd`** per the Interfaces block, with every field update happening inside a signal handler.

- [ ] **Step 2: Implement `scripts/ui/rhythm_bar_ui.gd`** per the Interfaces block.

- [ ] **Step 3: Build `scenes/ui/combat_hud.tscn` and `scenes/ui/rhythm_bar_ui.tscn`** with the `Label`/`ProgressBar`/`Button` nodes the scripts above reference by exported `NodePath`/`@onready` lookups.

- [ ] **Step 4: Verify headless boot**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: no parse/reference errors.

- [ ] **Step 5: Commit**

```bash
git add scripts/ui/combat_hud.gd scripts/ui/rhythm_bar_ui.gd scenes/ui/combat_hud.tscn scenes/ui/rhythm_bar_ui.tscn
git commit -m "feat: add CombatHUD and RhythmBarUI"
```

---

### Task 13: `main.tscn` final wiring and end-to-end smoke test

**Files:**
- Modify: `scenes/main.tscn`
- Modify: `project.godot` (set `run/main_scene="res://scenes/main.tscn"`)

**Interfaces:**
- Consumes: every class produced by Tasks 2-12.
- Produces: a fully playable `main.tscn` — instances `scenes/entities/player.tscn` at `Vector2i(1,1)`, `scenes/entities/rat.tscn` at `Vector2i(6,6)`, one `BeatManager`, the `GridManager` from Task 5, one `CombatManager` with `grid_manager`/`player`/`rat` wired, `scenes/ui/combat_hud.tscn` and `scenes/ui/rhythm_bar_ui.tscn` added as `CanvasLayer` children with `connect_to_managers`/`connect_to_beat_manager` called from a root script's `_ready()`, and input handling (`_unhandled_input`) routing `move_*`/`action_1..4`/`rhythm_confirm`/`cancel_action` to `CombatManager` (combat) or direct `PlayerController.move_to` (exploration, 0 AP, per GDD §4.1).

- [ ] **Step 1: Wire the scene tree and root script** connecting every signal per the Interfaces block above, and set `main_scene` in `project.godot`.

- [ ] **Step 2: Run the full headless test suite**

Run each of: `godot --headless --script res://tests/test_beat_manager.gd`, `test_grid_manager.gd`, `test_player_controller.gd`, `test_enemy_ai.gd`, `test_combat_manager.gd`.
Expected: all PASS, exit code 0 each.

- [ ] **Step 3: Run the full headless project boot**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: clean boot of `main.tscn`, no parse errors, no null-reference errors from signal wiring.

- [ ] **Step 4: Manual playtest checklist** (cannot be automated headless — requires a display)

Launch `godot --path /Users/dave/Documents/Repositories/dadadadunnnn` and confirm: exploration movement is free (no AP/rhythm bar); walking the player within Manhattan 5 of the rat triggers `"WALKA!"` and the combat metronome; selecting `ATTACK`/`SPELL` highlights in-range cells on the grid; pressing `Space` near a beat shows `PERFECT`/`GOOD`/`MISS` feedback with correct AP changes; a `MISS` on `ITEM` leaves the potion count unchanged; killing the rat shows `VICTORY` with a working "Zagraj ponownie" button; letting the player's HP reach 0 shows `DEFEAT`.

- [ ] **Step 5: Commit**

```bash
git add scenes/main.tscn project.godot
git commit -m "feat: wire main.tscn end-to-end, set as main scene"
```
