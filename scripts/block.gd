class_name Block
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

## Height of the lit band across the top of every block, in metres.
##
## A plain BoxMesh at this scale has no readable edge: one flat face of one
## colour, lit evenly, so a platform reads as a rectangle rather than as
## something with a thickness you could stand on. The lip is a separate thin
## slab in an unshaded pale material, sitting on the top face, and the
## underside is a band of near-black below. Two edges and a body to sit
## between them is what makes a box read as stone.
const LIP_HEIGHT: float = 0.05
const UNDER_HEIGHT: float = 0.16
## How far the lip and the underside are pulled inside the block's own faces, in
## metres. They are inset on every vertical face they touch.
##
## This is not tidiness, it is the "shaking platforms" bug. The lip sits on the
## top face with the SAME x extents as the body and its top surface at exactly
## the same height, so each platform drew two horizontal faces in one plane,
## one unshaded pale and one shaded stone, at identical depth and with nearly
## identical depth-buffer values. The gl-compatibility renderer has no
## per-triangle depth bias to fall back on, so which of the two won was decided
## by rounding on a value that changes as the camera pans: the strip along the
## top edge flipped between pale and dark as the world slid, and a still
## platform read as vibrating.
##
## The same was true of the lip's own front and back faces against the body's,
## and again along the underside. Insetting by a millimetre or two in each
## direction leaves one surface alone at each plane; at this scale it is
## invisible and the edges still read as edges.
const TRIM_INSET: float = 0.006
## Each repeat of ground.png contains four flagstones across about 4.25 m.
## Deriving UV scale from the block size keeps a stone roughly one metre wide
## on both long arena floors and the narrow stepping platforms.
const STONE_TEXTURE_REPEAT_METRES: float = 4.25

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
	## Resize the collider and every visible part from the one `size`.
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
	_apply_trim(visual)


func _apply_trim(visual: Node3D) -> void:
	## Keep the lit lip and the dark underside on this block's own top and
	## bottom faces. They are children of Visual, so they move with the tint
	## offset, but their HEIGHT comes from `size` and must follow it: a 1.6 m
	## pillar and a 1.2 m floor are the same scene with a different export.
	if visual == null:
		return
	# Resolved from the block, not from `visual`. A lookup made on a child node
	# reads as root-relative to validate_project.py, and a path only the engine
	# can resolve is a path no gate is able to check.
	# Every trim surface stops TRIM_INSET short of the plane it would otherwise
	# share with the body. Both x and z are inset, not just x: the lip drew its
	# front and back faces in the same planes as the visual slab's, which is a
	# second coplanar pair for the same reason as the top.
	var trim_w: float = maxf(0.001, size.x - TRIM_INSET * 2.0)
	var trim_d: float = maxf(0.001, visual_size_z - TRIM_INSET * 2.0)
	var lip := get_node_or_null("Visual/Lip") as MeshInstance3D
	if lip != null:
		var lip_mesh := lip.mesh as BoxMesh
		if lip_mesh != null:
			lip_mesh.size = Vector3(trim_w, LIP_HEIGHT, trim_d)
		# Sunk half its own height into the top face, so it reads as a
		# highlight on the edge rather than a separate slab resting on it -
		# and a further TRIM_INSET, so its top face is not the block's top face.
		lip.position = Vector3(0.0, size.y * 0.5 - LIP_HEIGHT * 0.5 - TRIM_INSET, 0.0)
	var under := get_node_or_null("Visual/Under") as MeshInstance3D
	if under != null:
		var under_mesh := under.mesh as BoxMesh
		if under_mesh != null:
			under_mesh.size = Vector3(trim_w, UNDER_HEIGHT, trim_d)
		under.position = Vector3(0.0, -size.y * 0.5 + UNDER_HEIGHT * 0.5 + TRIM_INSET, 0.0)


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
		mat.uv1_scale = Vector3(
			maxf(size.x, 0.1) / STONE_TEXTURE_REPEAT_METRES,
			maxf(size.y, 0.1) / STONE_TEXTURE_REPEAT_METRES,
			1.0,
		)
		# Texture detail needs enough albedo headroom to read in the dark scene;
		# preserve each region's hue while lifting the old near-black base tint.
		mat.albedo_color = tint.lightened(0.38)
		# A bridge is drawn as rising heat, not as stone: the player must be
		# able to tell the safe way into a room from the room's own floor.
		mat.emission_enabled = glow > 0.0
		if glow > 0.0:
			mat.emission = tint
			mat.emission_energy_multiplier = glow
