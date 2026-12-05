class_name Player
extends CharacterBody3D
## The Sinnerman — a 3D physics body wearing a 2D billboard sprite.
##
## Movement is read from physical keys (WASD / arrows) so the game works
## even before InputMap actions are defined in Project Settings; Main also
## registers move_* actions at runtime (see main.gd).
##
## The player cannot fight: 3 hearts, run and dash (i-frames) only.
## Internally everything is 3D. get_global_mouse_position() returns a
## point on the ground plane, which is all the aiming we need.

signal health_changed(current: int, maximum: int)
signal dashed
signal hit
signal died


# Arena bounds in metres (must match the walls in scenes/main.tscn).
const ARENA_MIN := Vector2(-6.9, -4.8)
const ARENA_MAX := Vector2(6.9, 4.8)

# Centre height of the billboard (Sprite3D is centred, so half its world
# height: 184 px * 0.0086 m/px / 2).
const SPRITE_BASE_Y := 0.79

@export var max_hp: int = 3
@export var move_speed: float = 4.4
@export var dash_speed: float = 13.5
@export var dash_duration: float = 0.18
@export var dash_cooldown: float = 1.1
@export var invulnerability_time: float = 0.9
@export var knockback_strength: float = 6.0

var current_hp: int = 3
var active: bool = false

var _is_dashing: bool = false
var _dash_time_left: float = 0.0
var _dash_cooldown_left: float = 0.0
var _invuln_time_left: float = 0.0
var _dash_direction: Vector3 = Vector3.FORWARD
var _knockback: Vector3 = Vector3.ZERO
var _blink_time: float = 0.0
var _squash: float = 1.0

@onready var sprite: Sprite3D = $Sprite
@onready var glow: OmniLight3D = $Glow
@onready var trail: CPUParticles3D = $DashTrail


func _ready() -> void:
	current_hp = max_hp
	health_changed.emit(current_hp, max_hp)


func reset_player(spawn_position: Vector3) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	current_hp = max_hp
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_cooldown_left = 0.0
	_invuln_time_left = 0.0
	_knockback = Vector3.ZERO
	_squash = 1.0
	active = true
	_set_sprite_alpha(1.0)
	if trail != null:
		trail.emitting = false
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
	# Dash toward the mouse cursor (aim), like a runner leaning into the run.
	var to_mouse: Vector2 = get_global_mouse_position() - global_position
	if to_mouse.length() > 0.2:
		_dash_direction = Vector3(to_mouse.x, 0.0, to_mouse.y).normalized()
	else:
		var input_dir: Vector2 = _get_input_direction()
		if input_dir != Vector2.ZERO:
			_dash_direction = Vector3(input_dir.x, 0.0, input_dir.y).normalized()
	_is_dashing = true
	_dash_time_left = dash_duration
	_dash_cooldown_left = dash_cooldown


func dash_cooldown_fraction() -> float:
	## 1.0 = dash ready, 0.0 = just used.
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_dash_cooldown_left / dash_cooldown), 0.0, 1.0)


func take_damage(from_position: Vector3) -> void:
	if not active or _invuln_time_left > 0.0 or _is_dashing:
		# Dashing gives brief i-frames: you slip past the hounds.
		return
	current_hp -= 1
	_invuln_time_left = invulnerability_time
	var away: Vector3 = global_position - from_position
	away.y = 0.0
	if away.length() > 0.05:
		_knockback = away.normalized() * knockback_strength
	health_changed.emit(current_hp, max_hp)
	hit.emit()
	if current_hp <= 0:
		active = false
		velocity = Vector3.ZERO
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
			_set_sprite_alpha(0.4)
		else:
			_set_sprite_alpha(1.0)
	else:
		_set_sprite_alpha(1.0)

	if not active:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	if _is_dashing:
		velocity.x = _dash_direction.x * dash_speed
		velocity.z = _dash_direction.z * dash_speed
		_dash_time_left -= delta
		if _dash_time_left <= 0.0:
			_is_dashing = false
		# Lean into the dash: stretch the billboard along motion, and kick
		# out a little dust/light trail.
		_squash = lerpf(_squash, 1.16, delta * 18.0)
		if trail != null:
			trail.emitting = true
	else:
		var input_dir: Vector2 = _get_input_direction()
		velocity.x = input_dir.x * move_speed + _knockback.x
		velocity.z = input_dir.y * move_speed + _knockback.z
		_knockback = _knockback.move_toward(Vector3.ZERO, 42.0 * delta)
		_squash = lerpf(_squash, 1.0, delta * 10.0)
		if trail != null:
			trail.emitting = false

	move_and_slide()

	# Safety clamp in case a wall is missing / edited away.
	var pos := global_position
	pos.x = clampf(pos.x, ARENA_MIN.x, ARENA_MAX.x)
	pos.z = clampf(pos.z, ARENA_MIN.y, ARENA_MAX.y)
	pos.y = 0.0
	global_position = pos

	# Billboard lean: squash/stretch + a slight hop while dashing.
	if sprite != null:
		var s: float = lerpf(1.0, _squash, 0.8)
		sprite.scale = Vector3(s, 2.0 - s, 1.0)
		var bob: float = sin(Time.get_ticks_msec() * 0.012) * 0.02
		sprite.position.y = SPRITE_BASE_Y + bob + (0.05 if _is_dashing else 0.0)
		# Small hue shift while invulnerable.
		if _invuln_time_left > 0.0:
			glow.light_energy = 2.4
		else:
			glow.light_energy = 1.4


func _set_sprite_alpha(a: float) -> void:
	if sprite == null:
		return
	var c: Color = sprite.modulate
	c.a = a
	sprite.modulate = c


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
