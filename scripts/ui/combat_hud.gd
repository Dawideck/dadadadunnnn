class_name CombatHUD
extends Control

## Pure display layer for the player-vs-dungeon encounter. Every label/bar/
## button update happens inside a signal handler wired by connect_to_managers()
## — this node never polls CombatManager/BeatManager state in _process(). It
## reads PlayerController/EnemyEntity fields only to render them; it holds no
## combat math of its own (AP costs, damage, hit-rating logic all stay in
## CombatManager/BeatManager — this file only calls their small public API:
## select_action()/end_player_turn()).

@onready var _turn_counter_label: Label = %TurnCounterLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _bpm_label: Label = %BpmLabel
@onready var _room_label: Label = %RoomLabel
@onready var _hp_label: Label = %HpLabel
@onready var _hp_bar: ProgressBar = %HpBar
@onready var _ap_label: Label = %ApLabel
@onready var _ap_pips: HBoxContainer = %ApPips
@onready var _guarded_label: Label = %GuardedLabel
@onready var _right_panel: VBoxContainer = %RightPanel
@onready var _enemy_list: VBoxContainer = %EnemyList
@onready var _context_hint_label: Label = %ContextHintLabel
@onready var _attack_button: Button = %AttackButton
@onready var _defend_button: Button = %DefendButton
@onready var _spell_button: Button = %SpellButton
@onready var _item_button: Button = %ItemButton
@onready var _end_turn_button: Button = %EndTurnButton
@onready var _end_panel: Panel = %EndPanel
@onready var _result_label: Label = %ResultLabel
@onready var _replay_button: Button = %ReplayButton
@onready var _main_menu_button: Button = %MainMenuButton
@onready var _hint_revert_timer: Timer = %HintRevertTimer

## Victory/Defeat's "return to menu" target. change_scene_to_file discards
## this whole scene tree (BeatManager, CombatManager, every entity), so no
## combat/dungeon state survives into the next "Zacznij Rozgrywkę".
const MAIN_MENU_SCENE_PATH: String = "res://scenes/ui/main_menu.tscn"

var _combat_manager: CombatManager
var _beat_manager: BeatManager
var _turn_count: int = 0
var _combat_announced: bool = false
## Count of room_cleared signals received so far -- the final room never
## emits room_cleared (it ends in combat_ended(true)/VICTORY instead), so
## this tops out at GameTypes.ROOM_COUNT - 1 and the room label's "N/4"
## correctly reaches N == 4 while fighting the last room.
var _rooms_cleared: int = 0


func _ready() -> void:
	_replay_button.pressed.connect(_on_replay_pressed)
	_main_menu_button.pressed.connect(_on_main_menu_pressed)
	_attack_button.pressed.connect(_on_attack_pressed)
	_defend_button.pressed.connect(_on_defend_pressed)
	_spell_button.pressed.connect(_on_spell_pressed)
	_item_button.pressed.connect(_on_item_pressed)
	_end_turn_button.pressed.connect(_on_end_turn_pressed)
	_hint_revert_timer.timeout.connect(_on_hint_revert_timeout)
	_right_panel.visible = false
	_end_panel.visible = false
	_guarded_label.visible = false


## Wires every manager signal this HUD displays to its internal _on_* handlers.
## Call once after both managers exist; nothing is polled afterward.
func connect_to_managers(combat_manager: CombatManager, beat_manager: BeatManager) -> void:
	_combat_manager = combat_manager
	_beat_manager = beat_manager
	_combat_manager.state_changed.connect(_on_state_changed)
	_combat_manager.turn_phase_changed.connect(_on_turn_phase_changed)
	_combat_manager.action_resolved.connect(_on_action_resolved)
	_combat_manager.combat_ended.connect(_on_combat_ended)
	_combat_manager.room_cleared.connect(_on_room_cleared)
	_beat_manager.beat_hit.connect(_on_beat_hit)
	_beat_manager.hit_evaluated.connect(_on_hit_evaluated)
	_refresh_all()


func _on_state_changed(new_state: GameTypes.GameState) -> void:
	var announce_combat_start: bool = false
	if new_state == GameTypes.GameState.COMBAT_PLAYER_TURN:
		_turn_count += 1
		_right_panel.visible = true
		if not _combat_announced:
			_combat_announced = true
			announce_combat_start = true
	elif new_state == GameTypes.GameState.EXPLORATION:
		_turn_count = 0
		_right_panel.visible = false
		_combat_announced = false
	_mode_label.text = _mode_text(new_state)
	_turn_counter_label.text = ("Tura: %d" % _turn_count) if _turn_count > 0 else "Tura: -"
	_update_action_buttons_enabled()
	_refresh_player_stats()
	_refresh_enemy_list()
	# Transient combat-start announcement per GDD §4.1; the next phase-driven
	# hint update (turn_phase_changed/action_resolved/etc.) naturally overwrites it.
	_context_hint_label.text = "WALKA!" if announce_combat_start else _context_hint_text()


