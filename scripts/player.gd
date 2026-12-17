class_name Player
extends CharacterBody3D
## The Sinnerman — a 3D physics body wearing a 2D billboard sprite.
##
## Movement is read from physical keys (WASD / arrows) so the game works
## even before InputMap actions are defined in Project Settings; Main also
## registers move_* actions at runtime (see main.gd).
##
## The player cannot fight: 3 hearts, run and dash (i-frames) only.
## Everything here is 3D, so aiming is done by casting a ray from the camera
## through the cursor onto the shelf (`_aim_point`); there is no 2D mouse
## position in a 3D scene.

signal health_changed(current: int, maximum: int)
## F was pressed: show the attack animation (preview while combat is undecided).
## The sinnerman vaulted over a hound (it is now staggered).
signal vaulted
## An attack swing connected with a hound.
## Emitted once per distinct thing that blocks him, with the collider's name.
signal blocked(what: String, at: Vector3)
signal smote
signal brace_absorbed
signal dashed
signal hit
signal damage_direction(direction: float)
signal died
signal jumped
signal landed
signal footstepped(at: Vector3)
signal fell_out_of_level

# Corridor bounds in metres. The right edge is past the last floor (170.0), so
# the end rail - a real collider - is what stops him, and it is the only thing.
#
# These were once -1.5 and 57.5, the length of a five-screen level, and the
# clamp did not move when the corridor grew to fourteen. `pos.x = clampf(...)`
# then slid him back to 57.5 every frame: he stalled at x=58 with nothing in his
# way and an empty blocker report, because the wall was arithmetic, not
# geometry. Moving the rail could not help - there were two walls, and one was
# in code.
const CORRIDOR_MIN_X := -2.0
const CORRIDOR_MAX_X := 176.0
## Read from the level, never restated. This was a second copy of 0.45 that
## claimed to "match Level.PLAY_Z" and did - while both were wrong, because 0.45
## is the slab's CENTRE. Two correct-looking copies of one wrong number is the
## same trap as the corridor clamp; one owner is the fix.
const PLAY_Z: float = Level.PLAY_Z
## Where the hand-drawn animation JSONs live. Every animation becomes a clip on
## the AnimationPlayer at load; these used to be nine separate loads here.
const DEFAULT_ANIM_DIR := "res://assets/placeholders/sprites/character"
## The same character, drawn empty-handed. Swapping the source, not the pose:
## the two sets are separate imports of separate drawings, so nothing here has
## to guess which clip has a sword in it.
## Depth drift is not gameplay in a side view, but a tiny amount of give stops
## the body feeling welded to a rail if a collider nudges it.
const Z_SNAP_RATE := 14.0
## Below this Y he has fallen out of the level.
const FALL_LINE_Y := -1.25

## Fallback delay before a swing lands when no sheet is loaded: frame 3 of a
## six-frame swing at the authored rate.
const ATTACK_FALLBACK_SECONDS: float = 0.15

## Where the run clip takes over, as a fraction of the gap between the walk
## pace and full speed. Derived from walk_speed_scale rather than typed in, so
## the band cannot end up under the walk pace - which is the failure that makes
## a walking character play the run clip forever.
const RUN_BAND_UP := 0.60
const FROST_FANG_GEAR: GearDefinition = preload("res://data/gear/frost_fang.tres")
const WINDSTEP_GEAR: GearDefinition = preload("res://data/gear/windstep_greaves.tres")
## The same, on the way back down, so the switch has hysteresis and cannot
## flicker. Lower than RUN_BAND_UP on purpose.
const RUN_BAND_DOWN := 0.30
## Airborne: the fraction of ground acceleration he can steer with, and how hard
## letting go slows him. AIR_STEER_DRAG must stay well under ground_deceleration
## or a jump is a commitment that cannot be adjusted. See _cut_short_jump().
const AIR_CONTROL := 0.55
const AIR_STEER_DRAG := 6.0

# Hand-drawn character animation (optional). When empty the placeholder
# player.png billboard is used, so the game always runs. When you have frames,
# run tools/import_character_frames.py and paste the printed json path into the
# matching field below (or select it in the Inspector).
## Every verb key in ONE table: the InputMap is built from it and the
## physical-key fallback reads it, so a key cannot mean two things. A const
## Dictionary folds at parse time, so reads are typed `int` and need a cast
## where they meet a `Key` parameter.
const VERB_KEYS: Dictionary = {
	# Leap is G, NOT E: E is the interact press at shrines, and one key doing
	# two things is the defect this project has already fixed twice. G sits
	# under the same left hand, so nothing about the leap's reachability changed.
	"leap": KEY_G,
	"brace": KEY_Q,
	"dash": KEY_SHIFT,
	"attack": KEY_F,
	# Draw / sheathe. One key, and its own action, so nothing else can share it.
	"sheath": KEY_X,
}

@export_file("*.json") var attack_anim_path: String = ""
@export_file("*.json") var run_anim_path: String = ""
@export_file("*.json") var walk_anim_path: String = ""
@export_file("*.json") var idle_anim_path: String = ""
@export_file("*.json") var death_anim_path: String = ""
@export_file("*.json") var hit_anim_path: String = ""
@export_file("*.json") var jump_anim_path: String = ""
@export_file("*.json") var roll_anim_path: String = ""
@export_file("*.json") var slide_anim_path: String = ""
## Which sheet plays for the dash. Slide is the default: it reads as a low
## burst, and its authored length (5 frames @ 28 fps = 0.179 s) matches the dash
## window almost exactly. Roll is kept as an alternative (it was authored at
## 0.29 s, so it has to be compressed to fit).
## ROLL. The tumbling sheet belongs to the verb that travels; the brace used to
## play it, which is why he rolled on the spot. See try_brace().
@export_enum("Slide", "Roll") var dash_style: int = 1
## World height of the drawn character in metres.
@export var character_height: float = 1.9

@export var max_hp: int = 3
## Falling. Gravity is deliberately heavy and jump velocity moderate: the
## arc should read as a leap of faith, not a float.
@export var gravity: float = 26.0
@export var jump_velocity: float = 8.1
## Extra downward pull once you are past the apex, so falls land decisively.
@export var fall_gravity_multiplier: float = 1.35
@export var max_fall_speed: float = 22.0
## Coyote time: a few frames of grace after walking off a ledge, which is what
## makes platforming feel fair rather than precise.
@export var coyote_time: float = 0.10
## Jump buffering: a press just before landing still jumps on landing.
@export var jump_buffer_time: float = 0.12
## Release-height control, in METRES of remaining rise. Holding jump gives the
## full arc; letting go caps whatever rise is left to this, so a tap is a low
## hop and a held press is the 1.33 m leap.
##
## This was missing entirely: every press produced the identical arc, so the
## jump was a fixed parabola the player rode rather than a move he made. The
## cut is a CAP, never a stop - a jump that halts dead in mid-air reads as
## hitting nothing - and the heavier fall gravity then lands him briskly.
@export var jump_min_apex: float = 0.45
@export var move_speed: float = 4.4
## How quickly he reaches full speed, in m/s per second. 16 means about a
## quarter-second to top pace, which is long enough to see the walk and short
## enough not to feel unresponsive.
@export var ground_acceleration: float = 16.0
## How quickly he stops. Higher than the acceleration: letting go should feel
## decisive, starting should feel like effort.
@export var ground_deceleration: float = 26.0
## The pace he moves at when nothing asks him to hurry, as a fraction of
## move_speed. Walking is the DEFAULT; the run key is the exception.
##
## 0.70 is 3.08 m/s: a shade faster than a normal hound (2.85) and slower than
## a swift one (3.48). That is the point of the flip - the default pace no
## longer escapes anything, so hurrying is a decision rather than a state you
## are permanently in.
@export var walk_speed_scale: float = 0.70

## worth a cooldown: 15.5 m/s over 0.2 s is 3.10 m, 3.5x the running pace.
@export var dash_speed: float = 15.5
@export var dash_duration: float = 0.20
## 1.7 s: longer than a hound's 1.4 s bite cycle. See DESIGN.md, "Controls".
@export var dash_cooldown: float = 1.7
## HALF the roll, not all of it. See DESIGN.md, "Controls".
@export var dash_invuln_time: float = 0.10
## Rolls banked. Three, one back every 0.7 s after a 0.35 s delay.
@export var dash_charges: int = 3
@export var dash_recharge_time: float = 0.7
@export var dash_recharge_delay: float = 0.35
@export var invulnerability_time: float = 0.9
## Grace period at the start of a run, before the hounds can land a hit.
@export var spawn_grace_time: float = 1.4
@export var knockback_strength: float = 6.0
## How fast a shove bleeds off, in m/s per second. 30 takes a bite's 6 m/s to
## nothing in 0.2 s, which is a stagger you feel and can get over.
@export var knockback_decay: float = 30.0

