# Multi-Room Dungeon Expansion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Expand the single-room PoC into a 4-room, 28x22 dungeon with a multi-enemy combat queue, Line-of-Sight-gated ranged combat, a new `ZombieMage` enemy, camera tracking, and door/room progression — while leaving the existing rhythm/AP/combat mechanics and their test suites working.

**Architecture:** Pure data/logic classes (`DungeonGenerator`, `DungeonTileData`, `RoomData`) describe the dungeon and stay fully headless-testable, mirroring the existing `GridManager`/`EnemyAI` split between logic and presentation. `GridManager` gains tile-type awareness and `has_line_of_sight` on top of its existing obstacle/occupancy model, staying backward-compatible with its current default 8x8 `_ready()` so existing tests are untouched. `CombatManager` is refactored from a single `rat` reference to an `active_enemies: Array[EnemyEntity]` queue, with a new `EnemyEntity` base class shared by `EnemyAI` (melee) and the new `ZombieMageAI` (ranged) so turn-processing stays polymorphic. A new `DungeonManager` owns room/door/pickup state and is wired into `main.gd` alongside a new `CameraController`.

**Tech Stack:** Godot 4.7.1 (GDScript, strict static typing), `AStarGrid2D`, `AudioStreamGenerator` (unchanged), headless `godot --headless --script` test runner with the existing `TestHarness`.

**Spec:** `GDD_DUNGEON.md` (this iteration) and `GDD_POC.md` (base mechanics, unchanged).

## Global Constraints

- Strict GDScript typing throughout (`class_name`, explicit param/return types) per `CLAUDE.md` §3 — no bare `Variant` except where engine API forces it.
- Grid logic stays on `Vector2i`/`AStarGrid2D`; `Vector3`/`Node3D.position` stays a pure Tween-driven visual, never read for logic (`CLAUDE.md` §3).
- Every entity/tile visual checks `ResourceLoader.exists()` for its `.glb` and falls back to a procedural `MeshInstance3D` placeholder — `zombie_mage.glb` at `res://assets/models/zombie_mage.glb`, purple robe + conical hat fallback (`CLAUDE.md` §4, GDD §5).
- Dungeon grid: `28 x 22` cells, 4 rooms: Room 0 `8x8` (1 Rat), Room 1 `9x9` (1 Rat + 1 ZombieMage, 3 asymmetric column obstacles, 1 `health_potion` pickup), Room 2 `10x7` (1 Rat + 2 ZombieMage, 2 center columns), Room 3 `9x9` (2 Rat + 2 ZombieMage, 4 columns) (GDD §2).
- `ZombieMage`: `Max HP 16`, move range `1`, Dark Bolt `5 DMG` @ Manhattan `2..4` requiring LoS, melee fallback `2 DMG` @ Manhattan `1` (GDD §5).
- Room-clear heal: `+6 HP`, clamped to `Max HP 30` (GDD §2.3).
- Enemy turn order within a room: melee (`Rat`) before ranged (`ZombieMage`); real-time pacing between individual enemy actions is `1` beat (`GameTypes.BEAT_INTERVAL`, ≈`0.545s`) — a presentation-layer concern, not part of the headlessly-tested logic (GDD §4).
- Dungeon-wide `VICTORY` fires only after Room 3 is cleared; clearing Rooms 0-2 returns to `EXPLORATION` with the heal message instead (GDD §4).
- *Akord Mocy* (`SPELL`) keeps ignoring LoS/obstacles — do not add an LoS requirement to it (GDD §5 note).
- No dedicated headless tests exist today for `CombatHUD`/`RhythmBarUI` (no scene-tree Control fixtures in `tests/`); this plan does not introduce any either, consistent with that existing convention — UI changes are verified via the headless boot smoke test plus manual playtest.
- Per explicit product decision for this iteration: grid range highlighting / click-to-target is **not** implemented (it does not exist in the current codebase — `GridManager.cell_highlighted`/`highlight_cleared` are unused signals, and `main.gd` has no mouse picking). Leave those two signals as-is; do not wire or remove them.

## Review Focus

- A player standing exactly on a `DOOR_CLOSED` tile mid-corridor when the gating room clears: door-opening must update `AStarGrid2D` solidity immediately, not just the `DungeonTileData.tile_type`, or the player stays stuck. → pinned in Task 2's `set_door_state` test.
- `has_line_of_sight` on a perfectly diagonal line (e.g. `(0,0)` to `(3,3)`) must use a real supercover walk, not a Bresenham variant that skips corner-adjacent cells — a wall placed exactly on one of the two corner cells of a diagonal step must still block it. → pinned in Task 2's LoS tests.
- Two `ZombieMage`s in the same room both trying to kite on the same enemy turn: the second mage's kite-candidate search must see the first mage's already-updated occupied cell (not a stale snapshot), or two mages can path onto the same tile. → pinned in Task 5's multi-enemy occupancy regression test.
- `DEFEAT` mid-enemy-turn-queue must stop remaining enemies from acting at all (not just stop damage) — GDD §4 "natychmiast przerwij kolejkę" — an enemy later in the order must not move or consume its action. → pinned in Task 5's interrupt test.
- `check_room_trigger` must not re-trigger combat for a room the player is standing in but has already cleared, and must not trigger for corridor (`room_id == -1`) tiles even though they're walkable — only an uncleared room with living enemies triggers. → pinned in Task 6's `DungeonManager` tests.

---

## File Structure

- **Create** `scripts/core/tile_data.gd` — `class_name DungeonTileData`: one dungeon cell's `room_id`, `tile_type`, `pickup_item`.
- **Create** `scripts/core/room_data.gd` — `class_name RoomData`: one room's bounds, door cells it unlocks on clear, enemy spawn list, discovered/cleared flags.
- **Create** `scripts/core/dungeon_generator.gd` — `class_name DungeonGenerator`: pure, deterministic 28x22 layout builder. No node dependencies.
- **Modify** `scripts/core/game_types.gd` — add `TileType` enum and dungeon-wide constants.
- **Modify** `scripts/core/grid_manager.gd` — dynamic width/height, tile-type storage, `load_dungeon`, `get_tile_type`, `set_door_state`, `has_line_of_sight`.
- **Create** `scripts/core/dungeon_manager.gd` — `class_name DungeonManager`: room-enter trigger, door-opening, pickup collection, discovery flags. Owns no nodes besides the `GridManager`/`RoomData` it's handed.
- **Create** `scripts/core/camera_controller.gd` — `class_name CameraController extends Node` (not `RefCounted`: Task 8 instances it as a scene node, and its own test manually `.free()`s it the same way `GridManager`/`BeatManager`/`CombatManager` already do): pure exploration/combat target+size math, applied to a `Camera3D` via lerp.
- **Create** `scripts/entities/enemy_entity.gd` — `class_name EnemyEntity extends GridEntity`: shared `max_hp`/`current_hp`/`is_ranged`/`take_damage`/virtual `plan_turn`.
- **Modify** `scripts/entities/enemy_ai.gd` (the Rat) — `extends EnemyEntity` instead of `GridEntity`; `plan_turn` gains a `room` param (default `null`, unused) and a `"damage"` dict key.
- **Create** `scripts/entities/zombie_mage_ai.gd` — `class_name ZombieMageAI extends EnemyEntity`: kiting/Dark Bolt/melee/seek-LoS algorithm.
- **Create** `scenes/entities/zombie_mage.tscn` — mirrors `rat.tscn`'s structure.
- **Modify** `scripts/core/combat_manager.gd` — `active_enemies: Array[EnemyEntity]` replacing `rat`; `start_room_combat`, `_enemy_at`, `get_enemy_turn_order`, `run_single_enemy_turn`, `finish_enemy_turn`, `room_cleared` signal, `is_final_room`.
- **Modify** `scripts/ui/combat_hud.gd` + `scenes/ui/combat_hud.tscn` — enemy list panel replacing the single Rat card, "Pokój: N/4" indicator.
- **Modify** `scripts/ui/rhythm_bar_ui.gd` — no logic change expected; revisit only if `CombatManager` signal shapes it depends on changed.
- **Modify** `scripts/core/main.gd` + `scenes/main.tscn` — composition root: builds the dungeon via `DungeonGenerator`/`GridManager.load_dungeon`, instances all enemy nodes, wires `DungeonManager`/`CameraController`, async-paced enemy turn stepping.
- **Modify** `tests/test_grid_manager.gd`, `tests/test_enemy_ai.gd`, `tests/test_combat_manager.gd` — extended with new assertions; existing assertions untouched.
- **Create** `tests/test_dungeon_generator.gd`, `tests/test_dungeon_manager.gd`, `tests/test_zombie_mage_ai.gd`, `tests/test_camera_controller.gd`.

