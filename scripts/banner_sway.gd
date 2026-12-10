extends Node3D
## Gentle movement for cloth dressing on the distant ruins.

@export var phase: float = 0.0
@export var sway_amount: float = 0.06
@export var sway_rate: float = 0.8

var _time := 0.0
var _base_angle := 0.0


func _ready() -> void:
	_base_angle = rotation.z


func _process(delta: float) -> void:
	_time += delta
	rotation.z = _base_angle + sin(_time * sway_rate + phase) * sway_amount
