class_name StoryRemnant
extends Node3D
## Roadside offering that briefly glints and brightens when combat is nearby.

var _light: OmniLight3D
var _token_material: StandardMaterial3D
var _flash := 0.0
var _time := 0.0


func _ready() -> void:
	add_to_group("reactive_props")
	var token := get_node_or_null("OfferingToken") as MeshInstance3D
	if token != null:
		_token_material = token.material_override as StandardMaterial3D
	_light = OmniLight3D.new()
	_light.name = "OfferingGlow"
	_light.position = Vector3(-0.62, 0.2, 0.12)
	_light.light_color = Color(1.0, 0.58, 0.25)
	_light.light_energy = 0.12
	_light.omni_range = 1.9
	add_child(_light)


func _process(delta: float) -> void:
	_time += delta
	_flash = move_toward(_flash, 0.0, delta * 2.0)
	if _light != null:
		_light.light_energy = 0.1 + _flash + (0.025 * (0.5 + 0.5 * sin(_time * 2.1)))
	if _token_material != null:
		_token_material.emission_energy_multiplier = 0.18 + _flash * 0.8


func react_to_combat(origin: Vector3) -> void:
	if global_position.distance_to(origin) < 4.0:
		_flash = maxf(_flash, 1.0)
