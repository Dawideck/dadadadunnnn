class_name DungeonTileData
extends RefCounted

## Pure data for a single dungeon grid cell. No logic — DungeonGenerator fills
## these in, GridManager/DungeonManager (later tasks) read them to drive
## walkability, room membership, and pickups.
##
## Named DungeonTileData (not TileData) because Godot 4.x already ships a
## built-in engine class called TileData (TileSet/TileMap per-cell metadata,
## ClassDB.class_exists("TileData") == true). class_name cannot shadow a
## built-in: TileData.new() silently constructs the ENGINE object instead of
## this script, so none of these fields would exist. Confirmed by reproducing
## the collision directly before picking this name.

var room_id: int = -1
var tile_type: GameTypes.TileType = GameTypes.TileType.WALL
var pickup_item: String = ""
