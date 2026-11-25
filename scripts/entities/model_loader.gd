class_name ModelLoader
extends RefCounted


## Returns the Meshy .glb instanced as a Node3D when it exists on disk,
## otherwise the Node3D produced by placeholder_factory (procedural voxel placeholder).
## A real .glb is auto-shifted vertically so its mesh bounds rest on y=0,
## regardless of where the source file's pivot actually is -- Meshy exports
## often pivot at the model's center rather than its feet.
static func load_or_placeholder(glb_path: String, placeholder_factory: Callable) -> Node3D:
	if ResourceLoader.exists(glb_path):
		var packed: PackedScene = load(glb_path) as PackedScene
		if packed != null:
			var instance: Node3D = packed.instantiate() as Node3D
			if instance != null:
				_rest_on_floor(instance)
				return instance
	var placeholder: Node3D = placeholder_factory.call() as Node3D
	return placeholder


## Shifts `root` on its local Y axis so the combined AABB of every
## MeshInstance3D under it touches y=0 at its lowest point. No-op if no mesh
## is found (bounds default to a zero-size AABB at the origin).
static func _rest_on_floor(root: Node3D) -> void:
	var bounds: AABB = _local_mesh_bounds(root)
	root.position.y -= bounds.position.y


## Computes the AABB of every MeshInstance3D under `root`, expressed in
## root's own local space. Uses local `transform` composition rather than
## `global_transform` -- a freshly instantiated PackedScene isn't inside the
## scene tree yet, and global_transform only resolves for in-tree nodes.
static func _local_mesh_bounds(root: Node3D) -> AABB:
	var bounds: AABB = AABB()
	var found: bool = false
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_instance: MeshInstance3D = node
			if mesh_instance.mesh != null:
				var relative: Transform3D = _transform_relative_to(mesh_instance, root)
				var mesh_aabb: AABB = relative * mesh_instance.mesh.get_aabb()
				bounds = mesh_aabb if not found else bounds.merge(mesh_aabb)
				found = true
		for child in node.get_children():
			stack.append(child)
	return bounds


## Composes `node`'s local transform with every ancestor's up to (but
## excluding) `root`, yielding node's transform expressed in root's frame.
static func _transform_relative_to(node: Node3D, root: Node3D) -> Transform3D:
	var result: Transform3D = Transform3D.IDENTITY
	var current: Node3D = node
	while current != null and current != root:
		result = current.transform * result
		current = current.get_parent() as Node3D
	return result
