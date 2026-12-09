class_name Rock
extends StaticBody3D
## A rock from the song: "Run to the rock to hide your face."
## The body is a real 3D cylinder (collision layer 2), so it blocks both
## you and the hounds; the visible boulder is a 2D billboard sprite
## standing on it. Each rock picks one of the boulder PNGs, a random
## height and a random width when it spawns — edit the exported range in
## the Inspector to taste.

const TEXTURES: Array[Texture2D] = [
	preload("res://assets/placeholders/sprites/rock_1.png"),
	preload("res://assets/placeholders/sprites/rock_2.png"),
	preload("res://assets/placeholders/sprites/rock_3.png"),
]


@export var min_radius: float = 0.7
@export var max_radius: float = 1.25
@export var min_height: float = 0.9
@export var max_height: float = 1.9

var radius: float = 1.1

@onready var collision: CollisionShape3D = $CollisionShape3D
@onready var billboard: Sprite3D = $Billboard


func _ready() -> void:
	radius = randf_range(min_radius, max_radius)
	var height: float = randf_range(min_height, max_height)

	# Collision: a cylinder standing on the shelf.
	var shape := collision.shape as CylinderShape3D
	if shape != null:
		var copy := shape.duplicate() as CylinderShape3D
		copy.radius = radius * 0.85
		copy.height = height
		collision.shape = copy
	collision.position.y = height * 0.5

	# Billboard: a random boulder PNG, scaled so the boulder is exactly as
	# tall as its 3D collision cylinder.
	if billboard != null:
		var tex: Texture2D = TEXTURES[randi() % TEXTURES.size()]
		billboard.texture = tex
		var tex_height: float = maxf(1.0, float(tex.get_height()))
		billboard.pixel_size = (height * randf_range(0.92, 1.05)) / tex_height
		billboard.position.y = height * 0.5
		billboard.flip_h = randf() < 0.5
		var tint: float = randf_range(0.75, 1.05)
		billboard.modulate = Color(tint, tint, tint * 1.05, 1.0)
