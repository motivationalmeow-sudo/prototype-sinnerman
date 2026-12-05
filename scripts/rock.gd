extends StaticBody2D
class_name Rock
## A rock from the song: "Run to the rock to hide your face."
## Rocks block both you and the hounds (collision layer 2), so a
## rock between you and a hound breaks the chase for a moment.
## Each rock gets a slightly different shape / size / rotation
## when it spawns — edit min_radius / max_radius in the Inspector.

@export var min_radius: float = 24.0
@export var max_radius: float = 40.0
@export var point_count: int = 7

@onready var visual: Polygon2D = $Visual
@onready var collision: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	rotation = randf_range(0.0, TAU)
	var radius: float = randf_range(min_radius, max_radius)
	scale = Vector2.ONE * (radius / 32.0)

	# Generate an irregular rock polygon so no two rocks look alike.
	var points := PackedVector2Array()
	for i in point_count:
		var angle: float = TAU * float(i) / float(point_count)
		var r: float = radius * randf_range(0.75, 1.1)
		points.append(Vector2(cos(angle), sin(angle)) * r)
	visual.polygon = points

	# Keep the collision roughly matching the visual size.
	var shape := collision.shape as CircleShape2D
	if shape != null:
		# Duplicate so instances don't share one shape resource.
		var copy := shape.duplicate() as CircleShape2D
		copy.radius = radius * 0.85
		collision.shape = copy

	# Slight colour variation.
	var shade: float = randf_range(0.85, 1.1)
	visual.color = Color(0.34 * shade, 0.35 * shade, 0.4 * shade, 1.0)