func _on_turn_phase_changed(_new_phase: GameTypes.PlayerTurnPhase) -> void:
	_update_action_buttons_enabled()
	_context_hint_label.text = _context_hint_text()


func _on_action_resolved(_rating: GameTypes.HitRating, _action: GameTypes.ActionType) -> void:
	_refresh_player_stats()
	_refresh_enemy_list()
	_update_action_buttons_enabled()


func _on_combat_ended(victory: bool) -> void:
	_end_panel.visible = true
	_result_label.text = "ZWYCIĘSTWO!" if victory else "PORAŻKA..."
	_update_action_buttons_enabled()


## Surfaces the room-cleared heal/door-unlock as a transient message and
## advances the "Pokój: N/4" counter -- the dungeon-wide VICTORY case bypasses
## this entirely (see _on_combat_ended), so _rooms_cleared only ever counts
## non-final rooms.
func _on_room_cleared(_room_id: int) -> void:
	_rooms_cleared += 1
	_refresh_room_label()


## No label here is tied to the raw beat itself (that pulse lives in
## RhythmBarUI) — the BPM label gets a small flash so the HUD still visibly
## breathes in time with the metronome.
func _on_beat_hit(_beat_index: int) -> void:
	_bpm_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	var tween: Tween = create_tween()
	tween.tween_property(_bpm_label, "modulate", Color(0.7, 0.7, 0.7, 1.0), 0.15)


func _on_hit_evaluated(rating: GameTypes.HitRating, _deviation_ms: float) -> void:
	_context_hint_label.text = _hit_rating_text(rating)
	_hint_revert_timer.start()


func _on_hint_revert_timeout() -> void:
	_context_hint_label.text = _context_hint_text()


func _on_replay_pressed() -> void:
	get_tree().reload_current_scene()


func _on_main_menu_pressed() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func _on_attack_pressed() -> void:
	if _combat_manager != null:
		_combat_manager.select_action(GameTypes.ActionType.ATTACK)


func _on_defend_pressed() -> void:
	if _combat_manager != null:
		_combat_manager.select_action(GameTypes.ActionType.DEFEND)


func _on_spell_pressed() -> void:
	if _combat_manager != null:
		_combat_manager.select_action(GameTypes.ActionType.SPELL)


func _on_item_pressed() -> void:
	if _combat_manager != null:
		_combat_manager.select_action(GameTypes.ActionType.ITEM)


func _on_end_turn_pressed() -> void:
	if _combat_manager != null:
		_combat_manager.end_player_turn()


func _refresh_all() -> void:
	_mode_label.text = _mode_text(_combat_manager.state)
	_refresh_player_stats()
	_refresh_enemy_list()
	_refresh_room_label()
	_update_action_buttons_enabled()
	_context_hint_label.text = _context_hint_text()


## Public hook for events this HUD doesn't learn about via a manager signal
## (e.g. main.gd granting a potion from an exploration pickup) — re-renders
## exactly what _on_action_resolved/_on_state_changed already render.
func refresh_player_stats() -> void:
	_refresh_player_stats()


## Public hook for a one-off transient announcement (e.g. "POKÓJ OCZYSZCZONY!
## +6 HP") driven from outside this HUD's own signal handlers. Reuses the same
## hint-revert timer as _on_hit_evaluated's PERFECT/GOOD/MISS flash.
func show_message(text: String) -> void:
	_context_hint_label.text = text
	_hint_revert_timer.start()


func _refresh_player_stats() -> void:
	var player: PlayerController = _combat_manager.player
	if player == null:
		return
	_hp_label.text = "HP: %d/%d" % [player.current_hp, player.max_hp]
	_hp_bar.max_value = player.max_hp
	_hp_bar.value = player.current_hp
	_ap_label.text = "AP: %d/%d" % [player.current_ap, player.max_ap]
	_update_ap_pips(player.current_ap, player.max_ap)
	_guarded_label.visible = player.guarded
	_item_button.text = "[4] Mikstura (1 AP, x%d)" % player.potion_charges


