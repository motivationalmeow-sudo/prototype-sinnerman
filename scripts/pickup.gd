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
		if halo != null:
			halo.light_color = Color(0.35, 0.85, 1.0)
			halo.light_energy = 1.6
	else:
		sprite.texture = HEART_TEXTURE
		if halo != null:
			halo.light_color = Color(1.0, 0.3, 0.4)
			halo.light_energy = 1.2


func _process(delta: float) -> void:
	_time += delta
	# Bob + tilt + pulse. Cheap, readable, no animation frames needed.
	if sprite != null:
		sprite.position.y = _base_y + sin(_time * 2.4) * 0.13
		sprite.rotation.y = sin(_time * 1.4) * 0.12
		var pulse: float = 1.0 + sin(_time * 3.6) * 0.08
		sprite.scale = Vector3(pulse, pulse, 1.0)
	if halo != null:
		halo.light_energy = (1.6 if kind == Kind.SOUL else 1.2) * (0.85 + sin(_time * 4.2) * 0.2)
	if _trail != null:
		_trail.rotation.y = _time * 1.8
		_trail.scale = Vector3.ONE * (0.92 + sin(_time * 3.0) * 0.08)


func _on_body_entered(body: Node3D) -> void:
	if _collected:
		return
	if body is Player:
		_collected = true
		collected.emit(self)
		call_deferred("queue_free")
