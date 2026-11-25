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
	cm4.player = PlayerController.new(); cm4.rat = EnemyAI.new()
	cm4.player.current_ap = 4; cm4.player.potion_charges = 1; cm4.player.current_hp = 20
	cm4.state = GameTypes.GameState.COMBAT_PLAYER_TURN
	cm4.turn_phase = GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
	cm4.pending_action = GameTypes.ActionType.ITEM
	cm4.confirm_rhythm(GameTypes.HitRating.MISS)
	h.check(cm4.player.potion_charges == 1, "MISS on ITEM does not consume the potion")
	h.check(cm4.player.current_hp == 20, "MISS on ITEM does not heal")
	h.check(cm4.player.current_ap == 3, "MISS applies flat -1 AP stumble only")

	quit(h.finish())
