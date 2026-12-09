class_name CharacterPlayer
extends AnimationPlayer
## Drives a Sprite3D from hand-drawn strips, using a real AnimationPlayer.
##
## Every animation in assets/placeholders/sprites/character is a strip PNG plus a small JSON
## describing it. At load this turns each one into an `Animation` whose single
## track keys `Sprite3D:frame` and registers it on this AnimationPlayer, so the
## engine owns playback: timing, looping, seeking and blending are the
## AnimationPlayer's job rather than a hand-rolled `frame += 1` loop.
##
## Two Godot details worth stating, because both shipped as bugs:
##
##  * `Sprite3D` slices by `region_rect` AND by `hframes`/`vframes`, and the two
##    compose. With `hframes = frame_count` and a one-cell region, each frame was
##    drawn from a region already divided by the frame count - a sliver about a
##    quarter of a cell wide. So the strip is treated as one sheet: `hframes` is
##    the frame count, `region_enabled` is off, and the clip drives `frame`.
##  * Cell width is `strip_width / frame_count`, never the JSON's cell_width,
##    which could silently disagree with the art.
##
## Usage:
##     char_player.load_from_dir("res://assets/placeholders/sprites/character", sprite)
##     char_player.play("run")
##     char_player.set_speed_scale(1.3)     # gait follows ground speed
##
## One-shot clips report completion through AnimationPlayer's own
## `animation_finished` signal, so there is no second signal to keep in step.


const DEFAULT_DIR := "res://assets/placeholders/sprites/character"
## Every clip is registered under this library, so names are plainly "run".
const LIBRARY := ""

# Animation enums, by their documented names. These were hand-copied integers
# once, and `TYPE_VALUE` was guessed as 2 - which is TYPE_ROTATION_3D, so every
# clip keyed a rotation track and the engine rejected it with
# "Condition t->type != TYPE_VALUE is true". Named constants cannot drift.
## Typed as the engine's own enums, not `int`: an int copy is what produced
## "Cannot assign 1 as Enum Animation.LoopMode: no enum member has matching
## value", because a plain int loses the enum type on the way through.
const LOOP_NONE: Animation.LoopMode = Animation.LOOP_NONE
const LOOP_LINEAR: Animation.LoopMode = Animation.LOOP_LINEAR
const TYPE_VALUE: Animation.TrackType = Animation.TYPE_VALUE
const INTERPOLATION_NEAREST: Animation.InterpolationType = Animation.INTERPOLATION_NEAREST
const UPDATE_DISCRETE: Animation.UpdateMode = Animation.UPDATE_DISCRETE

## Clips by animation name (`run`, `jump`, ...), for the presentation numbers.
var clips: Dictionary = {}
## The clip currently holding a pose instead of finishing. One at a time: a
## hold is released by playing anything else.
var _held_clip: String = ""
## Authored timing per clip, so a clip pinned to a gameplay window (a 0.18 s
## dash) can be put back to its drawn speed for normal use. Without this a leap
## leaves the jump sheet stretched for every later jump.
var _authored: Dictionary = {}

var _sprite: Sprite3D = null
## Path the clips key, built from the actual sprite node name. Hardcoding
## "Sprite3D" silently keyed nothing, because the node is called `Sprite`.
var _sprite_path: String = "Sprite"


func load_from_dir(dir_path: String, target: Sprite3D) -> bool:
	## Build a clip per `<name>.json` in `dir_path`. Returns false (and leaves the
	## sprite untouched) if no animation art exists, so the game still runs
	## before the character art is drawn.
	_sprite = target
	# String() matters: a StringName concatenated with ":" fails at runtime.
	_sprite_path = String(target.name)
	clips.clear()
	if has_animation_library(LIBRARY):
		remove_animation_library(LIBRARY)

	var library := AnimationLibrary.new()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return false
	var found: int = 0
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		var loaded := _read_clip(dir_path.path_join(file_name))
		if loaded == null:
			continue
		clips[loaded.anim_name] = loaded
		_authored[loaded.anim_name] = {"duration": loaded.duration(), "fps": loaded.fps}
		# Name collisions (a stale JSON next to a new strip) keep the first.
		if not library.has_animation(loaded.anim_name):
			library.add_animation(loaded.anim_name, _build_animation(loaded))
		found += 1
	if found == 0 or library.get_animation_list().is_empty():
		return false
	add_animation_library(LIBRARY, library)
	return true


