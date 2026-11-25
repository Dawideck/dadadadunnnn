class_name GridManager
extends Node

## Pure grid math + AStarGrid2D pathfinding for the 8x8 arena. No rendering here —
## scenes/main.tscn owns the visual floor/obstacle meshes; this node just tracks
## walkability and produces orthogonal-only paths for GridEntity/EnemyAI consumers.

signal cell_highlighted(cell: Vector2i)
signal highlight_cleared()

const STATIC_OBSTACLES: Array[Vector2i] = [Vector2i(3, 3), Vector2i(4, 4)]

var _astar_grid: AStarGrid2D = AStarGrid2D.new()
var _obstacle_cells: Dictionary[Vector2i, bool] = {}
var _occupied_cells: Dictionary[Vector2i, bool] = {}


func _ready() -> void:
	_astar_grid.region = Rect2i(0, 0, GameTypes.GRID_SIZE, GameTypes.GRID_SIZE)
	_astar_grid.cell_size = Vector2(1, 1)
	_astar_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar_grid.update()

	for cell in STATIC_OBSTACLES:
		set_obstacle(cell, true)


## Grid (taxicab) distance between two cells.
func manhattan_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


## Maps a grid cell to its visual-layer world position (y is always 0, a flat floor).
func grid_to_world(cell: Vector2i) -> Vector3:
	return Vector3(cell.x, 0.0, cell.y)


## True when cell lies within the 0..GRID_SIZE-1 square, regardless of occupancy/obstacles.
func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < GameTypes.GRID_SIZE and cell.y < GameTypes.GRID_SIZE


## Marks/clears cell as a static obstacle (terrain). Independent of the occupied flag:
## the AStarGrid2D point is solid whenever either flag is set, so clearing this one
## leaves set_occupied's solid state intact and vice versa.
func set_obstacle(cell: Vector2i, blocked: bool) -> void:
	if not is_in_bounds(cell):
		return
	if blocked:
		_obstacle_cells[cell] = true
	else:
		_obstacle_cells.erase(cell)
	_sync_solid(cell)


## Marks/clears cell as occupied by an entity (dynamic). See set_obstacle for the
## dual-flag note: this never clobbers the obstacle flag on the same cell.
func set_occupied(cell: Vector2i, occupied: bool) -> void:
	if not is_in_bounds(cell):
		return
	if occupied:
		_occupied_cells[cell] = true
	else:
		_occupied_cells.erase(cell)
	_sync_solid(cell)


## In-bounds AND not an obstacle AND not occupied.
func is_cell_walkable(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	return not _obstacle_cells.has(cell) and not _occupied_cells.has(cell)


## Orthogonal-only shortest path from "from" to "to", exclusive of neither endpoint
## (AStarGrid2D.get_id_path includes both). Empty if no path exists or from == to.
## The "from" cell is never treated as solid for the duration of this query —
## whoever's asking for a path is standing there, so their own occupied/obstacle
## flag must not make get_id_path return empty (AStarGrid2D returns [] whenever
## the START point itself is solid).
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if from == to:
		return result
	if not is_in_bounds(from) or not is_in_bounds(to):
		return result
	var from_was_solid: bool = _obstacle_cells.has(from) or _occupied_cells.has(from)
	if from_was_solid:
		_astar_grid.set_point_solid(from, false)
	var id_path: Array[Vector2i] = _astar_grid.get_id_path(from, to)
	if from_was_solid:
		_astar_grid.set_point_solid(from, true)
	for point in id_path:
		result.append(point)
	return result


## Re-derives the AStarGrid2D solid flag for cell from the two independent dictionaries.
func _sync_solid(cell: Vector2i) -> void:
	var solid: bool = _obstacle_cells.has(cell) or _occupied_cells.has(cell)
	_astar_grid.set_point_solid(cell, solid)
