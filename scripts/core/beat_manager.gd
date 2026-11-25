class_name BeatManager
extends Node

signal beat_hit(beat_index: int)
signal hit_evaluated(rating: GameTypes.HitRating, deviation_ms: float)

const MIX_RATE_HZ: float = 44100.0
const GENERATOR_BUFFER_LENGTH_SEC: float = 0.1
const CLICK_DURATION_SEC: float = 0.03
const CLICK_FREQUENCY_HZ: float = 1760.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _is_running: bool = false
var _last_beat_index: int = -1
var _frames_until_next_click: int = 0
var _click_frames_remaining: int = 0
var _click_length_frames: int = 0


func _ready() -> void:
	set_process(false)


## Builds the AudioStreamGenerator-backed metronome player and starts emitting beat_hit.
func start() -> void:
	if _is_running:
		return

	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE_HZ
	generator.buffer_length = GENERATOR_BUFFER_LENGTH_SEC

	_player = AudioStreamPlayer.new()
	_player.stream = generator
	_player.bus = "Master"
	add_child(_player)
	_player.play()

	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	_click_length_frames = int(CLICK_DURATION_SEC * MIX_RATE_HZ)
	_frames_until_next_click = 0
	_click_frames_remaining = 0
	_last_beat_index = -1
	_is_running = true
	set_process(true)
	_fill_buffer()


## Stops the metronome and tears down the audio player.
func stop() -> void:
	if not _is_running:
		return
	_is_running = false
	set_process(false)
	if _player != null:
		_player.stop()
		_player.queue_free()
	_player = null
	_playback = null


## Current song position in milliseconds, synced to the audio hardware clock rather than
## _process delta-accumulation: playback position of the last mixed buffer, plus time elapsed
## since that mix, minus the output latency of the audio device.
func get_song_position_ms() -> float:
	if _player == null or not _is_running:
		return 0.0
	var song_position_sec: float = _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return song_position_sec * 1000.0


## Evaluates a rhythm_confirm input against the audio-synced clock and emits hit_evaluated.
func confirm_beat() -> GameTypes.HitRating:
	var song_position_sec: float = get_song_position_ms() / 1000.0
	var deviation_ms: float = get_deviation_to_nearest_beat_ms(song_position_sec)
	var rating: GameTypes.HitRating = evaluate_hit(deviation_ms)
	hit_evaluated.emit(rating, deviation_ms)
	return rating


## Distance in milliseconds from song_position_sec to the nearest beat. Always >= 0.
func get_deviation_to_nearest_beat_ms(song_position_sec: float) -> float:
	var phase: float = fmod(song_position_sec, GameTypes.BEAT_INTERVAL)
	if phase < 0.0:
		phase += GameTypes.BEAT_INTERVAL
	var distance_sec: float = minf(phase, GameTypes.BEAT_INTERVAL - phase)
	return distance_sec * 1000.0


func evaluate_hit(deviation_ms: float) -> GameTypes.HitRating:
	if deviation_ms <= GameTypes.PERFECT_WINDOW_MS:
		return GameTypes.HitRating.PERFECT
	if deviation_ms <= GameTypes.GOOD_WINDOW_MS:
		return GameTypes.HitRating.GOOD
	return GameTypes.HitRating.MISS


## Detects audio-clock beat-boundary crossings each frame (never the source of the clock
## itself) and refills the generator buffer so the metronome click keeps playing.
func _process(_delta: float) -> void:
	if not _is_running:
		return
	_fill_buffer()
	var song_position_sec: float = get_song_position_ms() / 1000.0
	var current_beat_index: int = int(floor(song_position_sec / GameTypes.BEAT_INTERVAL))
	if current_beat_index != _last_beat_index:
		_last_beat_index = current_beat_index
		beat_hit.emit(current_beat_index)


## Pushes a decaying sine-wave click once per BEAT_INTERVAL into the generator's ring buffer.
func _fill_buffer() -> void:
	if _playback == null:
		return
	var click_interval_frames: int = int(GameTypes.BEAT_INTERVAL * MIX_RATE_HZ)
	var frames_available: int = _playback.get_frames_available()
	for _i in range(frames_available):
		var sample: float = 0.0
		if _click_frames_remaining > 0:
			var elapsed_sec: float = float(_click_length_frames - _click_frames_remaining) / MIX_RATE_HZ
			var envelope: float = float(_click_frames_remaining) / float(_click_length_frames)
			sample = sin(TAU * CLICK_FREQUENCY_HZ * elapsed_sec) * envelope
			_click_frames_remaining -= 1
		_playback.push_frame(Vector2(sample, sample))
		_frames_until_next_click -= 1
		if _frames_until_next_click <= 0:
			_frames_until_next_click = click_interval_frames
			_click_frames_remaining = _click_length_frames