func has_clip(anim_name: String) -> bool:
	return clips.has(anim_name)


func clip(anim_name: String) -> CharacterClip:
	return clips.get(anim_name) as CharacterClip


func current_frame(anim_name: String) -> int:
	## Which drawing of the clip is on screen right now.
	##
	## Gameplay keys off this: the swing's two hit windows are defined as
	## fractions of the attack clip, so it has to be read from the sprite the
	## AnimationPlayer is driving rather than tracked separately.
	if _sprite == null or current_animation != anim_name:
		return 0
	return _sprite.frame


func current_progress(anim_name: String) -> float:
	## How far through the clip playback is, 0..1.
	var c := clip(anim_name)
	if c == null or c.frame_count <= 1:
		return 0.0
	return clampf(float(current_frame(anim_name)) / float(c.frame_count - 1), 0.0, 1.0)


func animation_fps(anim_name: String) -> float:
	## Authored rate of a clip (the sheet's own cadence).
	var c := clip(anim_name)
	return c.fps if c != null else 0.0


func play_looping(anim_name: String) -> void:
	## Locomotion: play (restarting only if the clip actually changed), and keep
	## loop mode on so a held direction never stalls on the last frame.
	if not has_clip(anim_name):
		return
	_release_hold()
	if current_animation != anim_name:
		play(anim_name)
	# Flip the engine's loop mode on, but NEVER off: this is locomotion, and it
	# is called for walk / run / idle, which are all drawn to repeat.
	#
	# The jump sheet also came through here, so an 8-frame one-shot drawn as
	# rise -> apex -> fall was wrapped and looped, and the character re-coiled
	# into a crouch every half second while airborne. Whether a sheet loops is
	# the ARTIST'S answer, already written in its JSON (`loop: false`), and the
	# loader honours it at build time. This line was overwriting that answer.
	var anim := get_animation(anim_name)
	if anim != null and clip_loops(anim_name) and anim.loop_mode == LOOP_NONE:
		anim.loop_mode = LOOP_LINEAR
	# One-way on purpose. A non-looping sheet handed to this function is left
	# exactly as the art drew it: silently switching it to LOOP_NONE would make
	# a one-shot played through the wrong function look like a correct
	# one-shot, and hide the mistake. tools/check_loops.py rejects the call.


func play_once(anim_name: String) -> void:
	## A one-shot reaction (attack, hit, dash, death). `one_shot_finished` fires
	## when it reaches the end, so callers can clear their lock from the clip's
	## real length instead of a duplicated timer.
	if not has_clip(anim_name):
		return
	var anim := get_animation(anim_name)
	if anim != null:
		anim.loop_mode = LOOP_NONE
	play(anim_name)


func play_once_and_hold(anim_name: String) -> void:
	## Play a one-shot sheet through once, then stop on its LAST drawing.
	##
	## Not `play_once` plus a timer: LOOP_NONE genuinely halts the clip, with
	## `speed_scale` still applied, so a clip already pinned to a gameplay window
	## stays pinned and the freeze lands at the end of that window rather than at
	## the end of the drawing. That is the whole reason this is not a Timer -
	## the leap stretches the jump sheet to 0.55 s, and a separate clock would
	## have to duplicate that number to agree with it.
	if not has_clip(anim_name):
		return
	_held_clip = anim_name
	play_once(anim_name)


func clip_loops(anim_name: String) -> bool:
	## Whether the ARTIST drew this sheet to repeat. The JSON is the only
	## authority; nothing in the game may decide a one-shot should loop.
	var c := clip(anim_name)
	return c != null and c.loops


