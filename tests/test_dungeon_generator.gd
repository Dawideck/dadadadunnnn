extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	var result: Dictionary = DungeonGenerator.new().generate()
	var tiles: Dictionary = result["tiles"]
	var rooms: Array = result["rooms"]

	h.check(rooms.size() == GameTypes.ROOM_COUNT, "generates exactly 4 rooms")
	h.check(rooms[0].bounds.size == Vector2i(8, 8), "room 0 is 8x8")
	h.check(rooms[1].bounds.size == Vector2i(9, 9), "room 1 is 9x9")
	h.check(rooms[2].bounds.size == Vector2i(10, 7), "room 2 is 10x7")
	h.check(rooms[3].bounds.size == Vector2i(9, 9), "room 3 is 9x9")

	h.check(_count_spawns(rooms[0], "rat") == 1 and _count_spawns(rooms[0], "zombie_mage") == 0, "room 0: 1 rat only")
	h.check(_count_spawns(rooms[1], "rat") == 1 and _count_spawns(rooms[1], "zombie_mage") == 1, "room 1: 1 rat + 1 mage")
	h.check(_count_spawns(rooms[2], "rat") == 1 and _count_spawns(rooms[2], "zombie_mage") == 2, "room 2: 1 rat + 2 mage")
	h.check(_count_spawns(rooms[3], "rat") == 2 and _count_spawns(rooms[3], "zombie_mage") == 2, "room 3: 2 rat + 2 mage")

	h.check(rooms[3].door_cells.is_empty(), "last room has no outgoing door")
	h.check(not rooms[0].door_cells.is_empty(), "room 0 has a door to the next room")

	# every spawn cell and the player start sit on a FLOOR tile inside their own room's bounds, tagged with that room's id
	for room in rooms:
		for spawn in room.enemy_spawns:
			var cell: Vector2i = spawn["cell"]
			h.check(room.bounds.has_point(cell), "spawn cell lies inside its own room's bounds")
			var tile: DungeonTileData = tiles[cell]
			h.check(tile.tile_type == GameTypes.TileType.FLOOR and tile.room_id == room.id, "spawn cell is FLOOR tagged with its room's id")

	var player_start: Vector2i = result["player_start"]
	h.check(rooms[0].bounds.has_point(player_start), "player starts inside room 0")
	h.check(tiles[player_start].tile_type == GameTypes.TileType.FLOOR, "player start is a floor tile")

	# exactly one health_potion pickup, inside room 1's bounds
	var potion_cells: Array[Vector2i] = []
	for cell in tiles:
		if tiles[cell].pickup_item == "health_potion":
			potion_cells.append(cell)
	h.check(potion_cells.size() == 1, "exactly one health_potion pickup exists")
	h.check(rooms[1].bounds.has_point(potion_cells[0]), "the health_potion sits inside room 1")

	# doors start closed, and are inside neither room's bounds (room_id == -1)
	for room in rooms:
		for door_cell in room.door_cells:
			h.check(tiles[door_cell].tile_type == GameTypes.TileType.DOOR_CLOSED, "every door starts DOOR_CLOSED")
			h.check(tiles[door_cell].room_id == -1, "a door tile's room_id is -1 (corridor), not a room id")

	# whole grid is within bounds and defaults to WALL outside carved areas
	h.check(tiles.size() == GameTypes.DUNGEON_WIDTH * GameTypes.DUNGEON_HEIGHT, "every one of the 28x22 cells has a TileData entry")

	quit(h.finish())


func _count_spawns(room: RoomData, type: String) -> int:
	var n := 0
	for spawn in room.enemy_spawns:
		if spawn["type"] == type:
			n += 1
	return n
