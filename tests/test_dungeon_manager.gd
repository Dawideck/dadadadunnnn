extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
	var gm := GridManager.new(); gm._ready()
	var dm := DungeonManager.new()
	dm.grid_manager = gm
	var player_start: Vector2i = dm.load(gm)
	h.check(dm.rooms.size() == GameTypes.ROOM_COUNT, "DungeonManager.load exposes all 4 rooms")
	h.check(gm.is_in_bounds(player_start), "returned player_start is a valid cell")

	var room0: RoomData = dm.rooms[0]
	var spawn_cell: Vector2i = room0.enemy_spawns[0]["cell"]
	h.check(dm.check_room_trigger(spawn_cell) == room0, "stepping onto a living-enemy room's cell triggers that room")

	var corridor_cell: Vector2i = room0.door_cells[0]
	h.check(dm.check_room_trigger(corridor_cell) == null, "a door/corridor cell (room_id -1) never triggers combat")

	dm.on_room_cleared(0)
	h.check(dm.rooms[0].cleared, "on_room_cleared marks the room cleared")
	h.check(dm.check_room_trigger(spawn_cell) == null, "an already-cleared room no longer triggers combat")
	for door_cell in room0.door_cells:
		h.check(gm.is_cell_walkable(door_cell), "on_room_cleared opens every one of the room's door cells")

	var potion_cells: Array[Vector2i] = []
	for cell in dm.tiles:
		if dm.tiles[cell].pickup_item == "health_potion":
			potion_cells.append(cell)
	var potion_cell: Vector2i = potion_cells[0]
	h.check(dm.try_collect_pickup(potion_cell) == "health_potion", "try_collect_pickup returns the item at that cell")
	h.check(dm.try_collect_pickup(potion_cell) == "", "collecting the same cell twice returns nothing the second time")

	dm.mark_discovered(1)
	h.check(dm.rooms[1].discovered, "mark_discovered flips the room's discovered flag")

	gm.free()
	quit(h.finish())
