class_name PlayerController
extends GridEntity

## The warrior. Owns stats, damage/heal/AP bookkeeping only — no combat-flow
## state machine or input handling (that belongs to CombatManager/PlayerController's
## later collaborators). CombatManager drives turn transitions by calling the
## methods below at the appropriate points.

var max_hp: int = 30
var current_hp: int = 30
var max_ap: int = 4
var current_ap: int = 4
var refunds_used: int = 0
var guarded: bool = false
var potion_charges: int = 1


func _ready() -> void:
	var visual: Node3D = ModelLoader.load_or_placeholder(
		"res://assets/models/warrior.glb",
		_build_placeholder
	)
	add_child(visual)
	visual_mesh = _find_first_mesh_instance(visual)


## Procedural voxel placeholder: a capsule "body" on a small box "base", used
## until warrior.glb is dropped into res://assets/models/.
func _build_placeholder() -> Node3D:
	var root: Node3D = Node3D.new()

	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.2, 0.45, 0.85)

	var capsule: MeshInstance3D = MeshInstance3D.new()
	var capsule_mesh: CapsuleMesh = CapsuleMesh.new()
	capsule_mesh.radius = 0.3
	capsule_mesh.height = 1.2
	capsule_mesh.material = material
	capsule.mesh = capsule_mesh
	capsule.position = Vector3(0, 0.6, 0)
	root.add_child(capsule)

	return root


## Resets AP/refunds at the start of a new player turn. Deliberately does NOT
## touch `guarded` — CombatManager clears that explicitly (see clear_guard)
## at a separate, earlier call site so GUARDED visibly survives the enemy turn.
func reset_turn() -> void:
	current_ap = max_ap
	refunds_used = 0


## Clears the GUARDED flag. Called explicitly by CombatManager at the start of
## the player's turn — one call site before reset_turn() — never from inside
## take_damage, so GUARDED persists across every hit taken during the
## intervening enemy turn.
func clear_guard() -> void:
	guarded = false


## Applies damage, halved (rounded down) while guarded. Never clears guarded.
func take_damage(amount: int) -> void:
	var final_amount: int = int(floor(amount * 0.5)) if guarded else amount
	current_hp = max(0, current_hp - final_amount)


## Heals, clamped to max_hp.
func heal(amount: int) -> void:
	current_hp = min(max_hp, current_hp + amount)


## Spends AP, clamped to 0.
func spend_ap(amount: int) -> void:
	current_ap = max(0, current_ap - amount)


## Grants AP, clamped to max_ap.
func gain_ap(amount: int) -> void:
	current_ap = min(max_ap, current_ap + amount)


## Grants potion charges, mirroring gain_ap's style.
func gain_potion(amount: int = 1) -> void:
	potion_charges += amount
