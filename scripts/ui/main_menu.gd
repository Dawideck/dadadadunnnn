class_name MainMenu
extends Control

## The game's boot screen (project.godot's run/main_scene). "Start Run"
## always boots a brand-new dungeon encounter by loading scenes/main.tscn --
## main.gd's _ready() rebuilds the DungeonManager/GridManager/entities from
## scratch each time that scene is instanced, so swapping to it here is
## sufficient to guarantee no state survives from any previous run.

const MAIN_SCENE_PATH: String = "res://scenes/main.tscn"

@onready var _start_button: Button = %StartButton
@onready var _quit_button: Button = %QuitButton


func _ready() -> void:
	_start_button.pressed.connect(_on_start_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _on_quit_pressed() -> void:
	get_tree().quit()
