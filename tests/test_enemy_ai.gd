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

	h.check(rat is EnemyEntity, "EnemyAI is-a EnemyEntity")
	h.check(not rat.is_ranged, "the rat is a melee enemy")
	var plan3: Dictionary = rat.plan_turn(Vector2i(1, 1), gm)
	h.check(plan3["damage"] == EnemyAI.ATTACK_DAMAGE, "plan_turn's dict reports the rat's base attack damage")
	rat.current_hp = 10
	rat.take_damage(4)
	h.check(rat.current_hp == 6, "EnemyEntity.take_damage reduces current_hp")
	rat.take_damage(999)
	h.check(rat.current_hp == 0, "take_damage clamps at 0")

	# Bare .new() with no _ready() and no scene tree: stats must already be 18/18.
	var bare := EnemyAI.new()
	h.check(bare.current_hp == 18 and bare.max_hp == 18, "EnemyAI.new() without _ready has 18/18 HP")
	bare.free()

	rat.free()
	gm.free()

	quit(h.finish())
