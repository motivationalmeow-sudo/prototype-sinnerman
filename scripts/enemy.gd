class_name Enemy
extends CharacterBody3D
## A Hound of Hell — a 3D body with a 2D billboard sprite that always
## turns to face the camera.
##
## It hunts, it can be killed, and it TELEGRAPHS before it bites. That last one
## is not polish: the moment the player can choose to fight instead of run, a
## bite with no warning becomes unavoidable damage rather than a mistake. The
## windup is what makes standing your ground a decision.
##
## The sprite art faces left, so moving right mirrors the billboard —
## that is what makes a flat PNG read as a prowling animal.

## Fired once, when a killing blow lands. main.gd pays a soul for it.
signal died(hound: Enemy)
## Raised once at bite wind-up so the warning is audible as well as visible.
signal bite_telegraph_started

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
## Health. Two hits by default, so a single swing is a stagger and a second
## swing inside the window is the kill - the fight has a rhythm rather than
## being a one-press delete.
@export var max_hp: int = 2
## Telegraph. The hound crouches and its eyes flare for this long before the
## bite lands, and a bite that is still winding up is cancelled if it is
## interrupted. Long enough to react to, short enough to stay frightening.
@export var windup_time: float = 0.45
## How far it can start a lunge from.
@export var lunge_range: float = 2.2
## Cooldown between bites, so a hound cannot chain three bites in a second.
@export var bite_cooldown: float = 1.4
## How much faster than the player a "swift" variant runs. 1.0 = normal.
@export var speed_multiplier: float = 1.0
## Tint of the eyes, so a swift hound reads at a glance.
@export var eye_color: Color = Color(1.0, 0.45, 0.2, 1.0)
## A deliberate heavy variant: slower approach, one extra hit, and broader silhouette.
@export var armored: bool = false

var target: Node3D = null
var active: bool = true
## Reached zero hp: the hound is dying and must not bite, be hit again or be
## counted by anything that asks "is it alive".
var dead: bool = false

var _hp: int = 2
var _windup_left: float = 0.0
var _bite_cooldown_left: float = 0.0
var _dying: bool = false

var _speed: float = 4.1
var _stun_left: float = 0.0
var _slow_left: float = 0.0
var _slow_factor: float = 1.0
var _wobble_phase: float = 0.0
var _hop_cooldown: float = 0.0
var _stagger_side: float = 1.0
var _stagger_squash: float = 0.0
var _base_sprite_tint: Color = Color.WHITE
var _silhouette_scale := Vector3.ONE
var _tell_ring: MeshInstance3D
var _tell_material: StandardMaterial3D
## Whether the billboard is MIRRORED. The strip is drawn facing LEFT, so
## `mirrored == false` faces left and `mirrored == true` faces right. Naming it
## `_face_left` is how this went wrong twice: flip_h = true means the sprite
## faces RIGHT, so every assignment against a "left" concept was inverted.
var _mirrored: bool = false

@onready var sprite: Sprite3D = $Sprite
@onready var eyes: OmniLight3D = $Eyes
@onready var smoke: CPUParticles3D = $Smoke


