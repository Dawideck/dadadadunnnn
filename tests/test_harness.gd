class_name TestHarness
extends RefCounted

## Minimal headless test helper. Compose it from a SceneTree test script:
##   extends SceneTree
##   const TestHarness = preload("res://tests/test_harness.gd")
##   var h := TestHarness.new()
##   func _init() -> void:
##       h.check(1 + 1 == 2, "math works")
##       quit(h.finish())

var failures: int = 0
var passes: int = 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


## Prints a summary and returns the process exit code (0 = all passed, 1 = any failure).
func finish() -> int:
	print("RESULT: %d passed, %d failed" % [passes, failures])
	return 1 if failures > 0 else 0
