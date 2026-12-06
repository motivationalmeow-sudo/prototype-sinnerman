extends Node3D
## SINNERMAN: RUN — game manager / roguelike loop (2.5D build).
##
## One floor, dealt fresh every run on a 3D rock shelf:
##   rocks (random) -> souls (random) -> hounds (waves) -> portal.
## Collect souls, open the portal, escape. Die, and the floor is
## re-dealt. Best souls / fastest escape are saved to
## user://sinnerman_save.cfg.
##
## The world is 3D (physics + camera); everything you see standing on it
## is a 2D PNG billboard. Edit difficulty in the Inspector:
## souls_required, rock_count, enemy_spawn_interval, max_enemies, etc.

enum State { MENU, PLAYING, WIN, DEAD }


## The corridor. X is the level: four screens of 14 m, so about 56 m of run.
const PLAYER_SPAWN := Vector3(1.2, 0.1, 0.45)
const PORTAL_POSITION := Vector3(167.0, 0.0, 0.45)
## Souls and hounds are placed along the corridor, never inside a floor.
const RUN_START_X := 0.5
const RUN_END_X := 163.0
const SAVE_PATH := "user://sinnerman_save.cfg"
const SPAWN_MARGIN := 1.2
## Hounds never spawn closer than this to the player. Below about 10 m they
## arrive inside the reaction window and the run becomes a dice roll.
const ENEMY_SPAWN_MIN_DISTANCE := 14.0
## Falling costs one heart and puts him back on the last solid ground.
const FALL_DAMAGE := 1

# A hound must never appear on top of the player: at 2.85 m/s a spawn 2 m away
# kills you in the first second, which reads as an unfair start rather than a
# chase. Rejection-sample the arena edge until the spot is far enough away.


const EnemyScene = preload("res://scenes/enemy.tscn")
const PickupScene = preload("res://scenes/pickup.tscn")
const RockScene = preload("res://scenes/rock.tscn")

@export var souls_required: int = 5
@export var rock_count: int = 6
@export var heart_count: int = 1
@export var enemy_spawn_interval: float = 7.5
@export var max_enemies: int = 6
@export var initial_enemies: int = 1
## Seconds between dying and the "you died" panel, so the collapse is seen.
@export var death_panel_delay: float = 0.9
@export var enemy_speed_start: float = 2.9
@export var enemy_speed_per_second: float = 0.05
@export var enemy_speed_max: float = 5.2

var state: State = State.MENU
var souls_collected: int = 0
var run_time: float = 0.0
var _enemy_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _best_souls: int = 0
var _best_time: float = 0.0  # 0 = no win yet
var _runs_played: int = 0
var _wins: int = 0

@onready var camera_rig = $CameraRig
@onready var player: Player = $Player
@onready var portal: ExitPortal = $ExitPortal
@onready var hud: HUD = $HUD
@onready var level: Level = $Level as Level
@onready var audio: AudioManager = $AudioManager
@onready var rocks_node: Node3D = $Rocks
@onready var pickups_node: Node3D = $Pickups
@onready var enemies_node: Node3D = $Enemies


func _ready() -> void:
	_rng.randomize()
	_setup_input_map()
	_load_best()

	player.health_changed.connect(hud.set_health)
	player.dashed.connect(func() -> void: audio.play("dash"))
	player.vaulted.connect(_on_vaulted)
	player.smote.connect(_on_smote)
	player.brace_absorbed.connect(_on_brace_absorbed)
	player.hit.connect(_on_player_hit)
	player.jumped.connect(func() -> void: audio.play("jump"))
	player.landed.connect(func() -> void: audio.play("land"))
	player.died.connect(_on_player_died)
	player.fell_out_of_level.connect(_on_fell_out_of_level)
	portal.player_entered.connect(_on_portal_entered)
	hud.start_requested.connect(start_run)
	hud.restart_requested.connect(start_run)

	# The camera follows the corridor, not the old shelf.
	if camera_rig != null:
		camera_rig.configure_bounds(0.0, level.level_length())

	player.active = false
	_place_portal()
	hud.set_health(player.max_hp, player.max_hp)
	hud.set_souls(0, souls_required)
	hud.set_time(0.0)
	hud.set_dash_fraction(1.0)
	hud.set_best(_best_text())
	hud.show_start_panel(_best_text())
	state = State.MENU
	audio.play_music("menu")


