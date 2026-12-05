extends Node3D
## Cinematic-ish 2.5D camera: a fixed, tilted view of the rock shelf that
## drifts a touch toward the Sinnerman, plus trauma-based screen shake.
## The framing (eye height 20.25 m, ~57° down, 50° FOV) is tuned so the
## whole arena fills the 16:9 diorama and the HUD has room at the top.


@export var target_path: NodePath
@export var follow_strength: float = 0.12
@export var follow_clamp: Vector2 = Vector2(1.1, 0.55)  # metres of sway
@export var shake_decay: float = 2.4
@export var shake_frequency: float = 22.0

var shake: float = 0.0

var _target: Node3D = null
var _base_position: Vector3
var _time: float = 0.0
var _noise := FastNoiseLite.new()


func _ready() -> void:
	_base_position = position
	if target_path == NodePath():
		target_path = NodePath("../Player")
	_target = get_node_or_null(target_path) as Node3D
	_noise.frequency = 1.0
	_noise.seed = 7


func add_shake(amount: float) -> void:
	shake = maxf(shake, amount)


func _process(delta: float) -> void:
	_time += delta
	var wanted: Vector3 = Vector3.ZERO
	if _target != null and is_instance_valid(_target):
		wanted.x = clampf(_target.global_position.x * follow_strength, -follow_clamp.x, follow_clamp.x)
		wanted.z = clampf(_target.global_position.z * follow_strength, -follow_clamp.y, follow_clamp.y)

	# Idle drift: a slow breath so the diorama never feels pinned.
	wanted.x += sin(_time * 0.23) * 0.12
	wanted.z += cos(_time * 0.19) * 0.08

	var goal: Vector3 = _base_position + wanted
	position = position.lerp(goal, clampf(delta * 1.8, 0.0, 1.0))

	# Trauma shake (used by the hounds when they land a hit).
	if shake > 0.0:
		shake = maxf(0.0, shake - shake_decay * delta)
		var t: float = shake * shake
		rotation.z = _noise.get_noise_2d(_time * shake_frequency, 0.0) * 0.06 * t
		rotation.x = _noise.get_noise_2d(0.0, _time * shake_frequency) * 0.04 * t
	else:
		rotation.z = lerpf(rotation.z, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		rotation.x = lerpf(rotation.x, 0.0, clampf(delta * 6.0, 0.0, 1.0))
