extends Node2D
## SINNERMAN: RUN — game manager / roguelike loop.
##
## One floor, dealt fresh every run:
##   rocks (random) -> souls (random) -> hounds (waves) -> portal.
## Collect souls, open the portal, escape. Die, and the floor is
## re-dealt. Best souls / fastest escape are saved to
## user://sinnerman_save.cfg.
##
## Edit difficulty in the Inspector: souls_required, rock_count,
## enemy_spawn_interval, max_enemies, enemy_speed_start, etc.

enum State { MENU, PLAYING, WIN, DEAD }

@export var souls_required: int = 5
@export var rock_count: int = 7
@export var heart_count: int = 1
@export var enemy_spawn_interval: float = 11.0
@export var max_enemies: int = 6
@export var initial_enemies: int = 2
@export var enemy_speed_start: float = 135.0
@export var enemy_speed_per_second: float = 0.35
@export var enemy_speed_max: float = 190.0

const ARENA_RECT := Rect2(56, 104, 1040, 488)
const PLAYER_SPAWN := Vector2(576, 520)
const PORTAL_POSITION := Vector2(576, 150)
const SAVE_PATH := "user://sinnerman_save.cfg"

const EnemyScene = preload("res://scenes/enemy.tscn")
const PickupScene = preload("res://scenes/pickup.tscn")
const RockScene = preload("res://scenes/rock.tscn")

var state: State = State.MENU
var souls_collected: int = 0
var run_time: float = 0.0
var _enemy_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _best_souls: int = 0
var _best_time: float = 0.0  # 0 = no win yet
var _runs_played: int = 0
var _wins: int = 0

@onready var player: Player = $Player
@onready var portal: ExitPortal = $ExitPortal
@onready var hud: HUD = $HUD
@onready var audio: AudioManager = $AudioManager
@onready var rocks_node: Node2D = $Rocks
@onready var pickups_node: Node2D = $Pickups
@onready var enemies_node: Node2D = $Enemies


func _ready() -> void:
	_rng.randomize()
	_setup_input_map()
	_load_best()

	player.health_changed.connect(hud.set_health)
	player.dashed.connect(func() -> void: audio.play("dash"))
	player.hit.connect(_on_player_hit)
	player.died.connect(_on_player_died)
	portal.player_entered.connect(_on_portal_entered)
	hud.start_requested.connect(start_run)
	hud.restart_requested.connect(start_run)

	player.active = false
	portal.set_closed()
	hud.set_health(player.max_hp, player.max_hp)
	hud.set_souls(0, souls_required)
	hud.set_time(0.0)
	hud.set_dash_fraction(1.0)
	hud.set_best(_best_text())
	hud.show_start_panel(_best_text())
	state = State.MENU


func _process(delta: float) -> void:
	if state != State.PLAYING:
		return
	run_time += delta
	hud.set_time(run_time)
	hud.set_dash_fraction(player.dash_cooldown_fraction())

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

	portal.global_position = PORTAL_POSITION
	portal.set_closed()
	player.reset_player(PLAYER_SPAWN)

	_spawn_rocks()
	_spawn_souls()
	for i in initial_enemies:
		_spawn_enemy()

	state = State.PLAYING
	hud.hide_panels()
	hud.set_souls(souls_collected, souls_required)
	hud.set_time(0.0)
	hud.show_message("Run, Sinnerman! Collect %d souls!" % souls_required, 3.5)


func _on_player_hit() -> void:
	audio.play("hit")
	hud.show_message("The hounds got you!", 1.2)


func _on_player_died() -> void:
	state = State.DEAD
	audio.play("lose")
	_freeze_enemies()
	if souls_collected > _best_souls:
		_best_souls = souls_collected
	_save_best()
	hud.set_best(_best_text())
	hud.show_dead_panel(
		"Souls collected:  %d / %d\nTime survived:  %s\n\n%s\n\nPress R or click below for a new floor."
		% [souls_collected, souls_required, _format_time(run_time), _best_text()])


