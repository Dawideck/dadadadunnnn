extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	var gm := GridManager.new()
	gm._ready()

	h.check(gm.manhattan_distance(Vector2i(1, 1), Vector2i(6, 6)) == 10, "manhattan distance warrior-to-rat start")
	h.check(gm.grid_to_world(Vector2i(2, 3)) == Vector3(2.0, 0.0, 3.0), "grid_to_world mapping")
	h.check(gm.is_in_bounds(Vector2i(0, 0)), "origin is in bounds")
	h.check(gm.is_in_bounds(Vector2i(7, 7)), "far corner is in bounds")
	h.check(not gm.is_in_bounds(Vector2i(8, 0)), "x==GRID_SIZE is out of bounds")
	h.check(not gm.is_in_bounds(Vector2i(-1, 0)), "negative x is out of bounds")

	h.check(not gm.is_cell_walkable(Vector2i(3, 3)), "static obstacle blocks (3,3)")
	h.check(not gm.is_cell_walkable(Vector2i(4, 4)), "static obstacle blocks (4,4)")

	var path: Array[Vector2i] = gm.find_path(Vector2i(2, 2), Vector2i(3, 3))
	h.check(path.is_empty() or not path.has(Vector2i(3, 3)), "path never enters an obstacle cell")

	# diagonal-adjacency-only pair: (2,2) and (3,3) share no orthogonal step without detour
	var path2: Array[Vector2i] = gm.find_path(Vector2i(2, 3), Vector2i(3, 2))
	for i in range(path2.size() - 1):
		var step: Vector2i = path2[i + 1] - path2[i]
		h.check(abs(step.x) + abs(step.y) == 1, "every path step is orthogonal, never diagonal")

	gm.set_occupied(Vector2i(5, 5), true)
	h.check(not gm.is_cell_walkable(Vector2i(5, 5)), "occupied cell blocks pathing")

	# clearing one flag must not clobber the other on the same cell
	gm.set_obstacle(Vector2i(5, 5), true)
	gm.set_occupied(Vector2i(5, 5), false)
	h.check(not gm.is_cell_walkable(Vector2i(5, 5)), "obstacle flag survives occupied flag being cleared")
	gm.set_obstacle(Vector2i(5, 5), false)
	h.check(gm.is_cell_walkable(Vector2i(5, 5)), "cell walkable again once both flags cleared")

	# --- Final-review fix: find_path FROM an occupied cell must still find a
	# path (AStarGrid2D.get_id_path returns [] whenever the START point itself
	# is solid; the rat's own occupied cell must never block pathing from it).
	var gm2b := GridManager.new()
	gm2b._ready()
	gm2b.set_occupied(Vector2i(2, 2), true)
	var path_from_occupied: Array[Vector2i] = gm2b.find_path(Vector2i(2, 2), Vector2i(2, 5))
	h.check(not path_from_occupied.is_empty(), "find_path succeeds starting FROM an occupied cell")
	h.check(not gm2b.is_cell_walkable(Vector2i(2, 2)), "the from cell's occupied flag is restored after find_path returns")
	gm2b.free()

	gm.free()
	quit(h.finish())
