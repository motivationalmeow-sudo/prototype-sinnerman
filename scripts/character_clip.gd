class_name CharacterClip
extends Resource
## One hand-drawn animation, authored as an AnimationPlayer clip.
##
## What used to be a CharacterAnim object that ticked `sprite.frame` by hand is
## now a *resource*: the frames live in a real `Animation` whose only track keys
## `Sprite3D:frame`, and the clip carries the presentation numbers that go with
## them. Keeping the numbers on the clip (rather than in the player script)
## means the animation can be inspected and re-timed in Godot's Animation panel
## instead of only in code.
##
## The cell size is not stored here on purpose: it is read off each strip PNG at
## load (`strip_width / frame_count`), so a clip and its art cannot disagree.

@export var anim_name: String = ""
## The strip PNG: `frame_count` cells laid out in a single row.
@export var strip: Texture2D = null
@export var frame_count: int = 1
## Authored playback rate. Frames are evenly spaced across the clip, so this is
## really a description of `baked_length / frame_count`.
@export var fps: float = 12.0
@export var loops: bool = false
## Cell height (px). The width is derived from the strip, so this is only the
## one dimension that cannot be inferred.
@export var cell_height: int = 0
## Scale the importer applied (source px -> cell px), and the ink height of the
## figure inside the cell. Together these set the world size, independently of
## the cell height: a death cell is taller than an attack cell because it holds
## the fall, and sizing by cell would change the character's scale mid-run.
@export var importer_scale: float = 1.0
## Everything drawn, blade included. Used for framing, never for sizing.
@export var ink_height_px: int = 0
## The FIGURE alone, measured with a held blade ignored.
##
## This is the one the world size is derived from. `ink_height_px` cannot be:
## the armed idle raises a sword above his head, so its ink is 12% taller than
## the character, and a character sized by ink would have to shrink 12% to
## compensate. Falls back to the ink for a sheet imported before the measurement
## existed.
@export var body_height_px: int = 0
## "ink" (tight, re-centred) or "canvas" (the artist's frame is the staging).
@export var anchor: String = "ink"
## Row inside the cell where the character's feet rest, px from the cell top.
@export var ground_row_px: float = 0.0
## Where the character's feet sit horizontally in the cell, as a fraction of the
## cell width from its centre.
##
## The importer centres the cell on the CROP, and the crop is the union of the
## frame's ink - so a blade held out to one side drags the cell off the
## character. That is not a small error: the hit sheet's sword left his body
## 0.43 m to the right of the node origin, and he snapped sideways every time he
## was hurt. The number is measured from the art by the importer and corrected
## here, so no sheet can ever put him off his own feet.
@export var body_offset: float = 0.0




func cell_width() -> int:
	## One cell of the strip. Derived, so it always matches the PNG.
	if strip == null or frame_count <= 0:
		return 0
	# Float division on purpose: `/` between two ints truncates in GDScript.
	return int(float(strip.get_width()) / float(frame_count))


func standing_height_px() -> float:
	## Height of the figure in this clip, in SOURCE pixels.
	return float(body_height_px if body_height_px > 0 else ink_height_px)


func duration() -> float:
	return float(frame_count) / maxf(1.0, fps)


func sprite_offset_x(pixel_size: float) -> float:
	## Horizontal shift that puts the FEET back on the node origin. Sprite3D is
	## centred on its cell, so an offset of one cell is worth `cell_width *
	## pixel_size` metres; the sign is the opposite of where the body sits.
	return -body_offset * float(cell_width()) * pixel_size


func sprite_offset_y(pixel_size: float) -> float:
	## Height of the sprite's origin above the ground, so the feet land on the
	## floor. Sprite3D is CENTRED on its origin: cell rows 0..H map to
	## +H/2 .. -H/2 around it, so the ground row G sits at (H/2 - G) from the
	## origin. Putting that at world y = 0 means the origin goes (G - H/2) up.
	##
	## Verified per sheet: this keeps every one of the nine ground rows exactly
	## at y = 0. Do not "fix" the sign without checking that again.
	return (ground_row_px - cell_height * 0.5) * pixel_size


func metres_per_pixel(body_height_m: float, reference_ink_px: float) -> float:
	## Metres per *cell* pixel for a character whose standing figure measures
	## `body_height_m` in the world.
	return body_height_m / maxf(1.0, reference_ink_px * maxf(0.0001, importer_scale))
