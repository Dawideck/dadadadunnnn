extends SceneTree

const TestHarness = preload("res://tests/test_harness.gd")

var h := TestHarness.new()


func _init() -> void:
	# ProceduralAnimator._arc_height (Task 7) -------------------------------
	var anim := ProceduralAnimator.new()
	h.check(is_equal_approx(anim._arc_height(0.0, 1.0), 0.0), "arc height is 0 at t=0")
	h.check(is_equal_approx(anim._arc_height(1.0, 1.0), 0.0), "arc height is 0 at t=1")
	h.check(is_equal_approx(anim._arc_height(0.5, 1.0), 1.0), "arc height is peak at t=0.5")
	anim.free()

	quit(h.finish())