func _on_portal_entered() -> void:
	if state != State.PLAYING:
		return
	state = State.WIN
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
	hud.show_win_panel(
		"You ran to the Lord and escaped.\n\nTime:  %s\nSouls:  %d / %d\nRuns played:  %d\n\n%s\n\nPress R or click below for a new floor."
		% [_format_time(run_time), souls_collected, souls_required, _runs_played, _best_text()])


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


# --- Spawning (the procedural floor) --------------------------------------

func _spawn_rocks() -> void:
	var placed: Array[Vector2] = [PLAYER_SPAWN, PORTAL_POSITION]
	for i in rock_count:
		var pos: Vector2 = _random_arena_position(placed, [170.0, 130.0])
		placed.append(pos)
		var rock := RockScene.instantiate() as Node2D
		rock.position = pos
		rocks_node.add_child(rock)


func _spawn_souls() -> void:
	var avoid: Array[Vector2] = [PLAYER_SPAWN, PORTAL_POSITION]
	for child in rocks_node.get_children():
		avoid.append((child as Node2D).position)
	for i in souls_required:
		var pos: Vector2 = _random_arena_position(avoid, [90.0, 90.0])
		avoid.append(pos)
		_spawn_pickup(Pickup.Kind.SOUL, pos)
	for i in heart_count:
		var pos: Vector2 = _random_arena_position(avoid, [90.0, 90.0])
		avoid.append(pos)
		_spawn_pickup(Pickup.Kind.HEART, pos)


func _spawn_pickup(kind: Pickup.Kind, pos: Vector2) -> void:
	var pickup := PickupScene.instantiate() as Pickup
	pickup.kind = kind
	pickup.position = pos
	pickup.collected.connect(_on_pickup_collected)
	pickups_node.add_child(pickup)


func _spawn_enemy() -> void:
	var enemy := EnemyScene.instantiate() as Enemy
	enemy.position = _random_edge_position()
	enemy.target = player
	var speed: float = minf(enemy_speed_start + run_time * enemy_speed_per_second, enemy_speed_max)
	enemy.set_speed(speed)
	enemies_node.add_child(enemy)


func _random_arena_position(avoid: Array, min_distances: Array) -> Vector2:
	# Try a few times to find a spot far enough from everything in `avoid`.
	for attempt in 24:
		var pos := Vector2(
			_rng.randf_range(ARENA_RECT.position.x + 40.0, ARENA_RECT.end.x - 40.0),
			_rng.randf_range(ARENA_RECT.position.y + 40.0, ARENA_RECT.end.y - 40.0))
		var ok := true
		for j in avoid.size():
			var needed: float = float(min_distances[mini(j, min_distances.size() - 1)])
			var avoid_pos: Vector2 = avoid[j]
			if pos.distance_to(avoid_pos) < needed:
				ok = false
				break
		if ok:
			return pos
	return Vector2(_rng.randf_range(200.0, 950.0), _rng.randf_range(200.0, 500.0))


func _random_edge_position() -> Vector2:
	var edge: int = _rng.randi_range(0, 3)
	match edge:
		0:
			return Vector2(_rng.randf_range(ARENA_RECT.position.x, ARENA_RECT.end.x), ARENA_RECT.position.y + 24.0)
		1:
			return Vector2(_rng.randf_range(ARENA_RECT.position.x, ARENA_RECT.end.x), ARENA_RECT.end.y - 24.0)
		2:
			return Vector2(ARENA_RECT.position.x + 24.0, _rng.randf_range(ARENA_RECT.position.y, ARENA_RECT.end.y))
		_:
			return Vector2(ARENA_RECT.end.x - 24.0, _rng.randf_range(ARENA_RECT.position.y, ARENA_RECT.end.y))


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
	_add_key_action("dash", [KEY_SPACE, KEY_SHIFT])
	_add_key_action("restart", [KEY_R])


func _add_key_action(action_name: String, keys: Array) -> void:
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
	return "Best:  %d souls  •  fastest escape: %s  •  wins: %d" % [_best_souls, best_time_text, _wins]


func _format_time(seconds: float) -> String:
	var total: int = int(seconds)
	return "%02d:%02d" % [total / 60, total % 60]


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
