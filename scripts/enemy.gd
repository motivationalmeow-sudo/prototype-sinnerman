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
## Hounds obey gravity like the player does, so a chase across a pit is a
## chase, not a slide along an invisible floor.
@export var gravity: float = 26.0
## A hound will not leap a gap wider than this. The jump is the player's only
## real advantage — handing it to the hounds as well makes every gap they can
## clear worthless, because they cross it as easily as you do and keep coming.
## At 0.7 m they manage a stumble over rubble and nothing more.
@export var max_hop_gap: float = 0.7
@export var hop_speed: float = 5.4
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
var _hop_cooldown: float = 0.0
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


func _gap_ahead(dir_x: float) -> float:
	## How far the floor runs out in the direction of travel, up to 4 m.
	## Returns 0.0 when there is ground under the next step, and a large number
	## when there is no floor at all, so callers can treat it as "do not go".
	if absf(dir_x) < 0.05:
		return 0.0
	var probe := Vector3(global_position.x, global_position.y - 0.6, global_position.z)
	var travel: float = signf(dir_x)
	for step in range(1, 9):
		var x: float = probe.x + travel * step * 0.5
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(x, probe.y + 1.2, probe.z), Vector3(x, probe.y - 1.2, probe.z))
		query.collision_mask = 2
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return step * 0.5
	return 4.0


func _physics_process(delta: float) -> void:
	if _stun_left > 0.0:
		_stun_left -= delta
		velocity.x = move_toward(velocity.x, 0.0, 18.0 * delta)
		if is_on_floor():
			velocity.y = -0.1
		else:
			velocity.y = maxf(velocity.y - gravity * delta, -22.0)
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
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		if is_on_floor():
			velocity.y = -0.1
		else:
			velocity.y = maxf(velocity.y - gravity * delta, -22.0)
		move_and_slide()
		if smoke != null:
			smoke.emitting = false
		return

	var to_target: Vector3 = target.global_position - global_position
	var dist_x: float = to_target.x
	var dist: float = to_target.length()
	var dir_x: float = signf(dist_x) if absf(dist_x) > 0.001 else 0.0

	# In profile there is only one axis to chase along, so the hound runs
	# straight at the player. Separation still matters so a pack does not
	# collapse into one silhouette.
	var desired_x: float = dir_x
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var other_node := other as Node3D
		if other_node == null:
			continue
		var dx: float = global_position.x - other_node.global_position.x
		if absf(dx) < separation_radius and absf(dx) > 0.01:
			desired_x += signf(dx) * (1.0 - absf(dx) / separation_radius) * separation_strength

	# A little animal wobble in the run cadence.
	_wobble_phase += delta * 5.0
	var speed_scale: float = 1.0 + sin(_wobble_phase) * 0.08

	# Stop at the lip of a gap too wide to clear. Without this they walk in and
	# the gaps become a hound disposal system instead of an escape route.
	var gap: float = _gap_ahead(desired_x)
	var want_x: float = clampf(desired_x, -1.0, 1.0)
	if gap > max_hop_gap:
		want_x = -want_x * 0.35        # back off from the edge and pace
	velocity.x = move_toward(velocity.x, want_x * _speed * speed_scale,
		acceleration * delta)
	# Keep the pack on the play plane.
	velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)

	# Gravity, plus a hop when the floor runs out and the player is on the far
	# side of a gap. A hound that cannot follow across a pit is a hound you can
	# simply stand behind, so they jump the short ones.
	if is_on_floor():
		velocity.y = -0.1
		if _gap_ahead(dir_x) <= max_hop_gap and _hop_cooldown <= 0.0 \
				and absf(dist_x) > 0.3:
			# A short gap can be stumbled over; a real one cannot.
			velocity.y = hop_speed
			_hop_cooldown = 0.9
	else:
		velocity.y = maxf(velocity.y - gravity * delta, -22.0)
	_hop_cooldown = maxf(0.0, _hop_cooldown - delta)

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

	if global_position.y < -12.0:
		queue_free()
		return

	# Catch check (distance-based, no extra Area needed). A hound that is
	# reeling from a leap or a smite cannot bite from inside the radius —
	# that stagger is the whole reward for spending the move.
	if is_stunned():
		return
	if target.has_method("take_damage") and dist <= catch_distance:
		target.take_damage(global_position)
