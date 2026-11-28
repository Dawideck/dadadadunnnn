extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
	var cc := CameraController.new()
	var player_pos := Vector3(2.0, 0.0, 2.0)
	var room_center := Vector3(10.0, 0.0, 6.0)

	h.check(cc.target_position(GameTypes.GameState.EXPLORATION, player_pos, room_center) == player_pos + CameraController.CAMERA_OFFSET, "exploration camera targets the player")
	h.check(cc.target_position(GameTypes.GameState.COMBAT_PLAYER_TURN, player_pos, room_center) == room_center + CameraController.CAMERA_OFFSET, "combat camera targets the active room's center")
	h.check(cc.target_position(GameTypes.GameState.COMBAT_ENEMY_TURN, player_pos, room_center) == room_center + CameraController.CAMERA_OFFSET, "enemy-turn camera also targets the room center")

	h.check(is_equal_approx(cc.target_size(GameTypes.GameState.EXPLORATION), CameraController.EXPLORATION_SIZE), "exploration uses the base ortho size")
	h.check(is_equal_approx(cc.target_size(GameTypes.GameState.COMBAT_PLAYER_TURN), CameraController.COMBAT_SIZE), "combat widens the ortho size to fit the room")

	var stepped := cc.lerp_step(Vector3.ZERO, Vector3(10, 0, 0), 5.0, 1.0)
	h.check(stepped.x > 0.0 and stepped.x < 10.0, "lerp_step moves partway toward the target, never teleports")
	var fully_stepped := cc.lerp_step(Vector3.ZERO, Vector3(10, 0, 0), 5.0, 1000.0)
	h.check(fully_stepped.is_equal_approx(Vector3(10, 0, 0)), "lerp_step clamps to the target, never overshoots")

	cc.free()
	quit(h.finish())
