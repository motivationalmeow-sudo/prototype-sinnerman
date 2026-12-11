class_name Shrine
extends Node3D
## The shrine between arenas: the only place souls are spent.
##
## Two altars stand side by side, and the choice is made by foot:
##
##   left, green ankh  - MEND    3 souls - one heart back, now
##   right, amber ankh - SHARPEN 6 souls - the sword kills in one blow now
##
## One purchase per shrine, so you can never buy both. The two pulls sit
## against each other on purpose: mending buys you the NEXT room, sharpening
## buys you the LAST one. That is the same present-versus-future tension the
## golden-ratio ramp is built out of, expressed as a single walk-left-or-right.
##
## PROXIMITY PROMPTS, AND AN INTERACT PRESS TO COMMIT.
##
## This used to fire on `body_entered`: walking near an altar spent a soul
## whether you wanted it or not, so crossing the room to look at the other one
## bought something you had not chosen. That is the worst kind of defect - it
## takes a decision away from the player and makes the currency feel like a
## hazard.
##
## Now standing at an altar only ARMING it: the prompt brightens and says
## "E  MEND  3 souls". The purchase happens on an interact press, and only for
## the altar you are actually standing at. Walk away and it disarms.
##
## The key is E because it is the one the player's hand is already on - and it
## is NOT leap any more. Leap moved to G, because a key that means "leap" next
## to a shrine and "buy" inside one is the "one control doing two things"
## defect this project has fixed twice already.

## kind is a Purchase. main.gd validates the cost against the purse.
signal purchase_requested(kind: int, cost: int)
## An altar just went from unarmed to armed. main.gd plays the click for it.
signal armed
enum Purchase { MEND, SHARPEN }

const AMBIENT_MOTE_SCRIPT := preload("res://scripts/ambient_mote.gd")

const COST_MEND: int = 3
const COST_SHARPEN: int = 6

## Set false once this shrine has sold its one thing.
var available: bool = true

## 0.0 when nothing is armed, otherwise how strongly the nearest altar is lit.
var _armed: int = -1
var _time: float = 0.0

@onready var mend_altar: Area3D = $Mend
@onready var sharpen_altar: Area3D = $Sharpen
@onready var mend_prompt: Label3D = $Mend/Prompt
@onready var sharpen_prompt: Label3D = $Sharpen/Prompt
@onready var mend_light: OmniLight3D = $Mend/Light
@onready var sharpen_light: OmniLight3D = $Sharpen/Light


func _ready() -> void:
	# body_entered is GONE on purpose: it bought things the player never asked
	# for. Proximity is polled in _process and only ever arms an altar.
	_dress_counter(mend_altar, Color(0.34, 0.48, 0.37))
	_dress_counter(sharpen_altar, Color(0.6, 0.43, 0.28))
	_add_shrine_motes(mend_altar, Color(0.38, 0.48, 0.36), 0.0)
	_add_shrine_motes(sharpen_altar, Color(0.58, 0.43, 0.3), 1.4)


func _add_shrine_motes(altar: Node3D, tint: Color, phase: float) -> void:
	## Sparse low-energy motes lend the shrine a little depth without turning it
	## into a bright particle display. AmbientMote respects reduced-motion mode.
	for index in 2:
		var mote := AMBIENT_MOTE_SCRIPT.new() as AmbientMote
		mote.name = "ShrineMote_%d" % index
		mote.tint = tint.darkened(0.08)
		mote.mote_size = 0.6
		mote.drift_rate = 0.1
		mote.pulse_rate = 0.75
		mote.phase = phase + float(index) * 2.1
		mote.position = Vector3(-0.58 + float(index) * 1.16, 1.45 + float(index % 2) * 0.42, -0.28)
		altar.add_child(mote)


