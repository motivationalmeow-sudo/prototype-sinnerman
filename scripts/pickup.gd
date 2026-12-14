class_name Pickup
extends Area3D
## A collectible — a 2D billboard sprite floating over the 3D rock shelf.
## SOUL = glowing wisp; the currency the shrines take.
## HEART = rare heal. Change `kind` in the Inspector to reuse this
## scene for other pickups later.

signal collected(pickup: Pickup)

enum Kind { SOUL, HEART, GEAR }

const SOUL_TEXTURE := preload("res://assets/placeholders/sprites/soul.png")
const HEART_TEXTURE := preload("res://assets/placeholders/sprites/heart.png")


@export var kind: Kind = Kind.SOUL
@export var gear: GearDefinition

var _time: float = 0.0
var _collected: bool = false
var _base_y: float = 0.95
var _trail: MeshInstance3D
var _heart_orbits: Array[MeshInstance3D] = []
var _player_target: Node3D
var _attraction: float = 0.0
var _next_sparkle: float = 2.4

@onready var sprite: Sprite3D = $Sprite
@onready var halo: OmniLight3D = $Halo


func _ready() -> void:
	_base_y = sprite.position.y if sprite != null else 0.95
	_next_sparkle = randf_range(1.6, 3.4)
	body_entered.connect(_on_body_entered)
	_apply_kind_visuals()
	if kind == Kind.GEAR and gear != null:
		var item_label := Label3D.new()
		item_label.name = "GearName"
		var rarity_names := ["COMMON", "RARE", "LEGENDARY"]
		var bonus_text := gear.bonus_summary()
		item_label.text = "%s\n%s · %s" % [
			gear.display_name,
			rarity_names[clampi(gear.rarity, 0, rarity_names.size() - 1)],
			bonus_text,
		]
		item_label.font_size = 16
		item_label.outline_size = 8
		item_label.modulate = gear.accent
		item_label.pixel_size = 0.006
		item_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		item_label.position.y = 1.55
		add_child(item_label)
	if kind == Kind.SOUL:
		# A faint rotating aureole gives the wisp a readable collectible trail
		# without adding particle overdraw to the busy combat lane.
		var ring := TorusMesh.new()
		ring.inner_radius = 0.22
		ring.outer_radius = 0.27
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.3, 0.65, 0.72, 0.46)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.emission_enabled = true
		material.emission = Color(0.11, 0.38, 0.46)
		var mesh := MeshInstance3D.new()
		mesh.mesh = ring
		mesh.material_override = material
		mesh.position.y = 0.72
		mesh.rotation.x = PI * 0.5
		add_child(mesh)
		_trail = mesh
	elif kind == Kind.HEART:
		# The heart gets a pair of crossed metal aureoles rather than the soul's
		# single ground ring, making the rarer heal readable as a distinct relic.
		for orbit_index in 2:
			var orbit_mesh := TorusMesh.new()
			orbit_mesh.inner_radius = 0.27
			orbit_mesh.outer_radius = 0.305
			var orbit_material := StandardMaterial3D.new()
			orbit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			orbit_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			orbit_material.albedo_color = (
				Color(0.95, 0.31, 0.42, 0.72)
				if orbit_index == 0 else Color(0.82, 0.58, 0.25, 0.68)
			)
			orbit_material.emission_enabled = true
			orbit_material.emission = Color(0.75, 0.12, 0.2) if orbit_index == 0 else Color(0.42, 0.23, 0.05)
			var orbit := MeshInstance3D.new()
			orbit.mesh = orbit_mesh
			orbit.material_override = orbit_material
			orbit.position.y = 0.95
			orbit.rotation.z = 0.42 if orbit_index == 0 else -0.42
			orbit.rotation.y = 0.22 if orbit_index == 0 else -0.22
			add_child(orbit)
			_heart_orbits.append(orbit)


func _apply_kind_visuals() -> void:
	if sprite == null:
		return
	if kind == Kind.SOUL:
		sprite.texture = SOUL_TEXTURE
		sprite.pixel_size = 0.00565
		if halo != null:
			halo.light_color = Color(0.48, 0.72, 0.78)
			halo.light_energy = 1.3
	elif kind == Kind.HEART:
		sprite.texture = HEART_TEXTURE
		sprite.pixel_size = 0.00565
		if halo != null:
			halo.light_color = Color(1.0, 0.3, 0.4)
			halo.light_energy = 1.2
	else:
		sprite.texture = SOUL_TEXTURE
		sprite.pixel_size = 0.0062
		sprite.modulate = gear.accent if gear != null else Color(1.0, 0.76, 0.32)
		if halo != null:
			halo.light_color = gear.accent if gear != null else Color(1.0, 0.7, 0.25)
			halo.light_energy = 1.65


