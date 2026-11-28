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
var _width: int = GameTypes.GRID_SIZE
var _height: int = GameTypes.GRID_SIZE

## Loaded dungeon tile data, keyed Vector2i -> DungeonTileData. Empty until
## load_dungeon() is called (e.g. the default 8x8 arena never populates
## this) -- callers that need tile data outside a loaded dungeon get
## GameTypes.TileType.WALL back from get_tile_type, treating "no data" as
## solid. load_dungeon's own `new_tiles` parameter is a plain (untyped)
## Dictionary per its public signature -- GDScript 4.7 raises a runtime
## error assigning an untyped Dictionary literal directly into a typed
## one, so load_dungeon copies it in key-by-key instead of reassigning
## this var wholesale.
var tiles: Dictionary[Vector2i, DungeonTileData] = {}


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


## True when cell lies within the 0.._width-1 / 0.._height-1 rectangle,
## regardless of occupancy/obstacles. _width/_height default to
## GameTypes.GRID_SIZE until load_dungeon() resizes them.
func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _width and cell.y < _height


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


## Replaces the default 8x8 arena with a generated dungeon's tile data.
## Resets obstacle/occupied state, resizes the AStarGrid2D region to
## width x height, copies new_tiles into the strictly-typed `tiles` member
## key-by-key (new_tiles arrives as a plain Dictionary per the public
## signature; copying per-key avoids the untyped-literal assignment that
## GDScript 4.7 rejects at runtime), then marks every WALL/OBSTACLE/
## DOOR_CLOSED tile as a static obstacle so is_cell_walkable/find_path
## pick the dungeon's layout up for free via the existing machinery.
func load_dungeon(new_tiles: Dictionary, width: int, height: int) -> void:
	_obstacle_cells.clear()
	_occupied_cells.clear()
	_width = width
	_height = height
	tiles.clear()
	for cell: Vector2i in new_tiles:
		var tile: DungeonTileData = new_tiles[cell]
		tiles[cell] = tile
	_astar_grid.region = Rect2i(0, 0, width, height)
	_astar_grid.cell_size = Vector2(1, 1)
	_astar_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar_grid.update()
	for cell: Vector2i in tiles:
		var tile_type: GameTypes.TileType = tiles[cell].tile_type
		if tile_type == GameTypes.TileType.WALL or tile_type == GameTypes.TileType.OBSTACLE or tile_type == GameTypes.TileType.DOOR_CLOSED:
			set_obstacle(cell, true)


## Tile type at cell, or WALL if no dungeon tile data covers it (outside the
## loaded dungeon, or before load_dungeon() has been called at all).
func get_tile_type(cell: Vector2i) -> GameTypes.TileType:
	if not tiles.has(cell):
		return GameTypes.TileType.WALL
	var tile: DungeonTileData = tiles[cell]
	return tile.tile_type


## Opens/closes a door tile: updates the DungeonTileData record itself
## (DOOR_OPEN/DOOR_CLOSED) and the AStarGrid2D solid flag via set_obstacle,
## so pathfinding/walkability reflect the change immediately rather than
## only the data flag. No-op if cell has no tile data (e.g. not a loaded
## dungeon cell).
func set_door_state(cell: Vector2i, open: bool) -> void:
	if not tiles.has(cell):
		return
	var tile: DungeonTileData = tiles[cell]
	tile.tile_type = GameTypes.TileType.DOOR_OPEN if open else GameTypes.TileType.DOOR_CLOSED
	set_obstacle(cell, not open)


## True when nothing blocks sight between from and to: walks every cell the
## line segment passes through (see _supercover_cells) and fails the moment
## an intermediate cell -- excluding from/to themselves -- is a static
## obstacle. Reuses _obstacle_cells (the same flag set_obstacle/load_dungeon/
## set_door_state already maintain) rather than get_tile_type, so this works
## identically whether or not a dungeon is loaded: a plain arena blocks LoS
## via ad-hoc set_obstacle calls, a loaded dungeon via its WALL/OBSTACLE/
## DOOR_CLOSED tiles (load_dungeon mirrors those into the same flag).
## Occupancy (other units standing on a cell) never blocks LoS.
func has_line_of_sight(from: Vector2i, to: Vector2i) -> bool:
	var cells: Array[Vector2i] = _supercover_cells(from, to)
	for i in range(1, cells.size() - 1):
		var cell: Vector2i = cells[i]
		if not is_in_bounds(cell) or _obstacle_cells.has(cell):
			return false
	return true


## Supercover grid walk from "from" to "to", inclusive of both endpoints:
## every cell the line segment's boundary passes through, including BOTH
## cells adjacent to a corner when the segment crosses a vertical grid line
## and a horizontal grid line at the same point (the exact-diagonal-step
## case) -- not a thin Bresenham variant that only picks one side. Classic
## integer DDA: nx/ny are the step counts in each axis, and `decision`'s
## sign says whether the next grid line crossed is vertical, horizontal, or
## (decision == 0) both at once.
func _supercover_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [from]
	var dx: int = to.x - from.x
	var dy: int = to.y - from.y
	var nx: int = absi(dx)
	var ny: int = absi(dy)
	var sign_x: int = 1 if dx > 0 else -1
	var sign_y: int = 1 if dy > 0 else -1

	var x: int = from.x
	var y: int = from.y
	var ix: int = 0
	var iy: int = 0
	while ix < nx or iy < ny:
		var decision: int = (1 + 2 * ix) * ny - (1 + 2 * iy) * nx
		if decision == 0:
			# Crosses a corner exactly: visit both corner-adjacent cells
			# before the diagonal neighbor, so an obstacle on either one
			# still blocks sight passing through that corner.
			x += sign_x
			y += sign_y
			ix += 1
			iy += 1
			cells.append(Vector2i(x - sign_x, y))
			cells.append(Vector2i(x, y - sign_y))
			cells.append(Vector2i(x, y))
		elif decision < 0:
			x += sign_x
			ix += 1
			cells.append(Vector2i(x, y))
		else:
			y += sign_y
			iy += 1
			cells.append(Vector2i(x, y))
	return cells


## Re-derives the AStarGrid2D solid flag for cell from the two independent dictionaries.
func _sync_solid(cell: Vector2i) -> void:
	var solid: bool = _obstacle_cells.has(cell) or _occupied_cells.has(cell)
	_astar_grid.set_point_solid(cell, solid)
