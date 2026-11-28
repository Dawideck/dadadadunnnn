class_name EnemyAI
extends EnemyEntity

## The rat enemy. Owns aggro detection, capped movement-plan decisions, and
## attack-damage math only — it never applies movement or damage itself.
## CombatManager (a later task) is responsible for calling move_to()/
## take_damage() using the Dictionary plan_turn() hands back.

const MOVE_RANGE: int = 2
const ATTACK_DAMAGE: int = 4
const ATTACK_RANGE: int = 1


## Runs on every .new(), tree or no tree, so the rat's stats exist from
## construction (same as the original field initializers) and never depend on
## the node entering the scene tree.
func _init() -> void:
	max_hp = 18
	current_hp = 18


func _ready() -> void:
	var visual: Node3D = ModelLoader.load_or_placeholder(
		"res://assets/models/rat.glb",
		_build_placeholder
	)
	add_child(visual)
	visual_mesh = _find_first_mesh_instance(visual)


## Procedural voxel placeholder: a single low brown box, used until rat.glb is
## dropped into res://assets/models/.
func _build_placeholder() -> Node3D:
	var root: Node3D = Node3D.new()

	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.3, 0.2)

	var box: MeshInstance3D = MeshInstance3D.new()
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(0.5, 0.35, 0.7)
	box_mesh.material = material
	box.mesh = box_mesh
	box.position = Vector3(0, 0.175, 0)
	root.add_child(box)

	return root


## True when player_cell is within aggro range (Manhattan distance), inclusive
## of the boundary cell itself.
func is_aggro(player_cell: Vector2i) -> bool:
	var distance: int = absi(grid_position.x - player_cell.x) + absi(grid_position.y - player_cell.y)
	return distance <= GameTypes.AGGRO_RANGE


## Pure decision function: given the player's cell and a GridManager to
## pathfind with, decides how far the rat would move this turn — capped at
## MOVE_RANGE steps, never including the rat's own current cell — and whether
## it ends the turn adjacent enough to attack. Applies nothing itself.
## `room` is unused: the rat is melee and needs no room geometry, but the
## parameter keeps its signature identical to EnemyEntity.plan_turn.
func plan_turn(player_cell: Vector2i, grid_manager: GridManager, room: RoomData = null) -> Dictionary:
	if grid_manager.manhattan_distance(grid_position, player_cell) == 1:
		return {"path": [] as Array[Vector2i], "will_attack": true, "damage": compute_attack_damage(false)}

	# Shortest path to whichever orthogonal neighbor of player_cell is closest.
	var candidates: Array[Vector2i] = [
		player_cell + Vector2i(1, 0),
		player_cell + Vector2i(-1, 0),
		player_cell + Vector2i(0, 1),
		player_cell + Vector2i(0, -1),
	]

	var best_path: Array[Vector2i] = []
	for candidate in candidates:
		if candidate == grid_position:
			continue
		if not grid_manager.is_in_bounds(candidate):
			continue
		var full_path: Array[Vector2i] = grid_manager.find_path(grid_position, candidate)
		if full_path.is_empty():
			continue
		if best_path.is_empty() or full_path.size() < best_path.size():
			best_path = full_path

	# find_path includes the starting cell (index 0); strip it so "path" only
	# ever lists cells the rat actually moves into.
	var steps: Array[Vector2i] = []
	if best_path.size() > 1:
		steps = best_path.slice(1)

	var truncated: Array[Vector2i] = steps.slice(0, MOVE_RANGE)

	var will_attack: bool = false
	if not truncated.is_empty():
		will_attack = grid_manager.manhattan_distance(truncated.back(), player_cell) == 1

	return {"path": truncated, "will_attack": will_attack, "damage": compute_attack_damage(false)}


## Guarded targets take floored half damage; unguarded targets take the full hit.
func compute_attack_damage(target_guarded: bool) -> int:
	return int(floor(ATTACK_DAMAGE * 0.5)) if target_guarded else ATTACK_DAMAGE
