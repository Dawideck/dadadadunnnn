class_name BeatManager
extends Node

signal beat_hit(beat_index: int)
signal hit_evaluated(rating: GameTypes.HitRating, deviation_ms: float)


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
