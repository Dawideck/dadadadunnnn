class_name CombatManager
extends Node

## Full turn-flow state machine for the player-vs-rat combat encounter. Drives
## GridManager/PlayerController/EnemyAI through aggro detection, the two-step
## action+target selection, rhythmic confirmation (via resolve_beat_outcome),
## and the enemy turn, emitting signals the UI layer (CombatHUD) listens to.

signal state_changed(new_state: GameTypes.GameState)
signal turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase)
signal action_resolved(rating: GameTypes.HitRating, action: GameTypes.ActionType)
signal combat_ended(victory: bool)

var state: GameTypes.GameState = GameTypes.GameState.EXPLORATION
var turn_phase: GameTypes.PlayerTurnPhase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
var pending_action: GameTypes.ActionType = GameTypes.ActionType.MOVE
var pending_target: Vector2i = Vector2i.ZERO

var grid_manager: GridManager
var player: PlayerController
var rat: EnemyAI

## AP cost per action, used to drive resolve_beat_outcome. Mirrors GDD §3A.
const ACTION_AP_COST: Dictionary = {
	GameTypes.ActionType.MOVE: 1,
	GameTypes.ActionType.ATTACK: 2,
	GameTypes.ActionType.DEFEND: 1,
	GameTypes.ActionType.SPELL: 3,
	GameTypes.ActionType.ITEM: 1,
}


## Checks whether the rat is within aggro range of the player. When the
## encounter is still in EXPLORATION and the check succeeds, transitions into
## COMBAT_PLAYER_TURN and emits state_changed. Delegates the distance math to
## GridManager so the grid stays the single source of truth for cell math.
func check_aggro(player_cell: Vector2i, rat_cell: Vector2i) -> bool:
	var in_range: bool = grid_manager.manhattan_distance(player_cell, rat_cell) <= GameTypes.AGGRO_RANGE
	if in_range and state == GameTypes.GameState.EXPLORATION:
		state = GameTypes.GameState.COMBAT_PLAYER_TURN
		state_changed.emit(state)
		if player != null and rat != null:
			grid_manager.set_occupied(player.grid_position, true)
			grid_manager.set_occupied(rat.grid_position, true)
	return in_range


## Step 1 of the player's two-step action flow: picks the action type and
## advances SELECTING_ACTION -> SELECTING_TARGET. Rejects ITEM when the player
## has no potion charges left, and rejects any action the player cannot afford
## (current_ap below its ACTION_AP_COST), leaving pending_action/turn_phase
## untouched and emitting nothing. Returns whether the selection was accepted.
func select_action(action: GameTypes.ActionType) -> bool:
	if action == GameTypes.ActionType.ITEM and player.potion_charges <= 0:
		return false
	if player.current_ap < ACTION_AP_COST.get(action, 0):
		return false
	pending_action = action
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_TARGET
	turn_phase_changed.emit(turn_phase)
	return true


## Step 2: validates the target cell against the pending action's range/
## legality rules, and if valid, advances SELECTING_TARGET ->
## AWAITING_BEAT_CONFIRM, where the rhythm bar takes over. If invalid, stays in
## SELECTING_TARGET without touching pending_target and emits nothing. Returns
## whether the target was accepted.
func select_target(target_cell: Vector2i) -> bool:
	var valid: bool = false
	match pending_action:
		GameTypes.ActionType.MOVE:
			valid = grid_manager.manhattan_distance(player.grid_position, target_cell) == 1 and grid_manager.is_cell_walkable(target_cell)
		GameTypes.ActionType.ATTACK:
			valid = target_cell == rat.grid_position and grid_manager.manhattan_distance(player.grid_position, rat.grid_position) == 1
		GameTypes.ActionType.SPELL:
			valid = target_cell == rat.grid_position and grid_manager.manhattan_distance(player.grid_position, rat.grid_position) <= 3
		GameTypes.ActionType.DEFEND, GameTypes.ActionType.ITEM:
			valid = target_cell == player.grid_position

	if not valid:
		return false

	pending_target = target_cell
	turn_phase = GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
	turn_phase_changed.emit(turn_phase)
	return true


## Backs out of target selection or beat confirmation, returning to
## SELECTING_ACTION without spending AP or resolving anything.
func cancel_selection() -> void:
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
	turn_phase_changed.emit(turn_phase)