# --- Leap (jump sheet): clear a hound instead of dashing through it ----------
## How far a leap carries, and how long it lasts.
@export var leap_distance: float = 2.6
@export var leap_duration: float = 0.55
@export var leap_cooldown: float = 2.4
## A hound this close when the leap lifts off gets vaulted and staggered.
@export var vault_range: float = 1.7

# --- The guard: held, one drawn bite long, and it BREAKS on a bite --------
## The flinch sheet is stretched to fill the guard, which lasts this long.
@export var brace_duration: float = 0.6
@export var brace_cooldown: float = 2.2
## Shuffling while guarded: a guard that roots him is a free hit, extra steps.
@export var brace_move_scale: float = 0.45
## Bites one guard eats before it breaks: a saved heart, not a stance.
@export var brace_absorb_hits: int = 1

# --- Attack (attack sheet): smite the hounds back --------------------------

## A sword is shorter than the old smite, so it has to be used at a range
## where the hound can bite back. That is the tension the fight is built on.
@export var attack_reach: float = 1.9
## Short, because swinging is now the main verb rather than a panic button.
@export var attack_cooldown: float = 0.45
@export var attack_knockback: float = 7.0
@export var attack_stun_time: float = 0.55
## Damage per swing. Two swings kill a default hound.
@export var attack_damage: int = 1
## Where inside the swing the blade connects, as a fraction of the clip.
## Frame 3 of 6 - the big arc - begins at (3-1)/6. If the swing sheet is
## redrawn with a different frame count, or the arc moves to a different frame,
## this is the one number to change, and check_smite.py reads the strip's own
## metadata to make sure it still points at a real frame.
@export var attack_hit_frame: int = 3
## The pause card is up. main.gd clears `active` too; this says "hold still".
var is_paused: bool = false

var current_hp: int = 3
var active: bool = false

var _is_dashing: bool = false
var _dash_time_left: float = 0.0
var _dash_invuln_left: float = 0.0
## Rolls banked. The cooldown paces one roll; this stops a player rolling the
## whole corridor, which is the other half of the burst being too strong.
var _dash_charge: float = 3.0
var _dash_recharge_delay: float = 0.0
var _dash_cooldown_left: float = 0.0
var _invuln_time_left: float = 0.0
var _test_invincible: bool = false
var _dash_direction: Vector3 = Vector3.FORWARD
var _knockback: Vector3 = Vector3.ZERO
var _blink_time: float = 0.0  # phase, handed to SpriteTint.blink_alpha
var _squash: float = 1.0
var _leap_left: float = 0.0
var _leap_cooldown_left: float = 0.0
var _leap_dir: Vector3 = Vector3.FORWARD
var _brace_left: float = 0.0
## The guard is up. See _lower_brace() for the three ways it ends.
var _brace_held: bool = false
var _brace_absorb_left: int = 0
var _brace_cooldown_left: float = 0.0
var _attack_cooldown_left: float = 0.0
var _attack_hits_left: int = 0
var _attack_facing: Vector3 = Vector3.RIGHT
## Rate limit and de-duplicate the "what stopped me" reports. Its own state now
## lives with the reporting: see scripts/block_reporter.gd.
var _blocker := BlockReporter.for_bounds(CORRIDOR_MIN_X, CORRIDOR_MAX_X)
## A swing is in flight and has not reached its strike frame yet, so the spark
## still has to fire.
var _smite_pending: bool = false
## Seconds until the strike lands when there is no swing clip to watch.
var _attack_fallback_left: float = 0.0
## Where inside the swing the blade connects, derived from the loaded strip.
var _strike_window: float = 0.3333
## The direction he is facing: -1.0 left, +1.0 right. Every animation is drawn
## facing RIGHT, so this is the one place that decides which way the billboard
## is mirrored; nothing else writes `sprite.flip_h`.
var _facing: float = 1.0
var _verb_held: Dictionary = {}
var _coyote_left: float = 0.0
var _jump_buffer_left: float = 0.0
## A jump is in the air and the release has not been applied yet. Cleared on
## release, on landing, or the moment he starts to fall - so holding jump can
## never re-cut the arc on the way down.
var _jump_rising: bool = false
var _was_on_floor: bool = true
var _fell: bool = false
var _ice_surface: bool = false
var _fall_report_y: float = 0.0
var _step_distance: float = 0.0
## Smoothed playback rate for the walk/run cycle, fed to AnimationPlayer.speed_scale.
var _gait_speed: float = 1.0
## |velocity.x| this frame was steered toward, i.e. the pace the player ASKED
## for. Animation reads this rather than the measured speed so the clip and a
## walk key cannot disagree.
var _steer_speed: float = 0.0
## Gameplay window a one-shot must cover, set by _retime() and consumed by the
## next _play_reaction(). Zero means "play at the drawn rate".
var _pending_window: float = 0.0
## Which clip the pending window belongs to. A window is a request for ONE
## animation; if it is still armed when a different clip starts, it must be
## ignored. (It can stay armed: _play_reaction() returns early when a clip is
## missing, so a verb whose art is absent leaves its request behind.)
var _pending_window_clip: String = ""

## Clip names the AnimationPlayer knows, or "" when that art is missing.
## Animations are clips rather than objects now: the AnimationPlayer owns
## playback and this script only decides which clip should be running.
var _attack_anim: String = ""
var _run_anim: String = ""
var _walk_anim: String = ""
var _idle_anim: String = ""
var _death_anim: String = ""
var _hit_anim: String = ""
var _jump_anim: String = ""
var _roll_anim: String = ""
var _slide_anim: String = ""
var _current_anim: String = ""
var _dying: bool = false
## The current reaction animation (hit / attack) is what the player should be
## looking at, so walk/idle must not stomp it until it finishes. This is driven
## by the animation's own `finished` signal rather than a hard-coded timer.
var _reaction_playing: bool = false
## No walk cycle exists yet, so movement is sold with a procedural gait:
## a stride bob plus a lean into the direction of travel.
var _walk_phase: float = 0.0
var _lean: float = 0.0
## Standing FIGURE height in SOURCE pixels, shared by every animation batch
## (they are imported with --scale-from so they all share one scale). Keeping
## this fixed is what stops the character changing size between animations.
var _reference_ink_px: float = 0.0
## The last clip whose strip has actually been loaded onto the Sprite3D.
##
## The reference height has to be measured from a clip, and a clip can only be
## measured once it is on the sprite - so the size is settled on the first
## `_apply_clip()` and never recomputed. Recomputing it later is what made the
## character shrink the first time he attacked (see _standing_ink_px).
var _reference_set: bool = false
## The art half of the player: which drawing is on screen, and playing it.
## Deliberately a bare `var` and not an @onready, so it exists before _ready.
var _presentation := PlayerPresentation.new()

@onready var sword: SwordState = $SwordState
@onready var sprite: Sprite3D = $Sprite
@onready var char_player: CharacterPlayer = $AnimationPlayer
@onready var glow: OmniLight3D = $Glow
@onready var trail: CPUParticles3D = $DashTrail
@onready var smite_arc: CPUParticles3D = $SmiteArc


func _ready() -> void:
	# Causeway ramps connect the raised route; accept their steeper authored
	# surfaces as walkable so the profile variants stay continuous underfoot.
	floor_max_angle = deg_to_rad(68.0)
	add_to_group("players")
	current_hp = max_hp
	health_changed.emit(current_hp, max_hp)
	_setup_character()


func _setup_character() -> void:
	## Prefer real art when it exists; otherwise keep the placeholder billboard so
	## the game is always playable. Each .json in the directory becomes a clip on
	## the AnimationPlayer, which then owns all playback. The DIRECTORY is the
	## sword state (see SwordState).
	var dir: String = sword.anim_dir() if sword != null else DEFAULT_ANIM_DIR
	var loaded: bool = char_player != null and char_player.load_from_dir(dir, sprite)
	_resolve_clips()
	if not loaded or _idle_anim.is_empty():
		return
	# One-shot clips clear the reaction lock themselves. Guarded because this
	# function runs again on every sword swap: the AnimationPlayer is the SAME
	# object after a reload (only its library is replaced), so the second
	# connect reported "already connected to the given callable" and returned
	# ERR_INVALID_PARAMETER every time the player pressed X.
	if not char_player.animation_finished.is_connected(_on_animation_finished):
		char_player.animation_finished.connect(_on_animation_finished)
	if sword != null and not sword.changed.is_connected(_on_sword_changed):
		sword.changed.connect(_on_sword_changed)
	_refresh_strike_window()
	# Also reached from a sword swap, which is what un-freezes the sprite after
	# the old library was thrown away.
	if not is_on_floor() and not _dying and not _jump_anim.is_empty():
		_play_airborne(_jump_anim)
	else:
		_play_locomotion(_idle_anim)


func _bind_presentation() -> void:
	## Hand the art half what it needs to draw him. The clip name stays owned
	## here, so it is passed as a reader rather than copied.
	_presentation.bind(char_player, sprite, func() -> String: return _current_anim)
	_presentation.jump_anim = _jump_anim


