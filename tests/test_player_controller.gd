extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	# ProceduralAnimator._arc_height (Task 7) -------------------------------
	var anim := ProceduralAnimator.new()
	h.check(is_equal_approx(anim._arc_height(0.0, 1.0), 0.0), "arc height is 0 at t=0")
	h.check(is_equal_approx(anim._arc_height(1.0, 1.0), 0.0), "arc height is 0 at t=1")
	h.check(is_equal_approx(anim._arc_height(0.5, 1.0), 1.0), "arc height is peak at t=0.5")
	anim.free()

	# PlayerController (Task 8) ----------------------------------------------
	var pc := PlayerController.new()
	pc.guarded = true
	pc.current_hp = 30
	pc.take_damage(5) # odd value exercises floor()
	h.check(pc.current_hp == 28, "GUARDED halves odd damage rounded down: 5 -> 2 taken")
	h.check(pc.guarded, "GUARDED is still active immediately after absorbing one hit")
	pc.take_damage(4) # simulate a second hit later in the same enemy turn, still guarded
	h.check(pc.current_hp == 26, "GUARDED still applies to a second hit in the same enemy turn")
	pc.clear_guard()
	h.check(not pc.guarded, "clear_guard only runs at the explicit start-of-player-turn call site")
	var pc2 := PlayerController.new()
	pc2.current_hp = 25
	pc2.heal(12)
	h.check(pc2.current_hp == 30, "heal clamps to max_hp")
	pc.free()
	pc2.free()

	# GridEntity.move_to fallback path (no ProceduralAnimator sibling) ------
	# Re-confirmed after wiring jump_arc delegation into move_to(), to prove
	# the no-animator fallback still behaves exactly as before.
	var ge := GridEntity.new()
	var gm2 := GridManager.new()
	gm2._ready()
	ge.move_to(Vector2i(5, 6), gm2)
	h.check(ge.grid_position == Vector2i(5, 6), "GridEntity.move_to fallback path updates grid_position immediately, no ProceduralAnimator sibling present")
	ge.free()
	gm2.free()

	# GridEntity.move_to facing snap (feat/direction_of_movement) -----------
	# move_to uses Basis.looking_at(direction, UP, true) -- use_model_front
	# is a 180-degree correction for the current warrior/rat assets, which
	# face +Z rather than GDD §6's nominal -Z -- so basis.z (NOT -basis.z)
	# equals the movement's world-space direction. Checked synchronously
	# immediately after move_to returns (instant snap, not tweened).
	var gm3 := GridManager.new()
	gm3._ready()

	var right := GridEntity.new()
	right.grid_position = Vector2i(2, 2)
	right.move_to(Vector2i(3, 2), gm3) # +x
	h.check(right.basis.z.is_equal_approx(Vector3(1, 0, 0)), "move_to snaps facing to +x direction")
	right.free()

	var down := GridEntity.new()
	down.grid_position = Vector2i(2, 2)
	down.move_to(Vector2i(2, 3), gm3) # +y grid -> +z world
	h.check(down.basis.z.is_equal_approx(Vector3(0, 0, 1)), "move_to snaps facing to +z (down-grid) direction")
	down.free()

	var left := GridEntity.new()
	left.grid_position = Vector2i(2, 2)
	left.move_to(Vector2i(1, 2), gm3) # -x
	h.check(left.basis.z.is_equal_approx(Vector3(-1, 0, 0)), "move_to snaps facing to -x direction")
	left.free()

	var up := GridEntity.new()
	up.grid_position = Vector2i(2, 2)
	up.move_to(Vector2i(2, 1), gm3) # -y grid -> -z world
	h.check(up.basis.z.is_equal_approx(Vector3(0, 0, -1)), "move_to snaps facing to -z (up-grid) direction")
	up.free()

	var no_move := GridEntity.new()
	no_move.grid_position = Vector2i(4, 4)
	var basis_before := no_move.basis
	no_move.move_to(Vector2i(4, 4), gm3) # zero delta, same cell
	h.check(no_move.basis.is_equal_approx(basis_before), "move_to with zero delta leaves facing untouched (no divide-by-zero/NaN)")
	no_move.free()

	gm3.free()

	quit(h.finish())
