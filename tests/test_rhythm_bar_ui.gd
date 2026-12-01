extends SceneTree
const TestHarness = preload("res://tests/test_harness.gd")
var h := TestHarness.new()

func _init() -> void:
	var bar := RhythmBarUI.new()

	h.check(not bar.should_be_visible(GameTypes.GameState.EXPLORATION), "hidden during exploration")
	h.check(bar.should_be_visible(GameTypes.GameState.COMBAT_PLAYER_TURN), "visible during the player's turn")
	h.check(bar.should_be_visible(GameTypes.GameState.COMBAT_ENEMY_TURN), "visible during the enemy's turn")
	h.check(not bar.should_be_visible(GameTypes.GameState.VICTORY), "hidden on victory")
	h.check(not bar.should_be_visible(GameTypes.GameState.DEFEAT), "hidden on defeat")

	bar.free()
	quit(h.finish())
