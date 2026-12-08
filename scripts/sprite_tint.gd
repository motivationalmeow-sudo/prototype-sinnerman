class_name SpriteTint
extends RefCounted
## Setting a sprite's alpha without rewriting its colour.
##
## `modulate = Color(1, 1, 1, a)` looks equivalent and is not: it throws away any
## tint already on the sprite, so a hit flash and an i-frame fade undo each
## other depending on which ran last. Reading the colour and writing one channel
## back is the only version that composes.

## How much of a darkening grade the DRAWN characters are exempt from.
##
## The billboards are Sprite3D nodes, so they are lit by the same environment
## as the stone. Darkening the world therefore darkens the character with it,
## which is the one thing a moody grade must not do: the player and the hounds
## are what the player has to read at a glance, and they are already ink on a
## dark ground. This multiplies them back up so that "darker" costs the WORLD
## its light and not the silhouettes theirs.
const KEY_LIFT: float = 1.35
## Alpha for a character blinking through invulnerability: dim half the time,
## full the other half of one cycle. The blink's PHASE is the caller's (it owns
## the clock); its SHAPE is here, so the rate cannot drift between the player and
## anything else that ever needs to blink.
const BLINK_CYCLE: float = 0.16
const BLINK_DIM: float = 0.4


static func blink_alpha(elapsed: float) -> float:
	return BLINK_DIM if fmod(elapsed, BLINK_CYCLE) < BLINK_CYCLE * 0.5 else 1.0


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


static func set_key_lift(target: Object) -> void:
	## Push a drawn character up out of a dark grade, once, at setup.
	##
	## Deliberately applied here rather than baked into the PNGs: the art is the
	## user's own drawings, and a grade is a choice about the scene, not a
	## correction to the drawings.
	if target == null:
		return
	var item := target as CanvasItem
	var body := target as Node3D
	var tint: Color = Color(1, 1, 1, 1)
	if item != null:
		tint = item.modulate
	elif body != null:
		tint = body.modulate
	else:
		return
	var lifted := lift(Color(tint.r, tint.g, tint.b, 1.0))
	lifted.a = tint.a
	if item != null:
		item.modulate = lifted
	else:
		body.modulate = lifted


static func lift(tint: Color) -> Color:
	## The KEY_LIFT applied to a colour, alpha untouched.
	##
	## Separate from set_alpha so that a flash or a fade multiplies from a known
	## base rather than from whatever the last caller happened to leave.
	return Color(
		clampf(tint.r * KEY_LIFT, 0.0, 1.0),
		clampf(tint.g * KEY_LIFT, 0.0, 1.0),
		clampf(tint.b * KEY_LIFT, 0.0, 1.0),
		tint.a)
