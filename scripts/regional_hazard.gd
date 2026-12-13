class_name RegionalHazard
extends Area3D
## A clearly telegraphed biome mechanic: icy traction zones or periodic hazards.
## The visible mesh and trigger volume are built together so the warning matches
## the collision the player must answer.

signal warning_started(world_position: Vector3)

@export_enum("Ice", "Ember vent", "Thorn growth", "Tidal surge") var kind: int = 0
@export var active_duration: float = 0.9
@export var cycle_duration: float = 3.4
@export var phase_offset: float = 0.0
@export var half_extents: Vector3 = Vector3(2.4, 0.65, 1.15)

var _elapsed: float = 0.0
var _warning_active: bool = false
var _damage_cooldowns: Dictionary = {}
var _surface: MeshInstance3D
var _material: StandardMaterial3D
var _thorn_meshes: Array[MeshInstance3D] = []


func _ready() -> void:
	add_to_group("regional_hazards")
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	monitorable = false
	_elapsed = phase_offset
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_build_visual()
	if kind == 0:
		set_physics_process(false)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	for instance_id in _damage_cooldowns.keys():
		_damage_cooldowns[instance_id] = maxf(0.0, float(_damage_cooldowns[instance_id]) - delta)
	var phase := fposmod(_elapsed, cycle_duration)
	var warning_time := minf(0.75, cycle_duration - active_duration)
	var active_from := cycle_duration - active_duration
	var warning := phase >= active_from - warning_time
	var active_now := phase >= active_from
	if warning and not _warning_active:
		warning_started.emit(global_position)
	_warning_active = warning
	if _material != null:
		_material.emission_energy_multiplier = 0.45 if warning else 0.12
		_material.albedo_color.a = 0.92 if active_now else (0.58 if warning else 0.34)
	for thorn in _thorn_meshes:
		# Raise thorns during the warning and keep them visible while damaging;
		# retract only for the safe portion of the cycle.
		thorn.visible = kind != 2 or warning or active_now
	if not active_now:
		return
	for body in get_overlapping_bodies():
		if not body.is_in_group("players"):
			continue
		var instance_id: int = body.get_instance_id()
		if float(_damage_cooldowns.get(instance_id, 0.0)) > 0.0:
			continue
		if body.has_method("take_damage"):
			body.take_damage(global_position)
		_damage_cooldowns[instance_id] = 1.1


func _on_body_entered(body: Node3D) -> void:
	if kind == 0 and body.is_in_group("players") and body.has_method("set_ice_surface"):
		body.set_ice_surface(true)


func _on_body_exited(body: Node3D) -> void:
	if kind == 0 and body.is_in_group("players") and body.has_method("set_ice_surface"):
		body.set_ice_surface(false)


func _build_visual() -> void:
	var colors: Array[Color] = [
		Color(0.39, 0.78, 1.0, 0.45),
		Color(1.0, 0.31, 0.09, 0.82),
		Color(0.38, 0.82, 0.28, 0.86),
		Color(0.12, 0.58, 0.9, 0.72),
	]
	_material = StandardMaterial3D.new()
	_material.albedo_color = colors[kind]
	_material.roughness = 0.42
	_material.emission_enabled = true
	_material.emission = colors[kind]
	_material.emission_energy_multiplier = 0.25
	if kind == 0:
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = half_extents * 2.0
	shape_node.shape = box
	shape_node.position.y = half_extents.y
	add_child(shape_node)
	_surface = MeshInstance3D.new()
	_surface.name = "BiomeHazardVisual"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(half_extents.x * 2.0, 0.12, half_extents.z * 2.0)
	_surface.mesh = mesh
	_surface.material_override = _material
	_surface.position.y = 0.08
	add_child(_surface)
	if kind == 1:
		var plume := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.28
		cylinder.bottom_radius = 0.62
		cylinder.height = half_extents.y * 2.0
		plume.mesh = cylinder
		plume.material_override = _material
		plume.position.y = half_extents.y
		add_child(plume)
	elif kind == 2:
		for index in 5:
			var thorn := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.025
			cone.bottom_radius = 0.16
			cone.height = 0.9
			thorn.mesh = cone
			thorn.material_override = _material
			thorn.position = Vector3(
				lerpf(-half_extents.x * 0.75, half_extents.x * 0.75, float(index) / 4.0), 0.45, 0.0
			)
			thorn.rotation.z = -0.18 if index % 2 == 0 else 0.18
			add_child(thorn)
			_thorn_meshes.append(thorn)
