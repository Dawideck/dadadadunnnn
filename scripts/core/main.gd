extends Node3D

## Composition root for scenes/main.tscn. Builds the 4-room dungeon from
## DungeonManager/DungeonGenerator, instances the player and every room's
## enemies up front (hidden until their room is discovered), drives the
## isometric CameraController every frame, and routes keyboard input to
## either direct exploration movement (free, 0 AP) or CombatManager's
## two-step action+target+rhythm flow, depending on CombatManager.state/
## turn_phase. This is the one node allowed to drive run_single_enemy_turn()/
## finish_enemy_turn()/beat_manager.start()/stop() from outside CombatManager/
## BeatManager themselves.

const RAT_SCENE: PackedScene = preload("res://scenes/entities/rat.tscn")
const ZOMBIE_MAGE_SCENE: PackedScene = preload("res://scenes/entities/zombie_mage.tscn")

var grid_manager: GridManager
var dungeon_manager: DungeonManager
var camera_controller: CameraController
var player: PlayerController
var beat_manager: BeatManager
var combat_manager: CombatManager
var combat_hud: CombatHUD

## Every spawned enemy, keyed by the room id it belongs to -- built once in
## _ready() from DungeonManager.rooms[*].enemy_spawns and never rebuilt
## afterward. start_room_combat() reads a room's slice of this; _on_beat_hit/
## HUD instead read combat_manager.active_enemies (the subset currently in
## combat).
var _enemies_by_room: Dictionary[int, Array] = {}
## Every door cell's gate MeshInstance3D, keyed by cell -- toggled invisible
## by _open_room_doors() once DungeonManager.on_room_cleared() unlocks them.
var _door_gate_meshes: Dictionary[Vector2i, MeshInstance3D] = {}

var _pending_move_direction: Vector2i = Vector2i.ZERO


func _ready() -> void:
	grid_manager = $GridManager

	dungeon_manager = DungeonManager.new()
	add_child(dungeon_manager)
	var player_start: Vector2i = dungeon_manager.load(grid_manager)

	_build_dungeon_visuals()

	var player_scene: PackedScene = preload("res://scenes/entities/player.tscn")
	player = player_scene.instantiate()
	add_child(player)
	player.grid_position = player_start
	player.position = grid_manager.grid_to_world(player_start)

	_spawn_enemies()
	_discover_room_at(player.grid_position)

	camera_controller = CameraController.new()
	add_child(camera_controller)
	camera_controller.camera = $Camera3D

	beat_manager = BeatManager.new()
	add_child(beat_manager)

	combat_manager = CombatManager.new()
	combat_manager.grid_manager = grid_manager
	combat_manager.player = player
	add_child(combat_manager)

	var canvas_layer: CanvasLayer = CanvasLayer.new()
	add_child(canvas_layer)

	var combat_hud_scene: PackedScene = preload("res://scenes/ui/combat_hud.tscn")
	var rhythm_bar_scene: PackedScene = preload("res://scenes/ui/rhythm_bar_ui.tscn")
	combat_hud = combat_hud_scene.instantiate()
	var rhythm_bar_ui: RhythmBarUI = rhythm_bar_scene.instantiate()
	canvas_layer.add_child(combat_hud)
	canvas_layer.add_child(rhythm_bar_ui)

	combat_hud.connect_to_managers(combat_manager, beat_manager)
	rhythm_bar_ui.connect_to_beat_manager(beat_manager)
	rhythm_bar_ui.connect_to_combat_manager(combat_manager)

	combat_manager.state_changed.connect(_on_state_changed)
	combat_manager.combat_ended.connect(_on_combat_ended)
	combat_manager.turn_phase_changed.connect(_on_turn_phase_changed)
	combat_manager.action_resolved.connect(_on_action_resolved)
	combat_manager.room_cleared.connect(_on_room_cleared)
	beat_manager.beat_hit.connect(_on_beat_hit)
	beat_manager.hit_evaluated.connect(_on_hit_evaluated)


## Advances the isometric rig toward the player (exploration) or the active
## room's center (combat) every frame -- CameraController.apply() is a no-op
## until `camera` is assigned, which happens in _ready() above.
func _process(delta: float) -> void:
	camera_controller.apply(combat_manager.state, player.position, _active_room_center_world(), delta)