func _process(delta: float) -> void:
	if state != State.PLAYING:
		return
	run_time += delta
	hud.set_time(run_time)
	hud.set_dash_fraction(player.dash_cooldown_fraction())
	hud.set_ability_fractions(
		player.leap_fraction(), player.brace_fraction(), player.attack_fraction())

	_enemy_timer -= delta
	if _enemy_timer <= 0.0 and enemies_node.get_child_count() < max_enemies:
		_spawn_enemy()
		# Waves get a little more frequent as the run goes on.
		_enemy_timer = maxf(5.0, enemy_spawn_interval - run_time * 0.05)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.physical_keycode == KEY_R and state != State.MENU:
				start_run()
			# Enter starts a run from the menu. Space deliberately does NOT:
			# it is jump, and a focused button would eat it.
			elif key.physical_keycode == KEY_ENTER and state == State.MENU:
				start_run()
			elif key.physical_keycode == KEY_ENTER and (state == State.WIN or state == State.DEAD):
				start_run()


# --- Run lifecycle --------------------------------------------------------

func start_run() -> void:
	get_viewport().gui_release_focus()
	audio.play("click")
	_clear_container(enemies_node)
	_clear_container(pickups_node)
	_clear_container(rocks_node)

	souls_collected = 0
	run_time = 0.0
	_enemy_timer = enemy_spawn_interval
	_runs_played += 1
	_save_best()

	_place_portal()
	player.reset_player(PLAYER_SPAWN)

	# Souls first: rubble avoids their halos, and it can only avoid pickups that
	# already exist. Swapping these two lines silently disables that rule.
	_spawn_souls()
	_spawn_rocks()
	for i in initial_enemies:
		_spawn_enemy()

	state = State.PLAYING
	audio.play_music("chase")
	hud.hide_panels()
	hud.set_souls(souls_collected, souls_required)
	hud.set_time(0.0)
	hud.show_message("Run, Sinnerman! Collect %d souls!" % souls_required, 3.5)


func _place_portal() -> void:
	## The portal stands on whatever solid it was authored over, so moving the
	## platform moves the portal with it.
	var ground: float = level.ground_height_at(PORTAL_POSITION.x)
	portal.global_position = PORTAL_POSITION + Vector3(0.0, ground, 0.0)
	portal.set_closed()


func _on_fell_out_of_level() -> void:
	## Falling is a mistake, not a run-ender: one heart and back to the last
	## checkpoint. Permadeath is for the hounds.
	if state != State.PLAYING:
		return
	audio.play("hit")
	if camera_rig != null:
		camera_rig.add_shake(0.6)
	hud.show_message("Down you go.", 1.4)
	player.fall_damage(FALL_DAMAGE)
	if player.current_hp <= 0:
		return                      # died() already ended the run
	player.reset_player(level.respawn_point_for(player.global_position.x))


func _on_vaulted() -> void:
	audio.play("dash")
	if camera_rig != null:
		camera_rig.add_shake(0.5)
	hud.show_message("Vaulted!", 0.9)


func _on_smote() -> void:
	audio.play("hit")
	if camera_rig != null:
		camera_rig.add_shake(0.45)


func _on_brace_absorbed() -> void:
	audio.play("hit")
	hud.show_message("Braced!", 0.8)
	if camera_rig != null:
		camera_rig.add_shake(0.3)


func _on_player_hit() -> void:
	audio.play("hit")
	if camera_rig != null:
		camera_rig.add_shake(0.9)
	hud.show_message("The hounds got you!", 1.2)


func _on_player_died() -> void:
	state = State.DEAD
	# Let the lose sting land in silence, then the calm bed comes back under the
	# panel so the end screen is not a dead room.
	audio.stop_music()
	audio.play("lose")
	if camera_rig != null:
		camera_rig.add_shake(1.4)
	_freeze_enemies()
	if souls_collected > _best_souls:
		_best_souls = souls_collected
	_save_best()
	hud.set_best(_best_text())
	# Let the death animation play before the panel covers the shelf.
	await get_tree().create_timer(death_panel_delay).timeout
	if state != State.DEAD:
		return
	hud.show_dead_panel(
		"Souls collected:  %d / %d\nTime survived:  %s\n\n%s\n\nPress R or click below for a new floor."
		% [souls_collected, souls_required, _format_time(run_time), _best_text()])
	audio.play_music("menu")


func _on_portal_entered() -> void:
	if state != State.PLAYING:
		return
	state = State.WIN
	audio.stop_music()
	audio.play("win")
	_wins += 1
	if _best_time <= 0.0 or run_time < _best_time:
		_best_time = run_time
	if souls_collected > _best_souls:
		_best_souls = souls_collected
	_save_best()
	player.active = false
	_freeze_enemies()
	hud.set_best(_best_text())
	var stats := (
		"You ran to the Lord and escaped.\n\n"
		+ "Time:  %s\nSouls:  %d / %d\nRuns played:  %d\n\n%s\n\n"
		+ "Press R or click below for a new floor."
	) % [_format_time(run_time), souls_collected, souls_required, _runs_played, _best_text()]
	hud.show_win_panel(stats)


