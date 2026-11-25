class_name CombatManager
extends Node

## Pure rhythm-outcome resolution. Returns the AP change, updated refund count,
## and whether the action was cancelled. Keys: "ap_delta", "refunds_used", "cancelled".
func resolve_beat_outcome(action_ap_cost: int, hit_rating: GameTypes.HitRating, refunds_used: int) -> Dictionary:
	var ap_delta: int = 0
	var new_refunds_used: int = refunds_used
	var cancelled: bool = false

	match hit_rating:
		GameTypes.HitRating.PERFECT:
			if refunds_used < 2:
				ap_delta = -action_ap_cost + 1
				new_refunds_used = refunds_used + 1
			else:
				ap_delta = -action_ap_cost
		GameTypes.HitRating.GOOD:
			ap_delta = -action_ap_cost
		GameTypes.HitRating.MISS:
			cancelled = true
			ap_delta = -1

	return {"ap_delta": ap_delta, "refunds_used": new_refunds_used, "cancelled": cancelled}