## World-space center of the encounter's active room (ignored by
## CameraController.apply() whenever state == EXPLORATION, so a stale
## leftover room between encounters is harmless).
func _active_room_center_world() -> Vector3:
	var room: RoomData = combat_manager.active_room
	if room == null:
		return player.position
	var center: Vector2 = room.center()
	return Vector3(center.x, 0.0, center.y)


## Instances one rat.tscn/zombie_mage.tscn per RoomData.enemy_spawns entry
## across all 4 rooms up front, positioned on its spawn cell and hidden until
## _discover_room_at() reveals its room. Populates _enemies_by_room so
## start_room_combat() never has to re-derive which nodes belong to which
## room.
func _spawn_enemies() -> void:
	for room: RoomData in dungeon_manager.rooms:
		var room_enemies: Array[EnemyEntity] = []
		for spawn: Dictionary in room.enemy_spawns:
			var scene: PackedScene = RAT_SCENE if spawn["type"] == "rat" else ZOMBIE_MAGE_SCENE
			var enemy: EnemyEntity = scene.instantiate()
			enemy.grid_position = spawn["cell"]
			add_child(enemy)
			enemy.position = grid_manager.grid_to_world(enemy.grid_position)
			enemy.visible = room.discovered
			room_enemies.append(enemy)
		_enemies_by_room[room.id] = room_enemies


## Builds every always-visible dungeon mesh from DungeonManager.tiles/rooms:
## one floor plate per room (sized to its bounds), one small floor cell per
## corridor/door tile (room_id -1), one box per OBSTACLE tile, and one gate
## plate per door cell (visible while DOOR_CLOSED, hidden once opened -- see
## _open_room_doors()). Replaces main.tscn's old hand-authored 8x8 floor +
## 2 static obstacles.
func _build_dungeon_visuals() -> void:
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.30196078, 0.25882353, 0.21960784, 1)
	floor_material.roughness = 0.9

	var obstacle_material := StandardMaterial3D.new()
	obstacle_material.albedo_color = Color(0.1254902, 0.1254902, 0.15294118, 1)
	obstacle_material.roughness = 0.8

	var door_material := StandardMaterial3D.new()
	door_material.albedo_color = Color(0.65, 0.2, 0.18, 1)

	for room: RoomData in dungeon_manager.rooms:
		var floor_mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(room.bounds.size.x, 0.2, room.bounds.size.y)
		box.material = floor_material
		floor_mesh.mesh = box
		floor_mesh.position = _room_floor_center(room.bounds)
		add_child(floor_mesh)

	for cell: Vector2i in dungeon_manager.tiles:
		var tile: DungeonTileData = dungeon_manager.tiles[cell]
		match tile.tile_type:
			GameTypes.TileType.FLOOR:
				if tile.room_id < 0:
					_add_flat_cell_mesh(cell, floor_material, Vector3(1.0, 0.2, 1.0), -0.1)
			GameTypes.TileType.OBSTACLE:
				_add_flat_cell_mesh(cell, obstacle_material, Vector3(0.8, 1.6, 0.8), 0.8)
			GameTypes.TileType.DOOR_CLOSED, GameTypes.TileType.DOOR_OPEN:
				_add_flat_cell_mesh(cell, floor_material, Vector3(1.0, 0.2, 1.0), -0.1)
				_door_gate_meshes[cell] = _add_flat_cell_mesh(cell, door_material, Vector3(1.0, 1.4, 0.2), 0.7)


## World-space center of bounds' footprint (cells span [n-0.5, n+0.5] per
## GridManager.grid_to_world's convention), at the floor plate's own y.
func _room_floor_center(bounds: Rect2i) -> Vector3:
	var center_x: float = bounds.position.x + (bounds.size.x - 1) / 2.0
	var center_y: float = bounds.position.y + (bounds.size.y - 1) / 2.0
	return Vector3(center_x, -0.1, center_y)


