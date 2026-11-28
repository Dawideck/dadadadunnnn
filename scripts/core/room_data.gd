class_name RoomData
extends RefCounted

## Pure data for one dungeon room: its footprint, the doors it unlocks when
## cleared, and its enemy spawn list. DungeonGenerator builds these;
## DungeonManager/CombatManager (later tasks) read and mutate discovered/cleared.

var id: int = -1
var bounds: Rect2i = Rect2i()
var door_cells: Array[Vector2i] = []
var enemy_spawns: Array[Dictionary] = []
var discovered: bool = false
var cleared: bool = false


## Bounds center in grid coordinates (not world/visual space) — consumed by
## CameraController to frame the room.
func center() -> Vector2:
	return Vector2(bounds.position) + Vector2(bounds.size) * 0.5
