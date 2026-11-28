class_name EnemyEntity
extends GridEntity

## Shared contract for every enemy type. Owns the HP/ranged state that
## CombatManager reads uniformly, and a plan_turn() virtual so the turn loop can
## call any enemy polymorphically. Concrete enemies (EnemyAI, later
## ZombieMageAI) override plan_turn() and set their own stats; nothing here
## applies movement or damage on its own.

## Defaults are deliberately minimal: a subclass that forgets to set its stats
## shows up as a 1-HP enemy in play rather than silently inheriting another
## enemy's numbers.
var max_hp: int = 1
var current_hp: int = 1
var is_ranged: bool = false


## Reduces current_hp by amount, clamped at 0 so overkill never produces a
## negative HP value that UI and death checks would have to special-case.
func take_damage(amount: int) -> void:
	current_hp = maxi(current_hp - amount, 0)


## Virtual turn decision. The base returns an idle plan (no movement, no
## attack, zero damage). `room` is optional: enemies that need room geometry
## (e.g. ranged line-of-sight) read it, melee enemies ignore it, and keeping it
## in the signature lets CombatManager call every enemy the same way.
func plan_turn(player_cell: Vector2i, grid_manager: GridManager, room: RoomData = null) -> Dictionary:
	return {"path": [] as Array[Vector2i], "will_attack": false, "damage": 0}
