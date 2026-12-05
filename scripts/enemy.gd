extends CharacterBody2D
class_name Enemy
## A Hound of Hell. It only chases. It cannot be killed in this
## prototype — you escape it by running, hiding behind rocks,
## and dashing through gaps. That is the whole point of the song:
## "Sinnerman, where you gonna run to?"

@export var base_speed: float = 145.0
@export var catch_distance: float = 34.0
@export var separation_radius: float = 44.0
@export var separation_strength: float = 90.0

var target: Node2D = null
var active: bool = true

var _speed: float = 145.0
var _wobble_phase: float = 0.0

@onready var visual: Polygon2D = $Visual


func _ready() -> void:
	# Every hound is slightly different — a small roguelike touch.
	_speed = base_speed * randf_range(0.85, 1.15)
	_wobble_phase = randf_range(0.0, TAU)


func set_speed(value: float) -> void:
	base_speed = value
	_speed = value * randf_range(0.9, 1.1)


func _physics_process(delta: float) -> void:
	if not active or target == null or not is_instance_valid(target):
		velocity = Vector2.ZERO
		move_and_slide()
		return

	var to_target: Vector2 = target.global_position - global_position
	var dir: Vector2 = to_target.normalized()

	# Face the player (visual points up in the scene).
	if to_target.length() > 2.0:
		rotation = to_target.angle() + PI / 2.0

	var velocity_dir: Vector2 = dir

	# Separation: hounds push each other apart so they don't stack.
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var other_node := other as Node2D
		if other_node == null:
			continue
		var away: Vector2 = global_position - other_node.global_position
		var dist: float = away.length()
		if dist > 0.1 and dist < separation_radius:
			velocity_dir += away.normalized() * (1.0 - dist / separation_radius)

	# Slight side-to-side wobble makes them feel alive / animal.
	_wobble_phase += delta * 6.0
	var side := Vector2(-dir.y, dir.x)
	velocity_dir += side * sin(_wobble_phase) * 0.18

	velocity = velocity_dir.normalized() * _speed
	move_and_slide()

	# Catch check (distance-based, no extra Area needed).
	if target.has_method("take_damage") and to_target.length() <= catch_distance:
		target.take_damage(global_position)
