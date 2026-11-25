class_name ModelLoader
extends RefCounted


## Returns the Meshy .glb instanced as a Node3D when it exists on disk,
## otherwise the Node3D produced by placeholder_factory (procedural voxel placeholder).
static func load_or_placeholder(glb_path: String, placeholder_factory: Callable) -> Node3D:
	if ResourceLoader.exists(glb_path):
		var packed: PackedScene = load(glb_path) as PackedScene
		if packed != null:
			var instance: Node3D = packed.instantiate() as Node3D
			if instance != null:
				return instance
	var placeholder: Node3D = placeholder_factory.call() as Node3D
	return placeholder
