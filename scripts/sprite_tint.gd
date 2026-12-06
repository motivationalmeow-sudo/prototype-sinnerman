class_name SpriteTint
extends RefCounted
## Setting a sprite's alpha without rewriting its colour.
##
## `modulate = Color(1, 1, 1, a)` looks equivalent and is not: it throws away any
## tint already on the sprite, so a hit flash and an i-frame fade undo each
## other depending on which ran last. Reading the colour and writing one channel
## back is the only version that composes.

static func set_alpha(target: CanvasItem, alpha: float) -> void:
	if target == null:
		return
	var tint: Color = target.modulate
	tint.a = clampf(alpha, 0.0, 1.0)
	target.modulate = tint