func _dress_counter(altar: Node3D, accent: Color) -> void:
	## Small brasswork and a set stone sigil make the market stands feel built,
	## without altering their interaction areas or silhouette.
	if altar == null:
		return
	var brass := StandardMaterial3D.new()
	brass.albedo_color = accent.darkened(0.18)
	brass.metallic = 0.72
	brass.roughness = 0.3
	brass.emission_enabled = true
	brass.emission = accent * 0.06
	var dark_inlay := StandardMaterial3D.new()
	dark_inlay.albedo_color = Color(0.055, 0.07, 0.09)
	dark_inlay.metallic = 0.3
	dark_inlay.roughness = 0.65
	var plaque := MeshInstance3D.new()
	plaque.name = "EngravedCounterPlaque"
	var plaque_mesh := BoxMesh.new()
	plaque_mesh.size = Vector3(0.42, 0.34, 0.035)
	plaque.mesh = plaque_mesh
	plaque.material_override = dark_inlay
	plaque.position = Vector3(0.0, 0.57, 0.425)
	altar.add_child(plaque)
	var gem := MeshInstance3D.new()
	gem.name = "OfferSigil"
	var gem_mesh := PrismMesh.new()
	gem_mesh.size = Vector3(0.16, 0.22, 0.08)
	gem.mesh = gem_mesh
	gem.material_override = brass
	gem.position = Vector3(0.0, 0.57, 0.47)
	gem.rotation.z = PI * 0.25
	altar.add_child(gem)
	# A tiny engraved mark makes the choice legible on the counter itself:
	# cross-lines for mending, a slanted blade for sharpening.
	var mark := MeshInstance3D.new()
	var mark_mesh := BoxMesh.new()
	mark_mesh.size = Vector3(0.25, 0.035, 0.018) if altar == mend_altar else Vector3(0.31, 0.035, 0.018)
	mark.mesh = mark_mesh
	mark.material_override = brass
	mark.position = Vector3(0.0, 0.57, 0.493)
	mark.rotation.z = 0.0 if altar == mend_altar else -0.48
	altar.add_child(mark)
	if altar == mend_altar:
		var crossbar := MeshInstance3D.new()
		var cross_mesh := BoxMesh.new()
		cross_mesh.size = Vector3(0.035, 0.2, 0.018)
		crossbar.mesh = cross_mesh
		crossbar.material_override = brass
		crossbar.position = Vector3(0.0, 0.57, 0.494)
		altar.add_child(crossbar)
	for side in [-1.0, 1.0]:
		for level in [0.37, 0.77]:
			var rivet := MeshInstance3D.new()
			var rivet_mesh := SphereMesh.new()
			rivet_mesh.radius = 0.035
			rivet_mesh.height = 0.07
			rivet.mesh = rivet_mesh
			rivet.material_override = brass
			rivet.position = Vector3(side * 0.7, level, 0.435)
			altar.add_child(rivet)
	for level in [0.25, 0.86]:
		var band := MeshInstance3D.new()
		var band_mesh := BoxMesh.new()
		band_mesh.size = Vector3(1.46, 0.028, 0.025)
		band.mesh = band_mesh
		band.material_override = brass
		band.position = Vector3(0.0, level, 0.43)
		altar.add_child(band)
	# Weathered hanging cloth turns the bright striped canopy into a worn
	# roadside stall. Uneven lengths and angles make the tears deliberate.
	var frayed_cloth := StandardMaterial3D.new()
	frayed_cloth.albedo_color = accent.darkened(0.62)
	frayed_cloth.roughness = 1.0
	var tail_xs: Array[float] = [-0.72, -0.18, 0.51, 0.91]
	var tail_heights: Array[float] = [0.19, 0.27, 0.16, 0.23]
	for index in tail_xs.size():
		var tail := MeshInstance3D.new()
		tail.name = "TornCanopyTail_%d" % index
		var tail_mesh := BoxMesh.new()
		tail_mesh.size = Vector3(0.18, tail_heights[index], 0.035)
		tail.mesh = tail_mesh
		tail.material_override = frayed_cloth
		tail.position = Vector3(tail_xs[index], 2.12 - tail_heights[index] * 0.5, 0.385)
		tail.rotation.z = [-0.1, 0.06, -0.13, 0.09][index]
		altar.add_child(tail)
	for side in [-1.0, 1.0]:
		var hanger := MeshInstance3D.new()
		var hanger_mesh := CylinderMesh.new()
		hanger_mesh.top_radius = 0.012
		hanger_mesh.bottom_radius = 0.018
		hanger_mesh.height = 0.26
		hanger_mesh.radial_segments = 6
		hanger.mesh = hanger_mesh
		hanger.material_override = dark_inlay
		hanger.position = Vector3(side * 1.02, 2.05, 0.34)
		altar.add_child(hanger)
	# Rope lashings and a few dark chisel cuts break up the plain stall posts.
	# These are shallow visual overlays; the altar areas and collision stay put.
	for side in [-1.0, 1.0]:
		for band_y in [1.12, 1.82]:
			var lashing := MeshInstance3D.new()
			var lashing_mesh := BoxMesh.new()
			lashing_mesh.size = Vector3(0.23, 0.055, 0.24)
			lashing.mesh = lashing_mesh
			lashing.material_override = dark_inlay
			lashing.position = Vector3(side * 0.85, band_y, -0.42)
			altar.add_child(lashing)
		for cut_index in 2:
			var cut := MeshInstance3D.new()
			var cut_mesh := BoxMesh.new()
			cut_mesh.size = Vector3(0.025, 0.18, 0.018)
			cut.mesh = cut_mesh
			cut.material_override = dark_inlay
			cut.position = Vector3(side * 0.85 + (0.045 if cut_index == 0 else -0.045), 1.48, -0.515)
			cut.rotation.z = 0.12 if cut_index == 0 else -0.1
			altar.add_child(cut)
	# A folded, stained cloth and a small tool make the counter feel used.
	var folded_cloth := MeshInstance3D.new()
	var cloth_mesh := BoxMesh.new()
	cloth_mesh.size = Vector3(0.32, 0.045, 0.22)
	folded_cloth.mesh = cloth_mesh
	var cloth_material := StandardMaterial3D.new()
	cloth_material.albedo_color = accent.darkened(0.42).lerp(Color(0.28, 0.25, 0.21), 0.38)
	cloth_material.roughness = 1.0
	folded_cloth.material_override = cloth_material
	folded_cloth.position = Vector3(-0.55, 1.03, 0.16)
	altar.add_child(folded_cloth)
	var tool := MeshInstance3D.new()
	var tool_mesh := BoxMesh.new()
	tool_mesh.size = Vector3(0.42, 0.035, 0.055)
	tool.mesh = tool_mesh
	tool.material_override = brass
	tool.position = Vector3(0.47, 1.04, 0.19)
	tool.rotation.y = -0.18
	altar.add_child(tool)
	var tool_grip := MeshInstance3D.new()
	var grip_mesh := CylinderMesh.new()
	grip_mesh.top_radius = 0.025
	grip_mesh.bottom_radius = 0.035
	grip_mesh.height = 0.22
	grip_mesh.radial_segments = 6
	tool_grip.mesh = grip_mesh
	tool_grip.material_override = dark_inlay
	tool_grip.position = Vector3(0.58, 1.04, 0.2)
	tool_grip.rotation.z = PI * 0.5
	altar.add_child(tool_grip)