## Adds one MeshInstance3D box of `size` at `cell`'s world position (y
## overridden to `height_y`) and returns it, so callers that need to keep a
## reference (the door gate meshes) can do so without a second lookup.
func _add_flat_cell_mesh(cell: Vector2i, material: StandardMaterial3D, size: Vector3, height_y: float) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	mesh_instance.mesh = box
	var world: Vector3 = grid_manager.grid_to_world(cell)
	mesh_instance.position = Vector3(world.x, height_y, world.z)
	add_child(mesh_instance)
	return mesh_instance


## Hides room_id's door gate meshes once DungeonManager has opened them on
## the live grid -- the floor cell underneath stays, only the gate disappears.
func _open_room_doors(room_id: int) -> void:
	var room: RoomData = dungeon_manager.rooms[room_id]
	for door_cell: Vector2i in room.door_cells:
		if _door_gate_meshes.has(door_cell):
			_door_gate_meshes[door_cell].visible = false


## Marks cell's own room discovered (no-op if already discovered, or cell
## isn't inside any room) and reveals that room's spawned enemies.
func _discover_room_at(cell: Vector2i) -> void:
	var room_id: int = dungeon_manager.room_id_at(cell)
	if room_id < 0:
		return
	var room: RoomData = dungeon_manager.rooms[room_id]
	if room.discovered:
		return
	dungeon_manager.mark_discovered(room_id)
	for enemy: EnemyEntity in _enemies_by_room.get(room_id, []):
		enemy.visible = true


## Starts the metronome whenever a room's combat begins (start() is a no-op
## if it's already running) and stops it the moment play returns to free
## exploration, so it neither ticks silently in the background nor keeps
## audibly clicking between rooms -- also hands control to the (async)
## enemy-turn coroutine whenever CombatManager hands control to it --
## CombatManager deliberately never calls run_single_enemy_turn()/
## finish_enemy_turn() itself.
func _on_state_changed(new_state: GameTypes.GameState) -> void:
	if new_state == GameTypes.GameState.COMBAT_PLAYER_TURN:
		beat_manager.start()
	elif new_state == GameTypes.GameState.COMBAT_ENEMY_TURN:
		_run_enemy_turn_sequence()
	elif new_state == GameTypes.GameState.EXPLORATION:
		beat_manager.stop()


## Steps combat_manager.get_enemy_turn_order() one run_single_enemy_turn() at
## a time, pacing consecutive enemies with a full beat's delay so multiple
## enemies never resolve in the same instant -- then hands control back to
## the player via finish_enemy_turn(). Stops immediately (without calling
## finish_enemy_turn()) the moment any enemy's attack causes DEFEAT, mirroring
## CombatManager.run_enemy_turn()'s synchronous "remaining enemies never act"
## guarantee.
func _run_enemy_turn_sequence() -> void:
	var order: Array[EnemyEntity] = combat_manager.get_enemy_turn_order()
	for i in range(order.size()):
		var enemy: EnemyEntity = order[i]
		var hp_before: int = player.current_hp
		combat_manager.run_single_enemy_turn(enemy)
		if player.current_hp < hp_before:
			_flash_damage(player)
		if combat_manager.state == GameTypes.GameState.DEFEAT:
			return
		if i < order.size() - 1:
			await get_tree().create_timer(GameTypes.BEAT_INTERVAL).timeout
	combat_manager.finish_enemy_turn()


func _on_combat_ended(_victory: bool) -> void:
	beat_manager.stop()


## Unlocks DungeonManager's doors for the cleared room, heals the player per
## GameTypes.ROOM_CLEAR_HEAL, and surfaces a transient HUD message. Fires only
## for a non-final room: room_cleared is never emitted for the dungeon's last
## room -- that ends in combat_ended(true)/VICTORY instead (handled above).
func _on_room_cleared(room_id: int) -> void:
	dungeon_manager.on_room_cleared(room_id)
	_open_room_doors(room_id)
	player.heal(GameTypes.ROOM_CLEAR_HEAL)
	combat_hud.show_message("POKÓJ OCZYSZCZONY! +6 HP")


