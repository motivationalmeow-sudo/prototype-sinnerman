class_name Pickup
extends Area3D
## A collectible — a 2D billboard sprite floating over the 3D rock shelf.
## SOUL = glowing wisp; the currency the shrines take.
## HEART = rare heal. Change `kind` in the Inspector to reuse this
## scene for other pickups later.

signal collected(pickup: Pickup)

enum Kind { SOUL, HEART }

const SOUL_TEXTURE := preload("res://assets/placeholders/sprites/soul.png")
const HEART_TEXTURE := preload("res://assets/placeholders/sprites/heart.png")


@export var kind: Kind = Kind.SOUL

var _time: float = 0.0
var _collected: bool = false
var _base_y: float = 0.95
var _trail: MeshInstance3D
var _player_target: Node3D
var _attraction: float = 0.0

@onready var sprite: Sprite3D = $Sprite
@onready var halo: OmniLight3D = $Halo


func _ready() -> void:
	_base_y = sprite.position.y if sprite != null else 0.95
	body_entered.connect(_on_body_entered)
	_apply_kind_visuals()
	if kind == Kind.SOUL:
		# A faint rotating aureole gives the wisp a readable collectible trail
		# without adding particle overdraw to the busy combat lane.
		var ring := TorusMesh.new()
		ring.inner_radius = 0.22
		ring.outer_radius = 0.27
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.28, 0.82, 1.0, 0.52)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.emission_enabled = true
		material.emission = Color(0.12, 0.62, 1.0)
		var mesh := MeshInstance3D.new()
		mesh.mesh = ring
		mesh.material_override = material
		mesh.position.y = 0.72
		mesh.rotation.x = PI * 0.5
		add_child(mesh)
		_trail = mesh


func _apply_kind_visuals() -> void:
	if sprite == null:
		return
	if kind == Kind.SOUL:
		sprite.texture = SOUL_TEXTURE
		sprite.pixel_size = 0.00565
		if halo != null:
			halo.light_color = Color(0.35, 0.85, 1.0)
			halo.light_energy = 1.6
	else:
		sprite.texture = HEART_TEXTURE
		sprite.pixel_size = 0.00565
		if halo != null:
			halo.light_color = Color(1.0, 0.3, 0.4)
			halo.light_energy = 1.2


func _process(delta: float) -> void:
	_time += delta
	if _player_target == null or not is_instance_valid(_player_target):
		var players := get_tree().get_nodes_in_group("players")
		if not players.is_empty():
			_player_target = players[0] as Node3D
	if _player_target != null:
		var target_point := _player_target.global_position + Vector3(0.0, 0.72, 0.0)
		var distance := global_position.distance_to(target_point)
		_attraction = move_toward(_attraction, 1.0 if distance < 2.6 else 0.0, delta * 1.8)
		if distance < 2.6:
			global_position = global_position.move_toward(target_point, delta * (2.8 if kind == Kind.SOUL else 2.2))
	# Bob + tilt + pulse. Cheap, readable, no animation frames needed.
	if sprite != null:
		sprite.position.y = _base_y + sin(_time * 2.4) * 0.13
		sprite.rotation.y = sin(_time * 1.4) * 0.12
		var pulse: float = 1.0 + sin(_time * 3.6) * 0.08 + _attraction * 0.14
		sprite.scale = Vector3(pulse, pulse, 1.0)
	if halo != null:
		halo.light_energy = (1.6 if kind == Kind.SOUL else 1.2) * (0.85 + sin(_time * 4.2) * 0.2)
	if _trail != null:
		_trail.rotation.y = _time * 1.8
		_trail.scale = Vector3.ONE * (0.92 + sin(_time * 3.0) * 0.08)


func _play_collect_effect() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var tint := Color(0.28, 0.86, 1.0) if kind == Kind.SOUL else Color(1.0, 0.34, 0.48)
	var burst := CPUParticles3D.new()
	burst.name = "SoulCollectBurst" if kind == Kind.SOUL else "HeartCollectBurst"
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.amount = 18 if kind == Kind.SOUL else 13
	burst.lifetime = 0.48
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.12
	burst.direction = Vector3(0.0, 0.6, 0.0)
	burst.spread = 165.0
	burst.initial_velocity_min = 1.4 if kind == Kind.SOUL else 2.2
	burst.initial_velocity_max = 2.8 if kind == Kind.SOUL else 3.8
	burst.gravity = Vector3(0.0, 0.5, 0.0)
	burst.scale_amount_min = 0.025
	burst.scale_amount_max = 0.075
	var mote := SphereMesh.new()
	mote.radius = 0.04
	mote.height = 0.08
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint * 0.7
	mote.material = material
	burst.mesh = mote
	parent.add_child(burst)
	burst.global_position = global_position + Vector3(0.0, 0.65, 0.0)
	burst.emitting = true
	get_tree().create_timer(0.7).timeout.connect(burst.queue_free)

	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.12
	ring_mesh.outer_radius = 0.16
	ring.mesh = ring_mesh
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_material.albedo_color = Color(tint, 0.8)
	ring_material.emission_enabled = true
	ring_material.emission = tint
	ring.material_override = ring_material
	ring.rotation.x = PI * 0.5
	parent.add_child(ring)
	ring.global_position = global_position + Vector3(0.0, 0.62, 0.04)
	var tween := create_tween()
	tween.parallel().tween_property(ring, "scale", Vector3.ONE * 4.0, 0.32)
	tween.parallel().tween_property(ring, "transparency", 0.95, 0.32)
	tween.tween_callback(ring.queue_free)


func _on_body_entered(body: Node3D) -> void:
	if _collected:
		return
	if body is Player:
		_collected = true
		_play_collect_effect()
		collected.emit(self)
		call_deferred("queue_free")