---

### Task 1: `GameTypes` dungeon constants, `DungeonTileData`, `RoomData`, `DungeonGenerator`

**Files:**
- Create: `scripts/core/tile_data.gd`
- Create: `scripts/core/room_data.gd`
- Create: `scripts/core/dungeon_generator.gd`
- Modify: `scripts/core/game_types.gd`
- Test: `tests/test_dungeon_generator.gd`

**Interfaces:**
- Consumes: nothing (pure data layer).
- Produces: `GameTypes.TileType` enum (`FLOOR, WALL, OBSTACLE, DOOR_CLOSED, DOOR_OPEN`); `GameTypes.DUNGEON_WIDTH: int = 28`, `GameTypes.DUNGEON_HEIGHT: int = 22`, `GameTypes.ROOM_COUNT: int = 4`, `GameTypes.ROOM_CLEAR_HEAL: int = 6`.
  `DungeonTileData` fields: `room_id: int`, `tile_type: GameTypes.TileType`, `pickup_item: String = ""`.
  `RoomData` fields: `id: int`, `bounds: Rect2i`, `door_cells: Array[Vector2i]` (doors that unlock when *this* room clears — empty for the last room), `enemy_spawns: Array[Dictionary]` (each `{"type": String, "cell": Vector2i}`, `type` one of `"rat"`/`"zombie_mage"`), `discovered: bool = false`, `cleared: bool = false`. Method `func center() -> Vector2` (bounds center in world-ish grid coords, for `CameraController`).
  `DungeonGenerator.generate() -> Dictionary` returning `{"tiles": Dictionary, "rooms": Array[RoomData], "player_start": Vector2i}` where `tiles` is `Dictionary[Vector2i, DungeonTileData]` covering every cell in `[0, DUNGEON_WIDTH) x [0, DUNGEON_HEIGHT)` (every non-room/non-corridor cell is `WALL`).

- [ ] **Step 1: Write the failing tests**

```gdscript
var result: Dictionary = DungeonGenerator.new().generate()
var tiles: Dictionary = result["tiles"]
var rooms: Array = result["rooms"]
h.check(rooms.size() == GameTypes.ROOM_COUNT, "generates exactly 4 rooms")
h.check(rooms[0].bounds.size == Vector2i(8, 8), "room 0 is 8x8")
h.check(rooms[1].bounds.size == Vector2i(9, 9), "room 1 is 9x9")
h.check(rooms[2].bounds.size == Vector2i(10, 7), "room 2 is 10x7")
h.check(rooms[3].bounds.size == Vector2i(9, 9), "room 3 is 9x9")

func count_spawns(room: RoomData, type: String) -> int:
    var n := 0
    for spawn in room.enemy_spawns:
        if spawn["type"] == type:
            n += 1
    return n

h.check(count_spawns(rooms[0], "rat") == 1 and count_spawns(rooms[0], "zombie_mage") == 0, "room 0: 1 rat only")
h.check(count_spawns(rooms[1], "rat") == 1 and count_spawns(rooms[1], "zombie_mage") == 1, "room 1: 1 rat + 1 mage")
h.check(count_spawns(rooms[2], "rat") == 1 and count_spawns(rooms[2], "zombie_mage") == 2, "room 2: 1 rat + 2 mage")
h.check(count_spawns(rooms[3], "rat") == 2 and count_spawns(rooms[3], "zombie_mage") == 2, "room 3: 2 rat + 2 mage")

h.check(not rooms[3].door_cells.has(true) if false else rooms[3].door_cells.is_empty(), "last room has no outgoing door")
h.check(not rooms[0].door_cells.is_empty(), "room 0 has a door to the next room")

# every spawn cell and the player start sit on a FLOOR tile inside their own room's bounds, tagged with that room's id
for room in rooms:
    for spawn in room.enemy_spawns:
        var cell: Vector2i = spawn["cell"]
        h.check(room.bounds.has_point(cell), "spawn cell lies inside its own room's bounds")
        var tile: DungeonTileData = tiles[cell]
        h.check(tile.tile_type == GameTypes.TileType.FLOOR and tile.room_id == room.id, "spawn cell is FLOOR tagged with its room's id")

var player_start: Vector2i = result["player_start"]
h.check(rooms[0].bounds.has_point(player_start), "player starts inside room 0")
h.check(tiles[player_start].tile_type == GameTypes.TileType.FLOOR, "player start is a floor tile")

# exactly one health_potion pickup, inside room 1's bounds
var potion_cells: Array[Vector2i] = []
for cell in tiles:
    if tiles[cell].pickup_item == "health_potion":
        potion_cells.append(cell)
h.check(potion_cells.size() == 1, "exactly one health_potion pickup exists")
h.check(rooms[1].bounds.has_point(potion_cells[0]), "the health_potion sits inside room 1")

# doors start closed, and are inside neither room's bounds (room_id == -1)
for room in rooms:
    for door_cell in room.door_cells:
        h.check(tiles[door_cell].tile_type == GameTypes.TileType.DOOR_CLOSED, "every door starts DOOR_CLOSED")
        h.check(tiles[door_cell].room_id == -1, "a door tile's room_id is -1 (corridor), not a room id")

# whole grid is within bounds and defaults to WALL outside carved areas
h.check(tiles.size() == GameTypes.DUNGEON_WIDTH * GameTypes.DUNGEON_HEIGHT, "every one of the 28x22 cells has a DungeonTileData entry")
```

