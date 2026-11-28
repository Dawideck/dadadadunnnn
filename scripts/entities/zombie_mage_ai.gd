class_name ZombieMageAI
extends EnemyEntity

## The zombie mage enemy. Ranged kiter: prefers to keep its distance and pelt
## the player with Dark Bolt, only falling back to melee when truly cornered
## (adjacent, with no walkable retreat cell). Owns aggro-free decision math
## only (unlike the rat it has no is_aggro of its own in this task) -- it
## never applies movement or damage itself. CombatManager (a later task) is
## responsible for calling move_to()/take_damage() using the Dictionary
## plan_turn() hands back.

const MAX_HP: int = 16
const MOVE_RANGE: int = 1
const DARK_BOLT_DAMAGE: int = 5
const DARK_BOLT_RANGE_MIN: int = 2
const DARK_BOLT_RANGE_MAX: int = 4
const MELEE_DAMAGE: int = 2
const MELEE_RANGE: int = 1


## Runs on every .new(), tree or no tree, so the mage's stats exist from
## construction (same reasoning as EnemyAI's _init -- every test, including
## this task's own, constructs ZombieMageAI.new() directly without adding it
## to a scene tree, and _ready() never fires in that case).
func _init() -> void:
	is_ranged = true
	max_hp = MAX_HP
	current_hp = MAX_HP


func _ready() -> void:
	var visual: Node3D = ModelLoader.load_or_placeholder(
		"res://assets/models/zombie_mage.glb",
		_build_placeholder
	)
	add_child(visual)
	visual_mesh = _find_first_mesh_instance(visual)


## Procedural voxel placeholder: a purple-robed mage -- a capsule "body" under
## a cylindrical, near-conical "hat" -- used until zombie_mage.glb is dropped
## into res://assets/models/.
func _build_placeholder() -> Node3D:
	var root: Node3D = Node3D.new()

	var robe_material: StandardMaterial3D = StandardMaterial3D.new()
	robe_material.albedo_color = Color(0.4, 0.15, 0.55)

	var body: MeshInstance3D = MeshInstance3D.new()
	var body_mesh: CapsuleMesh = CapsuleMesh.new()
	body_mesh.radius = 0.3
	body_mesh.height = 1.1
	body_mesh.material = robe_material
	body.mesh = body_mesh
	body.position = Vector3(0, 0.55, 0)
	root.add_child(body)

	var hat_material: StandardMaterial3D = StandardMaterial3D.new()
	hat_material.albedo_color = Color(0.25, 0.08, 0.35)

	var hat: MeshInstance3D = MeshInstance3D.new()
	var hat_mesh: CylinderMesh = CylinderMesh.new()
	hat_mesh.top_radius = 0.02
	hat_mesh.bottom_radius = 0.25
	hat_mesh.height = 0.5
	hat_mesh.material = hat_material
	hat.mesh = hat_mesh
	hat.position = Vector3(0, 1.35, 0)
	root.add_child(hat)

	return root


## Pure decision function: given the player's cell and a GridManager/RoomData
## to pathfind and check line-of-sight with, decides whether the mage kites
## away first (when adjacent), then whether it ends the turn able to fire
## Dark Bolt, fall back to melee, or must instead move to seek a clear angle.
## Applies nothing itself.
##
## Order matters and is deliberately NOT re-ordered from the spec:
## 1. If adjacent (dist == 1), try to kite one step away first, and recompute
##    dist/pos from the (possibly unchanged) result.
## 2. If, after any kite, dist is within Dark Bolt's ring AND LoS is clear,
##    fire Dark Bolt -- even if that required kiting first.
## 3. Else if dist == MELEE_RANGE (the kite failed to create separation, e.g.
##    cornered), fall back to melee.
## 4. Else, if no kite step was taken this turn (MOVE_RANGE is 1 cell/turn
##    total, and a kite step already spends it), move one step toward the
##    nearest cell that is in Dark Bolt's ring with clear LoS, attacking
##    nothing this turn. A kite that still can't shoot ends the turn as
##    "moved, no attack" rather than also seeking a second move.
func plan_turn(player_cell: Vector2i, grid_manager: GridManager, room: RoomData = null) -> Dictionary:
	var pos: Vector2i = grid_position
	var dist: int = grid_manager.manhattan_distance(pos, player_cell)
	var path: Array[Vector2i] = []

	if dist == 1:
		var kite_cell: Vector2i = _find_kite_cell(pos, player_cell, grid_manager, room)
		if kite_cell != pos:
			path.append(kite_cell)
			pos = kite_cell
			dist = grid_manager.manhattan_distance(pos, player_cell)

	if dist >= DARK_BOLT_RANGE_MIN and dist <= DARK_BOLT_RANGE_MAX and grid_manager.has_line_of_sight(pos, player_cell):
		return {"path": path, "will_attack": true, "damage": DARK_BOLT_DAMAGE, "action": "dark_bolt"}
	if dist == MELEE_RANGE:
		return {"path": path, "will_attack": true, "damage": MELEE_DAMAGE, "action": "melee"}

	# MOVE_RANGE is 1 cell per turn, total -- if the kite step above already
	# consumed it (path is non-empty), do NOT also seek a cell this turn, even
	# though a kited mage that's now at dist==2 but LoS-blocked falls through
	# both checks above. A kite-then-still-can't-shoot turn is "move only, no
	# attack" -- the seek lookup is strictly for the case where no kite was
	# attempted at all (dist started out of range/blocked, never 1).
	if path.is_empty():
		var seek_cell: Vector2i = _find_seek_cell(pos, player_cell, grid_manager, room)
		if seek_cell != pos:
			var full_path: Array[Vector2i] = grid_manager.find_path(pos, seek_cell)
			if full_path.size() > 1:
				path.append(full_path[1])
	return {"path": path, "will_attack": false, "damage": 0, "action": "none"}