func _ready() -> void:
	floor_max_angle = deg_to_rad(68.0)
	add_to_group("enemies")
	if armored:
		max_hp = maxi(max_hp, 3)
		speed_multiplier *= 0.78
		eye_color = Color(0.62, 0.38, 0.2, 1.0)
	if smoke != null:
		smoke.add_to_group("environment_particles")
		smoke.set_meta("default_amount", smoke.amount)
	# Every hound is slightly different — a small roguelike touch.
	_hp = max_hp
	_speed = base_speed * speed_multiplier * randf_range(0.85, 1.15)
	_wobble_phase = randf_range(0.0, TAU)
	if sprite != null:
		SpriteTint.set_key_lift(sprite)
		# Give each hound a restrained coat cast so a pack reads as individuals,
		# not copies of one flat sprite. Keep the color near-neutral for clarity.
		var coat_tints: Array[Color] = [
			Color(0.84, 0.88, 0.98),
			Color(0.92, 0.78, 0.68),
			Color(0.72, 0.86, 0.92),
			Color(0.82, 0.92, 0.78),
		]
		_base_sprite_tint = SpriteTint.lift(coat_tints[randi() % coat_tints.size()])
		if armored:
			_base_sprite_tint = _base_sprite_tint.lerp(Color(0.58, 0.48, 0.36, 1.0), 0.3)
		sprite.modulate = _base_sprite_tint
		if smoke != null:
			smoke.color = _base_sprite_tint
		# Swift hounds are lean and tall; ordinary ones get small chunky variants.
		# Shape variation survives the billboard animation and improves pack reads.
		if armored:
			_silhouette_scale = Vector3(1.22, 0.94, 1.0)
		elif speed_multiplier > 1.1:
			_silhouette_scale = Vector3(0.88, 1.14, 1.0)
		else:
			_silhouette_scale = Vector3(1.08, 0.94, 1.0) if randf() < 0.38 else Vector3.ONE
		sprite.scale = _silhouette_scale
		sprite.flip_h = _mirrored
	if eyes != null:
		eyes.light_color = eye_color
		eyes.light_energy = randf_range(0.7, 1.2)
	# Ground-level warning ring supplements the crouch and eye flare, making
	# the bite tell legible when the sprite is small or partially occluded.
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.48
	ring_mesh.outer_radius = 0.54
	_tell_ring = MeshInstance3D.new()
	_tell_ring.name = "BiteTellRing"
	_tell_ring.mesh = ring_mesh
	_tell_material = StandardMaterial3D.new()
	_tell_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tell_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tell_material.albedo_color = Color(eye_color, 0.35)
	_tell_material.emission_enabled = true
	_tell_material.emission = eye_color
	_tell_material.emission_energy_multiplier = 0.65
	_tell_ring.material_override = _tell_material
	_tell_ring.position = Vector3(0.0, 0.025, 0.0)
	_tell_ring.visible = false
	add_child(_tell_ring)


func set_speed(value: float) -> void:
	base_speed = value
	_speed = value * randf_range(0.9, 1.1)


func apply_slow(duration: float, factor: float) -> void:
	if dead or _dying or duration <= 0.0:
		return
	_slow_left = maxf(_slow_left, duration)
	_slow_factor = minf(_slow_factor, clampf(factor, 0.1, 1.0))


func is_target_in_range() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	return to_target.length() <= catch_distance


func hurt(damage: int, from_x: float, knockback: float, stun_seconds: float = -1.0) -> bool:
	## Take a blow from the sword. Returns true if this killed it.
	##
	## The windup is cancelled on any hit: interrupting a lunge is the reward for
	## swinging into it, and it is what makes the telegraph worth watching.
	if dead or _dying:
		return false
	_hp -= damage
	# A surviving hound keeps a faint bruised coat cast after impact, giving
	# its remaining health a visual state without changing its sprite layout.
	if _hp > 0:
		_base_sprite_tint = _base_sprite_tint.lerp(Color(0.72, 0.42, 0.36, 1.0), 0.18)
		if smoke != null:
			smoke.color = _base_sprite_tint
	# A sharp warm flash marks the exact impact frame; the brief return keeps
	# enemy silhouettes and telegraphs readable during multi-hound fights.
	if sprite != null:
		var flash := create_tween()
		flash.tween_property(
			sprite, "modulate", Color(1.8, 1.35, 0.95, 1.0) * _base_sprite_tint, 0.055
		)
		flash.tween_property(sprite, "modulate", _base_sprite_tint, 0.16)
	_windup_left = 0.0
	_bite_cooldown_left = maxf(_bite_cooldown_left, bite_cooldown * 0.5)
	if _hp <= 0:
		_emit_impact_sparks(signf(global_position.x - from_x))
		_die()
		return true
	var away: float = signf(global_position.x - from_x)
	if absf(away) < 0.01:
		away = 1.0
	knock(Vector3(away * knockback, 2.0, 0.0), stun_seconds)
	return false


func _die() -> void:
	## Fall over, stop being a threat, then leave. Nothing is removed instantly:
	## a hound that vanishes on the frame it dies reads as a despawn, not a kill.
	_dying = true
	dead = true
	active = false
	_windup_left = 0.0
	velocity = Vector3.ZERO
	if smoke != null:
		smoke.emitting = true
	died.emit(self)
	var tween := create_tween()
	tween.tween_property(self, "rotation:z", PI * 0.5, 0.35)
	if sprite != null:
		tween.parallel().tween_property(
			sprite, "scale", _silhouette_scale * Vector3(1.18, 0.72, 1.0), 0.28
		)
		var death_tint := create_tween()
		death_tint.tween_property(
			sprite, "modulate", Color(0.48, 0.52, 0.62, 1.0) * _base_sprite_tint, 0.28
		)
	tween.tween_interval(0.25)
	tween.tween_callback(queue_free)


