extends Area2D
class_name ExitPortal
## The portal to the Lord. Closed (grey) until you collect enough
## souls, then open (glowing cyan/gold). Touch it while open to win.

signal player_entered

var is_open: bool = false

var _time: float = 0.0

@onready var visual: Polygon2D = $Visual
@onready var inner: Polygon2D = $Inner
@onready var label: Label = $Label


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	set_closed()


func set_closed() -> void:
	is_open = false
	visual.color = Color(0.3, 0.3, 0.35, 0.85)
	inner.color = Color(0.15, 0.15, 0.2, 0.9)
	label.text = "PORTAL\n(closed)"
	label.modulate = Color(0.6, 0.6, 0.65, 1.0)


func open_portal() -> void:
	is_open = true
	visual.color = Color(0.2, 0.9, 1.0, 0.95)
	inner.color = Color(1.0, 0.9, 0.4, 1.0)
	label.text = "PORTAL\n(OPEN!)"
	label.modulate = Color(1.0, 1.0, 0.8, 1.0)


func _process(delta: float) -> void:
	_time += delta
	visual.rotation += delta * (2.2 if is_open else 0.4)
	var pulse: float = 1.0 + sin(_time * (5.0 if is_open else 2.0)) * 0.08
	visual.scale = Vector2(pulse, pulse)
	if is_open:
		inner.rotation -= delta * 3.0


func _on_body_entered(body: Node2D) -> void:
	if is_open and body is Player:
		player_entered.emit()
