class_name AmbientMote
extends Node3D
## Slow, dim firefly-like motes in the far background layer.

@export var tint: Color = Color(0.25, 0.65, 0.82)
@export var phase: float = 0.0
@export var drift_rate: float = 0.24
@export var pulse_rate: float = 1.8
@export var mote_size: float = 1.0

var _time := 0.0
var _origin := Vector3.ZERO
var _orb: MeshInstance3D
var _material: StandardMaterial3D


func _ready() -> void:
	_origin = position
	_orb = MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.045
	mesh.height = 0.09
	_orb.mesh = mesh
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = tint
	_material.emission_enabled = true
	_material.emission = tint
	_material.emission_energy_multiplier = 0.45 if not HUD.reduced_glow else 0.16
	_orb.material_override = _material
	_orb.scale = Vector3.ONE * mote_size
	add_child(_orb)


func _process(delta: float) -> void:
	_time += delta
	if _material != null:
		_material.emission_energy_multiplier = 0.16 if HUD.reduced_glow else 0.45
	var motion_amount := 0.2 if HUD.reduced_motion else 1.0
	position = _origin + Vector3(sin(_time * drift_rate + phase) * 0.72 * motion_amount,
		cos(_time * drift_rate * 1.55 + phase) * 0.28 * motion_amount, 0.0)
	var portal := get_tree().get_first_node_in_group("portal_attractors") as ExitPortal
	if portal != null and (portal.is_lit or portal.is_open) and absf(_origin.x - portal.global_position.x) < 20.0:
		position.x = move_toward(position.x, portal.global_position.x, delta * 0.55 * motion_amount)
	var pulse := 0.86 + (sin(_time * pulse_rate + phase) + 1.0) * 0.07 * motion_amount
	_orb.scale = Vector3.ONE * pulse
