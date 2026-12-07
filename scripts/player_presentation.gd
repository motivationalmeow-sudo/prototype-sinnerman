class_name PlayerPresentation
extends RefCounted
## Which drawing of the character is on screen, and playing it.
##
## This is the half of the player that touches art rather than physics. It was
## the tail of scripts/player.gd, which is at its line cap, and the two are
## separable on a real boundary: everything here reads the body it is handed and
## asks a small callable for the pieces it cannot see (the loaded clip, the
## sprite's alpha, the current clip name), and writes only what it is told to.
##
## The split is not cosmetic. The jump needed a release-height curve and an
## air-steering fix, and neither would fit in a file one line under its cap -
## which is the situation the cap exists to prevent: tuning pressure forcing a
## rewrite nobody can review.
##
## What is DELIBERATELY left in player.gd: the walk/run band and clip selection
## (`_movement_anim`, `_update_gait`). Those are the wrong side of the line -
## they are gameplay pace deciding which clip applies, and check_jump.py and
## check_strips.py assert on their exact shape. Moving them would be a change
## this refactor is not allowed to make.

## Asked for the current clip name, so the caller stays the owner of that.
var clip_name: Callable
## The one-shot / looping playback helper (scripts/character_player.gd).
var playback: CharacterPlayer
## The billboard.
var sprite: Sprite3D
## Which sheet to draw in the air.
var jump_anim: String = ""
## The billboard's resting height, as _apply_clip() placed it. The squash and
## the bob are applied AGAINST this number; re-reading sprite.position.y each
## frame would compound them into a drift.
var _rest_y: float = 0.0
## The character is animated, so the procedural placeholder bob must not run.
var _animated: bool = false
## The gait last started, so play_locomotion() can tell a real change from the
## same clip being re-asserted every frame.
var _last_locomotion: String = ""


func bind(playback_node: CharacterPlayer, sprite_node: Sprite3D,
		clip_name_source: Callable) -> void:
	playback = playback_node
	sprite = sprite_node
	clip_name = clip_name_source
	# The drawn character is exempt from the world's dark grade. The billboards
	# are lit by the same environment as the stone, so a moodier scene would dim
	# him with it - and the silhouette is the one thing that has to be read at a
	# glance. Keyed off the sprite the caller just handed us, so it needs no new
	# call site in player.gd, which is at its line cap.
	SpriteTint.set_key_lift(sprite)


func set_rest_y(y: float) -> void:
	## Called by _apply_clip() every time a new drawing is placed.
	_rest_y = y


func set_animated(animated: bool) -> void:
	## True once a real clip is on the sprite. The bob below is PLACEHOLDER art
	## for a character with no sheets at all, and it must not run when there are.
	_animated = animated


func lift_out_of_grade() -> void:
	## The drawn character is exempt from the world's dark grade.
	##
	## The billboards are lit by the same environment as the stone, so a moodier
	## scene would dim the character with it - and the silhouette is the one
	## thing that has to be read at a glance. Lives here rather than in
	## player.gd because this is the object that owns the sprite.
	SpriteTint.set_key_lift(sprite)


func play_locomotion(clip: String) -> void:
	## A gait LOOPS. It is the opposite call to play_airborne(), and this line is
	## where that difference lives: walk, run and idle are drawn to repeat, and
	## handing them to the one-shot path plays the cycle once and then freezes
	## the character on its last drawing, mid-stride, for as long as he keeps
	## moving. That shipped: the two functions were written correctly and then a
	## scripted edit rewrote this body by matching the same text twice.
	##
	## The loop mode itself is the ARTIST'S, read from the sheet's JSON by
	## character_player. This only has to reach it.
	if clip.is_empty():
		return
	# A gait always starts at its DRAWN rate. A one-shot pins speed_scale to
	# stretch itself over a gameplay window, and the guard is the extreme case:
	# it pins the 0.250 s flinch over its 0.60 s window, which is 0.42x. Lowering
	# the guard releases the reaction lock, but nothing reset the rate, so the
	# idle sheet taking over played at 0.42x - 400 ms per drawing instead of
	# 167 - and a character whose breathing has slowed 2.4x does not read as
	# slow, it reads as FROZEN.
	#
	# Walk and run hid it: _update_gait() assigns speed_scale every frame for
	# those two sheets, so they heal within a frame. Idle is the one pose with no
	# gait owner, which is why the symptom was "some animations", not one.
	#
	# Only on a real change: this is called every frame for the same clip, and
	# resetting a clip _update_gait() is currently scaling would fight it.
	if clip != _last_locomotion:
		_last_locomotion = clip
		playback.reset_timing(clip)
	playback.play_looping(clip)


func play_airborne(clip: String) -> void:
	## One-shot, then hold. `speed_scale` belongs to the AnimationPlayer, not the
	## clip, so the reset matters: without it a jump after a dash runs at 1.45x.
	if clip.is_empty():
		return
	# Reset BEFORE playing, and only once. It was called twice - before and
	# after play_once_and_hold() - and the second call is what actually took:
	# `pin_to_window()` sets speed_scale AFTER play() because speed_scale only
	# affects a running animation, so a reset placed after it is overwritten by
	# nothing at all, while a reset placed before it is undone by the window.
	# One call, immediately before playback, is the whole rule.
	playback.reset_timing(clip)
	playback.play_once_and_hold(clip)


func apply_squash(squash: float, dashing: bool) -> void:
	## Uneven scale about his middle, for weight and for the dash's stretch.
	##
	## This block is why the placeholder bob must stay behind an `_animated`
	## test: it wrote `sprite.position.y` from a hardcoded 0.79 m - the height of
	## a sprite standing UPRIGHT - on every frame that was not a swing,
	## re-planting his boots 0.22 m (19 px) below where _apply_clip() had just
	## put them, 60 times a second. Four rounds of correcting the offset changed
	## nothing on screen because this overwrote the fix.
	##
	## The scale is the part that matters; the Y is derived from the resting
	## height instead of restated, so it cannot re-introduce that bug.
	if sprite == null or _animated:
		return
	var s: float = lerpf(1.0, squash, 0.8)
	sprite.scale = Vector3(s, 2.0 - s, 1.0)
	var bob: float = sin(Time.get_ticks_msec() * 0.012) * 0.02
	sprite.position.y = _rest_y + bob + (0.05 if dashing else 0.0)
