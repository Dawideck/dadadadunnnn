class_name GridEntity
extends Node3D

## Grid-position state + tweened visual movement, nothing else. Per the project's
## core architectural rule: grid_position (Vector2i) is the authoritative logical
## state consumed immediately by pathfinding/occupancy/combat-range code. The
## node's Vector3 `position` is purely a visual representation animated by a
## Tween; it is deliberately decoupled from grid_position so later game logic
## never has to wait on a visual slide to read the real cell.

var grid_position: Vector2i = Vector2i.ZERO

var _move_tween: Tween


## Sets grid_position instantly (before anything else happens), then tweens the
## node's visual position to the target cell's world position over `duration`
## seconds. Logic reading grid_position right after this call sees the new cell
## immediately, regardless of how long the visual tween takes to finish.
func move_to(target_cell: Vector2i, grid_manager: GridManager, duration: float = 0.3) -> void:
	grid_position = target_cell

	var target_world: Vector3 = grid_manager.grid_to_world(target_cell)

	var animator: ProceduralAnimator = get_node_or_null("ProceduralAnimator") as ProceduralAnimator
	if animator != null:
		animator.jump_arc(self, position, target_world, duration)
		return

	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()

	_move_tween = create_tween()
	_move_tween.tween_property(self, "position", target_world, duration)