- [ ] **Step 2: Run tests to verify they fail** (classes don't exist yet)

Run: `godot --headless --script res://tests/test_dungeon_generator.gd`
Expected: FAIL (parse error — `DungeonGenerator` not found).

- [ ] **Step 3: Implement `DungeonTileData`, `RoomData`, the `GameTypes` additions, and `DungeonGenerator.generate()`**

Lay out the 4 rooms and their connecting corridors/doors anywhere that fits inside `28 x 22` without overlap, in room order `0 -> 1 -> 2 -> 3` (pick concrete coordinates; the tests above only pin dimensions/counts/flags, not exact positions). Fill every cell not inside a room or corridor with `WALL`. Corridors are 1-2 cells wide, `room_id == -1`; the cell(s) at the threshold into the *next* room are `DOOR_CLOSED` and listed in the *current* room's `door_cells`. Obstacles (3 columns in room 1, 2 in room 2, 4 in room 3, asymmetric placement) are `OBSTACLE` tiles with `room_id` equal to their room. Player start: top-left area of room 0; Room 0's Rat: opposite corner (mirrors `GDD_POC.md`'s original `Vector2i(1,1)`/`Vector2i(6,6)` convention if room 0's bounds are placed at grid origin).

- [ ] **Step 4: Run tests to verify they pass**

Run: `godot --headless --script res://tests/test_dungeon_generator.gd`
Expected: all PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/tile_data.gd scripts/core/room_data.gd scripts/core/dungeon_generator.gd scripts/core/game_types.gd tests/test_dungeon_generator.gd
git commit -m "feat: add deterministic 4-room dungeon data generator"
```

---

### Task 2: `GridManager` tile-type awareness, doors, and Line of Sight

**Files:**
- Modify: `scripts/core/grid_manager.gd`
- Modify: `tests/test_grid_manager.gd` (append; do not remove or alter existing checks)

**Interfaces:**
- Consumes: `DungeonTileData`, `GameTypes.TileType` (Task 1).
- Produces: `GridManager.load_dungeon(tiles: Dictionary, width: int, height: int) -> void`; `GridManager.get_tile_type(cell: Vector2i) -> GameTypes.TileType`; `GridManager.set_door_state(cell: Vector2i, open: bool) -> void`; `GridManager.has_line_of_sight(from: Vector2i, to: Vector2i) -> bool`. Existing public API (`manhattan_distance`, `grid_to_world`, `is_in_bounds`, `set_obstacle`, `set_occupied`, `is_cell_walkable`, `find_path`) keeps its current signatures and default (`_ready()`-only) behavior unchanged.

- [ ] **Step 1: Write the failing tests** (append to `tests/test_grid_manager.gd`, before the final `gm.free(); quit(...)` lines)

```gdscript
# load_dungeon: dynamic bounds + tile-type-driven walkability
var gm_dungeon := GridManager.new()
gm_dungeon._ready()
var tiles: Dictionary = {}
for x in range(5):
    for y in range(3):
        var t := DungeonTileData.new()
        t.room_id = 0
        t.tile_type = GameTypes.TileType.FLOOR
        tiles[Vector2i(x, y)] = t
tiles[Vector2i(2, 1)].tile_type = GameTypes.TileType.WALL
var door_tile := DungeonTileData.new()
door_tile.room_id = -1
door_tile.tile_type = GameTypes.TileType.DOOR_CLOSED
tiles[Vector2i(4, 2)] = door_tile
gm_dungeon.load_dungeon(tiles, 5, 3)

h.check(gm_dungeon.is_in_bounds(Vector2i(4, 2)), "load_dungeon widens is_in_bounds to the new dimensions")
h.check(not gm_dungeon.is_in_bounds(Vector2i(5, 0)), "load_dungeon narrows is_in_bounds beyond the new width")
h.check(not gm_dungeon.is_cell_walkable(Vector2i(2, 1)), "a WALL tile is unwalkable after load_dungeon")
h.check(not gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "a DOOR_CLOSED tile is unwalkable")
h.check(gm_dungeon.get_tile_type(Vector2i(4, 2)) == GameTypes.TileType.DOOR_CLOSED, "get_tile_type reflects the loaded DungeonTileData")

gm_dungeon.set_door_state(Vector2i(4, 2), true)
h.check(gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "opening a door makes its cell walkable")
h.check(gm_dungeon.get_tile_type(Vector2i(4, 2)) == GameTypes.TileType.DOOR_OPEN, "opening a door updates its DungeonTileData.tile_type")
var path_through_open_door: Array[Vector2i] = gm_dungeon.find_path(Vector2i(0, 0), Vector2i(4, 2))
h.check(not path_through_open_door.is_empty(), "AStarGrid2D is actually unsolid-ed, not just the DungeonTileData flag")

gm_dungeon.set_door_state(Vector2i(4, 2), false)
h.check(not gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "re-closing a door blocks its cell again")
gm_dungeon.free()

# has_line_of_sight: clear vs blocked, straight and diagonal
var gm_los := GridManager.new()
gm_los._ready()
h.check(gm_los.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 0)), "clear straight line has LoS")
gm_los.set_obstacle(Vector2i(2, 0), true)
h.check(not gm_los.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 0)), "an OBSTACLE on a straight line blocks LoS")
h.check(gm_los.has_line_of_sight(Vector2i(0, 1), Vector2i(4, 1)), "a parallel clear row still has LoS (sanity: the obstacle doesn't block everything)")

var gm_los2 := GridManager.new()
gm_los2._ready()
h.check(gm_los2.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 3)), "a clear diagonal has LoS")
gm_los2.set_obstacle(Vector2i(1, 0), true)
h.check(not gm_los2.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 3)), "an obstacle on a diagonal's supercover corner cell blocks LoS")