func _refresh_strike_window() -> void:
	## Keep the strike frame honest against whatever strip is actually loaded.
	## With 6 drawn frames, frame 3 starts at 2/6 of the clip; current_progress()
	## divides by (frames - 1), so convert rather than assume.
	var c: CharacterClip = char_player.clip(_attack_anim)
	if c == null or c.frame_count <= 1:
		return
	var frame: int = clampi(SwordState.hit_frame(sword, attack_hit_frame) - 1, 0, c.frame_count - 1)
	_strike_window = float(frame) / float(c.frame_count - 1)


func _clip_or_empty(_path: String, clip_name: String) -> String:
	## A clip exists when the AnimationPlayer built one; the name identifies it.
	if char_player == null or not char_player.has_clip(clip_name):
		return ""
	return clip_name


func _resolve_clips() -> void:
	## Bind every animation name to whatever the AnimationPlayer just built.
	## Called at startup and after a sword swap, because a swap rebuilds the
	## whole library from the other drawing set.
	_attack_anim = _clip_or_empty(attack_anim_path, "attack")
	_run_anim = _clip_or_empty(run_anim_path, "run")
	_walk_anim = _clip_or_empty(walk_anim_path, "walk")
	_idle_anim = _clip_or_empty(idle_anim_path, "idle")
	_death_anim = _clip_or_empty(death_anim_path, "death")
	_hit_anim = _clip_or_empty(hit_anim_path, "hit")
	_jump_anim = _clip_or_empty(jump_anim_path, "jump")
	_roll_anim = _clip_or_empty(roll_anim_path, "roll")
	_slide_anim = _clip_or_empty(slide_anim_path, "slide")
	# The art half needs to know which sheet the air uses before it can play it.
	_bind_presentation()


func _standing_ink_px() -> float:
	## On-screen height, in reference pixels, of the character STANDING UP.
	##
	## This is the single number every clip's pixel_size is derived from, so it
	## decides the character's size in the world, and it is read exactly once.
	##
	## Two ways it has gone wrong, both of which changed his size mid-run:
	##   * it took the maximum across several clips, so the first attack - whose
	##     sheet's ink includes the swing arc - grew the "standing height" by 12%
	##     and shrank idle, walk and run by the same amount;
	##   * it scanned the clip folder for whatever was tallest, so merely
	##     IMPORTING a new sheet could resize the character in the next run.
	##
	## It now measures the clip that is actually on the sprite, and falls back to
	## the figure height of the idle clip. Either way it reads
	## `body_height_px` - the figure with a held blade ignored - never the ink.
	var c: CharacterClip = char_player.clip(_current_anim)
	if c == null or c.standing_height_px() <= 0.0:
		c = char_player.clip(_idle_anim)
	if c != null and c.standing_height_px() > 0.0:
		# SOURCE pixels, deliberately NOT multiplied by `importer_scale`:
		# `metres_per_pixel()` multiplies by it. Doing both here shrank the
		# character by the importer's scale factor (x1.074) for as long as this
		# function has existed - he was drawn 1.77 m for a declared 1.90 m, and
		# every reach and visibility number was 7% off with him.
		return c.standing_height_px()
	return 0.0


func play_brace_flash() -> void:
	if HUD.reduced_particles or HUD.reduced_flashes or HUD.reduced_motion:
		return
	var shield_ring := MeshInstance3D.new()
	shield_ring.name = "BraceImpactRing"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.32
	ring_mesh.outer_radius = 0.38
	shield_ring.mesh = ring_mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.52, 0.82, 0.98, 0.75)
	material.emission_enabled = true
	material.emission = Color(0.12, 0.55, 0.92)
	material.emission_energy_multiplier = 0.7 if HUD.reduced_glow else 1.2
	shield_ring.material_override = material
	shield_ring.position = Vector3(0.0, 0.84, 0.17)
	add_child(shield_ring)
	var tween := create_tween()
	shield_ring.scale = Vector3.ONE * 0.45
	(
		tween
		. tween_property(shield_ring, "scale", Vector3.ONE * 1.25, 0.3)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_OUT)
	)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.3)
	tween.tween_callback(shield_ring.queue_free)


func play_sword_glint() -> void:
	if HUD.reduced_particles or HUD.reduced_motion or sword == null or not sword.is_armed():
		return
	var glint := MeshInstance3D.new()
	glint.name = "SwordDrawGlint"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.045
	torus.outer_radius = 0.085
	glint.mesh = torus
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.88, 0.56, 0.95)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.64, 0.22)
	material.emission_energy_multiplier = 1.1 if not HUD.reduced_glow else 0.4
	glint.material_override = material
	glint.position = Vector3(signf(_facing) * 0.42, 0.9, 0.18)
	add_child(glint)
	var tween := create_tween()
	tween.tween_property(glint, "scale", Vector3.ONE * 1.7, 0.22)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.22)
	tween.tween_callback(glint.queue_free)


func set_sharpness(level: int) -> void:
	if sprite == null:
		return
	var armor_material := sprite.material_override as ShaderMaterial
	if armor_material != null:
		armor_material.set_shader_parameter("sharpness", clampf(float(level), 0.0, 1.0))


func set_legacy_mark(unlocked: bool) -> void:
	## Cosmetic only: the first successful escape leaves a small sigil on future runs.
	if sprite == null:
		return
	var armor_material := sprite.material_override as ShaderMaterial
	if armor_material != null:
		armor_material.set_shader_parameter("legacy_mark", 1.0 if unlocked else 0.0)


func _apply_clip(clip_name: String) -> void:
	## Point the Sprite3D at this clip's strip, keeping the world size.
	##
	## The whole strip is one sheet: `hframes` is the frame count and region
	## slicing stays OFF. Sprite3D multiplies region_rect by hframes, so enabling
	## both leaves each frame a sliver of a cell instead of a whole drawing.
	var c: CharacterClip = char_player.clip(clip_name)
	if c == null:
		return
	sprite.texture = c.strip
	var armor_material := sprite.material_override as ShaderMaterial
	if armor_material != null:
		armor_material.set_shader_parameter("sprite_texture", c.strip)
	sprite.hframes = c.frame_count
	sprite.vframes = 1
	sprite.region_enabled = false
	# Size is settled once, from whichever clip loads first (idle, at startup),
	# and never recomputed: a late clip must not change how big he is.
	if not _reference_set:
		_reference_ink_px = _standing_ink_px()
		_reference_set = _reference_ink_px > 0.0
	# ONE reference for every clip: a batch drawn at a different zoom renders at
	# its own size (walk is drawn at 95% of idle, run at 83%). Do NOT add a
	# per-clip correction - passing this call the clip's OWN height makes every
	# clip render at exactly character_height, the zoom differences vanish, and
	# he pops between sizes at the walk/run threshold. One reference is the rule.
	sprite.pixel_size = c.metres_per_pixel(character_height, _reference_ink_px)
	# Cells differ per animation (a canvas-anchored jump cell is much taller), so
	# place the origin from the animation's own ground row, never a fixed height.
	# The offset also un-tilts the billboard: see CharacterClip.sprite_offset_y().
	sprite.position.y = c.sprite_offset_y(sprite.pixel_size)
	_presentation.set_rest_y(sprite.position.y)
	# A real clip is on the sprite, so the placeholder bob must stand down.
	_presentation.set_animated(_reference_set)
	# Keep his feet on the node origin even when the cell is centred on a sword
	# rather than on him (see CharacterClip.body_offset).
	_apply_clip_offset_x(c)


func _apply_clip_offset_x(c: CharacterClip) -> void:
	## Horizontal placement of the billboard, so his FEET sit on `position.x`.
	##
	## `flip_h` reflects the cell about the SPRITE's origin, not about his feet,
	## so a corrected clip is corrected the wrong way the moment he turns: the
	## flinch, which carries a sword, would drift by 2 x 0.43 m every time a
	## hound bit him from the other side. Mirroring the shift with the draw is
	## what makes the offset survive turning around.
	var side: float = -1.0 if sprite.flip_h else 1.0
	sprite.position.x = side * c.sprite_offset_x(sprite.pixel_size)


func _set_facing(direction: float) -> void:
	## The ONLY writer of `sprite.flip_h`.
	##
	## Every strip is drawn FACING RIGHT - the OPPOSITE convention to the hound,
	## which is drawn facing left - so the two classes flip on opposite signs.
	## assets/README.md is the record; check_billboards.py reads it.
	## Turn only on a real direction: passing 0 through would snap him back to
	## the default orientation, which reads as a flicker whenever a sign flips.
	if absf(direction) < 0.01:
		return
	var wanted: float = 1.0 if direction > 0.0 else -1.0
	_facing = wanted
	if sprite != null:
		sprite.flip_h = wanted < 0.0
		# Turning changes which side the body's offset is measured from, so the
		# billboard has to be re-placed or he steps sideways on every turnaround.
		var c: CharacterClip = null
		if char_player != null:
			c = char_player.clip(_current_anim)
		if c != null:
			_apply_clip_offset_x(c)


