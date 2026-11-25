class_name GridEntity
extends Node3D

## Grid-position state + tweened visual movement, nothing else. Per the project's
## core architectural rule: grid_position (Vector2i) is the authoritative logical
## state consumed immediately by pathfinding/occupancy/combat-range code. The
## node's Vector3 `position` is purely a visual representation animated by a
## Tween; it is deliberately decoupled from grid_position so later game logic
## never has to wait on a visual slide to read the real cell.

var grid_position: Vector2i = Vector2i.ZERO

## First MeshInstance3D found under this entity's visual root (placeholder or
## loaded .glb), set by PlayerController/EnemyAI's _ready() via
## _find_first_mesh_instance. Lets main.gd call ProceduralAnimator.damage_flash
## on the right node without assuming a fixed child path into either the
## procedural placeholder or an arbitrary Meshy .glb's node structure.
var visual_mesh: MeshInstance3D

var _move_tween: Tween


## Recursively finds the first MeshInstance3D under `node` (depth-first,
## including `node` itself). Returns null if none exists.
func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var found: MeshInstance3D = _find_first_mesh_instance(child)
		if found != null:
			return found
	return null


## Sets grid_position instantly (before anything else happens), then tweens the
## node's visual position to the target cell's world position over `duration`
## seconds. Logic reading grid_position right after this call sees the new cell
## immediately, regardless of how long the visual tween takes to finish.
##
## Also snaps the entity's facing to the direction of this move, instantly, in
## the same frame the move starts (not animated/tweened). GDD §6 specifies the
## Meshy export's front as local -Z, but in practice the current warrior/rat
## models face +Z instead -- `use_model_front: true` below is exactly the
## 180-degree correction for that, so this still reads as "face the direction
## you're walking" regardless of which way a given asset was actually modeled.
func move_to(target_cell: Vector2i, grid_manager: GridManager, duration: float = 0.3) -> void:
	var previous_cell: Vector2i = grid_position
	grid_position = target_cell

	var delta: Vector2i = target_cell - previous_cell
	if delta != Vector2i.ZERO:
		var direction: Vector3 = Vector3(delta.x, 0.0, delta.y)
		basis = Basis.looking_at(direction, Vector3.UP, true)

	var target_world: Vector3 = grid_manager.grid_to_world(target_cell)

	var animator: ProceduralAnimator = get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if animator != null:
		animator.jump_arc(self, position, target_world, duration)
		return

	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()

	_move_tween = create_tween()
	_move_tween.tween_property(self, "position", target_world, duration)
