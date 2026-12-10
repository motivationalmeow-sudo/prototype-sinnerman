class_name FogBank
extends Node3D
## A thin, slow-moving veil of smoke behind the combat plane.

const SMOKE_TEXTURE := preload("res://assets/placeholders/textures/smoke.png")

@export var tint: Color = Color(0.42, 0.58, 0.68)
@export var phase: float = 0.0
@export var drift: float = 0.07
@export var width: float = 1.0

var _time := 0.0
var _origin := Vector3.ZERO
var _sprite: Sprite3D


func _ready() -> void:
	_origin = position
	_sprite = Sprite3D.new()
	_sprite.name = "SoftSmokeVeil"
	_sprite.texture = SMOKE_TEXTURE
	_sprite.pixel_size = 0.018
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.modulate = Color(tint, 0.115)
	_sprite.scale = Vector3(width, 0.46, 1.0)
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sprite)


func _process(delta: float) -> void:
	_time += delta
	var motion_scale := 0.18 if HUD.reduced_motion else 1.0
	position = _origin + Vector3(sin(_time * drift + phase) * 0.58 * motion_scale,
		cos(_time * drift * 1.4 + phase) * 0.12 * motion_scale, 0.0)
	if _sprite != null:
		var alpha := 0.07 if HUD.reduced_particles else 0.115
		_sprite.modulate = Color(tint, alpha + sin(_time * 0.3 + phase) * 0.018)