func _play_smite_arc() -> void:
	## The visible swing, layered on top of the drawing.
	##
	## The hand-drawn sheet now carries the motion: he winds up, the blade sweeps
	## a full arc, then he follows through and recovers. The burst is no longer
	## a substitute for direction (it was, while the sheet was drawn front-on and
	## was therefore unmirrorable) - it is the spark of the blade meeting
	## something, so it stays short and sides with the arc rather than becoming a
	## second animation fighting the first.
	##
	## Fire it with the strike window, not at the top of the swing: the flash
	## should land on the frame the blade is out, or the weapon and the impact
	## read as two different events.
	if smite_arc == null:
		return
	var dir: float = _attack_facing.x
	# Sit the burst just in front of the hand, pointing the way he swings. The box
	# extents are authored in the scene, so they are not restated here.
	smite_arc.position.x = 0.65 * dir
	smite_arc.direction = Vector3(dir, 0.0, 0.0)
	smite_arc.restart()
	smite_arc.emitting = true


func _busy() -> bool:
	## Mid-move: no verb may start while another owns his body.
	return _reaction_playing or _is_dashing or _leap_left > 0.0


func try_leap() -> void:
	## Vault a hound. Unlike the dash (i-frames, 0.18 s), the leap covers ground
	## for longer and staggers whatever it clears — so it answers a hound that is
	## already on top of you, where a dash would only barely escape.
	if not active or _dying or _leap_left > 0.0 or _leap_cooldown_left > 0.0:
		return
	if _busy():
		return
	var facing: float = _aim_direction()
	_leap_dir = Vector3(facing, 0.0, 0.0)
	_leap_left = leap_duration
	_invuln_time_left = maxf(_invuln_time_left, leap_duration)
	_set_facing(_leap_dir.x)
	# State the window, then start the clip: _play_reaction applies the stretch
	# once playback is running, which is when speed_scale takes effect.
	_retime(_jump_anim, leap_duration)
	_play_reaction(_jump_anim)
	# Vault: anything we are lifting off right next to gets bowled over. One
	# signal for the whole vault, so feedback fires once however many hounds.
	var cleared := 0
	for node in get_tree().get_nodes_in_group("enemies"):
		var hound := node as Enemy
		if hound == null or not hound.active:
			continue
		if hound.global_position.distance_to(global_position) <= vault_range:
			hound.stun()
			cleared += 1
	if cleared > 0:
		vaulted.emit()


func try_brace() -> void:
	## He plants; the first bite costs him nothing, then the guard breaks. HELD,
	## not a tap: as a one-shot, re-upping meant outlasting window AND cooldown.
	if not active or _dying or _brace_held or _brace_cooldown_left > 0.0:
		return
	if _busy():
		return
	_brace_held = true
	_brace_absorb_left = brace_absorb_hits
	if not _hit_anim.is_empty():
		_retime(_hit_anim, brace_duration)
		_play_reaction(_hit_anim)


func toggle_sword() -> void:
	## Draw or sheathe. Speed at once, drawings in _on_sword_changed().
	if active and not _dying and sword != null:
		sword.toggle()


func _on_sword_changed(_armed: bool) -> void:
	## A reload replaces the whole library, so anything mid-play is gone: the
	## lock, the strike window and the swing. _setup_character re-binds and
	## re-plays, which is also what un-freezes the sprite.
	_reaction_playing = false
	_pending_window = 0.0
	_pending_window_clip = ""
	_setup_character()


func try_attack() -> void:
	## Swing. The Sinnerman cannot fight his way out — but he can smite a hound
	## back to buy a second, which is the only offensive tool in the game.
	if not active or _dying or _attack_cooldown_left > 0.0 or _busy():
		return
	_attack_cooldown_left = attack_cooldown
	# ONE hit window, at the frame the blade actually sweeps through. Two made
	# the swing feel mushy: a second chance inside the same press rewards
	# mashing instead of timing.
	#
	# With no swing sheet on disk the window has nothing to advance it, so fall
	# back to a plain timer at the same moment in the swing. Otherwise a missing
	# or mis-scaled PNG does not merely look wrong - it silently removes the
	# game's only offensive verb, and the player reports "the sword does nothing"
	# for a reason nobody finds in the script.
	if _attack_anim.is_empty():
		_attack_hits_left = 0
		_attack_fallback_left = ATTACK_FALLBACK_SECONDS
	else:
		_attack_hits_left = 1
		_attack_fallback_left = 0.0
	# The swing plays at its drawn rate - 6 frames at 13 fps is 0.46 s, which
	# matches the 0.45 s cooldown, so the blade is ready as the recovery ends.
	#
	# Clear the "stretch this one-shot" request _retime() sets for the leap, the
	# brace and the dash: the NEXT reaction consumes it, so the swing used to
	# change speed depending on what he did a moment earlier. A swing is a swing.
	_pending_window = 0.0
	_pending_window_clip = ""
	# Swing toward the cursor, and freeze that direction for the whole swing:
	# the hit windows must not wander if the mouse drifts mid-animation.
	_attack_facing = Vector3(_aim_direction(), 0.0, 0.0)
	_set_facing(_attack_facing.x)
	# The sheet now shows the swing, so the spark belongs on the frame the blade
	# connects rather than at the top of the wind-up - see _apply_attack_hit.
	_smite_pending = true
	_play_reaction(_attack_anim)


func _retime(clip_name: String, duration: float) -> void:
	## Remember the gameplay window this one-shot must cover. The stretch is
	## applied AFTER play() - see _play_reaction: `speed_scale` only affects a
	## running animation, and the reaction that starts it is what establishes
	## which clip is current.
	_pending_window = duration if not clip_name.is_empty() else 0.0
	_pending_window_clip = clip_name


func _tick_dash_charge(delta: float) -> void:
	## After a beat, so spending all three costs something: a meter that refills
	## the instant you press can never be run dry.
	if _dash_recharge_delay > 0.0:
		_dash_recharge_delay = maxf(0.0, _dash_recharge_delay - delta)
		return
	if _dash_charge < float(dash_charges):
		var recharge_time := dash_recharge_time
		var boots_id := str(CampaignState.equipped_gear.get("boots", ""))
		if boots_id == String(WINDSTEP_GEAR.id):
			recharge_time *= 1.0 - WINDSTEP_GEAR.dash_recharge_bonus
		_dash_charge = minf(
			float(dash_charges), _dash_charge + delta / maxf(0.01, recharge_time)
		)


func _tick_brace(delta: float) -> void:
	## `brace_duration` stretches the drawn flinch to fill the guard, which lasts
	## exactly as long: the pose ends when the protection does.
	if not _brace_held:
		return
	_brace_left = maxf(0.0, _brace_left - delta)
	if _brace_left <= 0.0:
		_lower_brace()


func _lower_brace() -> void:
	## Release, a spent charge, or time up: the only way out - it releases the
	## lock and starts the cooldown, so no caller can leak either.
	if not _brace_held:
		return
	_brace_held = false
	_brace_left = 0.0
	_brace_cooldown_left = brace_cooldown
	# The guard owns the reaction lock for its whole window (the flinch drawing
	# is shorter than it), so release it when the guard ends.
	_reaction_playing = false


func brace_fraction() -> float:
	## Full WHILE the guard is up - it used to read 0.0 then, empty at the one
	## moment the verb was doing something.
	if _brace_held:
		return 1.0
	if brace_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_brace_cooldown_left / brace_cooldown), 0.0, 1.0)


func leap_fraction() -> float:
	if _leap_left > 0.0:
		return 0.0
	if leap_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_leap_cooldown_left / leap_cooldown), 0.0, 1.0)


func attack_fraction() -> float:
	if _attack_hits_left > 0:
		return 0.0
	if attack_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_attack_cooldown_left / attack_cooldown), 0.0, 1.0)


func _play_reaction(clip_name: String) -> void:
	## Play a one-shot reaction (hit / attack) that walk and idle must not
	## interrupt. The AnimationPlayer's own end-of-clip signal clears the lock,
	## so the lock can never outlive the animation even if its length changes.
	if clip_name.is_empty() or sprite == null or char_player == null:
		return
	_apply_clip(clip_name)
	_current_anim = clip_name
	_reaction_playing = true
	char_player.play_once(clip_name)
	# Start playback first, then set the rate: speed_scale belongs to the
	# AnimationPlayer and is read when the animation runs.
	# Only stretch the clip the window was declared FOR. Playing a different
	# reaction must never inherit someone else's timing.
	if _pending_window > 0.0 and _pending_window_clip == clip_name:
		char_player.pin_to_window(clip_name, _pending_window)
	else:
		char_player.reset_timing(clip_name)
	_pending_window = 0.0
	_pending_window_clip = ""


