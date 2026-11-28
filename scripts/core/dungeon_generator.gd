class_name DungeonGenerator
extends RefCounted

## Deterministic, hand-authored 4-room dungeon layout — no randomness, so
## generate() produces an identical grid every run. Rooms sit in a 2x2
## arrangement (room 0 top-left, room 1 top-right, room 2 bottom-right,
## room 3 bottom-left) connected by single-width corridors in clear order
## 0 -> 1 -> 2 -> 3; every cell outside a room or corridor defaults to WALL.

const _ROOM_0_BOUNDS: Rect2i = Rect2i(0, 0, 8, 8)
const _ROOM_1_BOUNDS: Rect2i = Rect2i(16, 0, 9, 9)
const _ROOM_2_BOUNDS: Rect2i = Rect2i(15, 13, 10, 7)
const _ROOM_3_BOUNDS: Rect2i = Rect2i(0, 12, 9, 9)

const _ROOM_1_OBSTACLES: Array[Vector2i] = [Vector2i(18, 2), Vector2i(21, 3), Vector2i(19, 6)]
const _ROOM_2_OBSTACLES: Array[Vector2i] = [Vector2i(17, 15), Vector2i(22, 17)]
const _ROOM_3_OBSTACLES: Array[Vector2i] = [Vector2i(2, 13), Vector2i(5, 14), Vector2i(1, 17), Vector2i(6, 19)]

## Corridor cell order runs FROM the originating room TOWARD the next one;
## the last cell of each is the DOOR_CLOSED threshold into that next room.
const _CORRIDOR_0_TO_1: Array[Vector2i] = [
	Vector2i(8, 4), Vector2i(9, 4), Vector2i(10, 4), Vector2i(11, 4),
	Vector2i(12, 4), Vector2i(13, 4), Vector2i(14, 4), Vector2i(15, 4),
]
const _CORRIDOR_1_TO_2: Array[Vector2i] = [
	Vector2i(20, 9), Vector2i(20, 10), Vector2i(20, 11), Vector2i(20, 12),
]
const _CORRIDOR_2_TO_3: Array[Vector2i] = [
	Vector2i(14, 16), Vector2i(13, 16), Vector2i(12, 16),
	Vector2i(11, 16), Vector2i(10, 16), Vector2i(9, 16),
]

const _PLAYER_START: Vector2i = Vector2i(1, 1)
const _POTION_CELL: Vector2i = Vector2i(22, 2)


## Builds the full dungeon: a WALL-filled 28x22 tile grid with 4 rooms and
## their connecting corridors carved in, room metadata (bounds/doors/spawns),
## and the player's starting cell. Returns
## {"tiles": Dictionary[Vector2i, DungeonTileData], "rooms": Array[RoomData], "player_start": Vector2i}.
func generate() -> Dictionary:
	var tiles: Dictionary = _build_empty_grid()

	var room0 := RoomData.new()
	room0.id = 0
	room0.bounds = _ROOM_0_BOUNDS
	_carve_room(tiles, room0.bounds, 0, [])
	room0.enemy_spawns = [
		{"type": "rat", "cell": Vector2i(6, 6)},
	]

	var room1 := RoomData.new()
	room1.id = 1
	room1.bounds = _ROOM_1_BOUNDS
	_carve_room(tiles, room1.bounds, 1, _ROOM_1_OBSTACLES)
	room1.enemy_spawns = [
		{"type": "rat", "cell": Vector2i(17, 1)},
		{"type": "zombie_mage", "cell": Vector2i(23, 7)},
	]

	var room2 := RoomData.new()
	room2.id = 2
	room2.bounds = _ROOM_2_BOUNDS
	_carve_room(tiles, room2.bounds, 2, _ROOM_2_OBSTACLES)
	room2.enemy_spawns = [
		{"type": "rat", "cell": Vector2i(16, 14)},
		{"type": "zombie_mage", "cell": Vector2i(23, 14)},
		{"type": "zombie_mage", "cell": Vector2i(20, 18)},
	]

	var room3 := RoomData.new()
	room3.id = 3
	room3.bounds = _ROOM_3_BOUNDS
	_carve_room(tiles, room3.bounds, 3, _ROOM_3_OBSTACLES)
	room3.enemy_spawns = [
		{"type": "rat", "cell": Vector2i(1, 12)},
		{"type": "rat", "cell": Vector2i(7, 20)},
		{"type": "zombie_mage", "cell": Vector2i(3, 16)},
		{"type": "zombie_mage", "cell": Vector2i(6, 13)},
	]
	# Last room in the clear chain: nothing left to unlock, so no outgoing door.
	room3.door_cells = []

	_carve_corridor(tiles, _CORRIDOR_0_TO_1)
	room0.door_cells = [_CORRIDOR_0_TO_1[_CORRIDOR_0_TO_1.size() - 1]]

	_carve_corridor(tiles, _CORRIDOR_1_TO_2)
	room1.door_cells = [_CORRIDOR_1_TO_2[_CORRIDOR_1_TO_2.size() - 1]]

	_carve_corridor(tiles, _CORRIDOR_2_TO_3)
	room2.door_cells = [_CORRIDOR_2_TO_3[_CORRIDOR_2_TO_3.size() - 1]]

	tiles[_POTION_CELL].pickup_item = "health_potion"

	var rooms: Array[RoomData] = [room0, room1, room2, room3]

	return {
		"tiles": tiles,
		"rooms": rooms,
		"player_start": _PLAYER_START,
	}


## A fresh DungeonTileData (defaults to WALL, room_id -1) for every cell in the
## 0..DUNGEON_WIDTH-1 x 0..DUNGEON_HEIGHT-1 grid.
func _build_empty_grid() -> Dictionary:
	var tiles: Dictionary = {}
	for x in range(GameTypes.DUNGEON_WIDTH):
		for y in range(GameTypes.DUNGEON_HEIGHT):
			tiles[Vector2i(x, y)] = DungeonTileData.new()
	return tiles


## Fills a room's full footprint with FLOOR tagged to room_id, then overrides
## the given cells to OBSTACLE (still tagged to the same room_id).
func _carve_room(tiles: Dictionary, bounds: Rect2i, room_id: int, obstacles: Array[Vector2i]) -> void:
	for x in range(bounds.position.x, bounds.position.x + bounds.size.x):
		for y in range(bounds.position.y, bounds.position.y + bounds.size.y):
			var cell := Vector2i(x, y)
			var tile: DungeonTileData = tiles[cell]
			tile.room_id = room_id
			tile.tile_type = GameTypes.TileType.FLOOR
	for cell in obstacles:
		var tile: DungeonTileData = tiles[cell]
		tile.tile_type = GameTypes.TileType.OBSTACLE


## Carves a corridor as FLOOR cells with room_id -1 (not part of any room),
## then marks only its final cell — the threshold into the next room —
## DOOR_CLOSED.
func _carve_corridor(tiles: Dictionary, cells: Array[Vector2i]) -> void:
	for cell in cells:
		var tile: DungeonTileData = tiles[cell]
		tile.room_id = -1
		tile.tile_type = GameTypes.TileType.FLOOR
	var door_cell: Vector2i = cells[cells.size() - 1]
	var door_tile: DungeonTileData = tiles[door_cell]
	door_tile.tile_type = GameTypes.TileType.DOOR_CLOSED