var gm_los3 := GridManager.new()
gm_los3._ready()
h.check(gm_los3.has_line_of_sight(Vector2i(1, 1), Vector2i(2, 1)), "adjacent cells always have LoS (no intermediate cell to block)")
gm_los.free()
gm_los2.free()
gm_los3.free()
```

- [ ] **Step 2: Run tests to verify the new checks fail**

Run: `godot --headless --script res://tests/test_grid_manager.gd`
Expected: existing checks still PASS; new `load_dungeon`/`get_tile_type`/`set_door_state`/`has_line_of_sight` checks FAIL (methods don't exist).

- [ ] **Step 3: Implement the four methods**

Add `var _width: int = GameTypes.GRID_SIZE`, `var _height: int = GameTypes.GRID_SIZE`, `var tiles: Dictionary = {}` (keyed `Vector2i -> DungeonTileData`). Change `is_in_bounds` to compare against `_width`/`_height` instead of the `GameTypes.GRID_SIZE` literal (numerically identical for the existing default path, so untouched tests keep passing). `_ready()` stays otherwise unchanged.

`load_dungeon(tiles, width, height)`: reset `_obstacle_cells`/`_occupied_cells`/`tiles`, set `_width`/`_height`, rebuild `_astar_grid.region`, store `tiles`, then for every cell whose `DungeonTileData.tile_type` is `WALL`, `OBSTACLE`, or `DOOR_CLOSED`, call `set_obstacle(cell, true)`.

`get_tile_type(cell)`: `tiles[cell].tile_type if tiles.has(cell) else GameTypes.TileType.WALL`.

`set_door_state(cell, open)`: look up `tiles[cell]`, set its `tile_type` to `DOOR_OPEN`/`DOOR_CLOSED`, then call `set_obstacle(cell, not open)`.

`has_line_of_sight(from, to)`: walk every grid cell the line from `from` to `to` passes through using a supercover algorithm (every cell touched by the segment, including both cells of a diagonal step — not a thin Bresenham that only picks one), excluding `from` and `to` themselves; return `false` the moment an intermediate cell is in `_obstacle_cells` (the same dictionary `set_obstacle`/`load_dungeon`/`set_door_state` already maintain as the solid-or-not source of truth — do **not** check `get_tile_type` here: `get_tile_type` defaults missing cells to `WALL`, which is correct for unloaded dungeon cells but would make every LoS check on the legacy default `_ready()` path — where `tiles` stays empty — report blocked, since `_obstacle_cells` is the one flag both the default 8x8 arena and `load_dungeon`/`set_door_state` keep accurate); otherwise `true`. Occupancy (`_occupied_cells`, i.e. other units) never blocks it — check only `_obstacle_cells`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `godot --headless --script res://tests/test_grid_manager.gd`
Expected: all PASS (old and new), exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/grid_manager.gd tests/test_grid_manager.gd
git commit -m "feat: add GridManager dungeon loading, doors, and line-of-sight"
```

---

### Task 3: `EnemyEntity` base class + `EnemyAI` refactor

**Files:**
- Create: `scripts/entities/enemy_entity.gd`
- Modify: `scripts/entities/enemy_ai.gd`
- Modify: `tests/test_enemy_ai.gd` (append)

**Interfaces:**
- Consumes: `RoomData` (Task 1, used only as an unused default param for signature uniformity).
- Produces: `EnemyEntity` fields `max_hp: int = 1`, `current_hp: int = 1`, `is_ranged: bool = false`; `EnemyEntity.take_damage(amount: int) -> void`; `EnemyEntity.plan_turn(player_cell: Vector2i, grid_manager: GridManager, room: RoomData = null) -> Dictionary` (base returns `{"path": [] as Array[Vector2i], "will_attack": false, "damage": 0}`, overridden by subclasses). `EnemyAI` (Rat) keeps its exact current field/method names and behavior, now inherited/overridden from `EnemyEntity`, and its `plan_turn` dict gains a `"damage"` key.

- [ ] **Step 1: Write the failing test** (append to `tests/test_enemy_ai.gd`, before `rat.free(); gm.free()`)

```gdscript
h.check(rat is EnemyEntity, "EnemyAI is-a EnemyEntity")
h.check(not rat.is_ranged, "the rat is a melee enemy")
var plan3: Dictionary = rat.plan_turn(Vector2i(1, 1), gm)
h.check(plan3["damage"] == EnemyAI.ATTACK_DAMAGE, "plan_turn's dict reports the rat's base attack damage")
rat.current_hp = 10
rat.take_damage(4)
h.check(rat.current_hp == 6, "EnemyEntity.take_damage reduces current_hp")
rat.take_damage(999)
h.check(rat.current_hp == 0, "take_damage clamps at 0")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_enemy_ai.gd`
Expected: FAIL (`EnemyEntity` not found / `take_damage` not found / `"damage"` key missing).

- [ ] **Step 3: Implement `EnemyEntity` and refactor `EnemyAI`**

`EnemyEntity extends GridEntity`: the fields/method/virtual `plan_turn` from the Interfaces block above.

`EnemyAI`: change `extends GridEntity` to `extends EnemyEntity`; remove its own `var max_hp: int = 18` / `var current_hp: int = 18` declarations and instead set `max_hp = 18; current_hp = 18` in `_init()` — **not** `_ready()`. `_ready()` only fires once a node enters the scene tree, but every existing and planned test (`tests/test_enemy_ai.gd`, `tests/test_combat_manager.gd`, and this plan's later tasks) constructs enemies with a bare `EnemyAI.new()`/`ZombieMageAI.new()` and never adds them to a tree, relying on member-initializer-equivalent defaults being set immediately on construction — exactly what the original `var max_hp: int = 18` did and what `_init()` preserves. Add `room: RoomData = null` as `plan_turn`'s third parameter (unused in the body). Add `"damage": compute_attack_damage(false)` to both returned dictionaries in `plan_turn`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `godot --headless --script res://tests/test_enemy_ai.gd`
Expected: all PASS, exit code 0 (including the pre-existing checks, unaffected by the default `room` param).

- [ ] **Step 5: Commit**

```bash
git add scripts/entities/enemy_entity.gd scripts/entities/enemy_ai.gd tests/test_enemy_ai.gd
git commit -m "refactor: extract EnemyEntity base class for polymorphic enemy turns"
```

---

### Task 4: `ZombieMageAI`

**Files:**
- Create: `scripts/entities/zombie_mage_ai.gd`
- Create: `scenes/entities/zombie_mage.tscn`
- Test: `tests/test_zombie_mage_ai.gd`

**Interfaces:**
- Consumes: `EnemyEntity` (Task 3), `GridManager.has_line_of_sight`/`find_path`/`is_cell_walkable` (Task 2), `RoomData.bounds` (Task 1), `ModelLoader.load_or_placeholder` (existing).
- Produces: `ZombieMageAI extends EnemyEntity`, stats `MAX_HP: int = 16`, `MOVE_RANGE: int = 1`, `DARK_BOLT_DAMAGE: int = 5`, `DARK_BOLT_RANGE_MIN: int = 2`, `DARK_BOLT_RANGE_MAX: int = 4`, `MELEE_DAMAGE: int = 2`, `MELEE_RANGE: int = 1`; overrides `plan_turn(player_cell, grid_manager, room = null) -> Dictionary` returning `{"path": Array[Vector2i], "will_attack": bool, "damage": int, "action": String}` (`action` one of `"dark_bolt"`, `"melee"`, `"none"`).

- [ ] **Step 1: Write the failing tests**

```gdscript
extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
    # Shoots Dark Bolt when already in range with clear LoS (no move needed)
    var gm1 := GridManager.new(); gm1._ready()
    var mage1 := ZombieMageAI.new()
    mage1.grid_position = Vector2i(4, 4)
    var plan1: Dictionary = mage1.plan_turn(Vector2i(4, 1), gm1) # dist 3, clear LoS
    h.check(plan1["path"].is_empty(), "stationary mage in range doesn't move")
    h.check(plan1["will_attack"] and plan1["action"] == "dark_bolt" and plan1["damage"] == ZombieMageAI.DARK_BOLT_DAMAGE, "shoots Dark Bolt at dist 3 with clear LoS")

    # Kites away when adjacent, then shoots since the kite lands it in range with clear LoS
    var gm2 := GridManager.new(); gm2._ready()
    var mage2 := ZombieMageAI.new()
    mage2.grid_position = Vector2i(2, 2) # player at (1,2): dist 1
    var plan2: Dictionary = mage2.plan_turn(Vector2i(1, 2), gm2)
    h.check(plan2["path"].size() == 1, "mage kites exactly one tile when adjacent")
    h.check(gm2.manhattan_distance(plan2["path"][0], Vector2i(1, 2)) > 1, "the kite cell is farther from the player than the starting cell")
    h.check(plan2["will_attack"] and plan2["action"] == "dark_bolt", "kiting to range 2 with clear LoS immediately follows up with Dark Bolt")

    # Seeks LoS when in range but blocked, instead of attacking
    var gm3 := GridManager.new(); gm3._ready()
    gm3.set_obstacle(Vector2i(2, 2), true) # blocks the straight line between mage and player
    var mage3 := ZombieMageAI.new()
    mage3.grid_position = Vector2i(0, 2) # player at (4,2): dist 4, LoS blocked by (2,2)
    var plan3: Dictionary = mage3.plan_turn(Vector2i(4, 2), gm3)
    h.check(not plan3["will_attack"], "blocked LoS at dist 4 does not attack")
    h.check(not plan3["path"].is_empty(), "blocked LoS at dist 4 moves to seek a clear angle instead")

    # Melee fallback when cornered (adjacent, no valid kite cell)
    var gm4 := GridManager.new(); gm4._ready()
    var mage4 := ZombieMageAI.new()
    mage4.grid_position = Vector2i(1, 1) # player at (1,0): dist 1
    gm4.set_obstacle(Vector2i(0, 1), true)
    gm4.set_obstacle(Vector2i(2, 1), true)
    gm4.set_obstacle(Vector2i(1, 2), true) # only remaining neighbor (1,0) is the player's own cell
    var plan4: Dictionary = mage4.plan_turn(Vector2i(1, 0), gm4)
    h.check(plan4["path"].is_empty(), "cornered mage does not move")
    h.check(plan4["will_attack"] and plan4["action"] == "melee" and plan4["damage"] == ZombieMageAI.MELEE_DAMAGE, "cornered mage falls back to melee")

    # Kites away when adjacent but the kite cell is STILL LoS-blocked: must not
    # also seek a second move the same turn -- MOVE_RANGE is 1 cell/turn total,
    # and a kite step already spent it. (All 3 of the mage's non-player
    # neighbors end up at dist 2 after kiting -- see the geometric note in the
    # plan body -- and each one's only path back to the player passes through
    # the mage's own pre-kite cell, so a single obstacle there blocks LoS from
    # every possible kite destination.)
    var gm5 := GridManager.new(); gm5._ready()
    var mage5 := ZombieMageAI.new()
    mage5.grid_position = Vector2i(5, 5) # player at (5,4): dist 1
    gm5.set_obstacle(Vector2i(5, 5), true)
    var plan5: Dictionary = mage5.plan_turn(Vector2i(5, 4), gm5)
    h.check(plan5["path"].size() == 1, "a kite-but-still-blocked turn moves exactly one cell (the kite step), never a second seek step on top of it")
    h.check(not plan5["will_attack"], "a kite-but-still-blocked turn does not attack")

    mage1.free(); mage2.free(); mage3.free(); mage4.free(); mage5.free()
    gm1.free(); gm2.free(); gm3.free(); gm4.free(); gm5.free()
    quit(h.finish())
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `godot --headless --script res://tests/test_zombie_mage_ai.gd`
Expected: FAIL (`ZombieMageAI` not found).

- [ ] **Step 3: Implement `ZombieMageAI`**

`_init()`: `is_ranged = true; max_hp = 16; current_hp = 16` — set here, **not** in `_ready()`, for the same reason as `EnemyAI` (Task 3): tests construct `ZombieMageAI.new()` directly without adding it to a scene tree, and `_ready()` never fires in that case. `_ready()`: load `res://assets/models/zombie_mage.glb` via `ModelLoader.load_or_placeholder`, falling back to a procedural purple-robed mage (`CapsuleMesh` or `CylinderMesh` body, `CylinderMesh` or cone-approximating `PrismMesh` hat, purple `StandardMaterial3D`) — this part stays in `_ready()` since it adds child visual nodes, matching `PlayerController`/`EnemyAI`'s existing convention.

`plan_turn(player_cell, grid_manager, room = null)`:

```gdscript
func plan_turn(player_cell: Vector2i, grid_manager: GridManager, room: RoomData = null) -> Dictionary:
    var pos: Vector2i = grid_position
    var dist: int = grid_manager.manhattan_distance(pos, player_cell)
    var path: Array[Vector2i] = []

    if dist == 1:
        var kite_cell: Vector2i = _find_kite_cell(pos, player_cell, grid_manager, room)
        if kite_cell != pos:
            path = [kite_cell]
            pos = kite_cell
            dist = grid_manager.manhattan_distance(pos, player_cell)

    if dist >= DARK_BOLT_RANGE_MIN and dist <= DARK_BOLT_RANGE_MAX and grid_manager.has_line_of_sight(pos, player_cell):
        return {"path": path, "will_attack": true, "damage": DARK_BOLT_DAMAGE, "action": "dark_bolt"}
    if dist == MELEE_RANGE:
        return {"path": path, "will_attack": true, "damage": MELEE_DAMAGE, "action": "melee"}

    # MOVE_RANGE is 1 cell per turn, total -- if the kite step above already
    # consumed it (path is non-empty), do NOT also seek a cell this turn, even
    # though a kited mage that's now at dist==2 but LoS-blocked falls through
    # both checks above. A kite-then-still-can't-shoot turn is "move only, no
    # attack" -- the seek lookup is strictly for the case where no kite was
    # attempted at all (dist started out of range/blocked, never 1).
    if path.is_empty():
        var seek_cell: Vector2i = _find_seek_cell(pos, player_cell, grid_manager, room)
        if seek_cell != pos:
            var full_path: Array[Vector2i] = grid_manager.find_path(pos, seek_cell)
            if full_path.size() > 1:
                path = [full_path[1]]
    return {"path": path, "will_attack": false, "damage": 0, "action": "none"}
```

`_find_kite_cell(pos, player_cell, grid_manager, room) -> Vector2i`: among `pos`'s 4 orthogonal neighbors that are `is_cell_walkable`, not equal to `player_cell` itself (never kite onto the player's cell — `is_cell_walkable` alone only rejects it when something has already called `grid_manager.set_occupied(player_cell, true)`, which an isolated test or speculative lookahead may not have done, so check it explicitly rather than relying on that bookkeeping), and (when `room != null`) inside `room.bounds`, return the one maximizing `manhattan_distance` to `player_cell` (tie-break: prefer one with `has_line_of_sight` to `player_cell`); if none qualify, return `pos` unchanged.

