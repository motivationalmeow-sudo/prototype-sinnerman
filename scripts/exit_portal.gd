class_name ExitPortal
extends Area3D
## The portal to the Lord. Shut (dark stone doorway) until the last wave falls,
## then open (glowing cyan/gold). Stand in it while open to win.
##
## It used to open on a soul count. It no longer does: the run's objective is
## the fight, so the gate is the fight's release - the last hound dies and the
## way out appears where the player is already looking. The visible gate is a
## 2D billboard; the trigger is a box.

signal player_entered

const TEX_CLOSED := preload("res://assets/sprites/portal_closed.png")
const TEX_OPEN := preload("res://assets/sprites/portal_open.png")

var is_open: bool = false

var _time: float = 0.0

@onready var sprite: Sprite3D = $Sprite
@onready var light: OmniLight3D = $Light
@onready var label: Label3D = $Label


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	set_closed()


func set_closed() -> void:
	is_open = false
	if sprite != null:
		sprite.texture = TEX_CLOSED
		sprite.modulate = Color(0.8, 0.82, 0.92, 1.0)
	if light != null:
		light.light_color = Color(0.45, 0.6, 1.0)
		light.light_energy = 0.25
	if label != null:
		label.text = "GATE  -  the waves hold it"
		label.modulate = Color(0.6, 0.62, 0.7, 1.0)


func open_portal() -> void:
	is_open = true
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
		var base_energy: float = 2.2 if is_open else 0.25
		light.light_energy = base_energy * (0.9 + sin(_time * (5.0 if is_open else 2.0)) * 0.18)
	if label != null and is_open:
		label.position.y = 3.15 + sin(_time * 2.5) * 0.06


func _on_body_entered(body: Node3D) -> void:
	if is_open and body is Player:
		player_entered.emit()
