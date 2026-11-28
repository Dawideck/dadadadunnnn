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

	mage1.free(); mage2.free(); mage3.free(); mage4.free()
	gm1.free(); gm2.free(); gm3.free(); gm4.free()

	quit(h.finish())
