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
signal smote
signal brace_absorbed
signal dashed
signal hit
signal died
signal jumped
signal landed
signal fell_out_of_level


# Arena bounds in metres (must match the walls in scenes/main.tscn).
## The corridor: X is the level, and Z is pinned to the play plane because
## this is a side-scroller seen in profile. Y is free (gravity).
const CORRIDOR_MIN_X := -1.5
const CORRIDOR_MAX_X := 57.5
## Matches Level.PLAY_Z: the front edge of the slab, so the receding floor
## never draws over the character.
const PLAY_Z := 0.45
## Depth drift is not gameplay in a side view, but a tiny amount of give stops
## the body feeling welded to a rail if a collider nudges it.
const Z_SNAP_RATE := 14.0
## Below this Y he has fallen out of the level.
const FALL_LINE_Y := -4.0

# Centre height of the billboard (Sprite3D is centred, so half its world
# height: 184 px * 0.0086 m/px / 2).
const SPRITE_BASE_Y := 0.79

# Hand-drawn character animation (optional). When empty the placeholder
# player.png billboard is used, so the game always runs. When you have frames,
# run tools/import_character_frames.py and paste the printed json path into the
# matching field below (or select it in the Inspector).
const _FALLBACK_KEYS: Dictionary = {
	"leap": KEY_E, "brace": KEY_Q, "dash": KEY_SPACE, "attack": KEY_F,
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
@export_enum("Slide", "Roll") var dash_style: int = 0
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
@export var move_speed: float = 4.4
@export var dash_speed: float = 13.5
@export var dash_duration: float = 0.18
@export var dash_cooldown: float = 1.1
@export var invulnerability_time: float = 0.9
## Grace period at the start of a run, before the hounds can land a hit.
@export var spawn_grace_time: float = 1.4
@export var knockback_strength: float = 6.0

# --- Leap (jump sheet): clear a hound instead of dashing through it ----------
## How far a leap carries, and how long it lasts.
@export var leap_distance: float = 2.6
@export var leap_duration: float = 0.55
@export var leap_cooldown: float = 2.4
## A hound closer than this when the leap lifts off gets vaulted and staggered.
@export var vault_range: float = 1.7

# --- Brace (roll sheet): a defensive stance --------------------------------
@export var brace_duration: float = 0.6
@export var brace_cooldown: float = 2.2
## While braced, i-frames after a hit are this much longer, so a brace turns a
## hound's second bite into a miss. (Hearts are whole, so damage cannot be a
## half heart.)
@export var brace_invuln_multiplier: float = 1.4
@export var brace_move_scale: float = 0.45
@export var brace_absorb_hits: int = 1

# --- Attack (attack sheet): smite the hounds back --------------------------
@export var attack_reach: float = 2.6
@export var attack_cooldown: float = 0.75
@export var attack_knockback: float = 9.5
@export var attack_stun_time: float = 0.9

var current_hp: int = 3
var active: bool = false

var _is_dashing: bool = false
var _dash_time_left: float = 0.0
var _dash_cooldown_left: float = 0.0
var _invuln_time_left: float = 0.0
var _dash_direction: Vector3 = Vector3.FORWARD
var _knockback: Vector3 = Vector3.ZERO
var _blink_time: float = 0.0
var _squash: float = 1.0
var _leap_left: float = 0.0
var _leap_cooldown_left: float = 0.0
var _leap_dir: Vector3 = Vector3.FORWARD
var _brace_left: float = 0.0
var _brace_absorb_left: int = 0
var _brace_cooldown_left: float = 0.0
var _attack_cooldown_left: float = 0.0
var _attack_hits_left: int = 0
var _attack_facing: Vector3 = Vector3.RIGHT
var _verb_held: Dictionary = {}
var _coyote_left: float = 0.0
var _jump_buffer_left: float = 0.0
var _was_on_floor: bool = true
var _falling_since_y: float = 0.0
var _fell: bool = false
var _fall_report_y: float = 0.0
var _squash_from_landing: bool = true
var _move_was_playing: bool = false

var _attack_anim: CharacterAnim = null
var _run_anim: CharacterAnim = null
var _walk_anim: CharacterAnim = null
var _idle_anim: CharacterAnim = null
var _death_anim: CharacterAnim = null
var _hit_anim: CharacterAnim = null
var _jump_anim: CharacterAnim = null
var _roll_anim: CharacterAnim = null
var _slide_anim: CharacterAnim = null
var _current_anim: CharacterAnim = null
var _moving: bool = false
var _dying: bool = false
## The current reaction animation (hit / attack) is what the player should be
## looking at, so walk/idle must not stomp it until it finishes. This is driven
## by the animation's own `finished` signal rather than a hard-coded timer.
var _reaction_playing: bool = false
## No walk cycle exists yet, so movement is sold with a procedural gait:
## a stride bob plus a lean into the direction of travel.
var _walk_phase: float = 0.0
var _lean: float = 0.0
## Standing ink height in SOURCE pixels, shared by every animation batch (they
## are imported with --scale-from so they all share one scale). Keeping this
## fixed is what stops the character changing size between animations.
var _reference_ink_px: float = 0.0

@onready var sprite: Sprite3D = $Sprite
@onready var glow: OmniLight3D = $Glow
@onready var trail: CPUParticles3D = $DashTrail


func _ready() -> void:
	current_hp = max_hp
	health_changed.emit(current_hp, max_hp)
	_setup_character()


func _setup_character() -> void:
	## Prefer real character art when it exists; otherwise keep the placeholder
	## billboard so the game is always playable.
	_attack_anim = CharacterAnim.load_into(sprite, attack_anim_path)
	_run_anim = CharacterAnim.load_into(sprite, run_anim_path)
	_walk_anim = CharacterAnim.load_into(sprite, walk_anim_path)
	_idle_anim = CharacterAnim.load_into(sprite, idle_anim_path)
	_death_anim = CharacterAnim.load_into(sprite, death_anim_path)
	_hit_anim = CharacterAnim.load_into(sprite, hit_anim_path)
	_jump_anim = CharacterAnim.load_into(sprite, jump_anim_path)
	_roll_anim = CharacterAnim.load_into(sprite, roll_anim_path)
	_slide_anim = CharacterAnim.load_into(sprite, slide_anim_path)
	# Only one of them may own the sprite's texture; the first that loaded wins.
	_current_anim = null
	for anim in [_idle_anim, _walk_anim, _run_anim, _attack_anim, _hit_anim,
			_jump_anim, _slide_anim, _roll_anim, _death_anim]:
		if anim != null:
			_current_anim = anim
			break
	if _current_anim == null:
		return
	_reference_ink_px = _standing_ink_px()
	_apply_anim(_current_anim)
	if _idle_anim != null:
		_current_anim = _idle_anim
		_current_anim.play("idle", true)
	elif _run_anim != null:
		_current_anim = _run_anim
		_current_anim.play("walk", true)


func _standing_ink_px() -> float:
	## Ink height (in cell pixels) of the character standing upright, shared as
	## the size reference by every animation.
	##
	## Only TIGHT (ink-anchored) batches count. A staged or canvas batch spans
	## whatever the motion needs - a death fall is taller than the character, a
	## jump is taller still - so using them as the reference would shrink him.
	var tallest: float = 0.0
	for anim in [_idle_anim, _run_anim, _walk_anim, _attack_anim, _hit_anim]:
		if anim == null or anim.anchor != "ink":
			continue
		tallest = maxf(tallest, float(anim.ink_height_px) * anim.scale)
	if tallest <= 0.0 and _death_anim != null:
		tallest = float(_death_anim.ink_height_px) * _death_anim.scale
	return maxf(1.0, tallest)


func _apply_anim(anim: CharacterAnim) -> void:
	## Point the Sprite3D at this animation's strip, keeping the world size.
	if anim == null:
		return
	sprite.texture = anim.sprite_texture()
	sprite.hframes = anim.frame_count
	sprite.vframes = 1
	sprite.region_enabled = true
	sprite.region_rect = Rect2(0, 0, float(anim.cell_width), float(anim.cell_height))
	sprite.pixel_size = anim.metres_per_pixel(character_height, _reference_ink_px)
	# Cells differ per animation (and a canvas-anchored jump cell is much
	# taller), so place the origin from the animation's own ground row instead
	# of a fixed height. Without this the character sinks into the shelf.
	sprite.position.y = anim.sprite_offset_y(sprite.pixel_size)


func try_leap() -> void:
	## Vault a hound. Unlike the dash (i-frames, 0.18 s), the leap covers ground
	## for longer and staggers whatever it clears — so it answers a hound that is
	## already on top of you, where a dash would only barely escape.
	if not active or _dying or _leap_left > 0.0 or _leap_cooldown_left > 0.0:
		return
	if _is_dashing or _reaction_playing:
		return
	var facing: float = _aim_direction()
	_leap_dir = Vector3(facing, 0.0, 0.0)
	_leap_left = leap_duration
	_invuln_time_left = maxf(_invuln_time_left, leap_duration)
	sprite.flip_h = _leap_dir.x < 0.0
	_play_reaction(_jump_anim)
	_retime(_jump_anim, leap_duration)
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
	## Drop into the roll and brace: incoming damage is halved for a moment.
	## The slowest, most forgiving option — it buys time instead of distance.
	if not active or _dying or _brace_left > 0.0 or _brace_cooldown_left > 0.0:
		return
	if _reaction_playing or _is_dashing or _leap_left > 0.0:
		return
	_brace_left = brace_duration
	_brace_absorb_left = brace_absorb_hits
	_play_reaction(_roll_anim)
	# The roll is a 0.29 s drawing but the guard has to read for the whole
	# 0.6 s window, otherwise he untucks and stands idle while still safe.
	_retime(_roll_anim, brace_duration)


func try_attack() -> void:
	## Swing. The Sinnerman cannot fight his way out — but he can smite a hound
	## back to buy a second, which is the only offensive tool in the game.
	if not active or _dying or _attack_cooldown_left > 0.0 or _reaction_playing:
		return
	if _is_dashing or _leap_left > 0.0:
		return
	_attack_cooldown_left = attack_cooldown
	_attack_hits_left = 2  # two hit windows across the 13-frame swing
	# Swing toward the cursor, and freeze that direction for the whole swing:
	# the hit windows must not wander if the mouse drifts mid-animation.
	_attack_facing = Vector3(_aim_direction(), 0.0, 0.0)
	sprite.flip_h = _attack_facing.x < 0.0
	_play_reaction(_attack_anim)


func _retime(anim: CharacterAnim, duration: float) -> void:
	## Pin a one-shot sheet to a gameplay duration so the pose covers the whole
	## window instead of finishing early.
	if anim == null or anim.frame_count <= 0:
		return
	anim.fps = float(anim.frame_count) / maxf(0.05, duration)


func brace_fraction() -> float:
	if _brace_left > 0.0:
		return 0.0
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


func _play_reaction(anim: CharacterAnim) -> void:
	## Play a one-shot reaction (hit / attack) that walk and idle must not
	## interrupt. `finished` clears the lock, so the lock never outlives the
	## animation even if its length changes.
	if anim == null or sprite == null:
		return
	_apply_anim(anim)
	_current_anim = anim
	_reaction_playing = true
	anim.finished.connect(_on_reaction_finished, CONNECT_ONE_SHOT)
	anim.play(anim.anim_name, false)


func _on_reaction_finished() -> void:
	_reaction_playing = false


func play_hit(from_position: Vector3) -> void:
	## Flinch away from whatever just hit us. The art is drawn facing left (like
	## the hounds), so mirror it while the knockback pushes us to the right.
	if _hit_anim == null:
		return
	var push: Vector3 = global_position - from_position
	push.y = 0.0
	sprite.flip_h = push.x > 0.0
	_play_reaction(_hit_anim)


func play_dash_visual() -> void:
	## The dash pose, chosen by `dash_style` (Slide / Roll).
	##
	## Either sheet is retimed to the dash window: the animation ends exactly
	## when the dash and its i-frames do, so it can never outlive its gameplay or
	## leak into the next state. Slide needs almost no retiming (authored 0.179 s
	## vs 0.18 s); roll compresses from 0.29 s.
	if _dying:
		return
	# Fall back to whichever sheet actually exists.
	var anim: CharacterAnim = _slide_anim if dash_style == 0 else _roll_anim
	if anim == null:
		anim = _roll_anim if dash_style == 0 else _slide_anim
	if anim == null:
		return
	anim.fps = float(anim.frame_count) / maxf(0.05, dash_duration)
	# Mirror when travelling left so the pose always faces the way we move.
	sprite.flip_h = _dash_direction.x < 0.0
	_play_reaction(anim)


func play_death() -> void:
	## Collapse. Locks the player out of walk/idle switching until reset.
	if _death_anim == null:
		return
	_dying = true
	_reaction_playing = false
	_current_anim = _death_anim
	_apply_anim(_death_anim)
	_death_anim.play("death", false)


func reset_player(spawn_position: Vector3) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	current_hp = max_hp
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_cooldown_left = 0.0
	_leap_left = 0.0
	_leap_cooldown_left = 0.0
	_brace_left = 0.0
	_brace_absorb_left = 0
	_brace_cooldown_left = 0.0
	_attack_cooldown_left = 0.0
	_attack_hits_left = 0
	_attack_facing = Vector3.RIGHT
	_invuln_time_left = spawn_grace_time
	_knockback = Vector3.ZERO
	_squash = 1.0
	active = true
	_dying = false
	_reaction_playing = false
	_knockback = Vector3.ZERO
	_walk_phase = 0.0
	_lean = 0.0
	sprite.flip_h = false
	sprite.rotation.z = 0.0
	_fell = false
	_coyote_left = coyote_time
	_jump_buffer_left = 0.0
	_was_on_floor = true
	_fall_report_y = spawn_position.y
	velocity = Vector3.ZERO
	_set_sprite_alpha(1.0)
	if _idle_anim != null:
		_current_anim = _idle_anim
		_apply_anim(_idle_anim)
		_idle_anim.play("idle", true)
	elif _current_anim != null:
		_apply_anim(_current_anim)
	if trail != null:
		trail.emitting = false
	health_changed.emit(current_hp, max_hp)


func _process(_delta: float) -> void:
	if not active:
		return
	# The four verbs. Actions are registered by main.gd, so they exist even
	# without touching Project Settings.
	if _just_pressed("jump", KEY_SPACE):
		_jump_buffer_left = jump_buffer_time
	if _just_pressed("leap", KEY_E):
		try_leap()
	if _just_pressed("brace", KEY_Q):
		try_brace()
	if _just_pressed("dash", KEY_SPACE):
		try_dash()
	if _just_pressed("attack", KEY_F):
		try_attack()
	# Remember the fallback keys so a held key only fires once.
	for action: String in _FALLBACK_KEYS.keys():
		if InputMap.has_action(action):
			_verb_held.erase(action)
		else:
			_verb_held[action] = Input.is_physical_key_pressed(_FALLBACK_KEYS[action])


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
			try_leap()      # right click: vault a hound
	# Dash: left mouse click (UI buttons consume their clicks first,
	# because this is _unhandled_input) or Space / Shift.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			try_dash()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.physical_keycode == KEY_SPACE or key.physical_keycode == KEY_SHIFT:
				try_dash()


func try_dash() -> void:
	if not active or _dying or _is_dashing or _dash_cooldown_left > 0.0:
		return
	if _leap_left > 0.0 or _brace_left > 0.0 or _reaction_playing:
		return
	# Dash the way he is facing or heading.
	_dash_direction = Vector3(_aim_direction(), 0.0, 0.0)
	_is_dashing = true
	_dash_time_left = dash_duration
	_dash_cooldown_left = dash_cooldown
	play_dash_visual()


func _aim_direction() -> float:
	## Which way the next dash / leap / smite points: -1 left, +1 right.
	##
	## In a side-scroller there is no ground plane to raycast onto, so aim comes
	## from input and facing, in that order. Mouse aiming is gone on purpose —
	## it was a top-down concept, and in profile it would mean aiming sideways
	## into the set.
	var input_x: float = Input.get_axis("move_left", "move_right")
	if absf(input_x) > 0.1:
		return signf(input_x)
	# Standing still: face the way he is already looking, so a dash away from
	# a hound is deliberate rather than accidental.
	return -1.0 if sprite != null and sprite.flip_h else 1.0


func dash_cooldown_fraction() -> float:
	## 1.0 = dash ready, 0.0 = just used.
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_dash_cooldown_left / dash_cooldown), 0.0, 1.0)