func is_holding(anim_name: String) -> bool:
	return _held_clip == anim_name and current_animation == anim_name


func _release_hold() -> void:
	_held_clip = ""


func reset_timing(anim_name: String) -> void:
	## Put a clip back to the rate it was drawn at, in case a gameplay window
	## stretched it earlier. The keys are never touched; only playback speed.
	if anim_name.is_empty():
		return
	animation_speed_for(anim_name, 0.0)


func pin_to_window(anim_name: String, duration: float) -> void:
	## Stretch a one-shot sheet so its pose covers a gameplay window exactly.
	##
	## This is done with `speed_scale`, NOT by rewriting key times. Re-timing the
	## keys walked off the end of the track and crashed the game:
	##
	##     Index (uint32_t)p_key_idx = 6 is out of bounds (vt->values.size() = 6)
	##
	## `Animation::track_set_key_time` removes the key and re-inserts it at the
	## new time, and `_insert` REPLACES any key it is is_equal_approx to - so the
	## track shrinks underneath the loop even though `track_get_key_count()`
	## reported the larger count. Slowing playback instead is exact, cannot lose
	## a key, and needs no engine-internal bookkeeping.
	animation_speed_for(anim_name, maxf(0.05, duration))


func animation_speed_for(anim_name: String, window: float) -> void:
	## Set `speed_scale` so the clip plays in `window` seconds, or at its
	## authored rate when `window` is 0.
	var anim := get_animation(anim_name)
	if anim == null or anim.length <= 0.0:
		return
	var target: float = anim.length if window <= 0.0 else window
	speed_scale = anim.length / maxf(0.001, target)


func _read_clip(path: String) -> CharacterClip:
	if not FileAccess.file_exists(path):
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return null
	var strip_name: String = str(data.get("strip", ""))
	var strip_path := path.get_base_dir().path_join(strip_name)
	if strip_name.is_empty() or not ResourceLoader.exists(strip_path):
		return null
	var tex := load(strip_path) as Texture2D
	if tex == null:
		return null

	var c := CharacterClip.new()
	c.anim_name = str(data.get("anim", path.get_file().get_basename()))
	c.frame_count = maxi(1, int(data.get("frames", 1)))
	c.fps = maxf(1.0, float(data.get("fps", 12.0)))
	c.loops = bool(data.get("loop", false))
	c.cell_height = int(data.get("cell_height", 0))
	c.importer_scale = maxf(0.0001, float(data.get("scale", 1.0)))
	c.ink_height_px = int(data.get("ink_height_px", c.cell_height))
	c.anchor = str(data.get("anchor", "ink"))
	c.ground_row_px = float(data.get("ground_row_px", c.cell_height))
	c.body_offset = float(data.get("body_offset", 0.0))
	c.body_height_px = int(data.get("body_height_px", 0))
	c.strip = tex
	return c


func _build_animation(c: CharacterClip) -> Animation:
	## One value track: `<sprite>:frame` stepped across the clip's length.
	##
	## Step interpolation, not linear: interpolating the frame index would blend
	## two drawings into a smear between keys.
	var anim := Animation.new()
	anim.loop_mode = LOOP_LINEAR if c.loops else LOOP_NONE
	var duration: float = c.duration()
	anim.length = duration
	var track: int = anim.add_track(TYPE_VALUE)
	anim.track_set_path(track, NodePath(_sprite_path + ":frame"))
	# Nearest + discrete: hold each drawing for its whole frame. Interpolating
	# the frame index would blend two drawings into a smear between keys.
	anim.track_set_interpolation_type(track, INTERPOLATION_NEAREST)
	anim.value_track_set_update_mode(track, UPDATE_DISCRETE)
	for i in c.frame_count:
		# Frame i holds for 1/fps of the clip, so the last key sits one frame
		# before the end and a looping clip wraps without a doubled frame.
		var t: float = duration * float(i) / float(c.frame_count)
		anim.track_insert_key(track, t, i)
	return anim