func _on_animation_finished(_anim_name: String) -> void:
	## Only reactions lock the player out of locomotion, so only they clear it.
	## Locomotion clips loop and never reach here.
	##
	## A pose held on a gameplay window must NOT release the lock when the
	## drawing ends: the guard stretches the flinch to fill its whole window, so
	## freeing the lock when the drawing ends let the gait switch to idle
	## mid-guard. The window owns the lock - and `_lower_brace()` releases it.
	if _brace_held:
		return
	_reaction_playing = false


func play_hit(from_position: Vector3) -> void:
	## Flinch, turned toward whatever just hit us.
	##
	## Every strip is drawn facing RIGHT - including this one, where the sword
	## arm is raised across to the screen-left, the same convention as the swing's
	## wind-up. So facing the attacker is the unmirrored draw when he is hit from
	## the right, and it keeps the blade between him and the blow.
	##
	## Two bugs lived here: `_hit_anim == null` never fired (a String is never
	## null), and a comment claiming this art faced left - the hound's rule
	## copied across - which would have mirrored it the wrong way round.
	if _hit_anim.is_empty():
		return
	var push: Vector3 = global_position - from_position
	push.y = 0.0
	_set_facing(-push.x)
	_play_reaction(_hit_anim)


func play_dash_visual() -> void:
	## The pose for `dash_style` (Slide / Roll), stretched to the dash window so
	## it can never outlive the i-frames it represents.
	if _dying:
		return
	# Fall back to whichever sheet actually exists.
	var clip_name: String = _slide_anim if dash_style == 0 else _roll_anim
	if clip_name.is_empty():
		clip_name = _roll_anim if dash_style == 0 else _slide_anim
	if clip_name.is_empty():
		return
	# Mirror when travelling left so the pose always faces the way we move.
	_set_facing(_dash_direction.x)
	# State the window, then start the clip (see _play_reaction).
	_retime(clip_name, dash_duration)
	_play_reaction(clip_name)


func play_death() -> void:
	## Collapse, drop the sword, and stay down. Locks the player out of walk/idle
	## switching until reset.
	##
	## The sheet is eight hand-drawn frames: he reels, folds, hits the ground and
	## the sword leaves his hand and stands up in it. It plays at its drawn rate -
	## main.gd waits `death_panel_delay` before the panel so the whole fall is
	## seen, and check_strips.py holds those two numbers together.
	# _dying BEFORE the missing-sheet guard: set after it, a missing death PNG
	# left the flag false - he died without entering the dying state, kept the
	# idle pose under the panel, and every verb that checks _dying thought he
	# was alive. Same class of silent failure as the missing swing sheet.
	_dying = true
	if _death_anim.is_empty():
		return
	_reaction_playing = false
	# A death while a leap or a swing was mid-window must not leave that request
	# armed: it would be consumed by the first reaction after a restart.
	_pending_window = 0.0
	_current_anim = _death_anim
	_apply_clip(_death_anim)
	char_player.play_once(_death_anim)


func reset_player(spawn_position: Vector3) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	current_hp = max_hp
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_invuln_left = 0.0
	_dash_cooldown_left = 0.0
	_dash_charge = float(dash_charges)
	_dash_recharge_delay = 0.0
	_leap_left = 0.0
	_leap_cooldown_left = 0.0
	_brace_left = 0.0
	_brace_held = false
	_brace_absorb_left = 0
	_brace_cooldown_left = 0.0
	_attack_cooldown_left = 0.0
	_attack_hits_left = 0
	_attack_fallback_left = 0.0
	_attack_facing = Vector3.RIGHT
	_smite_pending = false
	_pending_window = 0.0
	_invuln_time_left = spawn_grace_time
	_knockback = Vector3.ZERO
	_squash = 1.0
	_blocker.reset()
	active = true
	_dying = false
	_reaction_playing = false
	_knockback = Vector3.ZERO
	_walk_phase = 0.0
	_lean = 0.0
	_set_facing(1.0)
	sprite.rotation.z = 0.0
	_fell = false
	_ice_surface = false
	_coyote_left = coyote_time
	_jump_buffer_left = 0.0
	# A death or a restart mid-jump must not leave the release cut armed: the
	# next jump would then be slashed to a hop on its very first frame, and it
	# would look like the jump had randomly lost its height.
	_jump_rising = false
	_was_on_floor = true
	_fall_report_y = spawn_position.y
	velocity = Vector3.ZERO
	SpriteTint.set_alpha(sprite, 1.0)
	if not _idle_anim.is_empty():
		_current_anim = _idle_anim
		_apply_clip(_idle_anim)
		char_player.play_looping(_idle_anim)
	elif not _current_anim.is_empty():
		_apply_clip(_current_anim)
	if trail != null:
		trail.emitting = false
	health_changed.emit(current_hp, max_hp)


func _process(_delta: float) -> void:
	if not active:
		return
	# Jump is buffered: the press is remembered and spent by the physics step.
	if KeyBindings.just_pressed("jump", KEY_SPACE, _verb_held):
		_jump_buffer_left = jump_buffer_time
	# The four verbs, each read through its own action. The fallback key comes
	# from VERB_KEYS, so it can never disagree with the InputMap binding.
	if KeyBindings.just_pressed("leap", _verb_key("leap"), _verb_held):
		try_leap()
	# HELD: read every frame, so a bite breaks it early and the cooldown alone
	# decides when it can go up again.
	if KeyBindings.pressed("brace", [_verb_key("brace")]):
		try_brace()
	elif _brace_held:
		_lower_brace()
	if KeyBindings.just_pressed("dash", _verb_key("dash"), _verb_held):
		try_dash()
	if KeyBindings.just_pressed("attack", _verb_key("attack"), _verb_held):
		try_attack()
	if KeyBindings.just_pressed("sheath", _verb_key("sheath"), _verb_held):
		toggle_sword()
	KeyBindings.remember_held(VERB_KEYS, _verb_held)


func _unhandled_input(event: InputEvent) -> void:
	## Mouse bindings only. The KEYBOARD lives in exactly one place - the InputMap
	## actions set up in main.gd and read in _process.
	##
	## This used to also map a physical KEY_SPACE to the dash, on top of
	## `dash` = Shift, so one press jumped *and* dashed: two binding paths for
	## the keyboard, only one of them knowing what space was for.
	##
	## Left swings, right rolls, the wheel draws: the mouse is the FIGHT hand.
	if not active:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if not button.pressed:
			return
		match button.button_index:
			MOUSE_BUTTON_RIGHT:
				try_dash()  # right click: the ROLL (dash_style = Roll)
			MOUSE_BUTTON_LEFT:
				try_attack()  # left click: the swing
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				toggle_sword()  # wheel: sword / fists


func try_dash() -> void:
	if not active or _dying or _is_dashing or _dash_cooldown_left > 0.0 or _dash_charge < 1.0:
		return
	if _leap_left > 0.0 or _brace_left > 0.0 or _reaction_playing:
		return
	# Dash the way he is facing or heading.
	_dash_direction = Vector3(_aim_direction(), 0.0, 0.0)
	_is_dashing = true
	_dash_time_left = dash_duration
	_dash_invuln_left = dash_invuln_time
	_dash_cooldown_left = dash_cooldown
	# Spend the meter. Three rolls from full, and a full meter is about two
	# seconds of movement away.
	_dash_charge = maxf(0.0, _dash_charge - 1.0)
	_dash_recharge_delay = dash_recharge_delay
	play_dash_visual()
	# main.gd connects this to the dash sound. It was declared and connected
	# but never emitted, so the dash was silent.
	dashed.emit()


func _aim_direction() -> float:
	## -1 left, +1 right: where the next dash / leap / smite points. Aim comes
	## from input then facing - there is no ground plane to raycast onto, and
	## mouse aiming was a top-down concept that would aim into the set.
	var input_x: float = Input.get_axis("move_left", "move_right")
	if absf(input_x) > 0.1:
		return signf(input_x)
	# Standing still: face the way he is already looking, so a dash away from
	# a hound is deliberate rather than accidental.
	return _facing


func dash_cooldown_fraction() -> float:
	## 1.0 = a roll is ready, 0.0 = none. Reads the CHARGE meter, not the
	## cooldown timer: the timer only paces one roll, and a bar that filled
	## while the player had no roll left would be telling them the wrong thing.
	return clampf(_dash_charge / maxf(1.0, float(dash_charges)), 0.0, 1.0)


func set_ice_surface(inside: bool) -> void:
	## Frost patches preserve momentum and make direction changes less abrupt.
	_ice_surface = inside


func recover_from_fall(safe_floor_y: float) -> void:
	## Fail-safe recovery for a physics edge case: falls never cost health or end
	## a run. The continuous causeways should make this unnecessary in normal play.
	if not active or _dying:
		return
	global_position.y = safe_floor_y + 0.12
	velocity.y = 0.0
	_fell = false
	_was_on_floor = true
	_jump_rising = false
	_jump_buffer_left = 0.0


func set_test_invincible(enabled: bool) -> void:
	## Isolated QA switch; Main only enables it for an Inspector-selected test stage.
	_test_invincible = enabled


