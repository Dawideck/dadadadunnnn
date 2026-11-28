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

	# load_dungeon: dynamic bounds + tile-type-driven walkability
	var gm_dungeon := GridManager.new()
	gm_dungeon._ready()
	var tiles: Dictionary = {}
	for x in range(5):
		for y in range(3):
			var t := DungeonTileData.new()
			t.room_id = 0
			t.tile_type = GameTypes.TileType.FLOOR
			tiles[Vector2i(x, y)] = t
	tiles[Vector2i(2, 1)].tile_type = GameTypes.TileType.WALL
	var door_tile := DungeonTileData.new()
	door_tile.room_id = -1
	door_tile.tile_type = GameTypes.TileType.DOOR_CLOSED
	tiles[Vector2i(4, 2)] = door_tile
	gm_dungeon.load_dungeon(tiles, 5, 3)

	h.check(gm_dungeon.is_in_bounds(Vector2i(4, 2)), "load_dungeon widens is_in_bounds to the new dimensions")
	h.check(not gm_dungeon.is_in_bounds(Vector2i(5, 0)), "load_dungeon narrows is_in_bounds beyond the new width")
	h.check(not gm_dungeon.is_cell_walkable(Vector2i(2, 1)), "a WALL tile is unwalkable after load_dungeon")
	h.check(not gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "a DOOR_CLOSED tile is unwalkable")
	h.check(gm_dungeon.get_tile_type(Vector2i(4, 2)) == GameTypes.TileType.DOOR_CLOSED, "get_tile_type reflects the loaded DungeonTileData")

	gm_dungeon.set_door_state(Vector2i(4, 2), true)
	h.check(gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "opening a door makes its cell walkable")
	h.check(gm_dungeon.get_tile_type(Vector2i(4, 2)) == GameTypes.TileType.DOOR_OPEN, "opening a door updates its DungeonTileData.tile_type")
	var path_through_open_door: Array[Vector2i] = gm_dungeon.find_path(Vector2i(0, 0), Vector2i(4, 2))
	h.check(not path_through_open_door.is_empty(), "AStarGrid2D is actually unsolid-ed, not just the DungeonTileData flag")

	gm_dungeon.set_door_state(Vector2i(4, 2), false)
	h.check(not gm_dungeon.is_cell_walkable(Vector2i(4, 2)), "re-closing a door blocks its cell again")
	gm_dungeon.free()

	# has_line_of_sight: clear vs blocked, straight and diagonal
	var gm_los := GridManager.new()
	gm_los._ready()
	h.check(gm_los.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 0)), "clear straight line has LoS")
	gm_los.set_obstacle(Vector2i(2, 0), true)
	h.check(not gm_los.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 0)), "an OBSTACLE on a straight line blocks LoS")
	h.check(gm_los.has_line_of_sight(Vector2i(0, 1), Vector2i(4, 1)), "a parallel clear row still has LoS (sanity: the obstacle doesn't block everything)")

	var gm_los2 := GridManager.new()
	gm_los2._ready()
	h.check(gm_los2.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 3)), "a clear diagonal has LoS")
	gm_los2.set_obstacle(Vector2i(1, 0), true)
	h.check(not gm_los2.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 3)), "an obstacle on a diagonal's supercover corner cell blocks LoS")

	var gm_los3 := GridManager.new()
	gm_los3._ready()
	h.check(gm_los3.has_line_of_sight(Vector2i(1, 1), Vector2i(2, 1)), "adjacent cells always have LoS (no intermediate cell to block)")
	gm_los.free()
	gm_los2.free()
	gm_los3.free()

	gm.free()
	quit(h.finish())