## Pulses the player and every currently-active, living enemy in time with
## the metronome per CLAUDE.md §4's on_beat requirement (otherwise
## ProceduralAnimator.pulse_on_beat is never called from the real game loop).
func _on_beat_hit(_beat_index: int) -> void:
	var player_animator: ProceduralAnimator = player.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if player_animator != null:
		player_animator.pulse_on_beat(player)
	for enemy: EnemyEntity in combat_manager.active_enemies:
		if enemy.current_hp <= 0:
			continue
		var enemy_animator: ProceduralAnimator = enemy.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
		if enemy_animator != null:
			enemy_animator.pulse_on_beat(enemy)


## Lunges the player toward whichever enemy stands on pending_target and
## flashes its mesh red whenever a non-MISS ATTACK/SPELL actually lands -- a
## MISS is always cancelled by CombatManager, so nothing should lunge or
## flash for it. If the hit was the kill blow, also hides the enemy node
## (current_hp <= 0) so dead enemies stop appearing alive on the board --
## CombatManager only frees the cell on the grid, it never touches visuals.
func _on_action_resolved(rating: GameTypes.HitRating, action: GameTypes.ActionType) -> void:
	if rating == GameTypes.HitRating.MISS:
		return
	if action != GameTypes.ActionType.ATTACK and action != GameTypes.ActionType.SPELL:
		return
	var target: EnemyEntity = _enemy_at_cell(combat_manager.pending_target)
	if target == null:
		return
	var player_animator: ProceduralAnimator = player.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if player_animator != null:
		var direction: Vector3 = grid_manager.grid_to_world(target.grid_position) - player.position
		if direction.length_squared() > 0.0:
			player_animator.lunge(player, direction.normalized())
	_flash_damage(target)
	if target.current_hp <= 0:
		target.visible = false


## Critical rhythm miss also gets the damage-flash cue on the player, per GDD
## §5's "czerwony błysk... przy otrzymaniu obrażeń lub krytycznym pudle
## rytmicznym" — the same visual cue is reused for both cases.
func _on_hit_evaluated(rating: GameTypes.HitRating, _deviation_ms: float) -> void:
	if rating == GameTypes.HitRating.MISS:
		_flash_damage(player)


## Shared helper: flashes `entity`'s visual mesh red via its ProceduralAnimator
## child, if both exist.
func _flash_damage(entity: GridEntity) -> void:
	var animator: ProceduralAnimator = entity.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if animator != null and entity.visual_mesh != null:
		animator.damage_flash(entity.visual_mesh)


## The enemy (dead or alive) standing on cell among this encounter's roster,
## or null if none does -- used only to resolve action_resolved's visual
## target, which deliberately does not filter out a kill blow's target.
func _enemy_at_cell(cell: Vector2i) -> EnemyEntity:
	for enemy: EnemyEntity in combat_manager.active_enemies:
		if enemy.grid_position == cell:
			return enemy
	return null


## The living enemy nearest the player (Manhattan distance), or null if none
## are left -- this file's one piece of auto-targeting logic, reused for both
## ATTACK and SPELL below.
func _nearest_living_enemy() -> EnemyEntity:
	var best: EnemyEntity = null
	var best_distance: int = -1
	for enemy: EnemyEntity in combat_manager.active_enemies:
		if enemy.current_hp <= 0:
			continue
		var distance: int = grid_manager.manhattan_distance(player.grid_position, enemy.grid_position)
		if best == null or distance < best_distance:
			best = enemy
			best_distance = distance
	return best


## Resolves SELECTING_TARGET synchronously and identically regardless of
## whether the action was selected via keyboard or an HUD button click — the
## only auto-targeting logic in this file now lives here. MOVE targets the
## adjacent cell in the last-pressed keyboard direction (irrelevant for
## HUD-originated MOVE selections, which don't exist in this PoC's HUD);
## ATTACK/SPELL auto-target the nearest living enemy (real mouse-click
## targeting is explicitly out of scope for this PoC); DEFEND/ITEM target the
## player's own cell. If the computed target is rejected (e.g. ATTACK
## auto-targeting an enemy out of its 1-cell range), cancel_selection()
## bounces back to SELECTING_ACTION instead of leaving the player stuck in
## SELECTING_TARGET with no input handling for that phase.
func _on_turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase) -> void:
	if new_phase != GameTypes.PlayerTurnPhase.SELECTING_TARGET:
		return
	var target: Vector2i
	match combat_manager.pending_action:
		GameTypes.ActionType.MOVE:
			target = player.grid_position + _pending_move_direction
		GameTypes.ActionType.ATTACK, GameTypes.ActionType.SPELL:
			var enemy: EnemyEntity = _nearest_living_enemy()
			target = enemy.grid_position if enemy != null else player.grid_position
		GameTypes.ActionType.DEFEND, GameTypes.ActionType.ITEM:
			target = player.grid_position
	var ok: bool = combat_manager.select_target(target)
	if not ok:
		combat_manager.cancel_selection()


