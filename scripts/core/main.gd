extends Node3D

## Composition root for scenes/main.tscn. Instances the player/rat and the
## BeatManager/CombatManager, wires the UI layer, and routes keyboard input to
## either direct exploration movement (free, 0 AP) or CombatManager's two-step
## action+target+rhythm flow, depending on CombatManager.state/turn_phase.
## This is the one node allowed to drive run_enemy_turn()/beat_manager.start()/
## stop() from outside CombatManager/BeatManager themselves.

var grid_manager: GridManager
var player: PlayerController
var rat: EnemyAI
var beat_manager: BeatManager
var combat_manager: CombatManager

var _combat_started: bool = false
var _pending_move_direction: Vector2i = Vector2i.ZERO


func _ready() -> void:
	grid_manager = $GridManager

	var player_scene: PackedScene = preload("res://scenes/entities/player.tscn")
	var rat_scene: PackedScene = preload("res://scenes/entities/rat.tscn")
	player = player_scene.instantiate()
	rat = rat_scene.instantiate()
	add_child(player)
	add_child(rat)
	player.position = grid_manager.grid_to_world(player.grid_position)
	rat.position = grid_manager.grid_to_world(rat.grid_position)

	beat_manager = BeatManager.new()
	add_child(beat_manager)

	combat_manager = CombatManager.new()
	combat_manager.grid_manager = grid_manager
	combat_manager.player = player
	combat_manager.rat = rat
	add_child(combat_manager)

	var canvas_layer: CanvasLayer = CanvasLayer.new()
	add_child(canvas_layer)

	var combat_hud_scene: PackedScene = preload("res://scenes/ui/combat_hud.tscn")
	var rhythm_bar_scene: PackedScene = preload("res://scenes/ui/rhythm_bar_ui.tscn")
	var combat_hud: CombatHUD = combat_hud_scene.instantiate()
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
	beat_manager.beat_hit.connect(_on_beat_hit)
	beat_manager.hit_evaluated.connect(_on_hit_evaluated)


## Starts the metronome exactly once, the first time combat begins, and drives
## the enemy turn whenever CombatManager hands control to it — CombatManager
## deliberately never calls run_enemy_turn() itself.
func _on_state_changed(new_state: GameTypes.GameState) -> void:
	if new_state == GameTypes.GameState.COMBAT_PLAYER_TURN and not _combat_started:
		_combat_started = true
		beat_manager.start()
	elif new_state == GameTypes.GameState.COMBAT_ENEMY_TURN:
		var hp_before: int = player.current_hp
		combat_manager.run_enemy_turn()
		if player.current_hp < hp_before:
			_flash_damage(player)


func _on_combat_ended(_victory: bool) -> void:
	beat_manager.stop()


## Pulses both entities in time with the metronome per CLAUDE.md §4's
## on_beat requirement (otherwise ProceduralAnimator.pulse_on_beat is never
## called from the real game loop).
func _on_beat_hit(_beat_index: int) -> void:
	var player_animator: ProceduralAnimator = player.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	var rat_animator: ProceduralAnimator = rat.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if player_animator != null:
		player_animator.pulse_on_beat(player)
	if rat_animator != null:
		rat_animator.pulse_on_beat(rat)


## Lunges the player toward the rat and flashes the rat's mesh red whenever a
## non-MISS ATTACK/SPELL actually lands — a MISS is always cancelled by
## CombatManager, so nothing should lunge or flash for it.
func _on_action_resolved(rating: GameTypes.HitRating, action: GameTypes.ActionType) -> void:
	if rating == GameTypes.HitRating.MISS:
		return
	if action != GameTypes.ActionType.ATTACK and action != GameTypes.ActionType.SPELL:
		return
	var player_animator: ProceduralAnimator = player.get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if player_animator != null:
		var direction: Vector3 = grid_manager.grid_to_world(rat.grid_position) - player.position
		if direction.length_squared() > 0.0:
			player_animator.lunge(player, direction.normalized())
	_flash_damage(rat)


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


## Resolves SELECTING_TARGET synchronously and identically regardless of
## whether the action was selected via keyboard or an HUD button click — the
## only auto-targeting logic in this file now lives here. MOVE targets the
## adjacent cell in the last-pressed keyboard direction (irrelevant for
## HUD-originated MOVE selections, which don't exist in this PoC's HUD);
## ATTACK/SPELL target the rat; DEFEND/ITEM target the player's own cell.
## If the computed target is rejected (e.g. ATTACK auto-targeting the rat
## while out of its 1-cell range), cancel_selection() bounces back to
## SELECTING_ACTION instead of leaving the player stuck in SELECTING_TARGET
## with no input handling for that phase.
func _on_turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase) -> void:
	if new_phase != GameTypes.PlayerTurnPhase.SELECTING_TARGET:
		return
	var target: Vector2i
	match combat_manager.pending_action:
		GameTypes.ActionType.MOVE:
			target = player.grid_position + _pending_move_direction
		GameTypes.ActionType.ATTACK, GameTypes.ActionType.SPELL:
			target = rat.grid_position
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
func _handle_exploration_input(event: InputEvent) -> void:
	var direction: Vector2i = _move_direction_from_event(event)
	if direction == Vector2i.ZERO:
		return
	var target: Vector2i = player.grid_position + direction
	if grid_manager.is_cell_walkable(target):
		player.move_to(target, grid_manager)
		combat_manager.check_aggro(player.grid_position, rat.grid_position)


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
