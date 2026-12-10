class_name ExitPortal
extends Area3D
## The gate the Lord is behind. THREE states, and the middle one is the point:
##
##   shut    dark stone. The waves are still coming.
##   lit     the last hound is dead and the way out is GLOWING - but it is
##           holding something. Standing in it does not win: it calls him out.
##   open    he is dead. Now standing in it ends the run.
##
## It used to open on a soul count. It no longer does: the run's objective is
## the fight, so the gate is the fight's release - the last hound dies and the
## way out appears where the player is already looking. Its modeled stone frame
## surrounds an animated 2D energy membrane; the trigger remains a box.

## An OPEN gate has been stood in: the run is over.
signal player_entered
## A LIT gate has been stood in: call the Lord out.
signal player_arrived

const TEX_CLOSED := preload("res://assets/placeholders/sprites/portal_closed.png")
const TEX_OPEN := preload("res://assets/placeholders/sprites/portal_open.png")

var is_open: bool = false
## The gate is awake but still holding the Lord. Neither shut nor open: this is
## the state that makes walking into it a summon instead of an ending.
var is_lit: bool = false

var _time: float = 0.0
## Whether the player is inside the gate RIGHT NOW. `body_entered` is an edge:
## it fires once on the way in and never again. The gate opens when the Lord
## falls, and the player who killed him is usually standing in it - so the edge
## had already passed by the time there was anything to enter, and no amount of
## standing there would ever finish the run. See _process().
var _player_inside: bool = false
var _win_announced: bool = false
var _rune_energy: float = 0.14
var _rune_tint: Color = Color(0.34, 0.43, 0.58)
var _surface_energy: float = 0.04

@onready var sprite: Sprite3D = $Sprite
@onready var portal_material: ShaderMaterial = sprite.material_override as ShaderMaterial
@onready var light: OmniLight3D = $Light
@onready var label: Label3D = $Label


func _ready() -> void:
	add_to_group("portal_attractors")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_closed()


func _set_surface(texture: Texture2D, distortion: float, energy: float) -> void:
	if sprite == null:
		return
	sprite.texture = texture
	_surface_energy = energy
	if portal_material != null:
		portal_material.set_shader_parameter("surface_texture", texture)
		portal_material.set_shader_parameter("distortion", distortion)
		portal_material.set_shader_parameter("energy", energy * (0.45 if HUD.reduced_glow else 1.0))


func _set_rune_state(energy: float, tint: Color) -> void:
	_rune_energy = energy
	_rune_tint = tint
	for rune_name in ["RuneLeft", "RuneRight", "CrownMark", "GroundRuneRing", "GroundRuneLeft", "GroundRuneRight"]:
		var rune := get_node_or_null(rune_name) as MeshInstance3D
		if rune == null:
			continue
		var material := rune.material_override as StandardMaterial3D
		if material != null:
			material.emission = tint
			material.emission_energy_multiplier = energy * (0.45 if HUD.reduced_glow else 1.0)
			material.albedo_color = Color(tint, 0.58 if rune_name.begins_with("Ground") else 1.0)


func set_closed() -> void:
	_set_rune_state(0.12, Color(0.22, 0.31, 0.45))
	is_open = false
	is_lit = false
	_win_announced = false
	if sprite != null:
		_set_surface(TEX_CLOSED, 0.0015, 0.04)
		sprite.modulate = Color(0.8, 0.82, 0.92, 1.0)
	if light != null:
		light.light_color = Color(0.45, 0.6, 1.0)
		light.light_energy = 0.25
	if label != null:
		label.text = "DORMANT"
		label.modulate = Color(0.6, 0.62, 0.7, 1.0)


func set_lit() -> void:
	_set_rune_state(0.72, Color(0.72, 0.38, 1.0))
	## Awake, not open. Visibly warmer than shut and visibly barer than open, so
	## the player can read three states from across the arena without a legend.
	_win_announced = false
	is_open = false
	is_lit = true
	if sprite != null:
		_set_surface(TEX_OPEN, 0.018, 0.42)
		# Held back: the same texture as open, dimmed and drained of colour.
		# The gate is showing what is behind it, not letting it through.
		sprite.modulate = Color(0.62, 0.5, 0.72, 1.0)
	if light != null:
		light.light_color = Color(0.72, 0.5, 1.0)
		light.light_energy = 1.2
	if label != null:
		label.text = "SOMETHING STIRS"
		label.modulate = Color(1.0, 0.72, 0.86, 1.0)
	# He may already be standing in it when it lights: that is a summons too.
	_announce()