func take_damage(from_position: Vector3) -> void:
	if not active or _test_invincible or _invuln_time_left > 0.0 or _dash_invuln_left > 0.0:
		# The first slice of a roll slips past a bite; the rest does not.
		return
	# Hearts are whole, so the guard cannot halve damage: it EATS one bite. The
	# first bite costs no heart, the guard breaks, and the shove follows.
	if _brace_left > 0.0 and _brace_absorb_left > 0:
		# The guard EATS the bite and then breaks: that is a trade - one heart
		# saved for the rest of the guard - where it used to cost nothing at all
		# and keep standing, which made the guard strictly better than not
		# guarding. Shorter i-frames than the old absorbing brace, because the
		# hound now gets to follow up the moment the shove ends.
		_brace_absorb_left -= 1
		_invuln_time_left = invulnerability_time
		var recoil: Vector3 = global_position - from_position
		recoil.y = 0.0
		if recoil.length() > 0.05:
			_knockback = recoil.normalized() * knockback_strength * 0.5
		damage_direction.emit(signf(from_position.x - global_position.x))
		# Lower FIRST: _lower_brace() releases the reaction lock.
		_lower_brace()
		play_hit(from_position)
		brace_absorbed.emit()
		return
	current_hp -= 1
	_invuln_time_left = invulnerability_time
	var away: Vector3 = global_position - from_position
	away.y = 0.0
	if away.length() > 0.05:
		_knockback = away.normalized() * knockback_strength
	damage_direction.emit(signf(from_position.x - global_position.x))
	play_hit(from_position)
	health_changed.emit(current_hp, max_hp)
	hit.emit()
	if current_hp <= 0:
		active = false
		velocity = Vector3.ZERO
		play_death()
		died.emit()


func _set_max_hp(value: int) -> void:
	var missing_hearts := maxi(0, max_hp - current_hp)
	max_hp = maxi(1, value)
	current_hp = clampi(max_hp - missing_hearts, 0, max_hp)
	health_changed.emit(current_hp, max_hp)


func heal(amount: int = 1) -> void:
	if not active:
		return
	current_hp = mini(current_hp + amount, max_hp)
	health_changed.emit(current_hp, max_hp)


func _physics_process(delta: float) -> void:
	# The menu branch below applies gravity and resets the pose. A paused
	# mid-jump character must not fall: that is the world moving under a card
	# that says it has stopped.
	if not active and is_paused:
		return

	_tick_timers(delta)

	if not active:
		# Inactive means no input - NOT no gravity. Returning before the vertical
		# step left him suspended with velocity.y frozen, so a player who stepped
		# off a ledge in the menu hung mid-air, jump drawing looping for ever.
		velocity.x = 0.0
		velocity.z = 0.0
		_fall(delta)
		move_and_slide()
		_update_inactive_pose()
		return

	_apply_vertical_physics(delta)

	# Nothing is being asked for unless the movement branch below says so, so a
	# leap, dash, roll or death cannot leave last frame's pace for the gait.
	_steer_speed = 0.0
	if _leap_left > 0.0:
		# Leap: the jump. Gravity still owns Y; we only drive X, so the arc is
		# the jump arc and the leap is a forward commitment on top of it.
		_leap_left -= delta
		var progress: float = clampf(1.0 - _leap_left / leap_duration, 0.0, 1.0)
		var speed: float = (leap_distance / leap_duration) * (1.25 - 0.55 * progress)
		velocity.x = _leap_dir.x * speed
		if trail != null:
			trail.emitting = true
		if _leap_left <= 0.0:
			if trail != null:
				trail.emitting = false
			_leap_cooldown_left = leap_cooldown
	elif _is_dashing:
		velocity.x = _dash_direction.x * dash_speed
		_dash_time_left -= delta
		if _dash_time_left <= 0.0:
			_is_dashing = false
		# Lean into the dash: stretch the billboard along motion, and kick
		# out a little dust/light trail.
		_squash = lerpf(_squash, 1.16, delta * 18.0)
		if trail != null:
			trail.emitting = true
	else:
		var input_dir: Vector2 = KeyBindings.horizontal()
		# Bracing plants him: the guard buys time, it must not also be a
		# free sprint with i-frames bolted on.
		var weight: float = sword.speed_scale() if sword != null else 1.0
		var speed: float = (
			move_speed
			* HUD.movement_speed_scale
			* weight
			* (brace_move_scale if _brace_left > 0.0 else 1.0)
		)
		# Ground control is crisp, air control is weaker: you commit to a jump.
		var control: float = 1.0 if is_on_floor() else 0.72
		# Accelerate, never snap: assigning speed outright made the walk sheet
		# dead art, because he was at full tilt on the first frame of every
		# press. The run key is a PACE, not a second speed - it removes the walk
		# discount, so `move_speed` stays the top pace every gap was tuned to.
		# The setting selects which pace is the default: walk-first means
		# Ctrl opts into full speed; run-first means Ctrl opts back to walking.
		if _run_held() != HUD.hold_to_run:
			speed *= walk_speed_scale
		var wanted_speed: float = input_dir.x * speed * control
		_steer_speed = absf(wanted_speed)
		var accel: float = (
			ground_acceleration * HUD.movement_accel_scale
			if is_on_floor()
			else ground_acceleration * HUD.movement_accel_scale * AIR_CONTROL
		)
		if _ice_surface and is_on_floor():
			accel *= 0.58
		# Releasing a direction in the AIR must not brake like a plant on
		# concrete: ground_deceleration is 26, nearly 3x the 8.8 he can
		# accelerate at aloft, so letting go mid-jump stopped him dead and the
		# jump had to be steered against the very physics that was carrying it.
		# He keeps roughly his momentum and lands where the arc put him.
		if absf(input_dir.x) < 0.05:
			if is_on_floor():
				accel = ground_deceleration * (0.42 if _ice_surface else 1.0)
			else:
				accel = AIR_STEER_DRAG
		# The shove REPLACES ground control. Added on top it fed back through
		# move_toward every frame: one bite slid him 11 m, through two rooms.
		var driven: float = move_toward(velocity.x, wanted_speed, accel * delta)
		velocity.x = _knockback.x if absf(_knockback.x) > 0.05 else driven
		# Walk one way, look that way. Gated on real input rather than velocity so
		# a knockback does not spin him around, and gated on `active` because a
		# dead player keeps his pose.
		# Facing follows the input, EXCEPT while a shove still has him: running
		# into a bite is the one moment he should keep looking at the hound.
		if active and not _dying and absf(input_dir.x) > 0.1 and absf(_knockback.x) < 0.5:
			_set_facing(input_dir.x)
		_knockback = _knockback.move_toward(Vector3.ZERO, knockback_decay * delta)
		_squash = lerpf(_squash, 1.0, delta * 10.0)
		if trail != null:
			trail.emitting = false

	move_and_slide()
	_track_footsteps(delta)

	# Say what stopped him, on screen, when he stalls - after move_and_slide(),
	# the only moment there is a collision to name. The reporter finds and
	# rate-limits it; Player owns the signal, so Player is what emits it.
	var said: Dictionary = _blocker.tick(delta, self)
	if not said.is_empty():
		blocked.emit(said["what"] as String, said["at"] as Vector3)

	_track_fall(delta)

	# Keep him on the play plane, and inside the corridor's two ends.
	var pos := global_position
	pos.z = lerpf(pos.z, PLAY_Z, clampf(delta * Z_SNAP_RATE, 0.0, 1.0))
	pos.x = clampf(pos.x, CORRIDOR_MIN_X, CORRIDOR_MAX_X)
	global_position = pos

	# Gait from the speed this frame was STEERED at, not the measured one: the
	# measured version lagged a frame and divided lean and cadence by the full
	# pace, which is what "always running" looks like when the art is innocent.
	var planar_speed: float = _steer_speed
	_update_locomotion_anim(planar_speed)

	if not _current_anim.is_empty():
		# The AnimationPlayer advances the frames; only the presentation (lean,
		# cadence, stride bob) is left for the gait pass.
		_update_gait(planar_speed, delta)
	# The strike lands once, on the frame the blade sweeps through - see
	# attack_hit_frame, which is measured against the loaded strip.
	if _attack_hits_left > 0 and _current_anim == _attack_anim:
		# Read the frame the AnimationPlayer is actually showing; the strike
		# windows are fractions of this clip.
		var progress: float = char_player.current_progress(_attack_anim)
		# Read from the drawn art (the arc is the third of six frames), never a
		# fixed number.
		var window: float = _strike_window
		if progress >= window:
			_attack_hits_left -= 1
			_strike()
	elif _attack_fallback_left > 0.0:
		# No sheet: land the blow on a timer at the same point in the swing.
		_attack_fallback_left -= delta
		if _attack_fallback_left <= 0.0:
			_strike()
	# Weight: the billboard squashes unevenly on landing and stretches into a
	# dash. PLACEHOLDER art only - see PlayerPresentation.apply_squash() for the
	# 19 px bug this block caused when it ran over a real clip.
	_presentation.apply_squash(_squash, _is_dashing)

	# Glow reacts to i-frames whether or not the character is animated.
	if glow != null:
		glow.light_energy = 2.4 if _invuln_time_left > 0.0 else 1.4