func reset() -> void:
	available = true
	_armed = -1
	_refresh_visual()


func cost_for(kind: int) -> int:
	return COST_MEND if kind == Purchase.MEND else COST_SHARPEN


func spend() -> void:
	## Sold. Both altars go dark, so a spent shrine reads as spent from a
	## distance and nobody walks back to it hoping for a second helping.
	available = false
	_refresh_visual()
	_play_activation_burst(_armed, true)


func _play_activation_burst(which: int, spent: bool = false) -> void:
	if which < 0:
		return
	var altar: Node3D = mend_altar if which == Purchase.MEND else sharpen_altar
	var tint := Color(0.38, 0.62, 0.45) if which == Purchase.MEND else Color(0.72, 0.48, 0.28)
	var glint := MeshInstance3D.new()
	glint.name = "PurchaseConfirmationGlint"
	var glint_mesh := TorusMesh.new()
	glint_mesh.inner_radius = 0.24
	glint_mesh.outer_radius = 0.28
	glint.mesh = glint_mesh
	var glint_material := StandardMaterial3D.new()
	glint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glint_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glint_material.albedo_color = Color(tint, 0.8)
	glint_material.emission_enabled = true
	glint_material.emission = tint * 0.7
	glint_material.emission_energy_multiplier = 0.4 if HUD.reduced_glow else 1.0
	glint.material_override = glint_material
	glint.position.y = 0.82
	glint.rotation.x = PI * 0.5
	altar.add_child(glint)
	var glint_tween := create_tween()
	glint_tween.tween_property(glint, "scale", Vector3.ONE * 1.7, 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	glint_tween.parallel().tween_property(glint_material, "albedo_color:a", 0.0, 0.42)
	glint_tween.tween_callback(glint.queue_free)
	if spent:
		tint = Color(0.72, 0.59, 0.4)
	var burst := CPUParticles3D.new()
	burst.name = "ShrineActivationBurst"
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.amount = 18
	burst.lifetime = 0.56
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.28
	burst.direction = Vector3(0.0, 1.0, 0.0)
	burst.spread = 145.0
	burst.initial_velocity_min = 0.7
	burst.initial_velocity_max = 2.5
	burst.gravity = Vector3(0.0, -1.2, 0.0)
	burst.scale_amount_min = 0.025
	burst.scale_amount_max = 0.075
	var mote := SphereMesh.new()
	mote.radius = 0.045
	mote.height = 0.09
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint * 0.65
	mote.material = material
	burst.mesh = mote
	add_child(burst)
	burst.global_position = altar.global_position + Vector3(0.0, 0.8, 0.0)
	burst.emitting = true
	get_tree().create_timer(0.75).timeout.connect(burst.queue_free)


func _refresh_visual() -> void:
	## The armed altar leads with the key, so what E will do is never a guess.
	var live: bool = available
	_set_altar(mend_light, mend_prompt, live, _armed == Purchase.MEND,
		"MEND · %d souls" % COST_MEND, Color(0.34, 0.46, 0.36))
	_set_altar(sharpen_light, sharpen_prompt, live,
		_armed == Purchase.SHARPEN,
		"SHARPEN · %d souls" % COST_SHARPEN, Color(0.52, 0.4, 0.29))


func _set_altar(light: OmniLight3D, prompt: Label3D, live: bool,
		lit_now: bool, text: String, tint: Color) -> void:
	## `lit_now`, not `armed`: `armed` is this class's own SIGNAL, and a
	## parameter of the same name shadows it. Godot warns (SHADOWED_VARIABLE),
	## and a shadowed signal is the same class of defect this project has
	## already fixed once with a shadowed `hit`.
	if light != null:
		light.light_color = tint
		light.light_energy = 0.38 if live else 0.0
	if prompt == null:
		return
	if not live:
		prompt.text = "spent"
		prompt.modulate = Color(0.45, 0.45, 0.5, 1.0)
		return
	# Armed: name the key and lift the text. Idle: just the offer, dimmer, so
	# the difference between "you may" and "you will" is visible across a room.
	prompt.text = ("E   " + text) if lit_now else text
	prompt.modulate = tint if lit_now else Color(tint, 0.55)
	prompt.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)