func _on_pickup_collected(pickup: Pickup) -> void:
	if state != State.PLAYING:
		return
	if pickup.kind == Pickup.Kind.SOUL:
		souls_collected += 1
		audio.play("pickup")
		hud.set_souls(souls_collected, souls_required)
		if souls_collected >= souls_required:
			portal.open_portal()
			audio.play("portal")
			hud.show_message("The portal is open! Run to the Lord!", 3.5)
		else:
			hud.show_message("Soul: %d / %d" % [souls_collected, souls_required], 1.2)
	elif pickup.kind == Pickup.Kind.HEART:
		player.heal(1)
		audio.play("heart")
		hud.show_message("A heart! You feel stronger.", 1.5)


# --- Spawning along the corridor ------------------------------------------

func _spawn_rocks() -> void:
	## Rubble along the corridor. A side-scroller gets its variety from the
	## level, not from scattered props, so these stay low and out of the way:
	## all of them sit ON a solid span, never over a gap.
	var placed: Array[float] = []
	for i in rock_count:
		var x: float = -1.0
		var rock_y: float = 0.0
		# A dark rock inside a soul's halo turns cyan and reads as a glowing box
		# floating beside the player, so rubble keeps clear of the pickups. Draw
		# again rather than skip, or a cluster of souls could leave the corridor
		# empty of rubble.
		for attempt in 6:
			var candidate: float = _random_corridor_x(placed, 3.2)
			if candidate < 0.0:
				break
			var candidate_y: float = level.ground_height_at(candidate) - 0.35
			if not level.decor_clear_of_light(candidate, candidate_y + 0.35, -0.6):
				continue
			x = candidate
			rock_y = candidate_y
			break
		if x < 0.0:
			continue
		placed.append(x)
		var rock := RockScene.instantiate() as Rock
		rock.position = Vector3(x, rock_y, -0.6)
		# Rocks are StaticBody3D on the solid layer: in a side-scroller a
		# billboard standing in the running lane would be an invisible wall.
		# Pushed back and told not to block, they are set dressing instead.
		rock.scale = Vector3.ONE * 0.75
		rock.collision_layer = 0
		rock.collision_mask = 0
		rocks_node.add_child(rock)


func _spawn_souls() -> void:
	## Souls are a route, not a scatter: one guaranteed spot per screen, then
	## the rest drawn at random from the same authored list. That keeps the run
	## learnable (screen 2 always costs you the climb) while stopping it becoming
	## the same muscle memory every time.
	var spots: Array = level.SOUL_SPOTS.duplicate()
	spots.shuffle()

	# One per ZONE first, so no run can finish without crossing all four
	# palettes — with twelve screens, one per screen would be 25 souls' worth of
	# route for five souls and the pick would be arbitrary.
	var chosen: Array = []
	for zone in 4:
		for spot in spots:
			var x: float = float((spot as Array)[0])
			if level.zone_at(x) == zone and not chosen.has(spot):
				chosen.append(spot)
				break

	# Then fill up to souls_required from whatever is left.
	for spot in spots:
		if chosen.size() >= souls_required:
			break
		if not chosen.has(spot):
			chosen.append(spot)

	for spot in chosen:
		_place_pickup(Pickup.Kind.SOUL, spot)

	for i in heart_count:
		if i < level.HEART_SPOTS.size():
			_place_pickup(Pickup.Kind.HEART, level.HEART_SPOTS[i])


func _place_pickup(kind: Pickup.Kind, spot: Array) -> void:
	## A spot is [x, height above whatever is under it], so a soul on a ledge
	## sits on the ledge and a soul over a gap hangs in the air where the jump
	## passes — no second set of coordinates to keep in sync with the level.
	var x: float = float(spot[0])
	var y: float = level.ground_height_at(x) + float(spot[1])
	_spawn_pickup(kind, Vector3(x, y, 0.45))


func _spawn_pickup(kind: Pickup.Kind, pos: Vector3) -> void:
	var pickup := PickupScene.instantiate() as Pickup
	pickup.kind = kind
	pickup.position = pos
	pickup.collected.connect(_on_pickup_collected)
	pickups_node.add_child(pickup)


func _spawn_enemy() -> void:
	var enemy := EnemyScene.instantiate() as Enemy
	enemy.position = _safe_enemy_spawn()
	enemy.target = player
	var speed: float = minf(
		enemy_speed_start + run_time * enemy_speed_per_second, enemy_speed_max)
	enemy.set_speed(speed)
	enemies_node.add_child(enemy)


