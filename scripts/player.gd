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
signal attack_preview_pressed
signal dashed
signal hit
signal died


# Arena bounds in metres (must match the walls in scenes/main.tscn).
const ARENA_MIN := Vector2(-6.9, -4.8)
const ARENA_MAX := Vector2(6.9, 4.8)

# Centre height of the billboard (Sprite3D is centred, so half its world
# height: 184 px * 0.0086 m/px / 2).
const SPRITE_BASE_Y := 0.79

# Hand-drawn character animation (optional). When empty the placeholder
# player.png billboard is used, so the game always runs. When you have frames,
# run tools/import_character_frames.py and paste the printed json path into the
# matching field below (or select it in the Inspector).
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
@export var move_speed: float = 4.4
@export var dash_speed: float = 13.5
@export var dash_duration: float = 0.18
@export var dash_cooldown: float = 1.1
@export var invulnerability_time: float = 0.9
## Grace period at the start of a run, before the hounds can land a hit.
@export var spawn_grace_time: float = 1.4
@export var knockback_strength: float = 6.0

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


func play_jump() -> void:
	## Leap artwork. The hop itself is vertical staging, so the cell is
	## canvas-anchored and taller than the others; the ground row keeps the
	## feet planted in the crouch and landing frames.
	if _jump_anim == null or _dying:
		return
	sprite.flip_h = false
	_play_reaction(_jump_anim)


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


func play_attack() -> void:
	## One-shot attack animation. Used by main.gd/debug input; harmless when no
	## attack art is configured.
	if _attack_anim == null or _dying:
		return
	sprite.flip_h = false
	_play_reaction(_attack_anim)


func reset_player(spawn_position: Vector3) -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	current_hp = max_hp
	_is_dashing = false
	_dash_time_left = 0.0
	_dash_cooldown_left = 0.0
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
	# Keyboard shortcut to audition the attack animation.
	if active and InputMap.has_action("attack_preview") \
			and Input.is_action_just_pressed("attack_preview"):
		attack_preview_pressed.emit()
		play_attack()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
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
	if not active or _is_dashing or _dash_cooldown_left > 0.0:
		return
	# Dash toward the mouse cursor (aim), like a runner leaning into the run.
	var to_mouse: Vector3 = _aim_point() - global_position
	to_mouse.y = 0.0
	if to_mouse.length() > 0.2:
		_dash_direction = to_mouse.normalized()
	else:
		var input_dir: Vector2 = _get_input_direction()
		if input_dir != Vector2.ZERO:
			_dash_direction = Vector3(input_dir.x, 0.0, input_dir.y).normalized()
	_is_dashing = true
	_dash_time_left = dash_duration
	_dash_cooldown_left = dash_cooldown
	play_dash_visual()


func _aim_point() -> Vector3:
	## Where the cursor lands on the shelf.
	##
	## In 3D there is no "global mouse position": the cursor is a 2D point on
	## the screen, so we cast a ray from the active camera through it and
	## intersect it with the ground plane at y = 0.
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return global_position
	var screen: Vector2 = get_viewport().get_mouse_position()
	var from: Vector3 = camera.project_ray_origin(screen)
	var direction: Vector3 = camera.project_ray_normal(screen)
	# Ray/plane intersection with y = 0, solved directly so the result stays
	# statically typed (Plane.intersects_ray returns a Variant).
	if absf(direction.y) < 0.0001:
		return global_position
	var distance: float = -from.y / direction.y
	if distance <= 0.0:
		# Cursor is above the horizon: aim at the shelf point under the middle
		# of the screen instead of losing the dash entirely.
		var forward: Vector3 = -camera.global_transform.basis.z
		forward.y = 0.0
		if forward.length() < 0.001:
			return global_position
		return global_position + forward.normalized() * 2.0
	return from + direction * distance


func dash_cooldown_fraction() -> float:
	## 1.0 = dash ready, 0.0 = just used.
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - (_dash_cooldown_left / dash_cooldown), 0.0, 1.0)


func take_damage(from_position: Vector3) -> void:
	if not active or _invuln_time_left > 0.0 or _is_dashing:
		# Dashing gives brief i-frames: you slip past the hounds.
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

	if _is_dashing:
		velocity.x = _dash_direction.x * dash_speed
		velocity.z = _dash_direction.z * dash_speed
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
		velocity.x = input_dir.x * move_speed + _knockback.x
		velocity.z = input_dir.y * move_speed + _knockback.z
		_knockback = _knockback.move_toward(Vector3.ZERO, 42.0 * delta)
		_squash = lerpf(_squash, 1.0, delta * 10.0)
		if trail != null:
			trail.emitting = false

	move_and_slide()

	# Safety clamp in case a wall is missing / edited away.
	var pos := global_position
	pos.x = clampf(pos.x, ARENA_MIN.x, ARENA_MAX.x)
	pos.z = clampf(pos.z, ARENA_MIN.y, ARENA_MAX.y)
	pos.y = 0.0
	global_position = pos

	# Animated character: pick walk / idle from the actual speed and advance.
	var planar_speed: float = Vector2(velocity.x, velocity.z).length()
	_moving = planar_speed > 0.4
	if _current_anim != null and not _dying and not _reaction_playing:
		if _moving and _current_anim != _run_anim and _run_anim != null:
			_current_anim = _run_anim
			_current_anim.play("walk", true)
		elif not _moving and _current_anim != _idle_anim and _idle_anim != null:
			_current_anim = _idle_anim
			_current_anim.play("idle", true)
	if _current_anim != null:
		_current_anim.tick(delta)
		_update_gait(planar_speed, delta)
	elif sprite != null:
		# Placeholder art only: squash/stretch + a slight hop while dashing.
		var s: float = lerpf(1.0, _squash, 0.8)
		sprite.scale = Vector3(s, 2.0 - s, 1.0)
		var bob: float = sin(Time.get_ticks_msec() * 0.012) * 0.02
		sprite.position.y = SPRITE_BASE_Y + bob + (0.05 if _is_dashing else 0.0)

	# Glow reacts to i-frames whether or not the character is animated.
	if glow != null:
		glow.light_energy = 2.4 if _invuln_time_left > 0.0 else 1.4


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