func stun(seconds: float = -1.0) -> void:
	## Reel. Used when the player vaults over this hound: the leap costs a key
	## press and gives the hound a reason not to simply keep chasing.
	_stun_left = maxf(_stun_left, seconds if seconds > 0.0 else stun_duration)
	velocity = Vector3.ZERO


func _emit_impact_sparks(direction_x: float) -> void:
	for prop in get_tree().get_nodes_in_group("reactive_props"):
		if prop.has_method("react_to_combat"):
			prop.react_to_combat(global_position)
	for light in get_tree().get_nodes_in_group("reactive_lights"):
		if light.has_method("react_to_combat"):
			light.react_to_combat(global_position)
	if HUD.reduced_particles:
		return
	var sparks := CPUParticles3D.new()
	sparks.name = "ImpactSparks"
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = 10
	sparks.lifetime = 0.24
	sparks.direction = Vector3(direction_x, 0.45, 0.0)
	sparks.spread = 48.0
	sparks.initial_velocity_min = 1.2
	sparks.initial_velocity_max = 3.2
	sparks.gravity = Vector3(0.0, -3.2, 0.0)
	sparks.scale_amount_min = 0.018
	sparks.scale_amount_max = 0.055
	var spark := SphereMesh.new()
	spark.radius = 0.04
	spark.height = 0.08
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = eye_color.lightened(0.18)
	material.emission_enabled = true
	material.emission = eye_color
	spark.material = material
	sparks.mesh = spark
	sparks.position = Vector3(0.0, 0.58, 0.0)
	add_child(sparks)
	sparks.emitting = true
	get_tree().create_timer(0.45).timeout.connect(sparks.queue_free)


func knock(impulse: Vector3, stun_seconds: float = -1.0) -> void:
	## Shoved by a swing: slide back and reel for a moment.
	_emit_impact_sparks(signf(impulse.x))
	var flat := Vector3(impulse.x, 0.0, impulse.z)
	velocity += flat
	_stagger_side = signf(impulse.x) if not is_zero_approx(impulse.x) else 1.0
	_stagger_squash = 1.0
	stun(stun_seconds)


func _update_bite(delta: float, dist: float) -> void:
	## The bite, with a telegraph in front of it.
	##
	## Without the windup a hound that gets inside `catch_distance` bites on the
	## same frame it arrives, which the player cannot answer - fine when the only
	## verb was "run", unfair once "swing" is an option. The crouch is the tell:
	## eyes flare, the billboard compresses, and a hit in that window cancels it.
	_bite_cooldown_left = maxf(0.0, _bite_cooldown_left - delta)

	if _windup_left > 0.0:
		_windup_left -= delta
		# Hold still while winding up: a lunge that also tracks you is unreadable.
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		if is_on_floor():
			velocity.y = -0.1
		if _windup_left <= 0.0:
			_bite_cooldown_left = bite_cooldown
			if is_stunned() or dead:
				return
			if dist <= catch_distance * 1.6 and target.has_method("take_damage"):
				target.take_damage(global_position)
		return

	if is_stunned() or dead or not active:
		return
	if _bite_cooldown_left > 0.0:
		return
	# Close enough to commit, and not already reeling. (Spelled out rather than
	# mixing and/or on one line: `a and b or c` binds as `(a and b) or c`, which
	# made the catch radius bypass the range test entirely.)
	if dist <= lunge_range:
		_windup_left = windup_time
		bite_telegraph_started.emit()


func is_stunned() -> bool:
	return _stun_left > 0.0


