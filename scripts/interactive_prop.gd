class_name InteractiveProp
extends Area3D
## Small platform dressing that bends aside when a character brushes past.

enum Kind { GRASS, FLOWER, RUBBLE }

@export var kind: Kind = Kind.GRASS
@export var tint: Color = Color(0.24, 0.48, 0.29)

var _pivot: Node3D
var _sway: Node3D
var _rest_rotation: Vector3
var _busy := false
var _time := 0.0


func _ready() -> void:
	add_to_group("reactive_props")
	collision_layer = 0
	collision_mask = 1 | 4
	monitoring = true
	var shape_node := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.58
	shape_node.shape = shape
	shape_node.position.y = 0.2
	add_child(shape_node)
	_pivot = Node3D.new()
	_pivot.position = Vector3.ZERO
	add_child(_pivot)
	_sway = Node3D.new()
	_pivot.add_child(_sway)
	_build_shape()
	_rest_rotation = _pivot.rotation
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	return mat


func _add_mesh(mesh: PrimitiveMesh, color: Color, at: Vector3, tilt: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _material(color)
	part.position = at
	part.rotation = tilt
	_sway.add_child(part)
	return part


func _build_shape() -> void:
	match kind:
		Kind.GRASS:
			for i in range(5):
				var blade := CylinderMesh.new()
				blade.top_radius = 0.006
				blade.bottom_radius = 0.042
				blade.height = 0.32 + float((i * 3) % 4) * 0.055
				blade.radial_segments = 5
				var spread := float(i - 2) * 0.075
				_add_mesh(blade, tint.lightened(float(i % 3) * 0.07), Vector3(spread, blade.height * 0.5, float(i % 2) * 0.035), Vector3(0, 0, (i - 2) * 0.14))
			# A few broader leaves at the base make the tuft read as rooted grass.
			for i in range(2):
				var leaf := SphereMesh.new()
				leaf.radius = 0.09
				leaf.height = 0.08
				var leaf_part := _add_mesh(leaf, tint.darkened(0.08), Vector3(-0.08 + float(i) * 0.16, 0.09, 0.04), Vector3(0.0, 0.0, -0.36 + float(i) * 0.72))
				leaf_part.scale = Vector3(1.5, 0.55, 0.45)
		Kind.FLOWER:
			var stem := CylinderMesh.new()
			stem.top_radius = 0.018
			stem.bottom_radius = 0.025
			stem.height = 0.38
			stem.radial_segments = 6
			_add_mesh(stem, Color(0.28, 0.53, 0.31), Vector3(0, 0.19, 0))
			for i in range(5):
				var petal := SphereMesh.new()
				petal.radius = 0.075
				petal.height = 0.11
				var angle := TAU * float(i) / 5.0
				var petal_part := _add_mesh(petal, tint.lightened(0.08), Vector3(cos(angle) * 0.075, 0.42 + sin(angle) * 0.075, 0.04), Vector3(0, 0, angle))
				petal_part.scale = Vector3(1.0, 0.72, 0.56)
			var center := SphereMesh.new()
			center.radius = 0.043
			center.height = 0.08
			_add_mesh(center, Color(0.98, 0.76, 0.34), Vector3(0, 0.42, 0.105))
			# Two small leaves echo the flower's own tint and give the stem shape.
			for i in range(2):
				var leaf := SphereMesh.new()
				leaf.radius = 0.065
				leaf.height = 0.055
				var leaf_part := _add_mesh(leaf, Color(0.3, 0.57, 0.34), Vector3(-0.055 + float(i) * 0.11, 0.21 + float(i % 2) * 0.06, 0.035), Vector3(0, 0, -0.4 + float(i) * 0.8))
				leaf_part.scale = Vector3(1.5, 0.6, 0.45)
		Kind.RUBBLE:
			for i in range(4):
				var stone := CylinderMesh.new()
				stone.top_radius = 0.025
				stone.bottom_radius = 0.11 + float(i % 2) * 0.035
				stone.height = 0.12 + float((i * 3) % 3) * 0.035
				stone.radial_segments = 5 + i % 2
				stone.rings = 1
				var piece := _add_mesh(stone, tint.darkened(float(i) * 0.1), Vector3((i - 1.5) * 0.105, stone.height * 0.5, float(i % 2) * 0.05), Vector3(0.08 * float(i), 0.2 * float(i), (i - 1.5) * 0.12))
				piece.scale.x = 1.1 + float(i % 2) * 0.3
			# Chips of lighter stone pick up moonlight along the rubble edges.
			var chip := SphereMesh.new()
			chip.radius = 0.038
			chip.height = 0.055
			var chip_part := _add_mesh(chip, tint.lightened(0.18), Vector3(-0.12, 0.17, 0.07))
			chip_part.scale = Vector3(1.4, 0.7, 0.8)


func _process(delta: float) -> void:
	_time += delta
	if kind == Kind.GRASS or kind == Kind.FLOWER:
		_sway.rotation.z = sin(_time * 1.9 + global_position.x * 0.7) * 0.055


func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		_bend_away(body.global_position.x)


func react_to_combat(origin: Vector3) -> void:
	if global_position.distance_to(origin) <= 3.0:
		_bend_away(origin.x)


func _bend_away(from_x: float) -> void:
	if _busy:
		return
	_busy = true
	var away := signf(global_position.x - from_x)
	if is_zero_approx(away):
		away = 1.0
	var tween := create_tween()
	tween.tween_property(_pivot, "rotation:z", _rest_rotation.z + away * 0.72, 0.12)
	tween.tween_property(_pivot, "rotation:z", _rest_rotation.z, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.finished.connect(func(): _busy = false)


func _on_body_exited(_body: Node3D) -> void:
	# The bend tween already springs back; keeping exit connected makes the
	# Area stay ready for the next pass-through without adding a timer.
	pass
