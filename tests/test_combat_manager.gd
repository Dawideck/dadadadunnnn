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
	quit(h.finish())
