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
## Why altars and not a menu: the game has no interact key, and adding a fifth
## verb on a shared key is exactly the "one control doing two things" defect
## this project has already fixed twice. Walking into the thing you want is the
## cheapest possible choice — and it reads from across the room, because each
## altar has its own colour and its own floating price.

## kind is a Purchase. main.gd validates the cost against the purse.
signal purchase_requested(kind: int, cost: int)
enum Purchase { MEND, SHARPEN }

const COST_MEND: int = 3
const COST_SHARPEN: int = 6

## Set false once this shrine has sold its one thing.
var available: bool = true

var _time: float = 0.0

@onready var mend_altar: Area3D = $Mend
@onready var sharpen_altar: Area3D = $Sharpen
@onready var mend_prompt: Label3D = $Mend/Prompt
@onready var sharpen_prompt: Label3D = $Sharpen/Prompt
@onready var mend_light: OmniLight3D = $Mend/Light
@onready var sharpen_light: OmniLight3D = $Sharpen/Light


func _ready() -> void:
	mend_altar.body_entered.connect(_on_mend_entered)
	sharpen_altar.body_entered.connect(_on_sharpen_entered)


func reset() -> void:
	available = true
	_refresh_visual()


func cost_for(kind: int) -> int:
	return COST_MEND if kind == Purchase.MEND else COST_SHARPEN


func spend() -> void:
	## Sold. Both altars go dark, so a spent shrine reads as spent from a
	## distance and nobody walks back to it hoping for a second helping.
	available = false
	_refresh_visual()


func _refresh_visual() -> void:
	var live: bool = available
	_set_altar(mend_light, mend_prompt, live,
		"MEND  %d souls" % COST_MEND, Color(0.45, 1.0, 0.6))
	_set_altar(sharpen_light, sharpen_prompt, live,
		"SHARPEN  %d souls" % COST_SHARPEN, Color(1.0, 0.72, 0.35))


func _set_altar(light: OmniLight3D, prompt: Label3D, live: bool,
		text: String, tint: Color) -> void:
	if light != null:
		light.light_color = tint
		light.light_energy = 1.6 if live else 0.0
	if prompt != null:
		prompt.text = text if live else "spent"
		prompt.modulate = tint if live else Color(0.45, 0.45, 0.5, 1.0)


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


func _on_mend_entered(body: Node3D) -> void:
	_pressed(Purchase.MEND, body)


func _on_sharpen_entered(body: Node3D) -> void:
	_pressed(Purchase.SHARPEN, body)


func _pressed(kind: int, body: Node3D) -> void:
	if body as Player == null:
		return
	if not available:
		return
	purchase_requested.emit(kind, cost_for(kind))