`_find_seek_cell(pos, player_cell, grid_manager, room) -> Vector2i`: among cells at Manhattan distance `2..4` from `player_cell`, walkable, with clear LoS to `player_cell`, restricted to `room.bounds` when `room != null` (otherwise the full grid), return the one minimizing `manhattan_distance` to `pos`; if none qualify, return `pos` unchanged.

Create `scenes/entities/zombie_mage.tscn` mirroring `rat.tscn` (script = `zombie_mage_ai.gd`, a `ProceduralAnimator` child, `grid_position` left at the scene default since spawn position is set by the composition root).

- [ ] **Step 4: Run tests to verify they pass**

Run: `godot --headless --script res://tests/test_zombie_mage_ai.gd`
Expected: all PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/entities/zombie_mage_ai.gd scenes/entities/zombie_mage.tscn tests/test_zombie_mage_ai.gd
git commit -m "feat: add ZombieMageAI with kiting, Dark Bolt, and LoS-seeking"
```

---

### Task 5: `CombatManager` multi-enemy queue

**Files:**
- Modify: `scripts/core/combat_manager.gd`
- Modify: `tests/test_combat_manager.gd` (translate every existing `cm.rat` scenario to `active_enemies`; keep each original assertion's intent)

**Interfaces:**
- Consumes: `EnemyEntity` (Task 3), `ZombieMageAI.is_ranged` (Task 4).
- Produces: `CombatManager.active_enemies: Array[EnemyEntity]` (replaces `rat`), `CombatManager.is_final_room: bool`, `CombatManager.current_room_id: int`, `CombatManager.active_room: RoomData` (default `null`), `signal room_cleared(room_id: int)`, `CombatManager.start_room_combat(room_id: int, enemies: Array[EnemyEntity], final_room: bool, room: RoomData = null) -> void`, `CombatManager._enemy_at(cell: Vector2i) -> EnemyEntity`, `CombatManager.get_enemy_turn_order() -> Array[EnemyEntity]`, `CombatManager.run_single_enemy_turn(enemy: EnemyEntity) -> void`, `CombatManager.finish_enemy_turn() -> void`. `run_enemy_turn()` stays as a synchronous convenience wrapper (`for enemy in get_enemy_turn_order(): run_single_enemy_turn(enemy); if state == DEFEAT: return` then `finish_enemy_turn()`). `select_action`/`select_target`/`cancel_selection`/`end_player_turn`/`confirm_rhythm`/`resolve_beat_outcome` keep their exact current signatures. `check_aggro` keeps its exact current signature and distance-check behavior; only its internal occupancy side-effect changes (see Step 3).

- [ ] **Step 1: Write the failing tests**

Rewrite every existing `tests/test_combat_manager.gd` scenario that references `cm*.rat` to instead build `cm*.active_enemies = [EnemyAI.new()]` and assign that single enemy's `grid_position`/`current_hp` where the original test did so on `.rat` — same assertions, same intent (e.g. the existing "guarded rat attack deals exactly 2 damage" check becomes `cm6.active_enemies = [EnemyAI.new()]`, `cm6.active_enemies[0].grid_position = Vector2i(1, 0)`, then `cm6.start_room_combat(0, cm6.active_enemies, false)` before `cm6.run_enemy_turn()`, asserting `cm6.player.current_hp == 18` as before). Then append:

```gdscript
# Turn ordering: melee before ranged, stable within each group
var gm_order := GridManager.new(); gm_order._ready()
var cm_order := CombatManager.new()
cm_order.grid_manager = gm_order
cm_order.player = PlayerController.new()
var mage_a := ZombieMageAI.new(); mage_a.grid_position = Vector2i(5, 5)
var rat_a := EnemyAI.new(); rat_a.grid_position = Vector2i(2, 2)
var mage_b := ZombieMageAI.new(); mage_b.grid_position = Vector2i(6, 6)
var rat_b := EnemyAI.new(); rat_b.grid_position = Vector2i(3, 3)
cm_order.active_enemies = [mage_a, rat_a, mage_b, rat_b]
var order: Array[EnemyEntity] = cm_order.get_enemy_turn_order()
h.check(order == [rat_a, rat_b, mage_a, mage_b], "melee enemies act before ranged enemies, stable within each group")