func _random_corridor_x(placed: Array, min_gap: float, prefer_forward: bool = false) -> float:
	## A random X that is (a) on solid ground, (b) inside the run, and (c) not
	## too close to anything already placed. Returns -1.0 if it cannot find one.
	for attempt in 40:
		var x: float = _rng.randf_range(RUN_START_X, RUN_END_X)
		if prefer_forward and x < player.global_position.x + 2.0:
			continue
		if not level.is_solid_at(x):
			continue
		var too_close := false
		for other in placed:
			if absf(x - float(other)) < min_gap:
				too_close = true
				break
		if too_close:
			continue
		return x
	return -1.0


func _safe_enemy_spawn() -> Vector3:
	## Hounds come from behind, and sometimes ahead.
	##
	## Two numbers matter here and both were wrong at first: they spawn at least
	## ENEMY_SPAWN_MIN_DISTANCE away — at 4.5 m a hound could appear on top of
	## you and the first hit landed at t=2 s, which is not a chase. And they
	## mostly come from BEHIND: a corridor has no depth to dodge into, so a wall
	## of hounds ahead is a coin flip rather than a chase.
	for attempt in 28:
		var side: float = -1.0 if _rng.randf() < 0.75 else 1.0
		var offset: float = _rng.randf_range(ENEMY_SPAWN_MIN_DISTANCE,
			ENEMY_SPAWN_MIN_DISTANCE + 5.0) * side
		var x: float = clampf(player.global_position.x + offset, RUN_START_X, RUN_END_X)
		if absf(x - player.global_position.x) < ENEMY_SPAWN_MIN_DISTANCE:
			continue
		if not level.is_solid_at(x):
			continue
		return Vector3(x, level.ground_height_at(x) + 0.1, 0.45)
	return Vector3(RUN_END_X, level.ground_height_at(RUN_END_X) + 0.1, 0.45)


func _random_edge_position() -> Vector3:
	## Kept for compatibility with older callers: the corridor has no edges to
	## spawn from, so this is now just a solid spot.
	var x: float = _random_corridor_x([], 1.0)
	if x < 0.0:
		x = RUN_START_X
	return Vector3(x, level.ground_height_at(x) + 0.1, 0.45)


func _freeze_enemies() -> void:
	for child in enemies_node.get_children():
		var enemy := child as Enemy
		if enemy != null:
			enemy.active = false
			enemy.target = null


func _clear_container(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


# --- InputMap (so actions exist even if not set in the editor) ------------

func _setup_input_map() -> void:
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("move_up", [KEY_W, KEY_UP])
	_add_key_action("move_down", [KEY_S, KEY_DOWN])
	# Space is jump; the dash moves to Shift and left click, because in a
	# side-scroller the jump is the verb you press constantly.
	_add_key_action("jump", [KEY_SPACE])
	# The verb keys come from the player's own table, so the action map and the
	# player's physical-key fallback cannot drift apart.
	for action: String in Player.VERB_KEYS:
		_add_key_action(action, [Player.VERB_KEYS[action]])
	# Gameplay verbs, one per animation. This table and the bindings above must
	# agree: the old table still said "LMB / Space dash", which is how a single
	# space press ended up jumping and dashing at once.
	#   Space        jump   -> jump    (gravity; this is the verb you press most)
	#   Shift / LMB  dash   -> slide   (i-frames, short)
	#   E     / RMB  leap   -> jump    (long, vaults + staggers a hound)
	#   Q            brace  -> roll    (defensive stance, longer i-frames)
	#   F            smite  -> attack  (knock a hound back)

	# No `restart` action: R is handled in main._unhandled_input(), and an action
	# nobody reads is a second binding waiting to disagree with the first.


func _add_key_action(action_name: String, keys: Array[Key]) -> void:
	if InputMap.has_action(action_name):
		return
	InputMap.add_action(action_name)
	for key_code in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key_code
		InputMap.action_add_event(action_name, event)


# --- Save / best ------------------------------------------------------------

func _best_text() -> String:
	var best_time_text: String = _format_time(_best_time) if _best_time > 0.0 else "—"
	return "Best: %d souls · fastest %s · %d wins" % [_best_souls, best_time_text, _wins]


func _format_time(seconds: float) -> String:
	var total: int = int(seconds)
	# Whole minutes, then the remainder. The division is done in floats and cast,
	# which says "truncate deliberately" instead of leaving a bare int division
	# for the compiler to warn about.
	var minutes: int = int(total / 60.0)
	return "%02d:%02d" % [minutes, total % 60]


func _load_best() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		_best_souls = int(config.get_value("best", "souls", 0))
		_best_time = float(config.get_value("best", "time", 0.0))
		_runs_played = int(config.get_value("best", "runs", 0))
		_wins = int(config.get_value("best", "wins", 0))


func _save_best() -> void:
	var config := ConfigFile.new()
	config.set_value("best", "souls", _best_souls)
	config.set_value("best", "time", _best_time)
	config.set_value("best", "runs", _runs_played)
	config.set_value("best", "wins", _wins)
	config.save(SAVE_PATH)
