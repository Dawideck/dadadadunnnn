extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	h.check(ResourceLoader.exists("res://scenes/ui/main_menu.tscn"), "the main menu scene file exists")
	h.check(ResourceLoader.exists(MainMenu.MAIN_SCENE_PATH), "MainMenu's Start Run target (the dungeon scene) exists on disk")
	h.check(MainMenu.MAIN_SCENE_PATH == "res://scenes/main.tscn", "Start Run loads the dungeon's main scene")
	h.check(ResourceLoader.exists(CombatHUD.MAIN_MENU_SCENE_PATH), "CombatHUD's return-to-menu target exists on disk")
	h.check(CombatHUD.MAIN_MENU_SCENE_PATH == "res://scenes/ui/main_menu.tscn", "Victory/Defeat's 'Menu Główne' button targets the main menu scene")
	quit(h.finish())