func _apply_vertical_physics(delta: float) -> void:
	## Gravity, jump, coyote time and jump buffering.
	##
	## Coyote time and buffering are not polish here: a side-scroller with a
	## 152 px character on a 14 m screen lives and dies by its jumps feeling
	## fair, and without these every ledge is a precision test.
	if is_on_floor():
		_coyote_left = coyote_time
		if not _was_on_floor:
			_landed()
		_was_on_floor = true
	else:
		_coyote_left = maxf(0.0, _coyote_left - delta)
		_was_on_floor = false

	var jumped_now: bool = false
	if _jump_buffer_left > 0.0:
		if _coyote_left > 0.0 and not _dying:
			_do_jump()
			jumped_now = true
		else:
			_jump_buffer_left = maxf(0.0, _jump_buffer_left - delta)

	# Order matters. `is_on_floor()` is a cached result from the LAST
	# move_and_slide, so it still reads true on the frame he jumps - and the
	# floor bias below would overwrite the jump velocity before it ever moved
	# him. That is exactly the bug that made jumping show the jump animation
	# while staying planted: velocity.y went 8.1 -> -0.1 in one frame.
	if is_on_floor() and not jumped_now:
		# A small downward bias keeps is_on_floor() true on flat ground instead
		# of flickering between frames.
		velocity.y = -0.1
		_jump_rising = false
	else:
		_cut_short_jump()
		_fall(delta)


func _cut_short_jump() -> void:
	## A tap is a low hop, a held press is a real jump.
	##
	## Only ever cuts the RISING half: once he is past the apex the arc is the
	## fall's business, and re-applying a cut on the way down would brake him in
	## mid-air for keeping the key down. `_jump_rising` is cleared the moment the
	## cut is spent, so the arc is shaped exactly once per jump.
	if not _jump_rising:
		return
	if velocity.y <= 0.0:
		# Past the apex with the key still down: the arc is complete, and there
		# is nothing left to shorten.
		_jump_rising = false
		return
	if KeyBindings.pressed("jump", [KEY_SPACE]):
		return
	_jump_rising = false
	# Expressed as a HEIGHT, not a velocity, so the number is a distance a person
	# can picture - the same reason leap_distance and vault_range are metres.
	# Inverted: the velocity that still climbs `jump_min_apex` is sqrt(2gh), and
	# minf() means the cut can only ever shorten the rise, never lengthen it.
	if velocity.y > sqrt(2.0 * gravity * jump_min_apex):
		velocity.y = sqrt(2.0 * gravity * jump_min_apex)


func _tick_timers(delta: float) -> void:
	## Every cooldown and window, before anything reads one. Runs while a menu is
	## up so a timer never freezes; the pause card skips it deliberately.
	_dash_cooldown_left = _count_down(_dash_cooldown_left, delta)
	_dash_invuln_left = _count_down(_dash_invuln_left, delta)
	_leap_cooldown_left = _count_down(_leap_cooldown_left, delta)
	_brace_cooldown_left = _count_down(_brace_cooldown_left, delta)
	_attack_cooldown_left = _count_down(_attack_cooldown_left, delta)
	_tick_dash_charge(delta)
	_tick_brace(delta)
	_tick_blink(delta)


func _count_down(left: float, delta: float) -> float:
	return maxf(0.0, left - delta)  # no timer may go negative


func _run_held() -> bool:
	## The run key: a held PACE, not a verb.
	return KeyBindings.pressed("run", [KEY_CTRL])


func _verb_key(action: String) -> Key:
	## An uncast Dictionary read raises INT_AS_ENUM_WITHOUT_CAST on a Key param.
	return VERB_KEYS[action] as Key


func _tick_blink(delta: float) -> void:
	## Blink while invulnerable so the player reads the hit. The blink's shape is
	## SpriteTint's; only its clock is here.
	if _invuln_time_left <= 0.0:
		SpriteTint.set_alpha(sprite, 1.0)
		return
	_invuln_time_left -= delta
	_blink_time += delta
	SpriteTint.set_alpha(sprite, SpriteTint.blink_alpha(_blink_time))


func _fall(delta: float) -> void:
	## The descent, shared by both paths. Heavier on the way down: a floaty fall
	## reads as low gravity, a snappy one as weight.
	var g: float = gravity
	if velocity.y < 0.0:
		g *= fall_gravity_multiplier
	velocity.y = maxf(velocity.y - g * delta, -max_fall_speed)


func _update_inactive_pose() -> void:
	## Before the run starts: idle on the ground, the held jump pose in the air.
	## Never reached while paused - see _physics_process.
	var wanted: String = _idle_anim if is_on_floor() else _jump_anim
	if _dying or char_player == null or wanted.is_empty() or _current_anim == wanted:
		return
	if is_on_floor():
		_play_locomotion(wanted)
	else:
		_play_airborne(wanted)


func _ground_burst(tint: Color, count: int, speed: float) -> void:
	if HUD.reduced_particles:
		return
	## A compact burst anchors the jump arc to the platform without a HUD
	## message or a long-lived effect that distracts from combat.
	var burst := CPUParticles3D.new()
	burst.name = "GroundBurst"
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.amount = count
	burst.lifetime = 0.38
	burst.local_coords = false
	burst.direction = Vector3(0.0, 0.55, 0.0)
	burst.spread = 82.0
	burst.initial_velocity_min = speed * 0.45
	burst.initial_velocity_max = speed
	burst.gravity = Vector3(0.0, -2.2, 0.0)
	burst.scale_amount_min = 0.035
	burst.scale_amount_max = 0.075
	var dot := SphereMesh.new()
	dot.radius = 0.045
	dot.height = 0.09
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = tint
	mat.emission_enabled = true
	mat.emission = tint * 0.5
	dot.material = mat
	burst.mesh = dot
	burst.position = Vector3(0.0, 0.08, 0.0)
	add_child(burst)
	burst.emitting = true
	get_tree().create_timer(0.7).timeout.connect(burst.queue_free)


func _do_jump() -> void:
	_ground_burst(Color(0.34, 0.82, 0.92), 12, 1.5)
	velocity.y = jump_velocity
	_jump_buffer_left = 0.0
	_coyote_left = 0.0
	_jump_rising = true
	jumped.emit()


func _landed() -> void:
	_ground_burst(Color(0.72, 0.66, 0.49), 16, 2.0)
	## A landing has weight: the billboard squashes briefly, and the squash is
	## applied to the DRAWN character (see _apply_squash). The arc is over, so
	## the release cut is disarmed too.
	_jump_rising = false
	_squash = 0.88
	landed.emit()


func _track_footsteps(delta: float) -> void:
	if not active or _dying or not is_on_floor() or absf(velocity.x) < 1.1:
		_step_distance = 0.0 if not is_on_floor() else _step_distance
		return
	_step_distance += absf(velocity.x) * delta
	if _step_distance >= 0.78:
		_step_distance = fposmod(_step_distance, 0.78)
		footstepped.emit(global_position)


func _track_fall(_delta: float) -> void:
	## Falling out of the level is a run-level rule, not a movement detail, so
	## the player only reports it and main.gd decides what it costs.
	if not active or _dying or _fell:
		return
	if global_position.y < FALL_LINE_Y:
		_fell = true
		fell_out_of_level.emit()


func _update_locomotion_anim(planar_speed: float) -> void:
	## Walk / run / idle, or the jump sheet while airborne. The jump sheet is one
	## drawn arc, played once and HELD - see character_player.play_looping().
	if _current_anim.is_empty() or _dying or _reaction_playing:
		return
	if not _dying and not is_on_floor() and not _jump_anim.is_empty():
		if _current_anim != _jump_anim:
			# The leap's own timing already owns the sheet; if we got here it is
			# an ordinary jump, so play it at the authored rate and hold.
			_play_airborne(_jump_anim)
		return
	var wanted: String = _movement_anim(planar_speed)
	if wanted.is_empty():
		if not _idle_anim.is_empty() and _current_anim != _idle_anim:
			_play_locomotion(_idle_anim)
		return
	if _current_anim != wanted:
		_play_locomotion(wanted)


func _play_locomotion(clip: String) -> void:
	## Bookkeeping stays here; the playback moved to PlayerPresentation.
	if clip.is_empty():
		return
	_current_anim = clip
	_apply_clip(clip)
	_presentation.play_locomotion(clip)


func _play_airborne(clip: String) -> void:
	## One-shot, then hold - the jump sheet may not wrap. The reset-timing rule
	## and the reasoning behind it live in PlayerPresentation.play_airborne().
	if clip.is_empty():
		return
	_current_anim = clip
	_apply_clip(clip)
	_presentation.play_airborne(clip)


