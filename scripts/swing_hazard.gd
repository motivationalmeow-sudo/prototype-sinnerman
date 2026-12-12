class_name SwingHazard
extends Area3D
## A single slow, readable pendulum hazard introduces the sweep in the first arena.
## It damages on contact but never blocks movement; the player can wait, jump,
## dash or brace through its predictable sweep.

@export var sweep_width: float = 1.0
@export var cycle_speed: float = 0.78
@export var damage_cooldown: float = 1.0
@export var reliquary_tint: Color = Color(0.27, 0.21, 0.14, 1.0)
## Restrained warm pulse starts shortly before the reliquary crosses the lane.
@export_range(0.0, 1.0, 0.05) var telegraph_intensity: float = 0.6

var _origin := Vector3.ZERO
var _time := 0.0
var _cooldown := 0.0
var _orb_material: StandardMaterial3D
var _chain: MeshInstance3D


func _ready() -> void:
	name = "SwingingReliquary"
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	monitorable = false
	_origin = position
	var shape := SphereShape3D.new()
	shape.radius = 0.42
	var hit_shape := CollisionShape3D.new()
	hit_shape.name = "DamageVolume"
	hit_shape.shape = shape
	add_child(hit_shape)
	var orb := MeshInstance3D.new()
	orb.name = "WeightedReliquary"
	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.36
	orb_mesh.height = 0.72
	orb_mesh.radial_segments = 10
	orb_mesh.rings = 6
	orb.mesh = orb_mesh
	orb.scale = Vector3(1.0, 1.2, 0.72)
	_orb_material = StandardMaterial3D.new()
	_orb_material.albedo_color = reliquary_tint
	_orb_material.roughness = 0.82
	_orb_material.metallic = 0.18
	_orb_material.emission_enabled = true
	_orb_material.emission = reliquary_tint.lightened(0.18)
	_orb_material.emission_energy_multiplier = 0.22
	orb.material_override = _orb_material
	add_child(orb)
	var chain_mesh := CylinderMesh.new()
	chain_mesh.top_radius = 0.025
	chain_mesh.bottom_radius = 0.035
	chain_mesh.height = 1.35
	chain_mesh.radial_segments = 6
	_chain = MeshInstance3D.new()
	_chain.name = "SuspensionChain"
	_chain.mesh = chain_mesh
	_chain.position.y = 0.9
	var chain_material := StandardMaterial3D.new()
	chain_material.albedo_color = Color(0.22, 0.2, 0.17)
	chain_material.metallic = 0.36
	chain_material.roughness = 0.76
	_chain.material_override = chain_material
	add_child(_chain)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_time += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	# Constant, slow horizontal sweep; restrained vertical and angular motion
	# make the cycle legible without a fast or screen-filling swing.
	var phase := _time * cycle_speed
	position.x = _origin.x + sin(phase) * sweep_width
	position.y = _origin.y + (1.0 - cos(phase)) * 0.14
	rotation.z = sin(phase) * 0.16
	if _orb_material != null:
		# The reliable mid-sweep is the danger moment. A slow warm brightening
		# begins just before it, giving the player a readable timing cue without
		# a screen flash or a new object cluttering the arena.
		var approach := clampf(1.0 - absf(sin(phase)) * 2.2, 0.0, 1.0)
		var pulse := approach * telegraph_intensity
		_orb_material.emission_energy_multiplier = 0.08 if HUD.reduced_glow else 0.12 + pulse * 0.5
	if HUD.reduced_motion and _chain != null:
		_chain.rotation.z = 0.0
	else:
		_chain.rotation.z = -rotation.z * 0.55


func _on_body_entered(body: Node3D) -> void:
	if _cooldown > 0.0:
		return
	var player := body as Player
	if player == null or not player.active:
		return
	_cooldown = damage_cooldown
	player.take_damage(global_position)