func fall_damage(amount: int = 1) -> void:
	## A fall bypasses i-frames and the brace: the hounds get no credit for it,
	## so it has to be applied directly rather than through take_damage().
	if not active or _dying:
		return
	current_hp = maxi(0, current_hp - amount)
	health_changed.emit(current_hp, max_hp)
	hit.emit()
	if current_hp <= 0:
		active = false
		velocity = Vector3.ZERO
		play_death()
		died.emit()


func take_damage(from_position: Vector3) -> void:
	if not active or _invuln_time_left > 0.0 or _is_dashing:
		# Dashing gives brief i-frames: you slip past the hounds.
		return
	# Hearts are whole, so a brace cannot halve damage. What it does instead:
	# the first bite lands but is sopped up (a free hit, spent), and the
	# resulting i-frames run longer so the follow-up misses too. That is one
	# save per brace — enough to matter, not enough to camp.
	if _brace_left > 0.0 and _brace_absorb_left > 0:
		_brace_absorb_left -= 1
		_invuln_time_left = invulnerability_time * brace_invuln_multiplier
		var recoil: Vector3 = global_position - from_position
		recoil.y = 0.0
		if recoil.length() > 0.05:
			_knockback = recoil.normalized() * knockback_strength * 0.5
		play_hit(from_position)
		brace_absorbed.emit()
		return
	current_hp -= 1
	_invuln_time_left = invulnerability_time
	var away: Vector3 = global_position - from_position
	away.y = 0.0
	if away.length() > 0.05:
		_knockback = away.normalized() * knockback_strength
	play_hit(from_position)
	health_changed.emit(current_hp, max_hp)
	hit.emit()
	if current_hp <= 0:
		active = false
		velocity = Vector3.ZERO
		play_death()
		died.emit()


