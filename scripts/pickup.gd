extends Area2D
class_name Pickup
## A collectible. SOUL = glowing wisp you need to open the portal.
## HEART = rare heal. Change `kind` in the Inspector to reuse this
## scene for other pickups later.

signal collected(pickup: Pickup)

enum Kind { SOUL, HEART }

@export var kind: Kind = Kind.SOUL

var _time: float = 0.0
var _collected: bool = false
var _base_y: float = 0.0

@onready var visual: Polygon2D = $Visual
@onready var inner: Polygon2D = $Inner


func _ready() -> void:
	_base_y = visual.position.y
	body_entered.connect(_on_body_entered)
	_apply_kind_visuals()


func _apply_kind_visuals() -> void:
	if kind == Kind.SOUL:
		visual.color = Color(0.25, 0.85, 1.0, 0.9)
		inner.color = Color(0.85, 0.98, 1.0, 1.0)
	else:
		visual.color = Color(1.0, 0.25, 0.35, 0.95)
		inner.color = Color(1.0, 0.75, 0.8, 1.0)


func _process(delta: float) -> void:
	_time += delta
	# Bob + slow spin + pulse. Cheap, readable, no textures needed.
	visual.position.y = _base_y + sin(_time * 3.0) * 4.0
	visual.rotation = sin(_time * 1.5) * 0.35
	var pulse: float = 1.0 + sin(_time * 4.0) * 0.12
	visual.scale = Vector2(pulse, pulse)


func _on_body_entered(body: Node2D) -> void:
	if _collected:
		return
	if body is Player:
		_collected = true
		collected.emit(self)
		call_deferred("queue_free")