## Rebuilds the scrollable enemy roster from scratch every call (mirrors
## _update_ap_pips' own rebuild-from-scratch style below) — cheap enough for
## this PoC's handful of enemies per room, and avoids tracking per-enemy rows
## across kills/room transitions. Dead enemies (current_hp <= 0) are skipped
## entirely so corpses stop appearing in the HUD list.
func _refresh_enemy_list() -> void:
	if _enemy_list == null:
		return
	for child in _enemy_list.get_children():
		child.queue_free()
	for enemy: EnemyEntity in _combat_manager.active_enemies:
		if enemy.current_hp <= 0:
			continue
		_enemy_list.add_child(_build_enemy_row(enemy))


func _build_enemy_row(enemy: EnemyEntity) -> VBoxContainer:
	var row := VBoxContainer.new()

	var name_label := Label.new()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_label.text = _enemy_display_name(enemy)
	row.add_child(name_label)

	var hp_label := Label.new()
	hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hp_label.text = "HP: %d/%d" % [enemy.current_hp, enemy.max_hp]
	row.add_child(hp_label)

	var hp_bar := ProgressBar.new()
	hp_bar.max_value = enemy.max_hp
	hp_bar.value = enemy.current_hp
	hp_bar.show_percentage = false
	row.add_child(hp_bar)

	return row


func _enemy_display_name(enemy: EnemyEntity) -> String:
	if enemy is ZombieMageAI:
		return "Zombi Mag"
	if enemy is EnemyAI:
		return "Szczur"
	return "Wróg"


func _refresh_room_label() -> void:
	var current_room: int = mini(_rooms_cleared + 1, GameTypes.ROOM_COUNT)
	_room_label.text = "Pokój: %d/%d" % [current_room, GameTypes.ROOM_COUNT]


func _update_ap_pips(current_ap: int, max_ap: int) -> void:
	for child in _ap_pips.get_children():
		child.queue_free()
	for i in range(max_ap):
		var pip: ColorRect = ColorRect.new()
		pip.custom_minimum_size = Vector2(16, 16)
		pip.color = Color(0.95, 0.8, 0.2) if i < current_ap else Color(0.25, 0.25, 0.25)
		_ap_pips.add_child(pip)


func _update_action_buttons_enabled() -> void:
	if _combat_manager == null:
		return
	var player: PlayerController = _combat_manager.player
	var in_action_phase: bool = _combat_manager.state == GameTypes.GameState.COMBAT_PLAYER_TURN \
			and _combat_manager.turn_phase == GameTypes.PlayerTurnPhase.SELECTING_ACTION
	_attack_button.disabled = not in_action_phase
	_defend_button.disabled = not in_action_phase
	_spell_button.disabled = not in_action_phase
	_item_button.disabled = not in_action_phase or player == null or player.potion_charges <= 0
	_end_turn_button.disabled = _combat_manager.state != GameTypes.GameState.COMBAT_PLAYER_TURN


func _mode_text(state: GameTypes.GameState) -> String:
	match state:
		GameTypes.GameState.EXPLORATION:
			return "Eksploracja"
		GameTypes.GameState.COMBAT_PLAYER_TURN:
			return "Twoja tura"
		GameTypes.GameState.COMBAT_ENEMY_TURN:
			return "Tura przeciwnika"
		GameTypes.GameState.VICTORY:
			return "Zwycięstwo"
		GameTypes.GameState.DEFEAT:
			return "Porażka"
	return ""


func _context_hint_text() -> String:
	if _combat_manager == null:
		return ""
	match _combat_manager.state:
		GameTypes.GameState.EXPLORATION:
			return "Eksploruj pokoje w poszukiwaniu wrogów."
		GameTypes.GameState.COMBAT_ENEMY_TURN:
			return "Tura przeciwnika..."
		GameTypes.GameState.VICTORY:
			return "Zwycięstwo!"
		GameTypes.GameState.DEFEAT:
			return "Porażka..."
		GameTypes.GameState.COMBAT_PLAYER_TURN:
			match _combat_manager.turn_phase:
				GameTypes.PlayerTurnPhase.SELECTING_ACTION:
					return "Wybierz akcję: [1]-[4], albo [E] by zakończyć turę."
				GameTypes.PlayerTurnPhase.SELECTING_TARGET:
					return "Wybierz cel na siatce."
				GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM:
					return "Zatwierdź w rytm!"
	return ""


func _hit_rating_text(rating: GameTypes.HitRating) -> String:
	match rating:
		GameTypes.HitRating.PERFECT:
			return "PERFECT!"
		GameTypes.HitRating.GOOD:
			return "GOOD"
		GameTypes.HitRating.MISS:
			return "MISS"
	return ""