func _movement_anim(speed: float) -> String:
	## Walk at a stroll, run at full tilt, idle when stopped.
	##
	## Hysteresis: the switch between walk and run happens at a different speed
	## depending on which one is playing, so hovering exactly on the threshold
	## cannot flicker between the two sheets every frame.
	var ratio: float = speed / maxf(0.001, move_speed)
	if ratio <= 0.06:
		return ""
	# The band is measured from the WALK pace, not from full speed.
	#
	# Hardcoding 0.62 here is how this broke the first time: the walk happened
	# to sit at 100% of move_speed, well above the threshold, so the run clip
	# played always and the walk sheet could never be reached. Walking is now
	# the default, so a fixed number would have to be rewritten every time the
	# pace moves. Anything below the walk pace is a walk; the run takes over a
	# little above it.
	var threshold: float = walk_speed_scale + RUN_BAND_UP * (1.0 - walk_speed_scale)
	if _current_anim == _run_anim:
		threshold = walk_speed_scale + RUN_BAND_DOWN * (1.0 - walk_speed_scale)
	if ratio >= threshold and not _run_anim.is_empty():
		return _run_anim
	if not _walk_anim.is_empty():
		return _walk_anim
	return _run_anim


func _strike() -> void:
	## The impact window also draws a short sword arc, whether or not it lands.
	var armed := SwordState.armed_now(sword)
	if _smite_pending and armed:
		_spawn_sword_trail()
	_apply_attack_hit()
	if _smite_pending and armed:
		_smite_pending = false
		_play_smite_arc()


func _spawn_sword_trail() -> void:
	if HUD.reduced_particles or HUD.reduced_motion:
		return
	## A segmented luminous ribbon follows the blade path for a fraction of a
	## second. It is separate from hit sparks, so misses still read as swings.
	var direction := signf(_attack_facing.x)
	if is_zero_approx(direction):
		direction = 1.0
	var slash := Node3D.new()
	slash.name = "SwordTrail"
	slash.top_level = true
	add_child(slash)
	slash.global_position = global_position + Vector3(0.0, 0.0, 0.16)
	var points: Array[Vector2] = []
	for i in 9:
		var t := float(i) / 8.0
		points.append(Vector2(direction * (0.22 + 1.08 * t), 0.72 + sin(t * PI) * 0.72))
	for i in range(points.size() - 1):
		var start := points[i]
		var finish := points[i + 1]
		var segment := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		var length := start.distance_to(finish) * 1.3
		var segment_t := float(i) / float(maxi(1, points.size() - 2))
		var ribbon_width := lerpf(0.09, 0.025, segment_t)
		mesh.size = Vector3(length, ribbon_width, 0.025)
		segment.mesh = mesh
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.92, 0.78, 0.48, 1.0)
		material.emission_enabled = true
		material.emission = Color(0.9, 0.43, 0.12)
		material.emission_energy_multiplier = 1.35
		segment.material_override = material
		segment.position = Vector3((start.x + finish.x) * 0.5, (start.y + finish.y) * 0.5, 0.0)
		segment.rotation.z = atan2(finish.y - start.y, finish.x - start.x)
		var slash_glow := MeshInstance3D.new()
		var glow_mesh := BoxMesh.new()
		glow_mesh.size = Vector3(length * 1.12, ribbon_width * 2.2, 0.03)
		slash_glow.mesh = glow_mesh
		var glow_material := StandardMaterial3D.new()
		glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow_material.albedo_color = Color(0.92, 0.39, 0.12, 0.28)
		glow_material.emission_enabled = true
		glow_material.emission = Color(0.82, 0.2, 0.035)
		slash_glow.material_override = glow_material
		slash_glow.position = segment.position + Vector3(0.0, 0.0, -0.018)
		slash_glow.rotation.z = segment.rotation.z
		slash.add_child(slash_glow)
		slash.add_child(segment)
		var fade := create_tween()
		fade.tween_interval(0.025 * float(i))
		fade.tween_property(segment, "transparency", 0.92, 0.18)
		var glow_fade := create_tween()
		glow_fade.tween_interval(0.025 * float(i))
		glow_fade.tween_property(slash_glow, "transparency", 0.97, 0.2)
	get_tree().create_timer(0.5).timeout.connect(slash.queue_free)


func _equipped_weapon_gear() -> GearDefinition:
	var gear_id := str(CampaignState.equipped_gear.get("weapon", ""))
	return FROST_FANG_GEAR if gear_id == String(FROST_FANG_GEAR.id) else null


func _apply_attack_hit() -> void:
	## One strike: everything close and roughly ahead gets knocked back. The
	## billboard faces the camera, so "ahead" is along X, frozen at the swing.
	var facing: Vector3 = _attack_facing
	var struck := 0
	# The one thing the sword buys: sheathed, a swing is an empty hand. It still
	# connects - the shove reads and the hound flinches - but nothing dies, so a
	# "safe" run with the blade away can never clear a wave.
	var armed: bool = SwordState.armed_now(sword)
	var push_scale: float = SwordState.knock_scale(sword)
	for node in get_tree().get_nodes_in_group("enemies"):
		var hound := node as Enemy
		if hound == null or not hound.active:
			continue
		var to_hound: Vector3 = hound.global_position - global_position
		to_hound.y = 0.0
		var distance: float = to_hound.length()
		if distance > attack_reach:
			continue
		if distance > 0.01 and to_hound.normalized().dot(facing) < -0.35:
			continue  # behind the swing
		# A killed hound is gone, not knocked: main.gd pays a soul for it, and a
		# corpse that still collided would let him hide behind what he killed.
		if armed:
			if hound.hurt(
				attack_damage, global_position.x, attack_knockback, attack_stun_time
			):
				struck += 1
				continue
			var weapon_gear := _equipped_weapon_gear()
			if weapon_gear != null and weapon_gear.slow_duration > 0.0:
				hound.apply_slow(weapon_gear.slow_duration, weapon_gear.slow_factor)
		var push: Vector3 = facing if distance <= 0.01 else to_hound.normalized()
		hound.knock(push * attack_knockback * push_scale, attack_stun_time)
		struck += 1
	if struck > 0:
		smote.emit()


func _update_gait(planar_speed: float, delta: float) -> void:
	## Lean always; the stride bob only where the art has no walk cycle.
	##
	## With the run batch imported, footfalls are drawn into the art and a bob
	## on top of them would double up, so only walk and run skip it. Everything
	## else (idle, hit, jump, dash) falls through to the bob - and THAT path used
	## to write the sprite's height from a hardcoded `character_height * 0.5`
	## when the clip was missing, and from the clip's own ground row otherwise.
	## Two writers, one of them stale, both running every frame. The height now
	## comes from _apply_clip() and this function only ever ADDS a bob.
	if not _run_anim.is_empty() and (_current_anim == _run_anim or _current_anim == _walk_anim):
		var lean_only: float = 0.0
		if planar_speed > 0.4:
			lean_only = clampf(velocity.x / maxf(0.4, planar_speed), -1.0, 1.0) * -0.16
		_lean = lerpf(_lean, lean_only, clampf(delta * 9.0, 0.0, 1.0))
		sprite.rotation.z = _lean
		# Cadence tracks ground speed so the feet do not skate. The clip's own
		# authored rate is the reference (walk and run differ), and the
		# AnimationPlayer's speed_scale does the rest - it is smoothed so a
		# change of pace eases the cycle instead of snapping it.
		if char_player.animation_fps(_current_anim) > 0.0:
			# Full clip rate at whatever pace is being played: the walk sheet
			# authored at 12 fps IS the walk at walking speed. Multiplying it by
			# 0.45 of the authored pace is what made it a slowed-down run.
			var wanted: float = 1.0
			_gait_speed = lerpf(_gait_speed, wanted, clampf(delta * 6.0, 0.0, 1.0))
			char_player.speed_scale = _gait_speed
		return
	var gait_weight: float = clampf(planar_speed / move_speed, 0.0, 1.0)
	if gait_weight <= 0.05:
		_walk_phase = 0.0
	else:
		_walk_phase += delta * (9.0 + 5.0 * gait_weight)
	var stride: float = absf(sin(_walk_phase)) * 0.06 * gait_weight
	# _apply_clip() has just placed the sprite from THIS clip's ground row, so
	# this is the correct base - read it here, every time, and add the bob on
	# top. It used to be captured once into `_sprite_base_y` and restored from
	# there forever, which is the same trap as the placeholder branch: after any
	# clip swap the stored base no longer matched the sprite in front of it, and
	# the character was put back 19 px low on every idle frame.
	sprite.position.y += stride

	# Lean: tilt the billboard a few degrees toward travel. The sprite is
	# billboarded, so rotate around its facing axis (the mesh lies in XY).
	var wanted_lean: float = 0.0
	if planar_speed > 0.4:
		wanted_lean = clampf(velocity.x / move_speed, -1.0, 1.0) * -0.16
	_lean = lerpf(_lean, wanted_lean, clampf(delta * 9.0, 0.0, 1.0))
	sprite.rotation.z = _lean
