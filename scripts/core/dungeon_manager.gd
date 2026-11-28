class_name DungeonManager
extends Node

## Glue between DungeonGenerator's pure data and GridManager's live grid
## state. Owns room-entry triggers, door-opening-on-clear, and pickup
## collection -- CombatManager/PlayerController (later tasks) call into this
## rather than touching DungeonGenerator or room/tile data directly.

var grid_manager: GridManager
var rooms: Array[RoomData] = []
var tiles: Dictionary = {}


## Generates a fresh dungeon, loads it into grid_manager, and stores the
## rooms/tiles for this manager's own queries. Returns the player's
## starting cell.
func load(target_grid_manager: GridManager) -> Vector2i:
	grid_manager = target_grid_manager
	var result: Dictionary = DungeonGenerator.new().generate()
	tiles = result["tiles"]
	rooms = result["rooms"]
	grid_manager.load_dungeon(tiles, GameTypes.DUNGEON_WIDTH, GameTypes.DUNGEON_HEIGHT)
	return result["player_start"]


## The room id tagged on cell's tile data, or -1 if cell has no tile data
## (outside the loaded dungeon) or belongs to no room (corridor/door).
func room_id_at(cell: Vector2i) -> int:
	if not tiles.has(cell):
		return -1
	var tile: DungeonTileData = tiles[cell]
	return tile.room_id


## The room that combat should start for, now that the player has stepped
## onto player_cell -- or null if nothing should happen: the cell isn't
## part of a room (corridor/door, room_id -1), the room is already cleared,
## or the room has no enemies left to spawn.
func check_room_trigger(player_cell: Vector2i) -> RoomData:
	var room_id: int = room_id_at(player_cell)
	if room_id < 0:
		return null
	var room: RoomData = rooms[room_id]
	if room.cleared or room.enemy_spawns.is_empty():
		return null
	return room


## Marks room_id cleared and opens every one of its door_cells on the live
## grid (via grid_manager.set_door_state), unlocking the path onward.
func on_room_cleared(room_id: int) -> void:
	var room: RoomData = rooms[room_id]
	room.cleared = true
	for door_cell in room.door_cells:
		grid_manager.set_door_state(door_cell, true)


## Collects whatever pickup sits at cell, clearing it so a second call on
## the same cell returns "". Returns "" if cell has no tile data or no
## pickup at all.
func try_collect_pickup(cell: Vector2i) -> String:
	if not tiles.has(cell):
		return ""
	var tile: DungeonTileData = tiles[cell]
	var item: String = tile.pickup_item
	tile.pickup_item = ""
	return item


## Flips room_id's discovered flag on -- the camera/minimap (later tasks)
## use this to know which rooms to reveal.
func mark_discovered(room_id: int) -> void:
	rooms[room_id].discovered = true
