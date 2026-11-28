class_name CombatManager
extends Node

## Full turn-flow state machine for the player-vs-enemies combat encounter.
## Drives GridManager/PlayerController/EnemyEntity through aggro detection,
## the two-step action+target selection, rhythmic confirmation (via
## resolve_beat_outcome), and the enemy turn queue, emitting signals the UI
## layer (CombatHUD) listens to.

signal state_changed(new_state: GameTypes.GameState)
signal turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase)
signal action_resolved(rating: GameTypes.HitRating, action: GameTypes.ActionType)
signal combat_ended(victory: bool)
## Fires when a non-final room's last enemy falls, after state has already
## returned to EXPLORATION. DungeonManager (a later task) listens for this to
## unlock the room's doors.
signal room_cleared(room_id: int)

var state: GameTypes.GameState = GameTypes.GameState.EXPLORATION
var turn_phase: GameTypes.PlayerTurnPhase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
var pending_action: GameTypes.ActionType = GameTypes.ActionType.MOVE
var pending_target: Vector2i = Vector2i.ZERO

var grid_manager: GridManager
var player: PlayerController
## Every enemy alive or dead in the current encounter. Dead entries (current_hp
## <= 0) are kept rather than removed so _enemy_at/get_enemy_turn_order can
## filter them uniformly instead of every caller having to remember to prune.
var active_enemies: Array[EnemyEntity] = []
## True when the current encounter is the dungeon's final room: clearing it
## ends the whole run (VICTORY) instead of just unlocking doors back to
## EXPLORATION (room_cleared).
var is_final_room: bool = false
## The room id passed to the most recent start_room_combat call, echoed back
## by room_cleared so DungeonManager knows which room's doors to unlock.
var current_room_id: int = -1
## The room geometry enemies plan their turn against (e.g. ZombieMageAI's
## kite/seek bounds). Null outside a room-scoped encounter (e.g. tests that
## never call start_room_combat).
var active_room: RoomData = null

## AP cost per action, used to drive resolve_beat_outcome. Mirrors GDD §3A.
const ACTION_AP_COST: Dictionary = {
	GameTypes.ActionType.MOVE: 1,
	GameTypes.ActionType.ATTACK: 2,
	GameTypes.ActionType.DEFEND: 1,
	GameTypes.ActionType.SPELL: 3,
	GameTypes.ActionType.ITEM: 1,
}


## Begins a room's combat encounter: records the room id/enemy roster/
## final-room flag/room geometry, transitions EXPLORATION -> COMBAT_PLAYER_TURN,
## and occupies the player's and every enemy's starting cell on the grid so
## pathfinding treats them as solid from the very first turn (mirroring what
## check_aggro used to do for the single-rat encounter).
func start_room_combat(room_id: int, enemies: Array[EnemyEntity], final_room: bool, room: RoomData = null) -> void:
	current_room_id = room_id
	active_enemies = enemies
	is_final_room = final_room
	active_room = room
	grid_manager.set_occupied(player.grid_position, true)
	for enemy in active_enemies:
		grid_manager.set_occupied(enemy.grid_position, true)
	player.clear_guard()
	player.reset_turn()
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
	state = GameTypes.GameState.COMBAT_PLAYER_TURN
	turn_phase_changed.emit(turn_phase)
	state_changed.emit(state)


## Finds the living enemy standing on cell, or null if none does. Dead enemies
## (current_hp <= 0) are never matched, so a corpse's old cell can't be
## targeted or treated as "occupied" by combat logic.
func _enemy_at(cell: Vector2i) -> EnemyEntity:
	for enemy in active_enemies:
		if enemy.current_hp > 0 and enemy.grid_position == cell:
			return enemy
	return null


## The order enemies act in this enemy turn: every living melee enemy first,
## then every living ranged enemy, stable within each group (insertion order
## preserved) so turn order never depends on array-sort implementation
## details. Dead enemies are skipped entirely.
func get_enemy_turn_order() -> Array[EnemyEntity]:
	var melee: Array[EnemyEntity] = []
	var ranged: Array[EnemyEntity] = []
	for enemy in active_enemies:
		if enemy.current_hp <= 0:
			continue
		if enemy.is_ranged:
			ranged.append(enemy)
		else:
			melee.append(enemy)
	return melee + ranged