func _unhandled_input(event: InputEvent) -> void:
	match combat_manager.state:
		GameTypes.GameState.EXPLORATION:
			_handle_exploration_input(event)
		GameTypes.GameState.COMBAT_PLAYER_TURN:
			_handle_combat_input(event)
		_:
			pass


## Free, instant exploration movement (no AP, no rhythm bar) per GDD §4.1.
## After a successful move: reveals the destination room's enemies the first
## time the player sets foot in it, collects whatever pickup sits there, and
## -- if the cell belongs to a room with living enemies that hasn't been
## cleared yet -- starts that room's combat encounter.
func _handle_exploration_input(event: InputEvent) -> void:
	var direction: Vector2i = _move_direction_from_event(event)
	if direction == Vector2i.ZERO:
		return
	var target: Vector2i = player.grid_position + direction
	if not grid_manager.is_cell_walkable(target):
		return
	player.move_to(target, grid_manager)

	_discover_room_at(player.grid_position)

	var pickup: String = dungeon_manager.try_collect_pickup(player.grid_position)
	if pickup == "health_potion":
		player.gain_potion(1)
		combat_hud.refresh_player_stats()

	var room: RoomData = dungeon_manager.check_room_trigger(player.grid_position)
	if room != null:
		var enemies: Array[EnemyEntity] = _enemies_by_room.get(room.id, [])
		combat_manager.start_room_combat(room.id, enemies, room.id == GameTypes.ROOM_COUNT - 1, room)


func _handle_combat_input(event: InputEvent) -> void:
	if event.is_action_pressed("end_turn"):
		combat_manager.end_player_turn()
		return
	match combat_manager.turn_phase:
		GameTypes.PlayerTurnPhase.SELECTING_ACTION:
			_handle_selecting_action_input(event)
		GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM:
			_handle_awaiting_beat_confirm_input(event)
		_:
			pass


## Selects the action only. Auto-targeting (for both this keyboard path and
## any HUD button click) happens uniformly in _on_turn_phase_changed() once
## CombatManager transitions to SELECTING_TARGET — see that handler.
func _handle_selecting_action_input(event: InputEvent) -> void:
	var direction: Vector2i = _move_direction_from_event(event)
	if direction != Vector2i.ZERO:
		_pending_move_direction = direction
		combat_manager.select_action(GameTypes.ActionType.MOVE)
		return

	var action: GameTypes.ActionType
	if event.is_action_pressed("action_1"):
		action = GameTypes.ActionType.ATTACK
	elif event.is_action_pressed("action_2"):
		action = GameTypes.ActionType.DEFEND
	elif event.is_action_pressed("action_3"):
		action = GameTypes.ActionType.SPELL
	elif event.is_action_pressed("action_4"):
		action = GameTypes.ActionType.ITEM
	else:
		return

	combat_manager.select_action(action)


func _handle_awaiting_beat_confirm_input(event: InputEvent) -> void:
	if event.is_action_pressed("rhythm_confirm"):
		var rating: GameTypes.HitRating = beat_manager.confirm_beat()
		combat_manager.confirm_rhythm(rating)
	elif event.is_action_pressed("cancel_action"):
		combat_manager.cancel_selection()


func _move_direction_from_event(event: InputEvent) -> Vector2i:
	if event.is_action_pressed("move_up"):
		return Vector2i(0, -1)
	if event.is_action_pressed("move_down"):
		return Vector2i(0, 1)
	if event.is_action_pressed("move_left"):
		return Vector2i(-1, 0)
	if event.is_action_pressed("move_right"):
		return Vector2i(1, 0)
	return Vector2i.ZERO