func heal(amount: int = 1) -> void:
	if not active:
		return
	current_hp = mini(current_hp + amount, max_hp)
	health_changed.emit(current_hp, max_hp)


func _physics_process(delta: float) -> void:
	if _dash_cooldown_left > 0.0:
		_dash_cooldown_left -= delta
	if _leap_cooldown_left > 0.0:
		_leap_cooldown_left -= delta
	if _brace_cooldown_left > 0.0:
		_brace_cooldown_left -= delta
	if _attack_cooldown_left > 0.0:
		_attack_cooldown_left -= delta
	if _brace_left > 0.0:
		_brace_left -= delta
		if _brace_left <= 0.0:
			_brace_cooldown_left = brace_cooldown
	if _invuln_time_left > 0.0:
		_invuln_time_left -= delta
		_blink_time += delta
		# Blink while invulnerable so the player reads the hit.
		if fmod(_blink_time, 0.16) < 0.08:
			_set_sprite_alpha(0.4)
		else:
			_set_sprite_alpha(1.0)
	else:
		_set_sprite_alpha(1.0)

	if not active:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	_apply_vertical_physics(delta)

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
		var input_dir: Vector2 = _get_input_direction()
		# Bracing plants him: the guard buys time, it must not also be a
		# free sprint with i-frames bolted on.
		var speed: float = move_speed * (brace_move_scale if _brace_left > 0.0 else 1.0)
		# Ground control is crisp, air control is weaker: you commit to a jump.
		var control: float = 1.0 if is_on_floor() else 0.72
		velocity.x = input_dir.x * speed * control + _knockback.x
		_knockback = _knockback.move_toward(Vector3.ZERO, 42.0 * delta)
		_squash = lerpf(_squash, 1.0, delta * 10.0)
		if trail != null:
			trail.emitting = false

	move_and_slide()

	_track_fall(delta)

	# Keep him on the play plane, and inside the corridor's two ends.
	var pos := global_position
	pos.z = lerpf(pos.z, PLAY_Z, clampf(delta * Z_SNAP_RATE, 0.0, 1.0))
	pos.x = clampf(pos.x, CORRIDOR_MIN_X, CORRIDOR_MAX_X)
	global_position = pos

	# Animated character: walk / run / idle from ground speed, or the jump
	# sheet while airborne.
	var planar_speed: float = absf(velocity.x)
	_moving = planar_speed > 0.4
	_update_locomotion_anim(planar_speed)

	if _current_anim != null:
		_current_anim.tick(delta)
		_update_gait(planar_speed, delta)
	# Two strike windows land mid-swing (frames ~5 and ~9 of 13).
	if _attack_hits_left > 0 and _current_anim == _attack_anim:
		var denom: float = maxf(1.0, float(_attack_anim.frame_count - 1))
		var progress: float = float(_attack_anim.frame_index()) / denom
		var expected: int = 2 - _attack_hits_left
		var window: float = 0.34 + 0.3 * expected
		if progress >= window:
			_attack_hits_left -= 1
			_apply_attack_hit()
	elif sprite != null:
		# Placeholder art only: squash/stretch + a slight hop while dashing.
		var s: float = lerpf(1.0, _squash, 0.8)
		sprite.scale = Vector3(s, 2.0 - s, 1.0)
		var bob: float = sin(Time.get_ticks_msec() * 0.012) * 0.02
		sprite.position.y = SPRITE_BASE_Y + bob + (0.05 if _is_dashing else 0.0)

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

	if _jump_buffer_left > 0.0:
		if _coyote_left > 0.0 and not _dying:
			_do_jump()
		else:
			_jump_buffer_left = maxf(0.0, _jump_buffer_left - delta)

	if is_on_floor():
		# A small downward bias keeps is_on_floor() true on flat ground instead
		# of flickering between frames.
		velocity.y = -0.1
	else:
		var g: float = gravity
		if velocity.y < 0.0:
			g *= fall_gravity_multiplier
		velocity.y = maxf(velocity.y - g * delta, -max_fall_speed)