func _has_footing(dir_x: float) -> bool:
	## Is there floor one step ahead in this direction, at foot level? One step
	## is 0.45 m, a little wider than the collider, so a hound cannot stand with
	## its centre over solid ground and its far edge over nothing.
	var feet: float = global_position.y
	var x: float = global_position.x + signf(dir_x) * 0.45
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(x, feet + 0.35, global_position.z), Vector3(x, feet - 0.9, global_position.z)
	)
	query.collision_mask = 2
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _gap_ahead(dir_x: float, reach: float = 4.0) -> float:
	## How far the floor runs out in the direction of travel, up to `reach`.
	## Returns 0.0 when there is ground under the next step, and a large number
	## when there is no floor at all, so callers can treat it as "do not go".
	##
	## The probe starts at the FOOT LINE (global_position.y), not 0.6 m below it.
	## Probing below the feet meant a hound standing on a raised slab saw the
	## slab's own top surface at a lower level as "floor" all the way over the
	## edge, so it walked off ledges with no warning - the one case the gap test
	## exists to prevent.
	if absf(dir_x) < 0.05:
		return 0.0
	var feet: float = global_position.y
	var probe := Vector3(global_position.x, feet, global_position.z)
	var travel: float = signf(dir_x)
	var span: float = minf(reach, 4.0)
	for step in range(1, int(span / 0.5) + 1):
		var x: float = probe.x + travel * step * 0.5
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(x, feet + 0.35, probe.z), Vector3(x, feet - 1.2, probe.z)
		)
		query.collision_mask = 2
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return step * 0.5
	return 4.0


