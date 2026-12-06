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
## Two pieces are separate so level generation can size the collider to the
## visual without keeping a second set of numbers in sync.

@export var size: Vector3 = Vector3(4.0, 1.0, 2.0)
## Draw the block at all. Off for ledger-only geometry such as invisible walls.
@export var visible_block: bool = true
@export var tint: Color = Color(1, 1, 1, 1)

var _mesh: MeshInstance3D
var _shape: CollisionShape3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0

	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	_shape.shape = box
	add_child(_shape)

	if visible_block:
		_mesh = MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		_mesh.mesh = mesh
		_mesh.material_override = _make_material()
		add_child(_mesh)


func _make_material() -> StandardMaterial3D:
	## Stone that reads as cut rock: no texture needed, lighting does the work.
	## A slight metallic tint keeps it in step with the shelf material.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.82
	mat.metallic = 0.08
	return mat


func set_size(new_size: Vector3) -> void:
	## Resize after instancing, for level generation.
	size = new_size
	if _shape != null and _shape.shape is BoxShape3D:
		(_shape.shape as BoxShape3D).size = new_size
	if _mesh != null and _mesh.mesh is BoxMesh:
		(_mesh.mesh as BoxMesh).size = new_size