func _do_jump() -> void:
	velocity.y = jump_velocity
	_jump_buffer_left = 0.0
	_coyote_left = 0.0
	jumped.emit()


func _landed() -> void:
	## A landing has weight: the billboard squashes briefly.
	_squash = 0.88
	landed.emit()


func _track_fall(_delta: float) -> void:
	## Falling out of the level is a run-level rule, not a movement detail, so
	## the player only reports it and main.gd decides what it costs.
	if not active or _dying or _fell:
		return
	if global_position.y < FALL_LINE_Y:
		_fell = true
		fell_out_of_level.emit()


func _update_locomotion_anim(planar_speed: float) -> void:
	## Walk / run / idle, or the jump sheet while airborne.
	##
	## Airborne takes priority: in a side view the legs must not keep jogging
	## through a jump, and the jump sheet is the only cue for how high he is.
	if _current_anim == null or _dying or _reaction_playing:
		return
	if not _dying and not is_on_floor() and _jump_anim != null:
		if _current_anim != _jump_anim:
			_play_locomotion(_jump_anim, "jump")
			# The leap's own timing already owns the sheet; if we got here that
			# is because he jumped normally, so give it the authored speed.
		return
	var wanted: CharacterAnim = _movement_anim(planar_speed)
	if wanted == null:
		if _idle_anim != null and _current_anim != _idle_anim:
			_play_locomotion(_idle_anim, "idle")
		return
	if _current_anim != wanted:
		_play_locomotion(wanted, "walk" if wanted == _walk_anim else "run")


