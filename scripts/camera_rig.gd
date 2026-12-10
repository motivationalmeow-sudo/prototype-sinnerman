extends Node3D
## The side-scrolling camera.
##
## Looks straight down -Z at the play plane and pans along X. The framing is
## solved, not eyeballed: eye 4.2 m up, 8 deg down, 29.6 deg FOV, 17 m back puts
## 14 m of corridor on screen, the character at 152 px, the shelf floor at
## y=461 and a visible strip of receding floor so ledges and pits read.
##
## Panning uses a dead zone: the camera only moves once the player leaves the
## middle third of the screen, so small hops do not slide the whole world.
## It also refuses to show past either end of the level.

## Follow target. Falls back to ../Player.
@export var target_path: NodePath

## Where the camera sits before the rig's own drift.
@export var eye_height: float = 4.2
@export var distance: float = 17.0
@export var pitch_degrees: float = 8.0
@export var fov: float = 29.6

## Half-width of the dead zone, in metres. 14 m of screen -> about 2 m of slack
## either side of centre before the camera starts moving.
@export var dead_zone: float = 2.2
## How quickly the camera catches up once it is outside the dead zone.
@export var follow_smoothing: float = 6.0
## Look-ahead in the direction of travel, so you can see what you are running
## into rather than what you just left.
@export var look_ahead: float = 1.1
@export var look_ahead_speed: float = 4.0

@export var shake_decay: float = 2.4
@export var shake_frequency: float = 22.0

var shake: float = 0.0

var _target: Node3D = null
var _base_position: Vector3
var _time: float = 0.0
var _noise := FastNoiseLite.new()
var _level_min_x: float = 0.0
var _level_max_x: float = 56.0
## Where the camera is heading, in metres per second, decided on the physics
## tick. Between ticks it is integrated rather than recomputed; see _process.
var _velocity_x: float = 0.0
var _look: float = 0.0
var _last_target_x: float = 0.0


func _ready() -> void:
	_base_position = position
	# The camera itself sits under the rig; the rig does the panning, so the
	# eye offset is applied once here from the exports rather than being baked
	# into the scene's transform.
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera != null:
		camera.position = Vector3(0.0, eye_height, distance)
		camera.rotation_degrees = Vector3(-pitch_degrees, 0.0, 0.0)
		camera.fov = fov
	if target_path == NodePath():
		target_path = NodePath("../Player")
	_target = get_node_or_null(target_path) as Node3D
	if _target != null:
		_last_target_x = _target.global_position.x
	_noise.frequency = 1.0
	_noise.seed = 7


func configure_bounds(min_x: float, max_x: float) -> void:
	## Keep the frame inside the level so neither end is ever shown as void.
	_level_min_x = min_x
	_level_max_x = max_x


func add_shake(amount: float) -> void:
	if HUD.reduced_motion:
		return
	shake = maxf(shake, amount)


func focus_lord() -> void:
	if HUD.reduced_motion:
		return
	## Briefly tighten the frame for the Lord's entrance, then return to the
	## normal exploration lens so traversal never feels permanently zoomed.
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		return
	var tween := create_tween()
	tween.tween_property(camera, "fov", maxf(22.0, fov - 2.0), 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.38)
	tween.tween_property(camera, "fov", fov, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _physics_process(delta: float) -> void:
	## Decide the pan ONCE per physics tick, where the target actually moves.
	##
	## Everything the camera reads here - the player's position - only changes
	## at this rate, so this is the only rate at which the answer is new. Reading
	## it more often (as the old code did) invents motion between ticks that is
	## really just the smoothing catching up.
	var wanted_x: float = position.x

	if _target != null and is_instance_valid(_target):
		var tx: float = _target.global_position.x
		# Look-ahead: lead the target by its own horizontal speed.
		var vx: float = (tx - _last_target_x) / maxf(delta, 0.0001)
		_last_target_x = tx
		var lead: float = clampf(vx / look_ahead_speed, -1.0, 1.0) * look_ahead
		_look = lerpf(_look, lead, clampf(delta * 3.0, 0.0, 1.0))

		var focus: float = tx + _look
		# Dead zone: only chase once he is past the slack.
		var delta_x: float = focus - position.x
		if absf(delta_x) > dead_zone:
			wanted_x = focus - signf(delta_x) * dead_zone
		else:
			wanted_x = position.x

	# Never show past either end of the level.
	var half: float = 7.0
	wanted_x = clampf(wanted_x, _level_min_x + half, _level_max_x - half)

	# The same smoothing, expressed as a velocity so it can be integrated on
	# frames the physics tick does not land on:
	#   x + (wanted - x) * k  ==  x + (wanted - x) * k / dt * dt
	# so the camera covers exactly the distance it used to, at a steady rate.
	# Capped at 1.0 per tick, which is what lerp's weight did at 60 Hz.
	var weight: float = clampf(delta * follow_smoothing, 0.0, 1.0)
	_velocity_x = (wanted_x - position.x) * weight / maxf(delta, 0.0001)


func _process(delta: float) -> void:
	## Move by a velocity decided on the physics tick, not by a fraction of the
	## gap recomputed here.
	##
	## The old version did `position.x = lerp(position.x, wanted_x,
	## delta * follow_smoothing)` every rendered frame, and
	## `_target.global_position` only changes on PHYSICS ticks. Above 60 fps
	## that is several camera frames per player step: the frame that follows a
	## tick sees the gap at full size and moves a lot, the two after it see a
	## gap that has not grown and crawl. Measured at 144 fps, the per-frame
	## travel ran 14.4 mm, 16.9, 15.8, 18.2 - a stutter every single frame.
	##
	## A camera that stutters is invisible on its own and very visible on the
	## level: the whole corridor judders, and the platforms, being the largest
	## high-contrast shapes on screen, are what the eye picks it up on. It was
	## reported as "the platforms are shaking", which is what it looks like
	## from inside the frame.
	##
	## Integrating a velocity fixed at tick time gives the same total travel as
	## the smoothing did, spread evenly across however many frames the tick
	## covers. A 60 Hz display sees no change at all; a 144 Hz one stops
	## stuttering.
	_time += delta
	position.x += _velocity_x * delta
	position.y = _base_position.y
	position.z = _base_position.z

	# A breath of vertical drift so a static screen is not dead. This moves the
	# camera only, never the world, and at 0.05 m over 20 s it is a slow inhale
	# rather than anything that reads as motion. It also lifts the dead zone's
	# frozen-focus moment and the levelling-off at either end of the level, both
	# of which still read as still.
	position.y = _base_position.y + (sin(_time * 0.31) * 0.05 if not HUD.reduced_motion else 0.0)

	if shake > 0.0:
		shake = maxf(0.0, shake - shake_decay * delta)
		var t: float = shake * shake
		rotation.z = _noise.get_noise_2d(_time * shake_frequency, 0.0) * 0.03 * t
		rotation.x = _noise.get_noise_2d(0.0, _time * shake_frequency) * 0.02 * t
	else:
		rotation.z = lerpf(rotation.z, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		rotation.x = lerpf(rotation.x, 0.0, clampf(delta * 6.0, 0.0, 1.0))