func _process(delta: float) -> void:
	## Slow breathing pulse, so an unspent shrine is visible from the corridor
	## long before the player commits to walking into it.
	if not available:
		return
	_time += delta
	var glow_scale := 0.42 if HUD.reduced_glow else 1.0
	var pulse: float = (0.34 + sin(_time * 2.2) * 0.055) * glow_scale
	if mend_light != null:
		mend_light.light_energy = pulse
	if sharpen_light != null:
		sharpen_light.light_energy = pulse


func arm(player_position: Vector3, reach: float) -> void:
	## Called every frame by main.gd with the player's position. Arms whichever
	## altar he is standing at, or nothing. Arms and disarms are cheap because
	## the only thing that changes is the prompt text.
	var which: int = -1
	if available:
		var dm: float = mend_altar.global_position.distance_to(player_position)
		var ds: float = sharpen_altar.global_position.distance_to(player_position)
		if minf(dm, ds) <= reach:
			which = Purchase.MEND if dm <= ds else Purchase.SHARPEN
	if which != _armed:
		# Arming has a small voice of its own. Without it, stepping into range
		# is a silent change of text colour - and the one thing the player must
		# notice is that the offer just became actionable.
		var was_armed: bool = _armed >= 0
		_armed = which
		if which >= 0 and not was_armed:
			_play_activation_burst(which)
			armed.emit()
		_refresh_visual()


func commit() -> void:
	## The interact press. Only ever fires for the armed altar, so pressing E in
	## the middle of the room cannot buy the cheaper of the two.
	if not available or _armed < 0:
		return
	purchase_requested.emit(_armed, cost_for(_armed))
