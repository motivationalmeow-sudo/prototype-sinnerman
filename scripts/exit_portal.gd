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
## way out appears where the player is already looking. The visible gate is a
## 2D billboard; the trigger is a box.

## An OPEN gate has been stood in: the run is over.
signal player_entered
## A LIT gate has been stood in: call the Lord out.
signal player_arrived

const TEX_CLOSED := preload("res://assets/sprites/portal_closed.png")
const TEX_OPEN := preload("res://assets/sprites/portal_open.png")

var is_open: bool = false
## The gate is awake but still holding the Lord. Neither shut nor open: this is
## the state that makes walking into it a summon instead of an ending.
var is_lit: bool = false

var _time: float = 0.0

@onready var sprite: Sprite3D = $Sprite
@onready var light: OmniLight3D = $Light
@onready var label: Label3D = $Label


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	set_closed()


func set_closed() -> void:
	is_open = false
	is_lit = false
	if sprite != null:
		sprite.texture = TEX_CLOSED
		sprite.modulate = Color(0.8, 0.82, 0.92, 1.0)
	if light != null:
		light.light_color = Color(0.45, 0.6, 1.0)
		light.light_energy = 0.25
	if label != null:
		label.text = "GATE  -  the waves hold it"
		label.modulate = Color(0.6, 0.62, 0.7, 1.0)


func set_lit() -> void:
	## Awake, not open. Visibly warmer than shut and visibly barer than open, so
	## the player can read three states from across the arena without a legend.
	is_open = false
	is_lit = true
	if sprite != null:
		sprite.texture = TEX_OPEN
		# Held back: the same texture as open, dimmed and drained of colour.
		# The gate is showing what is behind it, not letting it through.
		sprite.modulate = Color(0.62, 0.5, 0.72, 1.0)
	if light != null:
		light.light_color = Color(0.72, 0.5, 1.0)
		light.light_energy = 1.2
	if label != null:
		label.text = "SOMETHING IS BEHIND IT"
		label.modulate = Color(1.0, 0.72, 0.86, 1.0)


func open_portal() -> void:
	is_open = true
	is_lit = false
	if sprite != null:
		sprite.texture = TEX_OPEN
		sprite.modulate = Color(1, 1, 1, 1)
	if light != null:
		light.light_color = Color(0.45, 0.95, 1.0)
		light.light_energy = 2.2
	if label != null:
		label.text = "THE GATE IS OPEN"
		label.modulate = Color(1.0, 0.94, 0.72, 1.0)


func _process(delta: float) -> void:
	_time += delta
	if sprite != null:
		var pulse: float = 1.0 + sin(_time * (4.5 if is_open else 1.8)) * 0.05
		sprite.scale = Vector3(pulse, pulse, 1.0)
	if light != null:
		var base_energy: float = 2.2 if is_open else (1.2 if is_lit else 0.25)
		var pace: float = 5.0 if is_open else (3.4 if is_lit else 2.0)
		light.light_energy = base_energy * (0.9 + sin(_time * pace) * 0.18)
	if label != null and (is_open or is_lit):
		label.position.y = 3.15 + sin(_time * 2.5) * 0.06


func _on_body_entered(body: Node3D) -> void:
	## Two different events, deliberately: a LIT gate is a summons and an OPEN
	## gate is the exit. Emitting the same signal for both is how walking into
	## the gate would have ended the run the moment the Lord appeared.
	if not (is_lit or is_open) or not body is Player:
		return
	if is_open:
		player_entered.emit()
	else:
		player_arrived.emit()
