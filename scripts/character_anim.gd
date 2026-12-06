class_name CharacterAnim
extends RefCounted
## Plays a hand-drawn animation on a Sprite3D from a single billboard strip.
##
## Why a strip instead of AnimatedSprite3D: this project keeps its scenes
## hand-written .tscn files, and AnimatedSprite3D needs a SpriteFrames resource
## whose internal serialisation is not worth guessing at. A strip PNG plus
## `hframes`/`frame` uses only documented Sprite3D properties, works the same in
## every Godot 4.x, and every frame is still a normal PNG you can replace.
##
## Each animation is described by a small JSON file written by
## tools/import_character_frames.py:
##
##     {"anim": "attack", "strip": "attack_strip.png", "frames": 13,
##      "fps": 16.0, "loop": false, "cell_width": 272, "cell_height": 212}
##
## Usage:
##     var anim := CharacterAnim.load_into(sprite, "res://assets/sprites/character/attack.json")
##     anim.play("attack")          # one-shot, emits finished
##     anim.play("walk", true)      # looping
##     ...
##     if anim != null: anim.tick(delta)

signal finished

const DEFAULT_DIR := "res://assets/sprites/character"

var sprite: Sprite3D = null
var anim_name: String = ""
var frame_count: int = 1
var fps: float = 12.0
var loop: bool = false
var cell_width: int = 0
var cell_height: int = 0
## Scale the importer used (source px -> cell px), and this batch's ink height.
var scale: float = 1.0
var ink_height_px: int = 0
## "ink" (tight, re-centred) or "canvas" (the artist's frame is the staging).
var anchor: String = "ink"
## Row inside the cell where the character's feet rest (px from cell top).
var ground_row_px: float = 0.0

var _texture: Texture2D = null
var _frame: int = 0
var _elapsed: float = 0.0
var _playing: bool = false


static func load_into(target: Sprite3D, meta_path: String) -> CharacterAnim:
	## Build an animator for `target` from a .json produced by the importer.
	## Returns null (and leaves the sprite alone) if the metadata is missing,
	## so the game still runs before any character art exists.
	if target == null:
		return null
	var text: String = ""
	if FileAccess.file_exists(meta_path):
		text = FileAccess.get_file_as_string(meta_path)
	if text.is_empty():
		return null
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return null

	var anim := CharacterAnim.new()
	anim.sprite = target
	anim.anim_name = str(data.get("anim", "default"))
	anim.frame_count = maxi(1, int(data.get("frames", 1)))
	anim.fps = maxf(1.0, float(data.get("fps", 12.0)))
	anim.loop = bool(data.get("loop", false))
	anim.cell_width = int(data.get("cell_width", 0))
	anim.cell_height = int(data.get("cell_height", 0))
	anim.scale = maxf(0.0001, float(data.get("scale", 1.0)))
	anim.ink_height_px = int(data.get("ink_height_px", anim.cell_height))
	anim.anchor = str(data.get("anchor", "ink"))
	anim.ground_row_px = float(data.get("ground_row_px", anim.cell_height))

	var strip: String = str(data.get("strip", ""))
	if not strip.is_empty():
		var path := meta_path.get_base_dir().path_join(strip)
		if ResourceLoader.exists(path):
			var tex: Texture2D = load(path) as Texture2D
			if tex != null:
				anim._texture = tex
				target.texture = tex
				target.hframes = anim.frame_count
				target.vframes = 1
				# The strip is N cells wide; only one cell may be drawn.
				target.region_enabled = true
				target.region_rect = Rect2(
					0, 0, float(anim.cell_width), float(anim.cell_height))

	target.frame = 0
	return anim


func sprite_texture() -> Texture2D:
	## The strip this animation plays (null if the PNG was not found).
	return _texture


func sprite_offset_y(pixel_size: float) -> float:
	## Height of the sprite's origin above the ground, so the feet land on the
	## shelf. Sprite3D is CENTRED on its origin: cell rows 0..H map to
	## +H/2 .. -H/2 around it, so the ground row G sits at (H/2 - G) from the
	## origin. Putting that at world y = 0 means the origin goes (G - H/2) up.
	##
	## Verified per sheet: this keeps every one of the nine ground rows exactly
	## at y = 0. Do not "fix" the sign without checking that again.
	return (ground_row_px - cell_height * 0.5) * pixel_size


func metres_per_pixel(body_height_m: float, reference_ink_px: float) -> float:
	## Metres per *cell* pixel for a character whose standing figure measures
	## `body_height_m` in the world.
	##
	## Size must not depend on the cell's height: a death strip's cell is taller
	## than an attack strip's (it also contains the fall), so sizing by cell
	## would visibly change the character's scale between animations. Instead
	## use the importer's source->cell scale and the character's standing ink
	## height in SOURCE pixels, which every batch shares via --scale-from.
	return body_height_m / maxf(1.0, reference_ink_px * scale)


func play(name: String = "", should_loop: bool = false) -> void:
	if not name.is_empty():
		anim_name = name
	loop = should_loop
	_frame = 0
	_elapsed = 0.0
	_playing = true
	_apply_frame()


func stop() -> void:
	_playing = false


func is_playing() -> bool:
	return _playing


func frame_index() -> int:
	return _frame


func tick(delta: float) -> void:
	## Advance the animation. Call from _process/_physics_process.
	if not _playing or sprite == null or frame_count <= 1 or fps <= 0.0:
		return
	_elapsed += delta
	var frame_time: float = 1.0 / fps
	while _elapsed >= frame_time:
		_elapsed -= frame_time
		if _frame + 1 >= frame_count:
			if loop:
				_frame = 0
			else:
				_frame = frame_count - 1
				_playing = false
				_apply_frame()
				finished.emit()
				return
		else:
			_frame += 1
		_apply_frame()


func _apply_frame() -> void:
	if sprite == null:
		return
	sprite.frame = _frame
	# Scroll the region to the current cell of the strip.
	if cell_width > 0 and cell_height > 0:
		sprite.region_rect = Rect2(
			_frame * cell_width, 0, float(cell_width), float(cell_height))
