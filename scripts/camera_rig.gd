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
	shake = maxf(shake, amount)


func _process(delta: float) -> void:
	_time += delta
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
	position.x = lerpf(position.x, wanted_x, clampf(delta * follow_smoothing, 0.0, 1.0))
	position.y = _base_position.y
	position.z = _base_position.z

	# A breath of vertical drift so a static screen is not dead.
	position.y = _base_position.y + sin(_time * 0.31) * 0.05

	if shake > 0.0:
		shake = maxf(0.0, shake - shake_decay * delta)
		var t: float = shake * shake
		rotation.z = _noise.get_noise_2d(_time * shake_frequency, 0.0) * 0.03 * t
		rotation.x = _noise.get_noise_2d(0.0, _time * shake_frequency) * 0.02 * t
	else:
		rotation.z = lerpf(rotation.z, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		rotation.x = lerpf(rotation.x, 0.0, clampf(delta * 6.0, 0.0, 1.0))
