class_name GuideLight
extends OmniLight3D
## Low path lights with a slow pulse and a combat-triggered flare.

@export var base_energy: float = 0.28
@export var phase: float = 0.0
@export var goal_energy: float = 1.15

var _time := 0.0
var _flash := 0.0
var _goal_active: bool = false


func _ready() -> void:
	add_to_group("reactive_lights")
	light_energy = base_energy


func _process(delta: float) -> void:
	_time += delta
	_flash = move_toward(_flash, 0.0, delta * 2.5)
	if _goal_active:
		light_energy = goal_energy * (0.82 + sin(_time * 2.0 + phase) * 0.18) + _flash
	else:
		light_energy = base_energy * (0.88 + sin(_time * 1.3 + phase) * 0.12) + _flash


func set_goal_active(active: bool) -> void:
	_goal_active = active


func react_to_combat(origin: Vector3) -> void:
	if global_position.distance_to(origin) < 5.0:
		_flash = maxf(_flash, 0.75)