# Room victory (not final) returns to EXPLORATION + room_cleared, not VICTORY
var gm_room := GridManager.new(); gm_room._ready()
var cm_room := CombatManager.new()
cm_room.grid_manager = gm_room
cm_room.player = PlayerController.new()
var weak_rat := EnemyAI.new()
weak_rat.grid_position = Vector2i(5, 5)
weak_rat.current_hp = 1
cm_room.start_room_combat(1, [weak_rat], false)
var room_cleared_box: Array = [-99] # GDScript lambdas capture locals BY VALUE, not by reference -- a plain int local reassigned inside the lambda would not be visible out here. Boxing in a one-element Array (a reference type) is the standard GDScript workaround.
cm_room.room_cleared.connect(func(room_id: int) -> void: room_cleared_box[0] = room_id)
weak_rat.current_hp = 0
cm_room.check_victory_defeat()
h.check(cm_room.state == GameTypes.GameState.EXPLORATION, "clearing a non-final room returns to EXPLORATION, not VICTORY")
h.check(room_cleared_box[0] == 1, "room_cleared fires with the cleared room's id")

# Final room victory fires combat_ended(true) and VICTORY
var gm_final := GridManager.new(); gm_final._ready()
var cm_final := CombatManager.new()
cm_final.grid_manager = gm_final
cm_final.player = PlayerController.new()
var last_rat := EnemyAI.new()
last_rat.grid_position = Vector2i(5, 5)
cm_final.start_room_combat(3, [last_rat], true)
var victory_fired_box: Array = [false] # same by-value-capture reason as room_cleared_box above
cm_final.combat_ended.connect(func(victory: bool) -> void: victory_fired_box[0] = victory)
last_rat.current_hp = 0
cm_final.check_victory_defeat()
h.check(cm_final.state == GameTypes.GameState.VICTORY and victory_fired_box[0], "clearing the final room fires VICTORY + combat_ended(true)")

# DEFEAT mid-queue stops the remaining enemies from acting
var gm_interrupt := GridManager.new(); gm_interrupt._ready()
var cm_interrupt := CombatManager.new()
cm_interrupt.grid_manager = gm_interrupt
cm_interrupt.player = PlayerController.new()
cm_interrupt.player.grid_position = Vector2i(0, 0)
cm_interrupt.player.current_hp = 1
var killer_rat := EnemyAI.new()
killer_rat.grid_position = Vector2i(1, 0) # adjacent, attacks immediately for 4 dmg -> DEFEAT
var never_acts_rat := EnemyAI.new()
never_acts_rat.grid_position = Vector2i(5, 5)
var never_acts_pos_before: Vector2i = never_acts_rat.grid_position
cm_interrupt.start_room_combat(0, [killer_rat, never_acts_rat], false)
cm_interrupt.run_enemy_turn()
h.check(cm_interrupt.state == GameTypes.GameState.DEFEAT, "first enemy's attack causes DEFEAT")
h.check(never_acts_rat.grid_position == never_acts_pos_before, "the queue stops immediately: the second enemy never got its turn")

# Two adjacent enemies both move without either's stale occupancy blocking the other
var gm_multi := GridManager.new(); gm_multi._ready()
var cm_multi := CombatManager.new()
cm_multi.grid_manager = gm_multi
cm_multi.player = PlayerController.new()
cm_multi.player.grid_position = Vector2i(0, 0)
var rat_x := EnemyAI.new(); rat_x.grid_position = Vector2i(5, 5)
var rat_y := EnemyAI.new(); rat_y.grid_position = Vector2i(5, 6) # adjacent to rat_x
cm_multi.start_room_combat(0, [rat_x, rat_y], false)
var rat_x_before: Vector2i = rat_x.grid_position
var rat_y_before: Vector2i = rat_y.grid_position
cm_multi.run_enemy_turn()
h.check(rat_x.grid_position != rat_x_before or rat_y.grid_position != rat_y_before, "at least one adjacent enemy actually moved toward the player (no self-blocking)")
```

- [ ] **Step 2: Run tests to verify the new/changed checks fail**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: FAIL to even parse (`rat` no longer exists on `CombatManager`) until Step 3 lands.

- [ ] **Step 3: Implement the `CombatManager` refactor**

Replace the `rat: EnemyAI` field with `active_enemies: Array[EnemyEntity] = []`, add `is_final_room: bool = false`, `current_room_id: int = -1`, and the `room_cleared(room_id: int)` signal.

```gdscript
func start_room_combat(room_id: int, enemies: Array[EnemyEntity], final_room: bool, room: RoomData = null) -> void:
    current_room_id = room_id
    active_enemies = enemies
    is_final_room = final_room
    active_room = room
    state = GameTypes.GameState.COMBAT_PLAYER_TURN
    grid_manager.set_occupied(player.grid_position, true)
    for enemy in active_enemies:
        grid_manager.set_occupied(enemy.grid_position, true)
    state_changed.emit(state)

func _enemy_at(cell: Vector2i) -> EnemyEntity:
    for enemy in active_enemies:
        if enemy.current_hp > 0 and enemy.grid_position == cell:
            return enemy
    return null

func get_enemy_turn_order() -> Array[EnemyEntity]:
    var melee: Array[EnemyEntity] = []
    var ranged: Array[EnemyEntity] = []
    for enemy in active_enemies:
        if enemy.current_hp <= 0:
            continue
        (ranged if enemy.is_ranged else melee).append(enemy)
    return melee + ranged

func run_single_enemy_turn(enemy: EnemyEntity) -> void:
    var plan: Dictionary = enemy.plan_turn(player.grid_position, grid_manager, active_room)
    var path: Array[Vector2i] = plan["path"]
    var old_cell: Vector2i = enemy.grid_position
    for step in path:
        enemy.move_to(step, grid_manager)
    if not path.is_empty():
        grid_manager.set_occupied(old_cell, false)
        grid_manager.set_occupied(enemy.grid_position, true)
    if plan["will_attack"]:
        player.take_damage(plan["damage"])
    check_victory_defeat()

func finish_enemy_turn() -> void:
    if state == GameTypes.GameState.DEFEAT or state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.EXPLORATION:
        return
    player.clear_guard()
    player.reset_turn()
    turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
    state = GameTypes.GameState.COMBAT_PLAYER_TURN
    turn_phase_changed.emit(turn_phase)
    state_changed.emit(state)

func run_enemy_turn() -> void:
    for enemy in get_enemy_turn_order():
        run_single_enemy_turn(enemy)
        if state == GameTypes.GameState.DEFEAT:
            return
    finish_enemy_turn()
