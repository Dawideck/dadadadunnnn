extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	var cm := CombatManager.new()
	var r1: Dictionary = cm.resolve_beat_outcome(2, GameTypes.HitRating.PERFECT, 0)
	h.check(r1["ap_delta"] == -1 and r1["refunds_used"] == 1 and not r1["cancelled"], "PERFECT attack: base 2 AP, refund +1, net -1, refunds_used -> 1")
	var r2: Dictionary = cm.resolve_beat_outcome(1, GameTypes.HitRating.PERFECT, 2)
	h.check(r2["ap_delta"] == -1 and r2["refunds_used"] == 2 and not r2["cancelled"], "3rd PERFECT in turn: refund cap hit, no bonus, refunds_used stays 2")
	var r3: Dictionary = cm.resolve_beat_outcome(3, GameTypes.HitRating.GOOD, 0)
	h.check(r3["ap_delta"] == -3 and r3["refunds_used"] == 0 and not r3["cancelled"], "GOOD spell: full 3 AP cost, no refund")
	var r4: Dictionary = cm.resolve_beat_outcome(1, GameTypes.HitRating.MISS, 1)
	h.check(r4["ap_delta"] == -1 and r4["refunds_used"] == 1 and r4["cancelled"], "MISS item: cancelled, flat -1 AP stumble, refunds_used untouched")
	cm.free()

	var gm := GridManager.new(); gm._ready()
	var cm_a := CombatManager.new()
	cm_a.grid_manager = gm
	h.check(cm_a.check_aggro(Vector2i(1, 1), Vector2i(3, 1)) == true, "manhattan 2 is in range, aggro fires")
	h.check(cm_a.state == GameTypes.GameState.COMBAT_PLAYER_TURN, "aggro moves state to COMBAT_PLAYER_TURN")

	var cm2 := CombatManager.new(); cm2.grid_manager = gm
	h.check(cm2.check_aggro(Vector2i(1, 6), Vector2i(6, 6)) == true, "manhattan exactly 5 triggers (boundary)")
	var cm3 := CombatManager.new(); cm3.grid_manager = gm
	h.check(cm3.check_aggro(Vector2i(0, 6), Vector2i(6, 6)) == false, "manhattan exactly 6 does not trigger")

	var cm4 := CombatManager.new(); cm4.grid_manager = gm
	cm4.player = PlayerController.new(); cm4.active_enemies = [EnemyAI.new()]
	cm4.player.current_ap = 4; cm4.player.potion_charges = 1; cm4.player.current_hp = 20
	cm4.state = GameTypes.GameState.COMBAT_PLAYER_TURN
	cm4.turn_phase = GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
	cm4.pending_action = GameTypes.ActionType.ITEM
	cm4.confirm_rhythm(GameTypes.HitRating.MISS)
	h.check(cm4.player.potion_charges == 1, "MISS on ITEM does not consume the potion")
	h.check(cm4.player.current_hp == 20, "MISS on ITEM does not heal")
	h.check(cm4.player.current_ap == 3, "MISS applies flat -1 AP stumble only")

	# --- Fix-round regression checks (task 11 review findings) ---

	# Fix 1: turn_phase resets to SELECTING_ACTION after run_enemy_turn, not
	# stuck at AWAITING_BEAT_CONFIRM from the previous player turn.
	var gm5 := GridManager.new(); gm5._ready()
	var cm5 := CombatManager.new()
	cm5.grid_manager = gm5
	cm5.player = PlayerController.new()
	var rat5 := EnemyAI.new()
	rat5.grid_position = Vector2i(5, 5)
	cm5.active_enemies = [rat5]
	cm5.player.grid_position = Vector2i(0, 0)
	cm5.turn_phase = GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
	cm5.state = GameTypes.GameState.COMBAT_ENEMY_TURN
	cm5.run_enemy_turn()
	h.check(cm5.turn_phase == GameTypes.PlayerTurnPhase.SELECTING_ACTION, "run_enemy_turn resets turn_phase to SELECTING_ACTION")

	# Fix 2: guarded damage from the rat's attack is exactly 2 (20 -> 18), not 1
	# (compute_attack_damage must be called with false; take_damage alone halves).
	var gm6 := GridManager.new(); gm6._ready()
	var cm6 := CombatManager.new()
	cm6.grid_manager = gm6
	cm6.player = PlayerController.new()
	cm6.active_enemies = [EnemyAI.new()]
	cm6.active_enemies[0].grid_position = Vector2i(1, 0)
	cm6.player.grid_position = Vector2i(0, 0)
	cm6.player.current_hp = 20
	cm6.start_room_combat(0, cm6.active_enemies, false)
	# guarded is set AFTER start_room_combat: per this branch's C1/I1 fix,
	# start_room_combat now resets guarded (matching finish_enemy_turn's
	# pattern) since a fresh room's combat must never inherit a leftover
	# GUARDED status from whatever the player was doing beforehand -- so the
	# guard this test wants to exercise has to be applied once the room has
	# already started, as it would be by a real DEFEND action mid-encounter.
	cm6.player.guarded = true
	cm6.run_enemy_turn()
	h.check(cm6.player.current_hp == 18, "guarded rat attack deals exactly 2 damage (20 -> 18), not double-halved to 1")

	# Fix 3: select_target rejects an invalid MOVE target (obstacle cell) and
	# leaves turn_phase unchanged.
	var gm7 := GridManager.new(); gm7._ready()
	var cm7 := CombatManager.new()
	cm7.grid_manager = gm7
	cm7.player = PlayerController.new()
	cm7.active_enemies = [EnemyAI.new()]
	cm7.player.grid_position = Vector2i(2, 3)
	cm7.active_enemies[0].grid_position = Vector2i(6, 6)
	cm7.pending_action = GameTypes.ActionType.MOVE
	cm7.turn_phase = GameTypes.PlayerTurnPhase.SELECTING_TARGET
	var rejected: bool = cm7.select_target(Vector2i(3, 3))
	h.check(rejected == false, "select_target rejects an obstacle cell for MOVE")
	h.check(cm7.turn_phase == GameTypes.PlayerTurnPhase.SELECTING_TARGET, "turn_phase stays SELECTING_TARGET after a rejected target")

	# Fix 3: select_target accepts a valid adjacent, walkable MOVE target.
	var accepted: bool = cm7.select_target(Vector2i(2, 4))
	h.check(accepted == true, "select_target accepts an adjacent, walkable MOVE target")
	h.check(cm7.turn_phase == GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM, "turn_phase advances to AWAITING_BEAT_CONFIRM after a valid target")

	# Fix 3: select_action(ITEM) is rejected when potion_charges == 0.
	var cm8 := CombatManager.new()
	cm8.grid_manager = gm
	cm8.player = PlayerController.new()
	cm8.active_enemies = [EnemyAI.new()]
	cm8.player.potion_charges = 0
	var item_result: bool = cm8.select_action(GameTypes.ActionType.ITEM)
	h.check(item_result == false, "select_action(ITEM) returns false when potion_charges == 0")

	# Fix 4: end_player_turn transitions COMBAT_PLAYER_TURN -> COMBAT_ENEMY_TURN
	# and resets turn_phase; calling it again in COMBAT_ENEMY_TURN is a no-op.
	var cm9 := CombatManager.new()
	cm9.grid_manager = gm
	cm9.player = PlayerController.new()
	cm9.active_enemies = [EnemyAI.new()]
	cm9.state = GameTypes.GameState.COMBAT_PLAYER_TURN
	cm9.turn_phase = GameTypes.PlayerTurnPhase.SELECTING_TARGET
	cm9.end_player_turn()
	h.check(cm9.state == GameTypes.GameState.COMBAT_ENEMY_TURN, "end_player_turn transitions COMBAT_PLAYER_TURN -> COMBAT_ENEMY_TURN")
	h.check(cm9.turn_phase == GameTypes.PlayerTurnPhase.SELECTING_ACTION, "end_player_turn resets turn_phase to SELECTING_ACTION")
	cm9.end_player_turn()
	h.check(cm9.state == GameTypes.GameState.COMBAT_ENEMY_TURN, "end_player_turn is a no-op when not in COMBAT_PLAYER_TURN")

	# --- Final whole-branch review fix-wave regression checks ---

	# Fix 1: the rat's own occupied cell (set by check_aggro) must never block
	# it from pathing away from itself. Player and rat start 3 apart (within
	# aggro range, farther than the rat's attack range), so after check_aggro
	# occupies both cells, run_enemy_turn() must still move the rat toward the
	# player instead of planning an always-empty path.
	var gm10 := GridManager.new(); gm10._ready()
	var cm10 := CombatManager.new()
	cm10.grid_manager = gm10
	cm10.player = PlayerController.new()
	var rat10 := EnemyAI.new()
	cm10.player.grid_position = Vector2i(0, 0)
	rat10.grid_position = Vector2i(3, 0)
	cm10.active_enemies = [rat10]
	var rat_cell_before: Vector2i = rat10.grid_position
	h.check(cm10.check_aggro(cm10.player.grid_position, rat10.grid_position) == true, "check_aggro triggers at distance 3 (<= AGGRO_RANGE 5)")
	h.check(cm10.state == GameTypes.GameState.COMBAT_PLAYER_TURN, "check_aggro moved state to COMBAT_PLAYER_TURN")
	cm10.run_enemy_turn()
	h.check(rat10.grid_position != rat_cell_before, "rat actually moves toward the player after aggro occupies its own cell (find_path-from-occupied-cell fix)")

	# Fix 3: select_action must reject an action the player can't afford
	# (current_ap below ACTION_AP_COST), leaving pending_action/turn_phase
	# untouched, instead of only ever checking ITEM's potion charges.
	var cm11 := CombatManager.new()
	cm11.grid_manager = gm
	cm11.player = PlayerController.new()
	cm11.active_enemies = [EnemyAI.new()]
	cm11.player.current_ap = 1
	var pending_action_before: GameTypes.ActionType = cm11.pending_action
	var turn_phase_before: GameTypes.PlayerTurnPhase = cm11.turn_phase
	var afford_result: bool = cm11.select_action(GameTypes.ActionType.SPELL)
	h.check(afford_result == false, "select_action(SPELL) returns false when current_ap (1) < its AP cost (3)")
	h.check(cm11.pending_action == pending_action_before, "rejected select_action leaves pending_action untouched")
	h.check(cm11.turn_phase == turn_phase_before, "rejected select_action leaves turn_phase untouched")

	# --- Task 5: CombatManager multi-enemy queue ---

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
	# Boxed in a single-element Array: GDScript lambdas capture outer locals by
	# value, so a plain `var room_cleared_room_id: int` reassigned inside the
	# connected lambda would never propagate back to this scope. The Array
	# itself is captured by value, but it's a reference type, so mutating its
	# element is visible here too.
	var room_cleared_room_id: Array = [-99]
	cm_room.room_cleared.connect(func(room_id: int) -> void: room_cleared_room_id[0] = room_id)
	weak_rat.current_hp = 0
	cm_room.check_victory_defeat()
	h.check(cm_room.state == GameTypes.GameState.EXPLORATION, "clearing a non-final room returns to EXPLORATION, not VICTORY")
	h.check(room_cleared_room_id[0] == 1, "room_cleared fires with the cleared room's id")

	# Final room victory fires combat_ended(true) and VICTORY
	var gm_final := GridManager.new(); gm_final._ready()
	var cm_final := CombatManager.new()
	cm_final.grid_manager = gm_final
	cm_final.player = PlayerController.new()
	var last_rat := EnemyAI.new()
	last_rat.grid_position = Vector2i(5, 5)
	cm_final.start_room_combat(3, [last_rat], true)
	# Boxed for the same reason as room_cleared_room_id above.
	var victory_fired: Array = [false]
	cm_final.combat_ended.connect(func(victory: bool) -> void: victory_fired[0] = victory)
	last_rat.current_hp = 0
	cm_final.check_victory_defeat()
	h.check(cm_final.state == GameTypes.GameState.VICTORY and victory_fired[0], "clearing the final room fires VICTORY + combat_ended(true)")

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

	# Whole-branch-review regression test (C1/I1/I2): a room-clearing kill
	# resolved through confirm_rhythm (the real gameplay path, not a direct
	# current_hp assignment) must leave turn_phase/AP/guard reset and both the
	# dead enemy's and the player's cells freed by the time the NEXT room's
	# combat starts -- not stuck at AWAITING_BEAT_CONFIRM with stale AP/target.
	var gm_transition := GridManager.new(); gm_transition._ready()
	var cm_transition := CombatManager.new()
	cm_transition.grid_manager = gm_transition
	cm_transition.player = PlayerController.new()
	cm_transition.player.grid_position = Vector2i(0, 0)
	var dying_rat := EnemyAI.new()
	dying_rat.grid_position = Vector2i(1, 0)
	dying_rat.current_hp = 1 # dies to any ATTACK (6 dmg)
	cm_transition.start_room_combat(0, [dying_rat], false)
	cm_transition.select_action(GameTypes.ActionType.ATTACK)
	cm_transition.select_target(dying_rat.grid_position)
	cm_transition.confirm_rhythm(GameTypes.HitRating.GOOD) # kills the rat, clears the room
	h.check(cm_transition.state == GameTypes.GameState.EXPLORATION, "room-clearing kill via confirm_rhythm returns to EXPLORATION")
	h.check(gm_transition.is_cell_walkable(dying_rat.grid_position), "the dead rat's cell is freed the instant it dies")
	h.check(gm_transition.is_cell_walkable(cm_transition.player.grid_position), "the player's own cell is freed once the room returns to EXPLORATION")

	var second_rat := EnemyAI.new()
	second_rat.grid_position = Vector2i(5, 5)
	cm_transition.start_room_combat(1, [second_rat], false)
	h.check(cm_transition.turn_phase == GameTypes.PlayerTurnPhase.SELECTING_ACTION, "entering the next room's combat resets turn_phase to SELECTING_ACTION, not stuck at AWAITING_BEAT_CONFIRM")
	h.check(cm_transition.player.current_ap == cm_transition.player.max_ap, "entering the next room's combat refills AP")
	h.check(not cm_transition.player.guarded, "entering the next room's combat clears any leftover GUARDED status")

	# Defense-in-depth: confirm_rhythm with a stale/nonexistent target must not crash.
	cm_transition.pending_action = GameTypes.ActionType.ATTACK
	cm_transition.pending_target = Vector2i(99, 99) # no enemy there
	cm_transition.confirm_rhythm(GameTypes.HitRating.GOOD) # must not crash
	h.check(true, "confirm_rhythm with a stale/no-enemy target does not crash (null-guard)")

	quit(h.finish())
