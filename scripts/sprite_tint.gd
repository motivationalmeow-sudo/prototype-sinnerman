class_name SpriteTint
extends RefCounted
## Setting a sprite's alpha without rewriting its colour.
##
## `modulate = Color(1, 1, 1, a)` looks equivalent and is not: it throws away any
## tint already on the sprite, so a hit flash and an i-frame fade undo each
## other depending on which ran last. Reading the colour and writing one channel
## back is the only version that composes.

static func set_alpha(target: Object, alpha: float) -> void:
	## `Object`, not `CanvasItem`: every billboard in this game is a Sprite3D,
	## which is a Node3D and has nothing to do with the 2D canvas. Typing this as
	## CanvasItem made the call a parse error in the one file that used it.
	if target == null:
		return
	var item := target as CanvasItem
	var body := target as Node3D
	if item == null and body == null:
		return
	var tint: Color = item.modulate if item != null else body.modulate
	tint.a = clampf(alpha, 0.0, 1.0)
	if item != null:
		item.modulate = tint
	else:
		body.modulate = tint