## Among pos's 4 orthogonal neighbors that are walkable, not the player's own
## cell (kiting can never step onto the target), and -- when room is given --
## inside room.bounds, returns the one maximizing distance to player_cell;
## ties prefer a candidate with clear LoS to player_cell over one without.
## Returns pos unchanged when no neighbor qualifies (e.g. cornered).
func _find_kite_cell(pos: Vector2i, player_cell: Vector2i, grid_manager: GridManager, room: RoomData) -> Vector2i:
	var neighbors: Array[Vector2i] = [
		pos + Vector2i(1, 0),
		pos + Vector2i(-1, 0),
		pos + Vector2i(0, 1),
		pos + Vector2i(0, -1),
	]

	var best_cell: Vector2i = pos
	var best_dist: int = -1
	var best_has_los: bool = false

	for candidate in neighbors:
		if candidate == player_cell:
			continue
		if not grid_manager.is_cell_walkable(candidate):
			continue
		if room != null and not room.bounds.has_point(candidate):
			continue

		var candidate_dist: int = grid_manager.manhattan_distance(candidate, player_cell)
		var candidate_has_los: bool = grid_manager.has_line_of_sight(candidate, player_cell)

		var is_better: bool = candidate_dist > best_dist
		var is_tiebreak: bool = candidate_dist == best_dist and candidate_has_los and not best_has_los
		if is_better or is_tiebreak:
			best_dist = candidate_dist
			best_cell = candidate
			best_has_los = candidate_has_los

	return best_cell


## Among cells at Manhattan distance DARK_BOLT_RANGE_MIN..DARK_BOLT_RANGE_MAX
## from player_cell that are walkable, have clear LoS to player_cell, and --
## when room is given -- lie inside room.bounds (otherwise the whole grid),
## returns the one minimizing distance to pos. Returns pos unchanged when no
## cell qualifies.
func _find_seek_cell(pos: Vector2i, player_cell: Vector2i, grid_manager: GridManager, room: RoomData) -> Vector2i:
	var best_cell: Vector2i = pos
	var best_dist: int = -1

	for dx in range(-DARK_BOLT_RANGE_MAX, DARK_BOLT_RANGE_MAX + 1):
		for dy in range(-DARK_BOLT_RANGE_MAX, DARK_BOLT_RANGE_MAX + 1):
			var candidate: Vector2i = player_cell + Vector2i(dx, dy)

			var dist_to_player: int = grid_manager.manhattan_distance(candidate, player_cell)
			if dist_to_player < DARK_BOLT_RANGE_MIN or dist_to_player > DARK_BOLT_RANGE_MAX:
				continue
			if room != null and not room.bounds.has_point(candidate):
				continue
			if not grid_manager.is_cell_walkable(candidate):
				continue
			if not grid_manager.has_line_of_sight(candidate, player_cell):
				continue

			var dist_to_pos: int = grid_manager.manhattan_distance(candidate, pos)
			if best_dist == -1 or dist_to_pos < best_dist:
				best_dist = dist_to_pos
				best_cell = candidate

	return best_cell
