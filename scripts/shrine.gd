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
	pass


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
	var tint := Color(0.48, 1.0, 0.62) if which == Purchase.MEND else Color(1.0, 0.7, 0.34)
	if spent:
		tint = Color(1.0, 0.88, 0.58)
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
		"MEND  %d souls" % COST_MEND, Color(0.45, 1.0, 0.6))
	_set_altar(sharpen_light, sharpen_prompt, live,
		_armed == Purchase.SHARPEN,
		"SHARPEN  %d souls" % COST_SHARPEN, Color(1.0, 0.72, 0.35))


func _set_altar(light: OmniLight3D, prompt: Label3D, live: bool,
		lit_now: bool, text: String, tint: Color) -> void:
	## `lit_now`, not `armed`: `armed` is this class's own SIGNAL, and a
	## parameter of the same name shadows it. Godot warns (SHADOWED_VARIABLE),
	## and a shadowed signal is the same class of defect this project has
	## already fixed once with a shadowed `hit`.
	if light != null:
		light.light_color = tint
		light.light_energy = 1.6 if live else 0.0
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
	var pulse: float = 1.5 + sin(_time * 2.2) * 0.3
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
