class_name ProceduralAnimator
extends Node

## Reusable procedural animation component. Every method here is purely
## visual (Tween-driven) — none of it touches grid/game state. Composed onto
## entity scenes (PlayerController, EnemyAI) so T-pose/static Meshy models
## still read as alive without hand-authored animation clips.


## Quick scale pulse in place, meant to be called on BeatManager's `on_beat`
## signal so idle entities visibly breathe in time with the music.
func pulse_on_beat(target: Node3D, scale_amount: float = 0.08) -> void:
	var base_scale: Vector3 = target.scale
	var pulsed_scale: Vector3 = base_scale * (1.0 + scale_amount)
	var tween: Tween = target.create_tween()
	tween.tween_property(target, "scale", pulsed_scale, 0.08)
	tween.tween_property(target, "scale", base_scale, 0.12)


## Moves target from `from` to `to` along a straight line in XZ while its Y
## follows a parabolic arc (see `_arc_height`), for the hop when an entity
## changes grid cells.
func jump_arc(target: Node3D, from: Vector3, to: Vector3, duration: float = 0.3) -> void:
	var peak: float = 0.5
	var tween: Tween = target.create_tween()
	tween.tween_method(
		func(t: float) -> void:
			var current: Vector3 = from.lerp(to, t)
			current.y += _arc_height(t, peak)
			target.position = current,
		0.0,
		1.0,
		duration
	)


## Pure parabola: 0 at t=0 and t=1, `peak` at t=0.5. No node/Tween access —
## this is the one piece of this component that can be unit tested headless.
func _arc_height(t: float, peak: float) -> float:
	return peak * 4.0 * t * (1.0 - t)


## Fast forward-and-back nudge toward `direction`, for melee attack wind-up.
func lunge(target: Node3D, direction: Vector3, distance: float = 0.3, duration: float = 0.15) -> void:
	var base_position: Vector3 = target.position
	var lunge_offset: Vector3 = direction.normalized() * distance
	var lunge_position: Vector3 = base_position + lunge_offset
	var tween: Tween = target.create_tween()
	tween.tween_property(target, "position", lunge_position, duration * 0.5)
	tween.tween_property(target, "position", base_position, duration * 0.5)


## Briefly tints mesh's material `flash_color` then eases back to its
## original color, for taking damage or whiffing a rhythm-critical input.
## Placeholder meshes (BoxMesh/CapsuleMesh built in _build_placeholder) set
## their material directly on the mesh RESOURCE, not as a surface override, so
## get_surface_override_material(0) alone is null for them — falling back to
## get_active_material(0) is required or this silently does nothing useful.
## The active material is duplicated before mutation (it may be shared by the
## mesh resource) and the ORIGINAL override (typically null) is restored once
## the tween finishes, instead of leaving the flash material in place forever.
func damage_flash(mesh: MeshInstance3D, flash_color: Color = Color.RED) -> void:
	var original_override: Material = mesh.get_surface_override_material(0)
	var base_material: Material = original_override if original_override != null else mesh.get_active_material(0)
	if base_material == null:
		return
	var flash_material: StandardMaterial3D = base_material.duplicate() as StandardMaterial3D
	if flash_material == null:
		return
	mesh.set_surface_override_material(0, flash_material)
	var original_color: Color = flash_material.albedo_color
	var tween: Tween = mesh.create_tween()
	tween.tween_property(flash_material, "albedo_color", flash_color, 0.05)
	tween.tween_property(flash_material, "albedo_color", original_color, 0.15)
	tween.finished.connect(func() -> void: mesh.set_surface_override_material(0, original_override))
