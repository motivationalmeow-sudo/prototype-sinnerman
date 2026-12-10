class_name InteractiveProp
extends Area3D
## Small platform dressing that bends aside when a character brushes past.

enum Kind { GRASS, FLOWER, RUBBLE, SHIELD, BONES, TORCH }

@export var kind: Kind = Kind.GRASS
@export var tint: Color = Color(0.24, 0.48, 0.29)

var _pivot: Node3D
var _sway: Node3D
var _rest_rotation: Vector3
var _busy := false
var _time := 0.0
var _flame: MeshInstance3D
var _torch_light: OmniLight3D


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
		Kind.SHIELD:
			var shield := CylinderMesh.new()
			shield.top_radius = 0.14
			shield.bottom_radius = 0.22
			shield.height = 0.09
			shield.radial_segments = 6
			var backing := _add_mesh(shield, tint.darkened(0.35), Vector3(0.0, 0.28, 0.0), Vector3(PI * 0.5, 0.0, 0.0))
			backing.scale = Vector3(1.0, 0.92, 1.0)
			var rim := CylinderMesh.new()
			rim.top_radius = 0.12
			rim.bottom_radius = 0.19
			rim.height = 0.035
			rim.radial_segments = 6
			_add_mesh(rim, tint.lightened(0.14), Vector3(0.0, 0.28, 0.055), Vector3(PI * 0.5, 0.0, 0.0))
			var boss := SphereMesh.new()
			boss.radius = 0.065
			boss.height = 0.11
			var boss_part := _add_mesh(boss, Color(0.42, 0.34, 0.22), Vector3(0.0, 0.28, 0.105))
			boss_part.scale = Vector3(1.0, 1.0, 0.55)
			for side in [-1.0, 1.0]:
				var strap := BoxMesh.new()
				strap.size = Vector3(0.032, 0.27, 0.04)
				_add_mesh(strap, Color(0.24, 0.15, 0.09), Vector3(side * 0.055, 0.28, 0.091), Vector3(0.0, 0.0, side * 0.08))
		Kind.BONES:
			for i in range(2):
				var bone := CylinderMesh.new()
				bone.top_radius = 0.035
				bone.bottom_radius = 0.045
				bone.height = 0.4
				bone.radial_segments = 6
				var tilt := 0.62 if i == 0 else -0.58
				var bone_part := _add_mesh(bone, tint.lightened(0.25), Vector3(0.0, 0.08 + float(i) * 0.035, 0.0), Vector3(0.0, 0.0, tilt))
				bone_part.scale = Vector3(1.0, 1.0, 0.72)
			for i in range(4):
				var joint := SphereMesh.new()
				joint.radius = 0.058
				joint.height = 0.11
				_add_mesh(joint, tint.lightened(0.25), Vector3(cos(float(i) * PI * 0.5) * 0.14, 0.09, sin(float(i) * PI * 0.5) * 0.045))
			var skull := SphereMesh.new()
			skull.radius = 0.09
			skull.height = 0.13
			_add_mesh(skull, tint.lightened(0.16), Vector3(0.0, 0.12, 0.11))
			for eye_x in [-0.035, 0.035]:
				var socket := SphereMesh.new()
				socket.radius = 0.018
				socket.height = 0.03
				_add_mesh(socket, Color(0.045, 0.04, 0.055), Vector3(eye_x, 0.135, 0.185))
		Kind.TORCH:
			var base := CylinderMesh.new()
			base.top_radius = 0.13
			base.bottom_radius = 0.17
			base.height = 0.16
			base.radial_segments = 7
			_add_mesh(base, tint.darkened(0.38), Vector3(0.0, 0.08, 0.0))
			var shaft := CylinderMesh.new()
			shaft.top_radius = 0.04
			shaft.bottom_radius = 0.075
			shaft.height = 0.42
			shaft.radial_segments = 6
			_add_mesh(shaft, Color(0.25, 0.16, 0.1), Vector3(0.0, 0.34, 0.0))
			var flame := SphereMesh.new()
			flame.radius = 0.12
			flame.height = 0.3
			var fire_mat := StandardMaterial3D.new()
			fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var flame_tint := tint.lightened(0.22).lerp(Color(0.95, 0.38, 0.12), 0.55)
			fire_mat.albedo_color = flame_tint
			fire_mat.emission_enabled = true
			fire_mat.emission = flame_tint.lerp(Color(1.0, 0.25, 0.035), 0.4)
			fire_mat.emission_energy_multiplier = 0.7
			_flame = MeshInstance3D.new()
			_flame.mesh = flame
			_flame.material_override = fire_mat
			_flame.position = Vector3(0.0, 0.67, 0.0)
			_flame.scale = Vector3(0.65, 1.25, 0.65)
			_sway.add_child(_flame)
			_torch_light = OmniLight3D.new()
			_torch_light.name = "TorchGlow"
			_torch_light.position = Vector3(0.0, 0.72, 0.02)
			_torch_light.light_color = tint.lerp(Color(1.0, 0.48, 0.18), 0.62).lightened(0.1)
			_torch_light.light_energy = 0.62
			_torch_light.omni_range = 2.4
			_torch_light.omni_attenuation = 1.7
			_torch_light.shadow_enabled = false
			_sway.add_child(_torch_light)
			var smoke := CPUParticles3D.new()
			smoke.name = "ThinTorchSmoke"
			smoke.amount = 7
			smoke.add_to_group("environment_particles")
			smoke.set_meta("default_amount", 7)
			if HUD.reduced_particles:
				smoke.amount = 3
			smoke.lifetime = 1.8
			smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			smoke.emission_sphere_radius = 0.035
			smoke.position = Vector3(0.0, 0.78, 0.0)
			smoke.direction = Vector3(0.0, 1.0, 0.0)
			smoke.spread = 18.0
			smoke.gravity = Vector3(0.0, 0.12, 0.0)
			smoke.initial_velocity_min = 0.08
			smoke.initial_velocity_max = 0.24
			smoke.scale_amount_min = 0.16
			smoke.scale_amount_max = 0.38
			var smoke_mesh := SphereMesh.new()
			smoke_mesh.radius = 0.05
			smoke_mesh.height = 0.1
			var smoke_material := StandardMaterial3D.new()
			smoke_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			smoke_material.albedo_color = Color(tint.darkened(0.42), 0.22)
			smoke_mesh.material = smoke_material
			smoke.mesh = smoke_mesh
			_sway.add_child(smoke)