func _process(delta: float) -> void:
	_time += delta
	if kind == Kind.HEART and not HUD.reduced_motion and _time >= _next_sparkle:
		_spawn_rare_sparkle()
		_next_sparkle = _time + randf_range(2.4, 4.2)
	if _player_target == null or not is_instance_valid(_player_target):
		var players := get_tree().get_nodes_in_group("players")
		if not players.is_empty():
			_player_target = players[0] as Node3D
	if _player_target != null:
		var target_point := _player_target.global_position + Vector3(0.0, 0.72, 0.0)
		var distance := global_position.distance_to(target_point)
		_attraction = move_toward(_attraction, 1.0 if distance < 2.6 else 0.0, delta * 1.8)
		if distance < 2.6:
			var speed := 2.8 if kind == Kind.SOUL else 2.2
			global_position = global_position.move_toward(target_point, delta * speed)
	# Bob + tilt + pulse. Reduced-motion mode preserves a quiet idle shimmer.
	var motion_scale := 0.2 if HUD.reduced_motion else 1.0
	if sprite != null:
		sprite.position.y = _base_y + sin(_time * 2.4) * 0.13 * motion_scale
		sprite.rotation.y = sin(_time * 1.4) * 0.12 * motion_scale
		var pulse: float = 1.0 + sin(_time * 3.6) * 0.08 * motion_scale + _attraction * 0.14
		sprite.scale = Vector3(pulse, pulse, 1.0)
	if halo != null:
		var glow_scale := 0.4 if HUD.reduced_glow else 1.0
		var base_energy := 1.3 if kind == Kind.SOUL else 1.2
		halo.light_energy = base_energy * (0.85 + sin(_time * 4.2) * 0.2) * glow_scale
	if _trail != null:
		_trail.rotation.y = _time * 1.8 * motion_scale
		_trail.scale = Vector3.ONE * (0.92 + sin(_time * 3.0) * 0.08 * motion_scale)
		var trail_material := _trail.material_override as StandardMaterial3D
		if trail_material != null:
			trail_material.emission_energy_multiplier = 0.18 if HUD.reduced_glow else 1.0
	for orbit_index in _heart_orbits.size():
		var orbit := _heart_orbits[orbit_index]
		var side := 1.0 if orbit_index == 0 else -1.0
		orbit.rotation.z = side * (0.42 + sin(_time * 1.6 + float(orbit_index)) * 0.08 * motion_scale)
		orbit.rotation.y = side * (0.22 + sin(_time * 1.2 + float(orbit_index)) * 0.1 * motion_scale)
		var orbit_material := orbit.material_override as StandardMaterial3D
		if orbit_material != null:
			orbit_material.emission_energy_multiplier = 0.45 if HUD.reduced_glow else 1.0


func _spawn_rare_sparkle() -> void:
	if HUD.reduced_particles or HUD.reduced_glow:
		return
	var sparkle := Node3D.new()
	sparkle.name = "HeartRelicGlint"
	sparkle.position = Vector3(randf_range(-0.28, 0.28), 1.25 + randf_range(-0.12, 0.12), 0.14)
	add_child(sparkle)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.86, 0.52, 0.88)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.62, 0.22)
	material.emission_energy_multiplier = 1.2
	for i in 2:
		var ray := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.025, 0.18 if i == 0 else 0.035, 0.025)
		ray.mesh = mesh
		ray.material_override = material
		ray.rotation.z = PI * 0.25 if i == 1 else 0.0
		sparkle.add_child(ray)
	var tween := create_tween()
	var scale_tween := tween.tween_property(sparkle, "scale", Vector3.ONE * 1.25, 0.18)
	scale_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.3)
	tween.tween_callback(sparkle.queue_free)


func _play_collect_effect() -> void:
	if HUD.reduced_particles:
		return
	var parent := get_parent()
	if parent == null:
		return
	var tint := Color(0.28, 0.86, 1.0)
	if kind == Kind.HEART:
		tint = Color(1.0, 0.34, 0.48)
	elif kind == Kind.GEAR and gear != null:
		tint = gear.accent
	var burst := CPUParticles3D.new()
	burst.name = "HeartCollectBurst"
	if kind == Kind.SOUL:
		burst.name = "SoulCollectBurst"
	elif kind == Kind.GEAR:
		burst.name = "GearCollectBurst"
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
