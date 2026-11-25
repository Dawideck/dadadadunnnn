extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	var gm := GridManager.new()
	gm._ready()

	var rat := EnemyAI.new()
	rat.grid_position = Vector2i(6, 6)

	# is_aggro (Manhattan distance vs GameTypes.AGGRO_RANGE = 5), boundary care:
	# rat stays at the DEFAULT (6,6) throughout; only the player cell varies,
	# chosen to land exactly on and exactly past the aggro-range boundary.
	h.check(rat.is_aggro(Vector2i(1, 1)) == false, "manhattan 10 is out of aggro range")
	h.check(rat.is_aggro(Vector2i(2, 6)) == true, "manhattan 4 is in aggro range")
	h.check(rat.is_aggro(Vector2i(1, 6)) == true, "manhattan exactly 5 (rat at (6,6)) triggers aggro (boundary)")
	h.check(rat.is_aggro(Vector2i(0, 6)) == false, "manhattan exactly 6 (rat at (6,6)) does not trigger aggro")

	# plan_turn: far away, path longer than MOVE_RANGE -> capped movement, no attack.
	var plan: Dictionary = rat.plan_turn(Vector2i(1, 1), gm)
	h.check(plan["path"].size() <= EnemyAI.MOVE_RANGE, "rat never moves more than 2 tiles in one plan")
	h.check(plan["will_attack"] == false, "rat does not attack if still not adjacent after capped move")

	# plan_turn: already adjacent -> no movement, immediate attack.
	rat.grid_position = Vector2i(2, 1)
	var plan2: Dictionary = rat.plan_turn(Vector2i(1, 1), gm)
	h.check(plan2["path"].is_empty(), "no movement needed when already adjacent")
	h.check(plan2["will_attack"] == true, "rat attacks immediately when already adjacent")

	# compute_attack_damage
	h.check(rat.compute_attack_damage(false) == 4, "unguarded damage is full 4")
	h.check(rat.compute_attack_damage(true) == 2, "guarded damage is floored half, 2")

	rat.free()
	gm.free()

	quit(h.finish())