```

Update `select_target`'s `ATTACK`/`SPELL` branches to validate via `_enemy_at(target_cell) != null` instead of `target_cell == rat.grid_position` (ranges unchanged: `== 1` for `ATTACK`, `<= 3` for `SPELL`, no LoS check). Update `confirm_rhythm`'s `ATTACK`/`SPELL` branches to `_enemy_at(pending_target).take_damage(6)` / `.take_damage(10)` then `check_victory_defeat()`.

Update `check_aggro`'s occupancy side-effect, which currently reads `rat.grid_position` directly: replace the `if player != null and rat != null:` block with `if player != null:` guarding `grid_manager.set_occupied(player.grid_position, true)` followed by `for enemy in active_enemies: grid_manager.set_occupied(enemy.grid_position, true)`. The distance math and state-transition lines above it are untouched. This loop safely no-ops for every existing `check_aggro` test that never populates `active_enemies`.

Rewrite `check_victory_defeat`:

```gdscript
func check_victory_defeat() -> void:
    if state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.DEFEAT:
        return
    if player.current_hp <= 0:
        state = GameTypes.GameState.DEFEAT
        state_changed.emit(state)
        combat_ended.emit(false)
        return
    if active_enemies.is_empty():
        return
    for enemy in active_enemies:
        if enemy.current_hp > 0:
            return
    if is_final_room:
        state = GameTypes.GameState.VICTORY
        state_changed.emit(state)
        combat_ended.emit(true)
    else:
        state = GameTypes.GameState.EXPLORATION
        state_changed.emit(state)
        room_cleared.emit(current_room_id)
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `godot --headless --script res://tests/test_combat_manager.gd`
Expected: all PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/combat_manager.gd tests/test_combat_manager.gd
git commit -m "refactor: CombatManager multi-enemy active_enemies queue and room-vs-dungeon victory"
```

---

### Task 6: `DungeonManager`

**Files:**
- Create: `scripts/core/dungeon_manager.gd`
- Test: `tests/test_dungeon_manager.gd`

**Interfaces:**
- Consumes: `RoomData`, `DungeonTileData`, `DungeonGenerator` (Task 1), `GridManager.load_dungeon`/`set_door_state` (Task 2).
- Produces: `DungeonManager.load(grid_manager: GridManager) -> Vector2i` (runs `DungeonGenerator`, calls `grid_manager.load_dungeon`, stores `rooms`/`tiles`, returns `player_start`); `DungeonManager.rooms: Array[RoomData]`; `DungeonManager.tiles: Dictionary` (`Vector2i -> DungeonTileData`, the same dictionary passed to `grid_manager.load_dungeon`); `DungeonManager.room_id_at(cell: Vector2i) -> int`; `DungeonManager.check_room_trigger(player_cell: Vector2i) -> RoomData` (returns the room at `player_cell` if its `room_id >= 0`, it isn't `cleared`, and it has at least one enemy spawn, else `null`); `DungeonManager.on_room_cleared(room_id: int) -> void` (marks that room `cleared = true` and opens every cell in its `door_cells` via `grid_manager.set_door_state(cell, true)`); `DungeonManager.try_collect_pickup(cell: Vector2i) -> String` (returns the `pickup_item` at `cell` and clears it to `""`, or `""` if none/already collected); `DungeonManager.mark_discovered(room_id: int) -> void`.

- [ ] **Step 1: Write the failing tests**

```gdscript
extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
    var gm := GridManager.new(); gm._ready()
    var dm := DungeonManager.new()
    dm.grid_manager = gm
    var player_start: Vector2i = dm.load(gm)
    h.check(dm.rooms.size() == GameTypes.ROOM_COUNT, "DungeonManager.load exposes all 4 rooms")
    h.check(gm.is_in_bounds(player_start), "returned player_start is a valid cell")

    var room0: RoomData = dm.rooms[0]
    var spawn_cell: Vector2i = room0.enemy_spawns[0]["cell"]
    h.check(dm.check_room_trigger(spawn_cell) == room0, "stepping onto a living-enemy room's cell triggers that room")

    var corridor_cell: Vector2i = room0.door_cells[0]
    h.check(dm.check_room_trigger(corridor_cell) == null, "a door/corridor cell (room_id -1) never triggers combat")

    dm.on_room_cleared(0)
    h.check(dm.rooms[0].cleared, "on_room_cleared marks the room cleared")
    h.check(dm.check_room_trigger(spawn_cell) == null, "an already-cleared room no longer triggers combat")
    for door_cell in room0.door_cells:
        h.check(gm.is_cell_walkable(door_cell), "on_room_cleared opens every one of the room's door cells")

    var potion_cells: Array[Vector2i] = []
    for cell in dm.tiles:
        if dm.tiles[cell].pickup_item == "health_potion":
            potion_cells.append(cell)
    var potion_cell: Vector2i = potion_cells[0]
    h.check(dm.try_collect_pickup(potion_cell) == "health_potion", "try_collect_pickup returns the item at that cell")
    h.check(dm.try_collect_pickup(potion_cell) == "", "collecting the same cell twice returns nothing the second time")

    dm.mark_discovered(1)
    h.check(dm.rooms[1].discovered, "mark_discovered flips the room's discovered flag")

    gm.free()
    quit(h.finish())
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_dungeon_manager.gd`
Expected: FAIL (`DungeonManager` not found).

- [ ] **Step 3: Implement `DungeonManager`**

`class_name DungeonManager extends Node` with `var grid_manager: GridManager`, `var rooms: Array[RoomData] = []`, `var tiles: Dictionary = {}`. `load(grid_manager)` calls `DungeonGenerator.new().generate()`, stores `tiles`/`rooms` from the result, calls `grid_manager.load_dungeon(tiles, GameTypes.DUNGEON_WIDTH, GameTypes.DUNGEON_HEIGHT)`, returns `result["player_start"]`. `room_id_at(cell)` reads `tiles[cell].room_id` (default `-1` if absent). `check_room_trigger(player_cell)` looks up the room whose `id == room_id_at(player_cell)`; returns it only if `room_id_at(player_cell) >= 0 and not room.cleared and not room.enemy_spawns.is_empty()`, else `null`. `on_room_cleared(room_id)` sets `rooms[room_id].cleared = true` and calls `grid_manager.set_door_state(cell, true)` for each of that room's `door_cells`. `try_collect_pickup(cell)` reads `tiles[cell].pickup_item`, sets it to `""`, returns the original value. `mark_discovered(room_id)` sets `rooms[room_id].discovered = true`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_dungeon_manager.gd`
Expected: all PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/dungeon_manager.gd tests/test_dungeon_manager.gd
git commit -m "feat: add DungeonManager for room triggers, door-opening, and pickups"
```

---

### Task 7: `CameraController`

**Files:**
- Create: `scripts/core/camera_controller.gd`
- Test: `tests/test_camera_controller.gd`

**Interfaces:**
- Consumes: `GameTypes.GameState` (existing), `RoomData.center()` (Task 1).
- Produces: `CameraController.CAMERA_OFFSET: Vector3 = Vector3(8.0, 8.0, 8.0)`, `CameraController.EXPLORATION_SIZE: float = 11.0`, `CameraController.COMBAT_SIZE: float = 12.5`, `CameraController.FOLLOW_SPEED: float = 5.0`; `CameraController.target_position(state: GameTypes.GameState, player_world_pos: Vector3, room_center_world: Vector3) -> Vector3`; `CameraController.target_size(state: GameTypes.GameState) -> float`; `CameraController.lerp_step(current: Vector3, target: Vector3, speed: float, delta: float) -> Vector3`; `CameraController.camera: Camera3D` (field, assigned by the caller); `CameraController.apply(state: GameTypes.GameState, player_world_pos: Vector3, room_center_world: Vector3, delta: float) -> void` (not unit-tested — see Step 3 — but this is the one method `main.gd` calls every frame in Task 8).

- [ ] **Step 1: Write the failing tests**

```gdscript
extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
    var cc := CameraController.new()
    var player_pos := Vector3(2.0, 0.0, 2.0)
    var room_center := Vector3(10.0, 0.0, 6.0)

    h.check(cc.target_position(GameTypes.GameState.EXPLORATION, player_pos, room_center) == player_pos + CameraController.CAMERA_OFFSET, "exploration camera targets the player")
    h.check(cc.target_position(GameTypes.GameState.COMBAT_PLAYER_TURN, player_pos, room_center) == room_center + CameraController.CAMERA_OFFSET, "combat camera targets the active room's center")
    h.check(cc.target_position(GameTypes.GameState.COMBAT_ENEMY_TURN, player_pos, room_center) == room_center + CameraController.CAMERA_OFFSET, "enemy-turn camera also targets the room center")

    h.check(is_equal_approx(cc.target_size(GameTypes.GameState.EXPLORATION), CameraController.EXPLORATION_SIZE), "exploration uses the base ortho size")
    h.check(is_equal_approx(cc.target_size(GameTypes.GameState.COMBAT_PLAYER_TURN), CameraController.COMBAT_SIZE), "combat widens the ortho size to fit the room")

    var stepped := cc.lerp_step(Vector3.ZERO, Vector3(10, 0, 0), 5.0, 1.0)
    h.check(stepped.x > 0.0 and stepped.x < 10.0, "lerp_step moves partway toward the target, never teleports")
    var fully_stepped := cc.lerp_step(Vector3.ZERO, Vector3(10, 0, 0), 5.0, 1000.0)
    h.check(fully_stepped.is_equal_approx(Vector3(10, 0, 0)), "lerp_step clamps to the target, never overshoots")

    cc.free()
    quit(h.finish())
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --script res://tests/test_camera_controller.gd`
Expected: FAIL (`CameraController` not found).

