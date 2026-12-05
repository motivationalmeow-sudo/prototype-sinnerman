class_name Enemy
extends CharacterBody3D
## A Hound of Hell — a 3D body with a 2D billboard sprite that always
## turns to face the camera. It only chases. It cannot be killed in this
## prototype: you escape it by running, using rocks to break line of
## sight, and dashing through gaps. That is the point of the song:
## "Sinnerman, where you gonna run to?"
##
## The sprite art faces left, so moving right mirrors the billboard —
## that is what makes a flat PNG read as a prowling animal.


# Centre height of the billboard (174 px * 0.0086 m/px / 2).
const SPRITE_BASE_Y := 0.75

@export var base_speed: float = 2.85
@export var catch_distance: float = 0.8
@export var separation_radius: float = 1.05
@export var separation_strength: float = 2.2
@export var acceleration: float = 9.0
## How long a hound is left reeling after the Sinnerman leaps over it.
@export var stun_duration: float = 1.1

var target: Node3D = null
var active: bool = true

var _speed: float = 4.1
var _stun_left: float = 0.0
var _wobble_phase: float = 0.0
var _face_left: bool = true

@onready var sprite: Sprite3D = $Sprite
@onready var eyes: OmniLight3D = $Eyes
@onready var smoke: CPUParticles3D = $Smoke


func _ready() -> void:
	add_to_group("enemies")
	# Every hound is slightly different — a small roguelike touch.
	_speed = base_speed * randf_range(0.85, 1.15)
	_wobble_phase = randf_range(0.0, TAU)
	if sprite != null:
		sprite.flip_h = _face_left
	if eyes != null:
		eyes.light_energy = randf_range(0.7, 1.2)


func set_speed(value: float) -> void:
	base_speed = value
	_speed = value * randf_range(0.9, 1.1)


func is_target_in_range() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	return to_target.length() <= catch_distance


func stun(seconds: float = -1.0) -> void:
	## Reel. Used when the player vaults over this hound: the leap costs a key
	## press and gives the hound a reason not to simply keep chasing.
	_stun_left = maxf(_stun_left, seconds if seconds > 0.0 else stun_duration)
	velocity = Vector3.ZERO


func knock(impulse: Vector3, stun_seconds: float = -1.0) -> void:
	## Shoved by a swing: slide back and reel for a moment.
	var flat := Vector3(impulse.x, 0.0, impulse.z)
	velocity += flat
	stun(stun_seconds)


func is_stunned() -> bool:
	return _stun_left > 0.0


func _physics_process(delta: float) -> void:
	if _stun_left > 0.0:
		_stun_left -= delta
		velocity = velocity.move_toward(Vector3.ZERO, 18.0 * delta)
		move_and_slide()
		if sprite != null:
			# Dazed: rock the billboard so the stagger is visible.
			sprite.rotation.z = sin(Time.get_ticks_msec() * 0.03) * 0.12
		if smoke != null:
			smoke.emitting = false
		return
	if sprite != null:
		sprite.rotation.z = 0.0
	if not active or target == null or not is_instance_valid(target):
		velocity = velocity.move_toward(Vector3.ZERO, 12.0 * delta)
		move_and_slide()
		if smoke != null:
			smoke.emitting = false
		return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist: float = to_target.length()
	var dir: Vector3 = to_target.normalized() if dist > 0.001 else Vector3.ZERO

	var desired: Vector3 = dir

	# Separation: hounds push each other apart so they don't stack.
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var other_node := other as Node3D
		if other_node == null:
			continue
		var away: Vector3 = global_position - other_node.global_position
		away.y = 0.0
		var d: float = away.length()
		if d > 0.01 and d < separation_radius:
			desired += away.normalized() * (1.0 - d / separation_radius) * separation_strength

	# Slight side-to-side wobble makes them feel alive / animal.
	_wobble_phase += delta * 5.0
	var side := Vector3(-dir.z, 0.0, dir.x)
	desired += side * sin(_wobble_phase) * 0.22

	if desired.length() > 0.01:
		desired = desired.normalized()
	velocity = velocity.move_toward(desired * _speed, acceleration * delta)
	move_and_slide()

	# Billboard: face the camera, but mirror to face the way it runs,
	# and bob its feet so it reads as a trot.
	if sprite != null and absf(velocity.x) > 0.2:
		var should_face_left: bool = velocity.x < 0.0
		if should_face_left != _face_left:
			_face_left = should_face_left
			sprite.flip_h = _face_left
		var trot: float = absf(sin(Time.get_ticks_msec() * 0.014)) * 0.06
		sprite.position.y = SPRITE_BASE_Y + trot
		sprite.scale = Vector3(1.0 - trot * 0.5, 1.0 + trot, 1.0)

	# Catch check (distance-based, no extra Area needed). A hound that is
	# reeling from a leap or a smite cannot bite from inside the radius —
	# that stagger is the whole reward for spending the move.
	if is_stunned():
		return
	if target.has_method("take_damage") and dist <= catch_distance:
		target.take_damage(global_position)