func _physics_process(delta: float) -> void:
	if _slow_left > 0.0:
		_slow_left = maxf(0.0, _slow_left - delta)
		if _slow_left <= 0.0:
			_slow_factor = 1.0
	if _dying:
		if is_on_floor():
			velocity.y = -0.1
		else:
			velocity.y = maxf(velocity.y - gravity * delta, -22.0)
		move_and_slide()
		return
	if _stun_left > 0.0:
		_stun_left -= delta
		velocity.x = move_toward(velocity.x, 0.0, 18.0 * delta)
		if is_on_floor():
			velocity.y = -0.1
		else:
			velocity.y = maxf(velocity.y - gravity * delta, -22.0)
		move_and_slide()
		_stagger_squash = move_toward(_stagger_squash, 0.0, delta * 1.6)
		if sprite != null:
			# Dazed: rock and compress the billboard so hit-stun reads distinctly
			# from the longer side-fall used on defeat.
			sprite.rotation.z = (
				sin(Time.get_ticks_msec() * 0.03) * 0.12 + _stagger_side * 0.11 * _stagger_squash
			)
			sprite.scale = (
				_silhouette_scale
				* Vector3(1.0 + _stagger_squash * 0.12, 1.0 - _stagger_squash * 0.14, 1.0)
			)
		if smoke != null:
			smoke.emitting = false
		return
	_stagger_squash = move_toward(_stagger_squash, 0.0, delta * 2.2)
	if sprite != null:
		sprite.rotation.z = 0.0
		if absf(velocity.x) <= 0.2:
			sprite.scale = sprite.scale.lerp(Vector3.ONE, delta * 8.0)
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
	# Separation is CLAMPED so it can never outvote the chase.
	#
	# It used to sum freely: two hounds crowding the same side added up to 4.4 m
	# of push against a chase vector of 1.0, so a hound in a pack walked away
	# from the player entirely. The player's report was "they walk the opposite
	# direction", and that is exactly what the arithmetic did. Separation now
	# nudges the heading; it never reverses it.
	var push: float = 0.0
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var other_node := other as Node3D
		if other_node == null:
			continue
		var dx: float = global_position.x - other_node.global_position.x
		if absf(dx) < separation_radius and absf(dx) > 0.01:
			push += signf(dx) * (1.0 - absf(dx) / separation_radius)
	desired_x = dir_x + clampf(push * separation_strength, -0.55, 0.55)

	# A little animal wobble in the run cadence.
	_wobble_phase += delta * 5.0
	var speed_scale: float = 1.0 + sin(_wobble_phase) * 0.08

	# Stop at the lip of a gap too wide to clear. Without this they walk in and
	# the gaps become a hound disposal system instead of an escape route.
	var want_x: float = clampf(desired_x, -1.0, 1.0)
	# LEDGE SAFETY, decided by standing where the hound is ABOUT to be rather
	# than by what is under it now. `_gap_ahead` goes back to the foot line, so
	# a hound on a slab finally notices its own edge; and a want_x that would
	# carry it over the lip is vetoed outright instead of being reversed into a
	# creep, which is how they used to shuffle over the edge anyway.
	if is_on_floor():
		var travel_dir: float = signf(want_x)
		if absf(travel_dir) > 0.01 and not _has_footing(travel_dir):
			want_x = 0.0
			# Reeling at the lip: hold still and look at the player rather than
			# pacing back and forth across it.
			velocity.x = move_toward(velocity.x, 0.0, acceleration * 2.0 * delta)
	velocity.x = move_toward(
		velocity.x, want_x * _speed * speed_scale * _slow_factor, acceleration * delta
	)
	# Keep the pack on the play plane.
	velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)

	# Gravity, plus a hop when the floor runs out and the player is on the far
	# side of a gap. A hound that cannot follow across a pit is a hound you can
	# simply stand behind, so they jump the short ones.
	if is_on_floor():
		velocity.y = -0.1
		if _gap_ahead(dir_x) <= max_hop_gap and _hop_cooldown <= 0.0 and absf(dist_x) > 0.3:
			# A short gap can be stumbled over; a real one cannot.
			velocity.y = hop_speed
			_hop_cooldown = 0.9
	else:
		velocity.y = maxf(velocity.y - gravity * delta, -22.0)
	_hop_cooldown = maxf(0.0, _hop_cooldown - delta)

	move_and_slide()

	# Billboard: face the camera, but mirror to face the way it runs,
	# and bob its feet so it reads as a trot.
	# THE POLARITY. The strip is drawn facing LEFT, so mirroring it makes it face
	# RIGHT: flip_h must be TRUE when the target is to the RIGHT.
	#
	# Both previous versions had this backwards. `velocity.x < 0.0` said "walking
	# left, so face left" and mirrored it into facing right; then `dist_x < 0.0`
	# said "target on the left, so face left" and mirrored it into facing away.
	# Two attempts, one inverted assumption - and the second only changed WHICH
	# wrong thing it looked at, which is exactly why the report came back
	# unchanged after being "fixed".
	if sprite != null:
		var should_mirror: bool = dist_x > 0.0
		if should_mirror != _mirrored:
			_mirrored = should_mirror
			sprite.flip_h = _mirrored
	if sprite != null and absf(velocity.x) > 0.2:
		# `trot` used to be declared inside the flip branch above and then read
		# out here, so the whole script failed to parse. It is a property of
		# running, not of turning round: declare it at the level that uses it.
		var trot: float = absf(sin(Time.get_ticks_msec() * 0.014)) * 0.06
		sprite.position.y = SPRITE_BASE_Y + trot
		sprite.scale = _silhouette_scale * Vector3(1.0 - trot * 0.5, 1.0 + trot, 1.0)

	# The telegraph, made visible: crouch low and flare the eyes. This has to be
	# readable at a glance from across the arena, because it is the one cue the
	# whole fight asks the player to react to.
	if _windup_left > 0.0 and sprite != null:
		var t: float = 1.0 - (_windup_left / maxf(0.001, windup_time))
		var pulse: float = 0.5 + 0.5 * sin(t * 26.0)
		if _tell_ring != null:
			_tell_ring.visible = true
			_tell_ring.scale = Vector3.ONE * (0.8 + pulse * 0.25)
		if _tell_material != null:
			_tell_material.albedo_color.a = 0.22 + pulse * 0.42
			var glow_scale := 0.35 if HUD.reduced_glow else 1.0
			_tell_material.emission_energy_multiplier = (0.5 + pulse * 1.35) * glow_scale
		sprite.scale = Vector3(1.0 + t * 0.22, 1.0 - t * 0.30, 1.0)
		# Built through the lift, not from white: the hound is exempt from the
		# dark grade, so a flash written as Color(1, ...) would be DARKER than
		# its own resting sprite and would read as a shadow, not a warning.
		var tell_tint := SpriteTint.lift(Color(1.0, 1.0 - t * 0.35, 1.0 - t * 0.35, 1.0))
		sprite.modulate = tell_tint * _base_sprite_tint
		if eyes != null:
			var eye_glow_scale := 0.35 if HUD.reduced_glow else 1.0
			eyes.light_energy = (1.4 + t * 3.0 + pulse * 0.8) * eye_glow_scale
	elif eyes != null and not dead:
		eyes.light_energy = lerpf(eyes.light_energy, 0.9, delta * 6.0)
	if _windup_left <= 0.0 and _tell_ring != null:
		_tell_ring.visible = false

	if global_position.y < -12.0:
		queue_free()
		return

	# Catch check (distance-based, no extra Area needed). A hound that is
	# reeling from a leap or a smite cannot bite from inside the radius —
	# that stagger is the whole reward for spending the move.
	_update_bite(delta, dist)
