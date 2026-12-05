extends Node2D
## Draws the sea / rock floor. No textures needed, so the whole
## look is editable here via the exported colours.
## "Run to the sea..." — the arena is a flooded rock shelf.

@export var sea_color: Color = Color(0.03, 0.07, 0.16, 1.0)
@export var floor_color: Color = Color(0.07, 0.09, 0.18, 1.0)
@export var grid_color: Color = Color(0.2, 0.3, 0.5, 0.18)
@export var border_color: Color = Color(0.35, 0.5, 0.7, 0.9)
@export var wave_color: Color = Color(0.2, 0.5, 0.8, 0.25)

const ARENA_RECT := Rect2(40, 88, 1072, 520)


func _ready() -> void:
	z_index = -10
	queue_redraw()


func _draw() -> void:
	# Sea (whole window).
	draw_rect(Rect2(0, 0, 1152, 648), sea_color)
	# Rock floor (playable arena).
	draw_rect(ARENA_RECT, floor_color)

	# Stone grid.
	var x: float = ARENA_RECT.position.x
	while x <= ARENA_RECT.end.x:
		draw_line(Vector2(x, ARENA_RECT.position.y), Vector2(x, ARENA_RECT.end.y), grid_color, 1.0)
		x += 48.0
	var y: float = ARENA_RECT.position.y
	while y <= ARENA_RECT.end.y:
		draw_line(Vector2(ARENA_RECT.position.x, y), Vector2(ARENA_RECT.end.x, y), grid_color, 1.0)
		y += 48.0

	# A few decorative "waves" / cracks.
	var waves: Array[Vector2] = [
		Vector2(180, 220), Vector2(420, 480), Vector2(760, 200),
		Vector2(980, 460), Vector2(300, 540), Vector2(880, 540),
	]
	for w in waves:
		draw_arc(w, 26.0, 0.2, PI - 0.4, 24, wave_color, 2.0)
		draw_arc(w + Vector2(10, 10), 18.0, 0.2, PI - 0.4, 20, wave_color, 1.5)

	# Border (matches the wall collision in main.tscn).
	draw_rect(ARENA_RECT, border_color, false, 3.0)
