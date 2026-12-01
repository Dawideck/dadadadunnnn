class_name RhythmBarUI
extends Control

## Always-on beat metronome display plus the rhythm "confirm window" overlay.
##
## Design choice: two separate connect_* entry points. connect_to_beat_manager()
## wires the raw-beat pulse and the PERFECT/GOOD/MISS result text (both owned
## by BeatManager's signals), while connect_to_combat_manager() wires only
## turn_phase_changed. This keeps RhythmBarUI able to brighten its own confirm
## window without requiring CombatHUD to relay anything to it — the composition
## root (main scene script) calls both connect_* methods directly. No field is
## ever polled in _process(); every update happens inside a signal handler.
##
## "Brightens on AWAITING_BEAT_CONFIRM" is implemented by: (1) showing the gold
## PerfectZone and lighter GoodZone overlay children, sized as fractions of the
## bar width derived from GameTypes.PERFECT_WINDOW_MS/GOOD_WINDOW_MS against one
## full beat interval, and (2) switching the pulse indicator's base color from a
## dim gray to bright white.
##
## The whole bar is only relevant while CombatManager is mid-encounter, so
## connect_to_combat_manager() also wires state_changed to should_be_visible()
## — a pure method so headless tests can exercise it against every
## GameTypes.GameState value without a live scene tree.

@onready var _pulse_indicator: ColorRect = %PulseIndicator
@onready var _good_zone: ColorRect = %GoodZone
@onready var _perfect_zone: ColorRect = %PerfectZone
@onready var _rating_label: Label = %RatingLabel
@onready var _rating_revert_timer: Timer = %RatingRevertTimer

const PULSE_DIM_COLOR: Color = Color(0.5, 0.5, 0.6, 1.0)
const PULSE_BRIGHT_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)


func _ready() -> void:
	_rating_revert_timer.timeout.connect(_on_rating_revert_timeout)
	_good_zone.visible = false
	_perfect_zone.visible = false
	_rating_label.text = ""
	_pulse_indicator.color = PULSE_DIM_COLOR
	_size_confirm_zones()


## Wires the raw-beat pulse and hit-rating text to BeatManager's signals.
func connect_to_beat_manager(beat_manager: BeatManager) -> void:
	beat_manager.beat_hit.connect(_on_beat_hit)
	beat_manager.hit_evaluated.connect(_on_hit_evaluated)


## Wires turn_phase_changed (confirm-window overlay brightens exactly when
## CombatManager enters AWAITING_BEAT_CONFIRM) and state_changed (the bar
## itself only shows during a COMBAT_* state).
func connect_to_combat_manager(combat_manager: CombatManager) -> void:
	combat_manager.turn_phase_changed.connect(_on_turn_phase_changed)
	combat_manager.state_changed.connect(_on_state_changed)
	visible = should_be_visible(combat_manager.state)


func _on_beat_hit(_beat_index: int) -> void:
	_pulse_indicator.modulate = Color(1.5, 1.5, 1.5, 1.0)
	var tween: Tween = create_tween()
	tween.tween_property(_pulse_indicator, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.2)


## True while the rhythm bar is relevant, i.e. CombatManager is mid-encounter
## (either side's turn) rather than exploring or showing a victory/defeat screen.
func should_be_visible(state: GameTypes.GameState) -> bool:
	return state == GameTypes.GameState.COMBAT_PLAYER_TURN \
			or state == GameTypes.GameState.COMBAT_ENEMY_TURN


func _on_state_changed(new_state: GameTypes.GameState) -> void:
	visible = should_be_visible(new_state)


func _on_turn_phase_changed(new_phase: GameTypes.PlayerTurnPhase) -> void:
	var awaiting_confirm: bool = new_phase == GameTypes.PlayerTurnPhase.AWAITING_BEAT_CONFIRM
	_good_zone.visible = awaiting_confirm
	_perfect_zone.visible = awaiting_confirm
	_pulse_indicator.color = PULSE_BRIGHT_COLOR if awaiting_confirm else PULSE_DIM_COLOR


func _on_hit_evaluated(rating: GameTypes.HitRating, _deviation_ms: float) -> void:
	match rating:
		GameTypes.HitRating.PERFECT:
			_rating_label.text = "PERFECT"
			_rating_label.modulate = Color(1.0, 0.85, 0.2, 1.0)
		GameTypes.HitRating.GOOD:
			_rating_label.text = "GOOD"
			_rating_label.modulate = Color(0.6, 0.9, 0.5, 1.0)
		GameTypes.HitRating.MISS:
			_rating_label.text = "MISS"
			_rating_label.modulate = Color(0.9, 0.3, 0.3, 1.0)
	_rating_revert_timer.start()


func _on_rating_revert_timeout() -> void:
	_rating_label.text = ""


## Sizes the gold PERFECT zone and lighter GOOD zone as fractions of the bar's
## width, derived from GameTypes.PERFECT_WINDOW_MS/GOOD_WINDOW_MS measured
## against one full beat interval. Pure display sizing — it reuses the
## existing constants rather than re-deriving the hit-rating math itself,
## which stays in BeatManager.evaluate_hit().
func _size_confirm_zones() -> void:
	var beat_interval_ms: float = GameTypes.BEAT_INTERVAL * 1000.0
	var good_fraction: float = clampf((2.0 * GameTypes.GOOD_WINDOW_MS) / beat_interval_ms, 0.0, 1.0)
	var perfect_fraction: float = clampf((2.0 * GameTypes.PERFECT_WINDOW_MS) / beat_interval_ms, 0.0, good_fraction)

	_good_zone.anchor_left = 0.5 - good_fraction / 2.0
	_good_zone.anchor_right = 0.5 + good_fraction / 2.0
	_perfect_zone.anchor_left = 0.5 - perfect_fraction / 2.0
	_perfect_zone.anchor_right = 0.5 + perfect_fraction / 2.0