func _play_locomotion(anim: CharacterAnim, anim_name: String) -> void:
	if anim == null:
		return
	_current_anim = anim
	_apply_anim(anim)
	anim.play(anim_name, true)


func _movement_anim(speed: float) -> CharacterAnim:
	## Walk at a stroll, run at full tilt, idle when stopped.
	##
	## Hysteresis: the switch between walk and run happens at a different speed
	## depending on which one is playing, so hovering exactly on the threshold
	## cannot flicker between the two sheets every frame.
	var ratio: float = speed / maxf(0.001, move_speed)
	if ratio <= 0.06:
		return null
	var threshold: float = 0.62
	if _current_anim == _run_anim:
		threshold = 0.52
	if ratio >= threshold and _run_anim != null:
		return _run_anim
	if _walk_anim != null:
		return _walk_anim
	return _run_anim


func _apply_attack_hit() -> void:
	## One strike: everything close and roughly ahead gets knocked back.
	# The billboard faces the camera, so "ahead" is along X in screen terms,
	# frozen at the moment of the swing.
	var facing: Vector3 = _attack_facing
	var struck := 0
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
		var push: Vector3 = facing if distance <= 0.01 else to_hound.normalized()
		hound.knock(push * attack_knockback, attack_stun_time)
		struck += 1
	if struck > 0:
		smote.emit()


