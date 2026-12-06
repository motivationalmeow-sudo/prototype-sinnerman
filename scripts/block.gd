extends StaticBody3D
## A solid block of level geometry.
##
## The important detail is that this is a *solid* collider that the player's
## CharacterBody3D collides with on all sides, not a one-way platform: a jump
## has to land on top and a wall has to stop him, and Godot's move_and_slide
## handles both off the same BoxShape3D as long as the surfaces are up/floor
## and the sides/wall. Steepness is what decides which is which, so no special
## casing is needed for a box.
##
## The collider and the visible slab are separate on purpose. Collision wants to
## be deep so the player always has floor under his capsule; the visible slab
## wants to be thin and recessed so the camera's downward tilt never draws floor
## over his legs. Sizing one to the other is what made the character look cut
## off at the shins.
##
## Both are real nodes in block.tscn, not built in _ready(). That is the whole
## point: a StaticBody3D with no CollisionShape3D child is shapeless, and the
## editor says so - "This node has no shape, so it can't collide or interact
## with other objects" - once for every floor in the level. A scene that only
## becomes solid at runtime is a scene nothing can be edited in.
##
## This script now only keeps the two nodes in step with `size`. Every level
## block overrides that one export.

@export var size: Vector3 = Vector3(4.0, 1.2, 1.2):
	set(value):
		size = value
		_apply_size()
## Depth of the visible slab. Thinner than `size.z` and pushed back so it can
## never draw over the character; see the note above.
@export var visual_size_z: float = 0.85:
	set(value):
		visual_size_z = value
		_apply_size()
## Offset of the visible slab along local Z.
@export var visual_offset_z: float = 0.45:
	set(value):
		visual_offset_z = value
		_apply_size()
## Draw the block at all. Off for the invisible rails at the corridor's ends.
@export var visible_block: bool = true:
	set(value):
		visible_block = value
		_apply_visibility()
@export var tint: Color = Color(1, 1, 1, 1):
	set(value):
		tint = value
		_apply_tint()
## Emissive glow, 0 = plain rock. Used by the bridges across the arena
## approach pits: a slab that is walkable but must never look like a floor.
@export var glow: float = 0.0:
	set(value):
		glow = value
		_apply_tint()


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	# The setters run before the children exist when the scene is being built,
	# so re-apply once here to be sure the block is the size it claims.
	_apply_size()
	_apply_visibility()
	_apply_tint()


func _shape_box() -> BoxShape3D:
	var node := get_node_or_null("Shape")
	if node == null:
		return null
	var shape := node as CollisionShape3D
	return shape.shape as BoxShape3D


func _mesh_box() -> BoxMesh:
	var node := get_node_or_null("Visual")
	if node == null:
		return null
	var mesh := node as MeshInstance3D
	return mesh.mesh as BoxMesh


func _apply_size() -> void:
	## Resize both the collider and the visible slab from the one `size`.
	## Guarded so it is safe to call before the children exist.
	var shape := _shape_box()
	if shape != null:
		shape.size = size
	var mesh := _mesh_box()
	if mesh != null:
		mesh.size = Vector3(size.x, size.y, visual_size_z)
	var visual := get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.position = Vector3(0.0, 0.0, visual_offset_z)


func _apply_visibility() -> void:
	var visual := get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.visible = visible_block


func _apply_tint() -> void:
	var visual := get_node_or_null("Visual") as MeshInstance3D
	if visual == null:
		return
	var mat := visual.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = tint
		# A bridge is drawn as rising heat, not as stone: the player must be
		# able to tell the safe way into a room from the room's own floor.
		mat.emission_enabled = glow > 0.0
		if glow > 0.0:
			mat.emission = tint
			mat.emission_energy_multiplier = glow