func _process(delta: float) -> void:
	_time += delta
	if kind == Kind.GRASS or kind == Kind.FLOWER:
		_sway.rotation.z = sin(_time * 1.9 + global_position.x * 0.7) * 0.055
	elif kind == Kind.TORCH and _flame != null:
		var motion_amount := 0.2 if HUD.reduced_motion else 1.0
		var pulse := 1.0 + sin(_time * 12.0 + global_position.x) * 0.11 * motion_amount
		_flame.scale = Vector3(0.65 * pulse, 1.25 / pulse, 0.65 * pulse)
		if _torch_light != null:
			var glow_scale := 0.38 if HUD.reduced_glow else 1.0
			_torch_light.light_energy = (0.54 + sin(_time * 9.0 + global_position.x * 1.7) * 0.11 * motion_amount) * glow_scale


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
	var bend := 0.12 if kind == Kind.TORCH else 0.72
	tween.tween_property(_pivot, "rotation:z", _rest_rotation.z + away * bend, 0.12)
	tween.tween_property(_pivot, "rotation:z", _rest_rotation.z, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.finished.connect(func(): _busy = false)


func _on_body_exited(_body: Node3D) -> void:
	# The bend tween already springs back; keeping exit connected makes the
	# Area stay ready for the next pass-through without adding a timer.
	pass
