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

## How far down the camera looks, in RADIANS, derived from the rig's own
## `pitch_degrees`. check_visibility.py fails if these two disagree: a
## billboard's ground contact depends on it, so it is not a free number.
const CAMERA_PITCH_DEGREES: float = 8.0
const DEG_TO_RAD: float = PI / 180.0
const CAMERA_PITCH: float = CAMERA_PITCH_DEGREES * DEG_TO_RAD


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
	## Height of the sprite's origin above the ground, so the feet land ON the
	## floor. Sprite3D is CENTRED on its origin: cell rows 0..H map to
	## +H/2 .. -H/2, so the ground row G sits (H/2 - G) below it and the origin
	## goes (G - H/2) up.
	##
	## That is only true for a sprite standing upright in the world. This one is
	## `billboard = 1`, so the quad stands perpendicular to the CAMERA, which is
	## pitched 8 deg down - his feet hang half*sin(8) = 0.156 m toward the camera
	## AND (1 - cos 8) of the half-height BELOW the origin. Uncorrected, 7 cm of
	## him sat inside the floor and his boots painted onto the slab's front face,
	## which reads as "he is standing too low" and is exactly what was reported.
	##
	## Solved exactly rather than approximated. The drawing is laid out along the
	## quad's own up axis, and one cell row is `pixel_size` along that axis. The
	## ground row sits (G - H/2) rows BELOW THE CENTRE - not G rows from the top
	## of a cell whose origin is its centre - so its world height under the
	## camera's tilt is that many rows times pixel_size times cos(pitch), and
	## putting it on the floor means the centre goes exactly that far up:
	##
	##     sprite.position.y = (G - H/2) * pixel_size * cos(pitch)
	##
	## Three earlier attempts each got a different term wrong and each left him
	## visibly wrong in a different way: forgetting the tilt buried 10.3 cm of
	## him, correcting only the origin offset buried 9.3 cm, and using G where
	## (G - H/2) belongs lifted him 1.1 m into the air.
	return (ground_row_px - cell_height * 0.5) * pixel_size * cos(CAMERA_PITCH)

func metres_per_pixel(body_height_m: float, reference_ink_px: float) -> float:
	## Metres per *cell* pixel for a character whose standing figure measures
	## `body_height_m` in the world.
	return body_height_m / maxf(1.0, reference_ink_px * maxf(0.0001, importer_scale))