## Checks whether an enemy is within aggro range of the player. When the
## encounter is still in EXPLORATION and the check succeeds, transitions into
## COMBAT_PLAYER_TURN and emits state_changed. Delegates the distance math to
## GridManager so the grid stays the single source of truth for cell math.
func check_aggro(player_cell: Vector2i, rat_cell: Vector2i) -> bool:
	var in_range: bool = grid_manager.manhattan_distance(player_cell, rat_cell) <= GameTypes.AGGRO_RANGE
	if in_range and state == GameTypes.GameState.EXPLORATION:
		state = GameTypes.GameState.COMBAT_PLAYER_TURN
		state_changed.emit(state)
		if player != null:
			grid_manager.set_occupied(player.grid_position, true)
			for enemy in active_enemies:
				grid_manager.set_occupied(enemy.grid_position, true)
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
## whether the target was accepted. ATTACK/SPELL require a living enemy
## standing on target_cell (via _enemy_at) rather than a specific enemy
## reference, so either action works against any enemy in the queue.
func select_target(target_cell: Vector2i) -> bool:
	var valid: bool = false
	match pending_action:
		GameTypes.ActionType.MOVE:
			valid = grid_manager.manhattan_distance(player.grid_position, target_cell) == 1 and grid_manager.is_cell_walkable(target_cell)
		GameTypes.ActionType.ATTACK:
			valid = _enemy_at(target_cell) != null and grid_manager.manhattan_distance(player.grid_position, target_cell) == 1
		GameTypes.ActionType.SPELL:
			valid = _enemy_at(target_cell) != null and grid_manager.manhattan_distance(player.grid_position, target_cell) <= 3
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
## way, then routes to the next phase: if the encounter just ended (VICTORY/
## DEFEAT) or the room was just cleared (EXPLORATION), stop here; otherwise
## back to SELECTING_ACTION if the player still has AP and at least one enemy
## is still alive, otherwise to the enemy's turn.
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
				var attack_target: EnemyEntity = _enemy_at(pending_target)
				if attack_target != null:
					attack_target.take_damage(6)
					if attack_target.current_hp <= 0:
						grid_manager.set_occupied(attack_target.grid_position, false)
					check_victory_defeat()
			GameTypes.ActionType.DEFEND:
				player.guarded = true
			GameTypes.ActionType.SPELL:
				var spell_target: EnemyEntity = _enemy_at(pending_target)
				if spell_target != null:
					spell_target.take_damage(10)
					if spell_target.current_hp <= 0:
						grid_manager.set_occupied(spell_target.grid_position, false)
					check_victory_defeat()
			GameTypes.ActionType.ITEM:
				player.heal(12)
				player.potion_charges -= 1

	action_resolved.emit(hit_rating, pending_action)

	if state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.DEFEAT or state == GameTypes.GameState.EXPLORATION:
		return

	if player.current_ap > 0 and not get_enemy_turn_order().is_empty():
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


## Runs a single enemy's turn: plans movement + attack via EnemyEntity.plan_turn
## (passing active_room so room-scoped AI like the mage's kite/seek stays
## bounded), applies the movement steps and (if in range) the attack to the
## player, then checks for victory/defeat. Applies nothing beyond that — guard/
## AP/turn-phase bookkeeping is finish_enemy_turn's job, run once per enemy
## TURN QUEUE rather than once per enemy.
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


## Hands control back to the player once the enemy queue has finished:
## clears the player's guard and resets their turn resources, then returns to
## SELECTING_ACTION/COMBAT_PLAYER_TURN. No-op if the encounter already ended
## (DEFEAT/VICTORY) or the room was just cleared (EXPLORATION) — there is no
## player turn to hand back to in any of those states.
func finish_enemy_turn() -> void:
	if state == GameTypes.GameState.DEFEAT or state == GameTypes.GameState.VICTORY or state == GameTypes.GameState.EXPLORATION:
		return
	player.clear_guard()
	player.reset_turn()
	turn_phase = GameTypes.PlayerTurnPhase.SELECTING_ACTION
	state = GameTypes.GameState.COMBAT_PLAYER_TURN
	turn_phase_changed.emit(turn_phase)
	state_changed.emit(state)


## Synchronous convenience wrapper driving the whole enemy turn: runs every
## living enemy in get_enemy_turn_order() one at a time, stopping the queue
## IMMEDIATELY the moment any enemy's attack causes DEFEAT (remaining enemies
## never get a turn — there is no player left to act against), then hands
## control back to the player via finish_enemy_turn().
func run_enemy_turn() -> void:
	for enemy in get_enemy_turn_order():
		run_single_enemy_turn(enemy)
		if state == GameTypes.GameState.DEFEAT:
			return
	finish_enemy_turn()


## Checks the player's HP and every active enemy's HP, ending or progressing
## the encounter accordingly. Safe to call redundantly — once state is
## VICTORY/DEFEAT it is left alone rather than re-emitted. Precedence: the
## player dying always ends the encounter in DEFEAT, even if the killing enemy
## also happened to be the last one standing. Otherwise, once every active
## enemy has fallen, a non-final room returns to EXPLORATION and emits
## room_cleared (DungeonManager unlocks its doors); the final room instead
## ends the whole run with VICTORY.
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
		grid_manager.set_occupied(player.grid_position, false)
		state = GameTypes.GameState.VICTORY
		state_changed.emit(state)
		combat_ended.emit(true)
	else:
		grid_manager.set_occupied(player.grid_position, false)
		state = GameTypes.GameState.EXPLORATION
		state_changed.emit(state)
		room_cleared.emit(current_room_id)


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
