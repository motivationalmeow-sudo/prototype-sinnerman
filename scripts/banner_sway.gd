extends Node3D
## Gentle movement for cloth dressing on the distant ruins.

@export var phase: float = 0.0
@export var sway_amount: float = 0.06
@export var sway_rate: float = 0.8

var _time := 0.0
var _base_angle := 0.0
var _impact_offset := 0.0


func _ready() -> void:
	_base_angle = rotation.z
	add_to_group("reactive_props")


func _process(delta: float) -> void:
	_time += delta
	var motion_amount := 0.2 if HUD.reduced_motion else 1.0
	rotation.z = _base_angle + sin(_time * sway_rate + phase) * sway_amount * motion_amount + _impact_offset


func react_to_combat(origin: Vector3) -> void:
	if global_position.distance_to(origin) > 5.0 or HUD.reduced_motion:
		return
	var away := signf(global_position.x - origin.x)
	if is_zero_approx(away):
		away = 1.0
	_impact_offset = away * 0.2
	var tween := create_tween()
	tween.tween_property(self, "_impact_offset", 0.0, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