func _update_gait(planar_speed: float, delta: float) -> void:
	## Only used when there is NO run cycle on disk.
	##
	## With the run batch imported, footfalls are drawn into the art and a bob
	## on top of them would double up. So the gait is reduced to the lean (which
	## no drawing supplies) and any stride bob is dropped.
	if _run_anim != null:
		var lean_only: float = 0.0
		if planar_speed > 0.4:
			lean_only = clampf(velocity.x / move_speed, -1.0, 1.0) * -0.16
		_lean = lerpf(_lean, lean_only, clampf(delta * 9.0, 0.0, 1.0))
		sprite.rotation.z = _lean
		# Match the stride to the ground speed so the feet do not skate: at full
		# speed the cycle runs at its authored rate, slower when easing off.
		if _current_anim != null and _current_anim.fps > 0.0:
			# Cadence tracks ground speed so the feet do not skate; each sheet
			# scales from its own authored rate (walk 12 fps, run 16 fps).
			var authored: float = 12.0 if _current_anim == _walk_anim else 16.0
			var wanted: float = clampf(planar_speed / move_speed, 0.35, 1.25) * authored
			_current_anim.fps = lerpf(_current_anim.fps, wanted, clampf(delta * 6.0, 0.0, 1.0))
		return
	var gait_weight: float = clampf(planar_speed / move_speed, 0.0, 1.0)
	if gait_weight <= 0.05:
		_walk_phase = 0.0
	else:
		_walk_phase += delta * (9.0 + 5.0 * gait_weight)
	var stride: float = absf(sin(_walk_phase)) * 0.06 * gait_weight
	var base_y: float = _current_anim.sprite_offset_y(sprite.pixel_size) \
		if _current_anim != null else character_height * 0.5
	sprite.position.y = base_y + stride

	# Lean: tilt the billboard a few degrees toward travel. The sprite is
	# billboarded, so rotate around its facing axis (the mesh lies in XY).
	var wanted_lean: float = 0.0
	if planar_speed > 0.4:
		wanted_lean = clampf(velocity.x / move_speed, -1.0, 1.0) * -0.16
	_lean = lerpf(_lean, wanted_lean, clampf(delta * 9.0, 0.0, 1.0))
	sprite.rotation.z = _lean