## Resolves the pending action against the player's rhythm input. Always runs
## resolve_beat_outcome exactly once (applying its ap_delta to the player
## regardless of hit rating), then — only when the beat was not a MISS —
## applies the action's game effect per GDD §3A. Emits action_resolved either
## way, then routes to the next phase: back to SELECTING_ACTION if the player
## still has AP and the rat is alive, otherwise to the enemy's turn.
func confirm_rhythm(hit_rating: GameTypes.HitRating) -> void:
	var ap_cost: int = ACTION_AP_COST.get(pending_action, 0)
	var outcome: Dictionary = resolve_beat_outcome(ap_cost, hit_rating, player.refunds_used)

	var ap_delta: int = outcome["ap_delta"]
	player.refunds_used = outcome["refunds_used"]
	if ap_delta < 0:
		player.spend_ap(-ap_delta)
	elif ap_delta > 0:
		player.gain_ap(ap_delta)

	var cancelled: bool = outcome["cancelled"]
	if not cancelled:
		match pending_action:
			GameTypes.ActionType.MOVE:
				var old_cell: Vector2i = player.grid_position
				player.move_to(pending_target, grid_manager)
				grid_manager.set_occupied(old_cell, false)
				grid_manager.set_occupied(player.grid_position, true)
			GameTypes.ActionType.ATTACK:
				rat.current_hp = max(0, rat.current_hp - 6)
				check_victory_defeat()
			GameTypes.ActionType.DEFEND:
				player.guarded = true
			GameTypes.ActionType.SPELL:
				rat.current_hp = max(0, rat.current_hp - 10)
				check_victory_defeat()
			GameTypes.ActionType.ITEM:
				player.heal(12)
				player.potion_charges -= 1

	action_resolved.emit(hit_rating, pending_action)

	if state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.DEFEAT:
		return

	if player.current_ap > 0 and rat.current_hp > 0:
		turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
		turn_phase_changed.emit(turn_phase)
	else:
		state = GameTypes.GameState.COMBAT_ENEMY_TURN
		state_changed.emit(state)


## Voluntarily ends the player's turn regardless of remaining AP (e.g. the
## "[E] Koniec tury" button). No-op unless currently in COMBAT_PLAYER_TURN.
## Mirrors confirm_rhythm's else-branch: hands off to COMBAT_ENEMY_TURN without
## itself calling run_enemy_turn() — that stays the caller's job.
func end_player_turn() -> void:
	if state != GameTypes.GameState.COMBAT_PLAYER_TURN:
		return
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
	state = GameTypes.GameState.COMBAT_ENEMY_TURN
	turn_phase_changed.emit(turn_phase)
	state_changed.emit(state)


## Runs the rat's full turn: plans movement + attack via EnemyAI.plan_turn,
## applies the movement steps and (if in range) the attack to the player —
## BEFORE touching guard/AP state, so GUARDED is still in effect when
## take_damage is applied — then clears the player's guard and resets their
## turn resources, and finally hands control back to the player. Always
## passes false to compute_attack_damage: GUARDED's 50% reduction is applied
## exactly once, inside take_damage itself.
func run_enemy_turn() -> void:
	var plan: Dictionary = rat.plan_turn(player.grid_position, grid_manager)
	var path: Array[Vector2i] = plan["path"]
	var old_rat_cell: Vector2i = rat.grid_position
	for step in path:
		rat.move_to(step, grid_manager)
	if not path.is_empty():
		grid_manager.set_occupied(old_rat_cell, false)
		grid_manager.set_occupied(rat.grid_position, true)
	if plan["will_attack"]:
		player.take_damage(rat.compute_attack_damage(false))

	check_victory_defeat()
	if state == GameTypes.GameState.DEFEAT:
		return

	player.clear_guard()
	player.reset_turn()
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
	state = GameTypes.GameState.COMBAT_PLAYER_TURN
	turn_phase_changed.emit(turn_phase)
	state_changed.emit(state)


## Checks both combatants' HP and ends the encounter if either has fallen,
## emitting combat_ended(victory). Safe to call redundantly — once state is
## VICTORY/DEFEAT it is left alone rather than re-emitted.
func check_victory_defeat() -> void:
	if state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.DEFEAT:
		return
	if rat.current_hp <= 0:
		state = GameTypes.GameState.VICTORY
		state_changed.emit(state)
		combat_ended.emit(true)
	elif player.current_hp <= 0:
		state = GameTypes.GameState.DEFEAT
		state_changed.emit(state)
		combat_ended.emit(false)


## Pure rhythm-outcome resolution. Returns the AP change, updated refund count,
## and whether the action was cancelled. Keys: "ap_delta", "refunds_used", "cancelled".
func resolve_beat_outcome(action_ap_cost: int, hit_rating: GameTypes.HitRating, refunds_used: int) -> Dictionary:
	var ap_delta: int = 0
	var new_refunds_used: int = refunds_used
	var cancelled: bool = false

	match hit_rating:
		GameTypes.HitRating.PERFECT:
			if refunds_used < 2:
				ap_delta = -action_ap_cost + 1
				new_refunds_used = refunds_used + 1
			else:
				ap_delta = -action_ap_cost
		GameTypes.HitRating.GOOD:
			ap_delta = -action_ap_cost
		GameTypes.HitRating.MISS:
			cancelled = true
			ap_delta = -1

	return {"ap_delta": ap_delta, "refunds_used": new_refunds_used, "cancelled": cancelled}
