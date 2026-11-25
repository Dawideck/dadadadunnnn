extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	var bm := BeatManager.new()
	h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(0.0), 0.0), "on-beat at t=0 has 0 deviation")
	h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(GameTypes.BEAT_INTERVAL), 0.0), "on-beat at t=interval has 0 deviation")
	h.check(is_equal_approx(bm.get_deviation_to_nearest_beat_ms(GameTypes.BEAT_INTERVAL / 2.0), (GameTypes.BEAT_INTERVAL / 2.0) * 1000.0), "halfway between beats is max deviation")
	h.check(bm.evaluate_hit(0.0) == GameTypes.HitRating.PERFECT, "0ms is PERFECT")
	h.check(bm.evaluate_hit(110.0) == GameTypes.HitRating.PERFECT, "110ms boundary is PERFECT")
	h.check(bm.evaluate_hit(110.1) == GameTypes.HitRating.GOOD, "110.1ms is GOOD")
	h.check(bm.evaluate_hit(220.0) == GameTypes.HitRating.GOOD, "220ms boundary is GOOD")
	h.check(bm.evaluate_hit(220.1) == GameTypes.HitRating.MISS, "220.1ms is MISS")
	bm.free()
	quit(h.finish())
