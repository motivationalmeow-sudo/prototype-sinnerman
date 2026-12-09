class_name CooldownIcon
extends Control
## Compact radial cooldown indicator with a distinct action glyph.

var charge: float = 1.0
var tint: Color = Color(0.6, 0.7, 0.6)
var glyph: String = "roll"


func set_charge(value: float) -> void:
	charge = clampf(value, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, 12.0, Color(0.025, 0.032, 0.04, 0.96))
	draw_arc(c, 12.0, 0.0, TAU, 36, Color(0.22, 0.23, 0.21, 0.9), 2.0, true)
	if charge > 0.001:
		draw_arc(c, 12.0, -PI * 0.5, -PI * 0.5 + TAU * charge,
			36, tint, 2.2, true)
	var ink: Color = tint if charge >= 0.999 else tint.darkened(0.45)
	match glyph:
		"roll":
			draw_arc(c, 5.5, -2.4, 1.3, 20, ink, 1.8, true)
			draw_line(c + Vector2(3, -5), c + Vector2(6, -4), ink, 1.8, true)
			draw_line(c + Vector2(3, -5), c + Vector2(4, -2), ink, 1.8, true)
		"leap":
			draw_line(c + Vector2(0, 6), c + Vector2(0, -5), ink, 2.0, true)
			draw_line(c + Vector2(-4, -1), c + Vector2(0, -5), ink, 2.0, true)
			draw_line(c + Vector2(4, -1), c + Vector2(0, -5), ink, 2.0, true)
		"guard":
			var shield := PackedVector2Array([c + Vector2(-6, -5), c + Vector2(6, -5),
				c + Vector2(5, 2), c + Vector2(0, 7), c + Vector2(-5, 2)])
			draw_colored_polygon(shield, ink)
		"swing":
			draw_line(c + Vector2(-5, 5), c + Vector2(5, -5), ink, 2.0, true)
			draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), ink, 2.0, true)
			draw_line(c + Vector2(-7, -4), c + Vector2(-4, -7), ink, 2.0, true)