- [ ] **Step 3: Implement `CameraController`**

Pure math only — no `Camera3D` access in these three methods (so they're callable headless without a scene tree). `target_position` returns `player_world_pos + CAMERA_OFFSET` for `EXPLORATION`, `room_center_world + CAMERA_OFFSET` for every `COMBAT_*` state. `target_size` returns `EXPLORATION_SIZE` for `EXPLORATION`, `COMBAT_SIZE` for every `COMBAT_*` state. `lerp_step(current, target, speed, delta)` returns `current.lerp(target, clampf(1.0 - exp(-speed * delta), 0.0, 1.0))` — framerate-independent exponential smoothing, **not** a plain `speed * delta` linear clamp: with `speed=5.0, delta=1.0` (the first test case below) a linear clamp would already be fully at the target (`clampf(5.0, 0, 1) == 1.0`), contradicting that same test's "moves partway, never teleports" assertion. The exponential form asymptotically approaches 1.0 without ever exactly reaching it for finite `delta`, satisfying both the "partway at delta=1.0" and "clamped to target at delta=1000" tests. Separately (not unit-tested, mirrors the project's existing Tween-not-tested convention), add a `camera: Camera3D` field and an `apply(state, player_world_pos, room_center_world, delta)` method that sets `camera.position = lerp_step(camera.position, target_position(...), FOLLOW_SPEED, delta)` and `camera.size = lerp_step(Vector3(camera.size,0,0), Vector3(target_size(...),0,0), FOLLOW_SPEED, delta).x` (or equivalent scalar lerp), called from `main.gd`'s `_process`.

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --script res://tests/test_camera_controller.gd`
Expected: all PASS, exit code 0.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/camera_controller.gd tests/test_camera_controller.gd
git commit -m "feat: add CameraController exploration/combat targeting math"
```

---

### Task 8: `main.tscn`/`main.gd` dungeon wiring and `CombatHUD` updates

**Files:**
- Modify: `scenes/main.tscn`
- Modify: `scripts/core/main.gd`
- Modify: `scripts/entities/player_controller.gd`
- Modify: `scripts/ui/combat_hud.gd`
- Modify: `scenes/ui/combat_hud.tscn`

**Interfaces:**
- Consumes: every class from Tasks 1-7.
- Produces (new, small addition needed by this task alone): `PlayerController.gain_potion(amount: int = 1) -> void` — `potion_charges += amount`, mirroring the existing `gain_ap`'s style. Add it next to `gain_ap` in `player_controller.gd`.
- Produces: a playable multi-room dungeon. `main.gd` on `_ready()`: builds `DungeonManager`, calls `dungeon_manager.load(grid_manager)` for the player start cell, instances one `rat.tscn`/`zombie_mage.tscn` per `enemy_spawns` entry across all 4 rooms up front (hidden until their room is discovered — `visible = room.discovered` kept in sync via a `mark_discovered` call on first entry to a room's corridor/door cell), instances `CameraController` and drives it from `_process`. Exploration movement additionally calls `dungeon_manager.try_collect_pickup` (on `"health_potion"`, calls a new `PlayerController.gain_potion(1)`) and `dungeon_manager.check_room_trigger`; when it returns a room, calls `combat_manager.start_room_combat(room.id, room's enemy nodes, room.id == GameTypes.ROOM_COUNT - 1, room)` (passing the `RoomData` itself so `ZombieMageAI.plan_turn` constrains kiting/seeking to that room's bounds, not through an already-open door into a cleared room). The `COMBAT_ENEMY_TURN` handler becomes an `await`-driven coroutine stepping `combat_manager.get_enemy_turn_order()` one `run_single_enemy_turn` at a time with `await get_tree().create_timer(GameTypes.BEAT_INTERVAL).timeout` between consecutive enemies, then calls `combat_manager.finish_enemy_turn()`. A new handler for `combat_manager.room_cleared(room_id)` calls `dungeon_manager.on_room_cleared(room_id)` and `player.heal(GameTypes.ROOM_CLEAR_HEAL)`, and surfaces a `"POKÓJ OCZYSZCZONY! +6 HP"` message through `CombatHUD`. `CombatHUD` replaces its single Rat card with a scrollable list of `active_enemies` HP rows and adds a `"Pokój: N/4"` label.

- [ ] **Step 1: Wire the scene tree and root script**

Implement per the Interfaces block above. Reuse the existing floor/obstacle `MeshInstance3D` rendering approach (per-room floor meshes sized to each `RoomData.bounds`, obstacle meshes per `OBSTACLE` tile, simple color/visibility change for `DOOR_CLOSED` vs `DOOR_OPEN` tiles) instead of one fixed 8x8 floor.

- [ ] **Step 2: Run the full headless test suite**

Run each of: `godot --headless --script res://tests/test_beat_manager.gd`, `test_grid_manager.gd`, `test_player_controller.gd`, `test_enemy_ai.gd`, `test_combat_manager.gd`, `test_dungeon_generator.gd`, `test_dungeon_manager.gd`, `test_zombie_mage_ai.gd`, `test_camera_controller.gd`.
Expected: all PASS, exit code 0 each.

- [ ] **Step 3: Run the full headless project boot**

Run: `godot --headless --path /Users/dave/Documents/Repositories/dadadadunnnn --quit`
Expected: clean boot of `main.tscn`, no parse errors, no null-reference errors from signal wiring.

- [ ] **Step 4: Manual playtest checklist** (cannot be automated headless — requires a display)

Launch `godot --path /Users/dave/Documents/Repositories/dadadadunnnn` and confirm: exploration movement is free in room 0; entering room 0 triggers `"WALKA!"`; clearing room 0 heals `+6 HP` and opens its door; the camera recenters on each room during combat and follows the player again during exploration; room 1's potion pickup increments the item count; room 1's `ZombieMage` kites/shoots/melees per the GDD; the dungeon-wide `VICTORY` screen only appears after room 3; a `DEFEAT` mid-encounter still shows the end panel correctly.

- [ ] **Step 5: Commit**

```bash
git add scenes/main.tscn scripts/core/main.gd scripts/ui/combat_hud.gd scenes/ui/combat_hud.tscn
git commit -m "feat: wire the 4-room dungeon, camera tracking, and multi-enemy HUD into main.tscn"
```

---

### Task 9: Final verification and merge to `main`

**Files:** none (verification + git only).

- [ ] **Step 1: Re-run every headless test file** (all 9 from Task 8 Step 2) and confirm PASS, exit code 0 each.
- [ ] **Step 2: Re-run the headless project boot** (`godot --headless --path . --quit`) and confirm a clean exit.
- [ ] **Step 3: Use the `superpowers:finishing-a-development-branch` skill** to integrate this work (currently on `feat/direction_of_movement`, which already carries prior unmerged commits) into `main`.
