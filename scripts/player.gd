extends CharacterBody2D
class_name Player
## The Sinnerman. You cannot fight — you can only run and dash.
## Movement is read from physical keys (WASD / arrows) so the game
## works even before InputMap actions are defined in Project Settings.
## Main also registers move_* actions at runtime (see main.gd).

signal health_changed(current: int, maximum: int)
signal dashed
signal hit
signal died

@export var max_hp: int = 3
@export var move_speed: float = 230.0
@export var dash_speed: float = 680.0
@export var dash_duration: float = 0.18
@export var dash_cooldown: float = 1.1
@export var invulnerability_time: float = 0.9

# Arena bounds (must match the walls in scenes/main.tscn).
const ARENA_MIN := Vector2(56, 104)
const ARENA_MAX := Vector2(1096, 592)

var current_hp: int = 3
var active: bool = false

var _is_dashing: bool = false
var _dash_time_left: float = 0.0
var _dash_cooldown_left: float = 0.0
var _invuln_time_left: float = 0.0
var _dash_direction: Vector2 = Vector2.RIGHT
var _knockback: Vector2 = Vector2.ZERO
var _blink_time: float = 0.0

@onready var visual: Polygon2D = $Visual
@onready var face: Polygon2D = $Face


func _ready() -> void:
	current_hp = max_hp
	health_changed.emit(current_hp, max_hp)


func reset_player(spawn_position: Vector2) -> void:
	global_position = spawn_position
	current_hp = max_hp
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_cooldown_left = 0.0
	_invuln_time_left = 0.0
	_knockback = Vector2.ZERO
	active = true
	visual.modulate = Color(1, 1, 1, 1)
	health_changed.emit(current_hp, max_hp)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	# Dash: left mouse click (UI buttons consume their clicks first,
	# because this is _unhandled_input) or Space / Shift.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			try_dash()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.physical_keycode == KEY_SPACE or key.physical_keycode == KEY_SHIFT:
				try_dash()


func try_dash() -> void:
	if not active or _is_dashing or _dash_cooldown_left > 0.0:
		return
	# Dash toward the mouse (aim), like a runner leaning into the run.
	var to_mouse: Vector2 = get_global_mouse_position() - global_position
	if to_mouse.length() > 4.0:
		_dash_direction = to_mouse.normalized()
	else:
		var input_dir: Vector2 = _get_input_direction()
		if input_dir != Vector2.ZERO:
			_dash_direction = input_dir
	_is_dashing = true
	_dash_time_left = dash_duration
	_dash_cooldown_left = dash_cooldown
	dashed.emit()


func dash_cooldown_fraction() -> float:
	## 1.0 = dash ready, 0.0 = just used.
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_dash_cooldown_left / dash_cooldown), 0.0, 1.0)


func take_damage(from_position: Vector2) -> void:
	if not active or _invuln_time_left > 0.0 or _is_dashing:
		# Dashing gives brief i-frames: you slip past the hounds.
		return
	current_hp -= 1
	_invuln_time_left = invulnerability_time
	var away: Vector2 = global_position - from_position
	if away.length() > 0.1:
		_knockback = away.normalized() * 340.0
	health_changed.emit(current_hp, max_hp)
	hit.emit()
	if current_hp <= 0:
		active = false
		velocity = Vector2.ZERO
		died.emit()


func heal(amount: int = 1) -> void:
	if not active:
		return
	current_hp = mini(current_hp + amount, max_hp)
	health_changed.emit(current_hp, max_hp)


func _physics_process(delta: float) -> void:
	if _dash_cooldown_left > 0.0:
		_dash_cooldown_left -= delta
	if _invuln_time_left > 0.0:
		_invuln_time_left -= delta
		_blink_time += delta
		# Blink while invulnerable so the player reads the hit.
		if fmod(_blink_time, 0.16) < 0.08:
			visual.modulate = Color(1, 1, 1, 0.45)
		else:
			visual.modulate = Color(1, 1, 1, 1)
	else:
		visual.modulate = Color(1, 1, 1, 1)

	if not active:
		velocity = Vector2.ZERO
		move_and_slide()
		return

	# Face the mouse: the cloak polygon points up (-Y) in the scene,
	# so rotate by mouse angle + 90 degrees.
	var to_mouse: Vector2 = get_global_mouse_position() - global_position
	if to_mouse.length() > 4.0:
		rotation = to_mouse.angle() + PI / 2.0

	if _is_dashing:
		velocity = _dash_direction * dash_speed
		_dash_time_left -= delta
		if _dash_time_left <= 0.0:
			_is_dashing = false
	else:
		var input_dir: Vector2 = _get_input_direction()
		velocity = input_dir * move_speed + _knockback
		_knockback = _knockback.move_toward(Vector2.ZERO, 1400.0 * delta)

	move_and_slide()
	# Safety clamp in case a wall is missing / edited away.
	global_position = global_position.clamp(ARENA_MIN, ARENA_MAX)


func _get_input_direction() -> Vector2:
	var dir := Vector2.ZERO
	# InputMap actions (registered by main.gd, or defined in the editor).
	if InputMap.has_action("move_left") and Input.is_action_pressed("move_left"):
		dir.x -= 1.0
	if InputMap.has_action("move_right") and Input.is_action_pressed("move_right"):
		dir.x += 1.0
	if InputMap.has_action("move_up") and Input.is_action_pressed("move_up"):
		dir.y -= 1.0
	if InputMap.has_action("move_down") and Input.is_action_pressed("move_down"):
		dir.y += 1.0
	# Physical keys as a fallback (works with no InputMap at all).
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir.length() > 1.0:
		dir = dir.normalized()
	return dir