func _on_body_exited(body: Node3D) -> void:
	if body is Player:
		_player_inside = false


func _announce() -> void:
	## What being inside the gate means RIGHT NOW. Called on the way in, and
	## again whenever the gate changes state, because the gate can change while
	## the player is already standing in it.
	if not (is_lit or is_open) or not _player_inside:
		return
	if is_open:
		if _win_announced:
			return
		_win_announced = true
		player_entered.emit()
	else:
		player_arrived.emit()


func open_portal() -> void:
	_set_rune_state(1.6, Color(0.28, 0.88, 1.0))
	is_open = true
	_play_opening_burst()
	is_lit = false
	# The player is usually standing right here - he killed the Lord from
	# inside the gate. `body_entered` fired minutes ago, so if the gate only
	# announced the win on that edge there would be no way to finish the run
	# except stepping out and back in, which nothing tells the player to do.
	_announce()
	if sprite != null:
		_set_surface(TEX_OPEN, 0.034, 0.78)
		sprite.modulate = Color(1, 1, 1, 1)
	if light != null:
		light.light_color = Color(0.45, 0.95, 1.0)
		light.light_energy = 2.2
	if label != null:
		label.text = "GATE OPEN"
		label.modulate = Color(1.0, 0.94, 0.72, 1.0)


func _play_opening_burst() -> void:
	if HUD.reduced_particles:
		return
	# One compact radial burst at the boss-clear moment: a visual punctuation,
	# not a sustained particle cloud that obscures the exit.
	var burst := CPUParticles3D.new()
	burst.name = "OpeningBurst"
	burst.position = Vector3(0.0, 1.2, 0.0)
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.amount = 28
	burst.lifetime = 0.7
	burst.emitting = true
	burst.direction = Vector3(0.0, 0.35, 1.0)
	burst.spread = 180.0
	burst.initial_velocity_min = 1.0
	burst.initial_velocity_max = 3.2
	burst.gravity = Vector3(0.0, 0.35, 0.0)
	burst.scale_amount_min = 0.035
	burst.scale_amount_max = 0.09
	var particle_material := StandardMaterial3D.new()
	particle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	particle_material.albedo_color = Color(0.38, 0.88, 1.0, 0.9)
	particle_material.emission_enabled = true
	particle_material.emission = Color(0.16, 0.68, 1.0)
	burst.mesh = SphereMesh.new()
	burst.mesh.material = particle_material
	add_child(burst)
	get_tree().create_timer(1.0).timeout.connect(burst.queue_free)


func _process(delta: float) -> void:
	_time += delta
	if portal_material != null:
		portal_material.set_shader_parameter("elapsed", _time)
		portal_material.set_shader_parameter("energy", _surface_energy * (0.45 if HUD.reduced_glow else 1.0))
	var motion_amount := 0.2 if HUD.reduced_motion else 1.0
	var rune_pulse := 1.0 + sin(_time * (4.8 if is_open else 2.6)) * 0.18 * motion_amount
	for rune_name in ["RuneLeft", "RuneRight", "CrownMark", "GroundRuneRing", "GroundRuneLeft", "GroundRuneRight"]:
		var rune := get_node_or_null(rune_name) as MeshInstance3D
		if rune == null:
			continue
		var rune_material := rune.material_override as StandardMaterial3D
		if rune_material != null:
			rune_material.emission_energy_multiplier = _rune_energy * rune_pulse * (0.45 if HUD.reduced_glow else 1.0)
	if sprite != null:
		var pulse: float = 1.0 + sin(_time * (4.5 if is_open else 1.8)) * 0.05 * motion_amount
		sprite.scale = Vector3(pulse, pulse, 1.0)
	if light != null:
		var base_energy: float = 2.2 if is_open else (1.2 if is_lit else 0.25)
		var pace: float = 5.0 if is_open else (3.4 if is_lit else 2.0)
		light.light_energy = base_energy * (0.9 + sin(_time * pace) * 0.18 * motion_amount) * (0.45 if HUD.reduced_glow else 1.0)
	if label != null and (is_open or is_lit):
		label.position.y = 3.15 + sin(_time * 2.5) * 0.06


func _on_body_entered(body: Node3D) -> void:
	## Two different events, deliberately: a LIT gate is a summons and an OPEN
	## gate is the exit. Emitting the same signal for both is how walking into
	## the gate would have ended the run the moment the Lord appeared.
	if not body is Player:
		return
	_player_inside = true
	_announce()
