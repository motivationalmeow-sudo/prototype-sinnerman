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


func _ready() -> void:
	_origin = position
	_orb = MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.045
	mesh.height = 0.09
	_orb.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint
	material.emission_energy_multiplier = 0.45
	_orb.material_override = material
	_orb.scale = Vector3.ONE * mote_size
	add_child(_orb)


func _process(delta: float) -> void:
	_time += delta
	position = _origin + Vector3(sin(_time * drift_rate + phase) * 0.72,
		cos(_time * drift_rate * 1.55 + phase) * 0.28, 0.0)
	var pulse := 0.72 + (sin(_time * pulse_rate + phase) + 1.0) * 0.14
	_orb.scale = Vector3.ONE * pulse