func _just_pressed(action: String, fallback_key: Key = KEY_NONE) -> bool:
	## Actions are registered at runtime by main.gd. If this scene is run on its
	## own (F6) the Input Map is empty, so fall back to the physical key — the
	## same belt-and-braces approach the movement keys already use.
	if InputMap.has_action(action):
		return Input.is_action_just_pressed(action)
	if fallback_key == KEY_NONE:
		return false
	var held: bool = _verb_held.get(action, false)
	return Input.is_physical_key_pressed(fallback_key) and not held


func _set_sprite_alpha(a: float) -> void:
	if sprite == null:
		return
	var c: Color = sprite.modulate
	c.a = a
	sprite.modulate = c


func _get_input_direction() -> Vector2:
	var dir := Vector2.ZERO
	# InputMap actions (registered by main.gd, or defined in the editor).
	if InputMap.has_action("move_left") and Input.is_action_pressed("move_left"):
		dir.x -= 1.0
	if InputMap.has_action("move_right") and Input.is_action_pressed("move_right"):
		dir.x += 1.0
	if InputMap.has_action("move_up") and Input.is_action_pressed("move_up"):
		dir.y -= 1.0
	if InputMap.has_action("move_down") and Input.is_action_pressed("move_down"):
		dir.y += 1.0
	# Physical keys as a fallback (works with no InputMap at all).
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir.length() > 1.0:
		dir = dir.normalized()
	return dir
