class_name CameraController
extends Node

## Frames the orthographic isometric camera: follows the player while exploring
## and pans to the active room's center (with a wider ortho size) during combat.
## The three math methods are pure and headless-testable; apply() is the only
## method that touches a live Camera3D and is driven from main.gd.

const CAMERA_OFFSET: Vector3 = Vector3(8.0, 8.0, 8.0)
const EXPLORATION_SIZE: float = 11.0
const COMBAT_SIZE: float = 12.5
const FOLLOW_SPEED: float = 5.0

## Camera3D the caller assigns; apply() writes position and size to it.
var camera: Camera3D = null


## World-space camera position the rig should drift toward for the given state.
func target_position(state: GameTypes.GameState, player_world_pos: Vector3, room_center_world: Vector3) -> Vector3:
	if state == GameTypes.GameState.EXPLORATION:
		return player_world_pos + CAMERA_OFFSET
	return room_center_world + CAMERA_OFFSET


## Orthographic size the camera should converge to for the given state.
func target_size(state: GameTypes.GameState) -> float:
	if state == GameTypes.GameState.EXPLORATION:
		return EXPLORATION_SIZE
	return COMBAT_SIZE


## Frame-rate-independent exponential follow toward target. The step weight
## 1 - exp(-speed * delta) is always in [0, 1), so the result never overshoots
## and approaches target exactly for very large delta.
func lerp_step(current: Vector3, target: Vector3, speed: float, delta: float) -> Vector3:
	return current.lerp(target, _follow_weight(speed, delta))


## Advances the assigned camera one frame toward the state's framing. No-op if no camera is set.
func apply(state: GameTypes.GameState, player_world_pos: Vector3, room_center_world: Vector3, delta: float) -> void:
	if camera == null:
		return
	var weight: float = _follow_weight(FOLLOW_SPEED, delta)
	camera.position = camera.position.lerp(target_position(state, player_world_pos, room_center_world), weight)
	camera.size = lerpf(camera.size, target_size(state), weight)


func _follow_weight(speed: float, delta: float) -> float:
	return 1.0 - exp(-maxf(speed * delta, 0.0))
