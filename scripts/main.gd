extends Node3D
# gdlint: disable=max-file-lines,class-definitions-order
## SINNERMAN: RUN — game manager / roguelike loop (2.5D build).
##
## One floor, dealt fresh every run on a 3D rock shelf:
##   the corridor (authored) -> four rooms, four waves -> the gate.
## Kill the waves, spend the souls they pay at the shrines, and leave.
## Die, and the floor is re-dealt. Best souls / fastest escape are saved
## to user://sinnerman_save.cfg.
##
## The world is 3D (physics + camera); everything you see standing on it
## is a 2D PNG billboard. Edit difficulty in the Inspector:
## souls_required, rock_count, souls_per_kill, max_sharpen_level, etc.

enum State { MENU, PLAYING, WIN, DEAD, PAUSED }

## The corridor. X is the level: four screens of 14 m, so about 56 m of run.
## Built from the level's own play plane, so the spawn cannot sit somewhere the
## depth rule does not allow. These said `0.45` - the slab's CENTRE - which put
## the player inside the block until the first physics frame snapped him out.
const PLAYER_SPAWN := Vector3(1.2, 0.1, Level.PLAY_Z)
# Keep the rendered gate slightly behind the player/enemy depth plane, while
# the trigger still overlaps the playable Z lane.
const PORTAL_POSITION := Vector3(Level.PORTAL_X, 0.0, Level.PLAY_Z - 0.25)
## Souls and hounds are placed along the corridor, never inside a floor.
const RUN_START_X := 0.5
const RUN_END_X := 163.0
const SAVE_PATH := "user://sinnerman_save.cfg"
const SPAWN_MARGIN := 1.2

## How close he has to stand for an altar to arm. Generous enough to be walked
## into by accident is fine - it only lights a prompt - but tight enough that
## both altars cannot be armed at once.
const SHRINE_REACH: float = 2.2
## Hounds never spawn closer than this to the player. Below about 10 m they
## arrive inside the reaction window and the run becomes a dice roll.
## Falling costs one heart and puts him back on the last solid ground.
const FALL_DAMAGE := 1

# A hound must never appear on top of the player: at 2.85 m/s a spawn 2 m away
# kills you in the first second, which reads as an unfair start rather than a
# chase. Rejection-sample the arena edge until the spot is far enough away.

const EnemyScene = preload("res://scenes/enemy.tscn")
const PickupScene = preload("res://scenes/pickup.tscn")
const RockScene = preload("res://scenes/rock.tscn")
const LordScene = preload("res://scenes/lord.tscn")
const GEAR_CATALOG = [
	preload("res://data/gear/salt_knife.tres"),
	preload("res://data/gear/frost_fang.tres"),
	preload("res://data/gear/huntress_edge.tres"),
	preload("res://data/gear/pilgrim_wrap.tres"),
	preload("res://data/gear/kiln_plate.tres"),
	preload("res://data/gear/deepwarden_mail.tres"),
	preload("res://data/gear/roadbound_boots.tres"),
	preload("res://data/gear/windstep_greaves.tres"),
	preload("res://data/gear/undertow_treads.tres"),
]

## How many soul pickups a run scatters along the route. Souls no longer open
## the gate - the waves do - so this is a route length, not a goal.
@export var souls_required: int = 5
## Souls paid for a kill.
@export var souls_per_kill: int = 1
## Sharpening is a single step, on purpose.
##
## A hound has 2 hp and the sword does 1, so the base fight is two swings. One
## sharpen takes the sword to 2 and every hound to a single swing - a power
## spike you can feel. A SECOND level would buy nothing at all (3 damage kills
## a 2 hp hound exactly as fast as 2 does), which makes it a dead option: the
## player pays six souls for no change. One step, 2 hp, one clarity.
@export var max_sharpen_level: int = 1
@export var rock_count: int = 6
@export var heart_count: int = 1
## Seconds between dying and the "you died" panel, so the collapse is seen.
##
## The death sheet is eight drawn frames - he reels, folds, hits the ground, and
## the sword leaves his hand and sticks in it - and at 11 fps it runs 0.73 s.
## The panel must not open before the sword has landed, or the best beat in the
## sheet is covered by a menu. check_strips.py reads the clip's own length and
## fails if this number is shorter than the animation.
@export var death_panel_delay: float = 0.95
@export var enemy_speed_start: float = 2.9
@export var opening_cutscene: CutsceneDefinition = preload(
	"res://data/campaign/cutscenes/opening_road.tres"
)
@export
var campaign_stage: CampaignStage = preload("res://data/campaign/stages/world_01_level_01.tres")
@export
var biome_definition: BiomeDefinition = preload("res://data/campaign/biomes/broken_march.tres")
@export_group("Godot Test Runner")
## Assign any CampaignStage resource to launch that level directly without
## unlocking it or recording completion. Leave empty for normal campaign flow.
@export var test_stage: CampaignStage
## Ignores all incoming damage, but only while test_stage is assigned.
@export var test_invincible: bool = false

var state: State = State.MENU
var souls_collected: int = 0
var clean_waves: int = 0
var _hits_taken: int = 0
var _wave_hit_taken: bool = false
var _boss_checkpoint_unlocked: bool = false
var sharpen_level: int = 0
var run_time: float = 0.0
var _rng := RandomNumberGenerator.new()
var _active_seed: int = 0
## The boss, while he is alive. Null before the gate is reached and after he
## falls, so "is he in the fight" is one test and not a search of the tree.
var _lord: Lord = null

var _best_souls: int = 0
var _best_time: float = 0.0  # 0 = no win yet
var _runs_played: int = 0
var _wins: int = 0
var _pending_win_stats: String = ""
var _pending_dead_stats: String = ""
var _campaign_stage_marked: bool = false
var _start_after_attributes: bool = false
var _campaign_outro_playing: bool = false
var _campaign_outro_finished: bool = false
var _campaign_resume_loaded: bool = false
var _stage_selected_manually: bool = false
var _last_zone: int = -1
var _last_bite_warning_msec: int = -1000
var _last_hazard_warning_msec: int = -1000
var _region_environment_tween: Tween
var _breath_timer: float = 0.0
var _pending_rebind_action: String = ""

@onready var camera_rig = $CameraRig
@onready var player: Player = $Player
@onready var portal: ExitPortal = $ExitPortal
@onready var hud: HUD = $HUD
@onready var cutscene_player: CutscenePlayer = $CutscenePlayer
@onready var campaign_map: CampaignMap = $CampaignMap
@onready var vignette: TextureRect = $Vignette/Image
@onready var level: Level = $Level as Level
@onready var audio: AudioManager = $AudioManager
@onready var rocks_node: Node3D = $Rocks
@onready var pickups_node: Node3D = $Pickups
@onready var enemies_node: Node3D = $Enemies
@onready var director: WaveDirector = $WaveDirector
@onready var shrines_node: Node3D = level.shrines_node()
var story_npcs_node: Node3D
var dialogue_catalog: DialogueCatalog


func _ready() -> void:
	_rng.randomize()
	story_npcs_node = level.get_node("StoryNPCs") as Node3D
	_apply_biome_definition()
	director.setup(player, enemies_node, EnemyScene, level)
	_connect_regional_hazard_warnings()
	_start_soft_title_transition()
	director.wave_started.connect(_on_wave_started)
	director.wave_cleared.connect(_on_wave_cleared)
	director.all_waves_cleared.connect(_on_all_waves_cleared)
	director.hound_killed.connect(_on_hound_killed)
	director.bite_telegraph_started.connect(_on_bite_telegraph_started)
	_setup_input_map()
	KeyBindings.apply_saved_bindings()
	hud.refresh_rebind_labels()
	_load_best()
	dialogue_catalog = DialogueCatalog.new()
	dialogue_catalog.load_file()
	hud.set_start_copy(
		(
			dialogue_catalog.copy("menu.intro", "\n\n")
			+ "\n\n"
			+ dialogue_catalog.text("menu.controls")
		)
	)

	player.health_changed.connect(hud.set_health)
	player.health_changed.connect(_on_health_changed)
	# The sword is the only toggle in the game, so its state is announced rather
	# than left to a HUD indicator nobody would find: show_message() already owns
	# a timed line under the top bar.
	# The readout is permanent; the message is only the confirmation of a press.
	hud.set_weapon(player.sword.is_armed())
	player.sword.changed.connect(
		func(armed: bool) -> void:
			hud.set_weapon(armed)
			player.play_sword_glint()
			hud.show_message(player.sword.state_text(), 2.2)
	)
	# Pressing the key when it is already in that state is silent otherwise, and
	# silence reads as a dead control.
	player.sword.refused.connect(
		func(armed: bool) -> void:
			hud.show_message("Sword already out." if armed else "Sword already away.", 1.2)
	)
	player.dashed.connect(func() -> void: audio.play("dash"))
	player.vaulted.connect(_on_vaulted)
	player.smote.connect(_on_smote)
	# A wall the player cannot see and cannot name is unanswerable: two rounds
	# of "I can't move further" were diagnosed by reading level data and guessing,
	# and both guesses were wrong. The engine knows the collider's name, so it
	# goes on screen where the player already is.
	player.blocked.connect(
		func(what: String, _at: Vector3) -> void: hud.show_message("Can't pass: %s" % what, 1.8)
	)
	player.brace_absorbed.connect(_on_brace_absorbed)
	player.hit.connect(_on_player_hit)
	player.damage_direction.connect(hud.flash_damage_direction)
	player.jumped.connect(func() -> void: audio.play("jump"))
	player.landed.connect(func() -> void: audio.play("land"))
	player.footstepped.connect(_on_player_footstep)
	player.died.connect(_on_player_died)
	player.fell_out_of_level.connect(_on_fell_out_of_level)
	portal.player_entered.connect(_on_portal_entered)
	portal.player_arrived.connect(_on_gate_reached)
	hud.start_requested.connect(_on_start_requested)
	hud.attribute_chosen.connect(_on_attribute_chosen)
	hud.character_requested.connect(_on_character_requested)
	hud.character_closed.connect(_on_character_closed)
	hud.gear_equip_requested.connect(_on_gear_equip_requested)
	hud.continue_requested.connect(_on_continue_requested)
	hud.rebind_requested.connect(_on_rebind_requested)
	hud.restart_requested.connect(_on_restart_requested)
	hud.campaign_requested.connect(_on_campaign_requested)
	campaign_map.stage_selected.connect(_on_campaign_stage_selected)
	campaign_map.map_closed.connect(_on_campaign_map_closed)
	cutscene_player.sequence_finished.connect(_on_cutscene_finished)
	hud.ending_finished.connect(_finish_ending)
	hud.dialogue_finished.connect(_on_conversation_finished)

	# The camera follows the corridor, not the old shelf.
	if camera_rig != null:
		camera_rig.configure_bounds(0.0, level.level_length())

	# The shrines exist now that the level scene is instanced, so this is where
	# their signals can be wired - not in start_run, which would double-connect
	# them on every restart.
	for child in shrines_node.get_children():
		var shrine := child as Shrine
		if shrine != null:
			shrine.purchase_requested.connect(_on_shrine_purchase)
			shrine.armed.connect(_on_shrine_armed)
			shrine.reset()
	for child in story_npcs_node.get_children():
		var npc := child as StoryNPC
		if npc != null:
			npc.bind_player(player)
			npc.dialogue_requested.connect(_on_npc_dialogue)

	player.active = false
	_place_portal()
	hud.set_health(player.max_hp, player.max_hp)
	hud.set_souls(0, souls_required)
	hud.set_time(0.0)
	hud.set_dash_fraction(1.0)
	hud.set_best(_best_text())
	hud.set_continue_available(CampaignState.has_progress_save())
	state = State.MENU
	hud.play_title_sequence(_best_text())
	audio.play_music("menu")
	if test_stage != null:
		if _install_campaign_stage(test_stage):
			_apply_biome_definition()
			call_deferred("_start_test_stage")


func _start_test_stage() -> void:
	if test_stage == null:
		return
	start_run()
	var test_label := "GODOT TEST · %s" % test_stage.title
	if test_invincible:
		test_label += " · INVINCIBLE"
	hud.show_message(test_label, 4.0)


func _tween_region_environment(zone: int) -> void:
	## Shift the grade within each biome without washing out its world identity.
	## Keep these colors separate from gameplay cues and readable silhouettes.
	var world_environment := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_environment == null or world_environment.environment == null:
		return
	var environment := world_environment.environment
	var world_index := clampi(floori(float(level.route_profile) / 5.0), 0, 4)
	var world_ambient: Array[Color] = [
		Color(0.25, 0.36, 0.34), Color(0.28, 0.42, 0.58), Color(0.48, 0.25, 0.15),
		Color(0.20, 0.42, 0.26), Color(0.23, 0.23, 0.48)
	]
	var world_fog: Array[Color] = [
		Color(0.045, 0.074, 0.078), Color(0.055, 0.095, 0.16), Color(0.12, 0.052, 0.026),
		Color(0.032, 0.09, 0.048), Color(0.038, 0.032, 0.12)
	]
	var zone_tint: Color = level.region_color_zone0
	match zone:
		1: zone_tint = level.region_color_zone1
		2: zone_tint = level.region_color_zone2
		3: zone_tint = level.region_color_zone3
	var ambient := world_ambient[world_index].lerp(zone_tint, 0.16)
	var fog := world_fog[world_index].lerp(zone_tint, 0.10)
	if _region_environment_tween != null and _region_environment_tween.is_running():
		_region_environment_tween.kill()
	_region_environment_tween = create_tween()
	_region_environment_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_region_environment_tween.parallel().tween_property(
		environment, "ambient_light_color", ambient, 1.25
	)
	_region_environment_tween.parallel().tween_property(
		environment, "fog_light_color", fog, 1.25
	)


func _process(delta: float) -> void:
	if state != State.PLAYING:
		return
	run_time += delta
	var current_zone := level.zone_at(player.global_position.x)
	if current_zone != _last_zone:
		_last_zone = current_zone
		var world_index := clampi(floori(float(level.route_profile) / 5.0), 0, 4)
		var region_names: Array[Array] = [
			["THE SHATTERED CAUSEWAY", "THE BELL ROAD", "SALT-RUIN SHELF", "THE LAST CROSSING"],
			["WHITEOUT", "GLASS LAKE", "THE BLUE PASS", "WINTER HOLD"],
			["CINDER ROAD", "CHARRED ORCHARD", "THE KILN", "SMOKE CROWN"],
			["ROOTBOUND GATE", "MOSS CATHEDRAL", "THE SUNKEN COURT", "THORNWAY"],
			["LOW LANTERNS", "THE TRENCH", "BELLGLASS REACH", "THE BLACK CURRENT"]
		]
		var world_names: Array[String] = [
			"THE BROKEN MARCH", "THE PALE FROST", "THE ASHEN WASTE",
			"THE VERDANT RUIN", "THE STARLESS DEEP"
		]
		var world_accents: Array[Color] = [
			Color(0.72, 0.82, 0.67), Color(0.56, 0.82, 0.96), Color(0.97, 0.68, 0.4),
			Color(0.53, 0.9, 0.58), Color(0.66, 0.58, 1.0)
		]
		hud.show_region_title(
			"%s · %s" % [world_names[world_index], region_names[world_index][current_zone]],
			world_accents[world_index]
		)
		_tween_region_environment(current_zone)
	if current_zone == 1 and player.is_on_floor() and absf(player.velocity.x) < 0.15:
		_breath_timer -= delta
		if _breath_timer <= 0.0:
			_spawn_cold_breath()
			_breath_timer = 4.2
	else:
		_breath_timer = 0.0
	hud.set_time(run_time)
	hud.set_dash_fraction(player.dash_cooldown_fraction())
	hud.set_ability_fractions(
		player.leap_fraction(), player.brace_fraction(), player.attack_fraction()
	)

	if _lord != null and is_instance_valid(_lord):
		hud.set_boss_fraction(_lord.health_fraction())

	hud.set_wave(
		director.wave_index,
		director.total_waves(),
		director.current_wave_name(),
		director.wave_hounds_alive,
		director.arena_index + 1
	)

	# Arm whichever altar he is standing at. This only ever lights a prompt -
	# nothing is bought by walking. The press is handled below.
	var near: Shrine = _shrine_near(player.global_position)
	for child in shrines_node.get_children():
		var shrine := child as Shrine
		if shrine != null:
			shrine.arm(player.global_position, SHRINE_REACH if shrine == near else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if hud.title_sequence_active:
		return
	if not _pending_rebind_action.is_empty():
		if (
			event is InputEventKey
			and (event as InputEventKey).pressed
			and not (event as InputEventKey).echo
		):
			var key := event as InputEventKey
			if key.physical_keycode == KEY_ESCAPE:
				_pending_rebind_action = ""
				hud.refresh_rebind_labels()
			else:
				var action := _pending_rebind_action
				if KeyBindings.bind_key(action, key.physical_keycode):
					_pending_rebind_action = ""
					hud.refresh_rebind_labels()
				else:
					hud.set_rebind_status(action, "Already used")
			get_viewport().set_input_as_handled()
		return
	if cutscene_player.is_playing() or campaign_map.visible:
		return
	if event is InputEventJoypadButton:
		if state == State.PLAYING and event.is_action_pressed("interact"):
			var npc := _story_npc_near(player.global_position)
			if npc != null:
				npc.interact()
			else:
				var shrine: Shrine = _shrine_near(player.global_position)
				if shrine != null:
					shrine.commit()
		elif state == State.MENU and event.is_action_pressed("menu_accept"):
			_on_start_requested()
		elif state == State.PLAYING and event.is_action_pressed("pause"):
			_set_paused(true)
		elif state == State.PAUSED and event.is_action_pressed("pause"):
			_set_paused(false)
		elif state == State.WIN and event.is_action_pressed("menu_accept"):
			hud.advance_ending()
		get_viewport().set_input_as_handled()
		return
	if (
		state == State.PLAYING
		and event is InputEventKey
		and event.is_action_pressed("interact")
		and (event as InputEventKey).physical_keycode != KEY_E
	):
		var npc := _story_npc_near(player.global_position)
		if npc != null:
			npc.interact()
		else:
			var shrine: Shrine = _shrine_near(player.global_position)
			if shrine != null:
				shrine.commit()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if hud.dialogue_active():
				if key.physical_keycode == KEY_ENTER or key.physical_keycode == KEY_SPACE:
					hud.advance_dialogue()
				elif key.physical_keycode == KEY_ESCAPE and state == State.PAUSED:
					hud.close_dialogue()
				get_viewport().set_input_as_handled()
				return
			# Esc pauses and resumes. It is the first key anyone reaches for
			# when a game will not let go of the screen, and there was no
			# pause at all: Esc did nothing, alt-tab was the only exit, and R
			# silently threw the run away.
			if key.physical_keycode == KEY_ESCAPE and state == State.PLAYING:
				_set_paused(true)
			elif key.physical_keycode == KEY_ESCAPE and state == State.PAUSED:
				_set_paused(false)
			elif (
				key.physical_keycode == KEY_B and state == State.DEAD and _boss_checkpoint_unlocked
			):
				_retry_boss_checkpoint()
			elif (
				state == State.WIN
				and (key.physical_keycode == KEY_ENTER or key.physical_keycode == KEY_SPACE)
			):
				hud.advance_ending()
			elif key.physical_keycode == KEY_R and state != State.MENU:
				# R from the pause card is the honest way to abandon a run, so
				# it unpauses first and starts clean.
				if state == State.PAUSED:
					_set_paused(false)
				_on_restart_requested()
			# Enter starts a run from the menu. Space deliberately does NOT:
			# it is jump, and a focused button would eat it.
			elif key.physical_keycode == KEY_E and state == State.PLAYING:
				var npc := _story_npc_near(player.global_position)
				if npc != null:
					npc.interact()
				else:
					var shrine: Shrine = _shrine_near(player.global_position)
					if shrine != null:
						shrine.commit()
			elif key.physical_keycode == KEY_ENTER and state == State.MENU:
				_on_start_requested()
			elif key.physical_keycode == KEY_ENTER and (state == State.WIN or state == State.DEAD):
				_on_restart_requested()


# --- Run lifecycle --------------------------------------------------------


func _set_paused(paused: bool) -> void:
	## Stop the world, and stop it in ONE place.
	##
	## Pausing by switching `state` alone is not enough and would fail quietly in
	## two ways: _process() gates run_time and the HUD on State.PLAYING, so the
	## clock would stop, but the player, the hounds and the wave director all run
	## their own _physics_process and none of them read `state`. The world would
	## keep moving under a card that said it had stopped.
	##
	## Each of the four has an `active` flag already - the death path uses the
	## same three - so this is the existing "stop everything" mechanism rather
	## than a second one that could drift from it.
	if paused:
		if state != State.PLAYING:
			return
		state = State.PAUSED
		player.active = false
		player.is_paused = true
		director.active = false
		_freeze_enemies()
		hud.show_pause_panel()
		audio.set_paused(true)
		hud.set_time_frozen(true)
	else:
		if state != State.PAUSED:
			return
		state = State.PLAYING
		player.active = true
		player.is_paused = false
		# The director is re-armed, but it is NOT restarted: a room that was
		# mid-spawn when the player paused must resume, not replay its first wave.
		# Its own state machine is untouched by being switched off.
		director.active = true
		# Put the hounds back exactly as _freeze_enemies() left them: switched
		# on, and pointed at the player again. A hound with no target keeps its
		# `active` true and simply stands there, which looks like a hound that
		# has stopped caring rather than a paused one that was resumed.
		for child in enemies_node.get_children():
			var enemy := child as Enemy
			if enemy != null and not enemy.dead:
				enemy.active = true
				enemy.target = player
		hud.hide_pause_panel()
		audio.set_paused(false)
		hud.set_time_frozen(false)


func _apply_biome_definition() -> void:
	if biome_definition == null:
		return
	var world_environment := get_node_or_null("WorldEnvironment") as WorldEnvironment
	biome_definition.apply_to(world_environment)
	audio.play_ambience(biome_definition.ambient_audio)
	var backdrop := get_node_or_null("Backdrop") as Node3D
	if backdrop == null:
		return
	var layers: Array[String] = ["Far", "Mid", "Chasm"]
	for index in layers.size():
		var mesh_instance := backdrop.get_node_or_null(layers[index]) as MeshInstance3D
		if mesh_instance == null:
			continue
		if mesh_instance.mesh == null:
			continue
		var material := mesh_instance.mesh.surface_get_material(0) as StandardMaterial3D
		if material == null:
			continue
		material = material.duplicate() as StandardMaterial3D
		if (
			index < biome_definition.background_layers.size()
			and biome_definition.background_layers[index] != null
		):
			material.albedo_texture = biome_definition.background_layers[index]
		else:
			material.albedo_color = Color.WHITE.lerp(biome_definition.accent_color, 0.14)
		mesh_instance.set_surface_override_material(0, material)


func _on_campaign_stage_selected(stage: CampaignStage) -> void:
	# Stage selection can come from the inter-world map while the prior boss is
	# still in WIN; intro cutscenes only hand off to start_run from MENU.
	state = State.MENU
	if not _install_campaign_stage(stage):
		return
	_stage_selected_manually = true
	_campaign_map_close_and_start()


func _install_campaign_stage(stage: CampaignStage) -> bool:
	if stage == null or stage.scene == null:
		return false
	var selected_level := stage.scene.instantiate() as Level
	if selected_level == null:
		push_error("Campaign stage '%s' must use a Level scene" % stage.id)
		return false
	campaign_stage = stage
	if stage.biome != null:
		biome_definition = stage.biome
	var previous_level := get_node_or_null("Level") as Level
	var insert_index: int = previous_level.get_index() if previous_level != null else 0
	if previous_level != null:
		previous_level.name = "ReplacedLevel"
		previous_level.free()
	selected_level.name = "Level"
	add_child(selected_level)
	move_child(selected_level, insert_index)
	level = selected_level
	_connect_regional_hazard_warnings()
	shrines_node = level.shrines_node()
	story_npcs_node = level.get_node("StoryNPCs") as Node3D
	if camera_rig != null:
		camera_rig.configure_bounds(0.0, level.level_length())
	director.setup(player, enemies_node, EnemyScene, level)
	for child in shrines_node.get_children():
		var shrine := child as Shrine
		if shrine != null:
			shrine.purchase_requested.connect(_on_shrine_purchase)
			shrine.armed.connect(_on_shrine_armed)
			shrine.reset()
	for child in story_npcs_node.get_children():
		var npc := child as StoryNPC
		if npc != null:
			npc.bind_player(player)
			npc.dialogue_requested.connect(_on_npc_dialogue)
	return true


func _campaign_map_close_and_start() -> void:
	campaign_map.close_map(false)
	_apply_biome_definition()
	_on_start_requested()


func _on_rebind_requested(action: String) -> void:
	if state != State.MENU or not KeyBindings.REMAPPABLE_ACTIONS.has(action):
		return
	_pending_rebind_action = action
	hud.set_rebind_status(action, "Press a key…")


func _on_campaign_requested() -> void:
	if state != State.MENU:
		return
	hud.hide_panels()
	campaign_map.open_map()


func _on_campaign_map_closed() -> void:
	match state:
		State.MENU:
			hud.show_start_panel(_best_text())
		State.DEAD:
			hud.show_dead_panel(_pending_dead_stats)
		State.WIN:
			var allow_replay := (
				campaign_stage == null or not CampaignState.is_stage_complete(campaign_stage.id)
			)
			hud.show_win_panel(_pending_win_stats, allow_replay)


func _on_restart_requested() -> void:
	if (
		state == State.WIN
		and campaign_stage != null
		and CampaignState.is_stage_complete(campaign_stage.id)
	):
		return
	start_run()


func _on_continue_requested() -> void:
	if state != State.MENU:
		return
	var saved_stage: CampaignStage = _find_campaign_stage(CampaignState.current_stage_id)
	if saved_stage == null or CampaignState.is_stage_complete(saved_stage.id):
		saved_stage = campaign_map.next_available_stage()
	if saved_stage == null:
		campaign_map.open_map()
		return
	if saved_stage.id != campaign_stage.id and not _install_campaign_stage(saved_stage):
		return
	_campaign_resume_loaded = true
	_stage_selected_manually = false
	if opening_cutscene != null and not CampaignState.has_seen_cutscene(opening_cutscene.id):
		cutscene_player.play_sequence(opening_cutscene)
		return
	_start_stage_intro_or_run()


func _find_campaign_stage(stage_id: String) -> CampaignStage:
	if campaign_map.campaign == null:
		return null
	for world in campaign_map.campaign.worlds:
		for stage in world.stages:
			if stage != null and String(stage.id) == stage_id:
				return stage
	return null


func _on_start_requested() -> void:
	var selected_stage_is_complete := false
	if campaign_stage != null:
		selected_stage_is_complete = CampaignState.is_stage_complete(campaign_stage.id)
	var should_resume := (
		not _stage_selected_manually and (not _campaign_resume_loaded or selected_stage_is_complete)
	)
	if should_resume:
		_campaign_resume_loaded = true
		var resume_stage := campaign_map.next_available_stage()
		if resume_stage == null:
			campaign_map.open_map()
			return
		if resume_stage.id != campaign_stage.id and not _install_campaign_stage(resume_stage):
			return
	_stage_selected_manually = false
	if opening_cutscene != null and not CampaignState.has_seen_cutscene(opening_cutscene.id):
		cutscene_player.play_sequence(opening_cutscene)
		return
	_start_stage_intro_or_run()


func _start_stage_intro_or_run() -> void:
	if (
		campaign_stage != null
		and campaign_stage.intro_cutscene != null
		and not CampaignState.has_seen_cutscene(campaign_stage.intro_cutscene.id)
	):
		cutscene_player.play_sequence(campaign_stage.intro_cutscene)
		return
	start_run()


func _on_cutscene_finished(cutscene_id: StringName, _was_skipped: bool) -> void:
	if opening_cutscene != null and cutscene_id == opening_cutscene.id and state == State.MENU:
		_start_stage_intro_or_run()
	elif (
		campaign_stage != null
		and campaign_stage.intro_cutscene != null
		and cutscene_id == campaign_stage.intro_cutscene.id
		and state == State.MENU
	):
		start_run()
	elif (
		campaign_stage != null
		and campaign_stage.outro_cutscene != null
		and cutscene_id == campaign_stage.outro_cutscene.id
		and state == State.WIN
	):
		_campaign_outro_playing = false
		_campaign_outro_finished = true
		_finish_ending()


func _campaign_world_label(stage: CampaignStage) -> String:
	if campaign_map.campaign == null:
		return "CAMPAIGN STAGE"
	for world_index in campaign_map.campaign.worlds.size():
		var world: WorldDefinition = campaign_map.campaign.worlds[world_index]
		if stage in world.stages:
			return "WORLD %02d · %s" % [world_index + 1, world.display_name.to_upper()]
	return "CAMPAIGN STAGE"


func _campaign_mechanic_hint(stage: CampaignStage) -> String:
	if campaign_map.campaign == null:
		return ""
	var hints: Array[String] = [
		"WATCH THE SWINGING RELIQUARIES · Dash through the clear rhythm",
		"SLICK ICE · Keep moving to carry momentum across the frozen floor",
		"EMBER VENTS · Read the warning glow before crossing",
		"WARNING THORNS · Cross when the growth retracts",
		"TIDAL SURGES · Move during the lull between waves",
	]
	for world_index in campaign_map.campaign.worlds.size():
		var world: WorldDefinition = campaign_map.campaign.worlds[world_index]
		if stage in world.stages:
			return hints[world_index]
	return ""


func _character_sheet_summary() -> String:
	var lines: PackedStringArray = []
	lines.append("Level %d  ·  %d / %d XP" % [
		CampaignState.hero_level, CampaignState.hero_xp, CampaignState.xp_for_next_level()
	])
	lines.append("Might %d  ·  Vitality %d  ·  Agility %d" % [
		CampaignState.might, CampaignState.vitality, CampaignState.agility
	])
	var combat := _equipped_gear_bonuses()
	lines.append("Sword %d dmg  ·  %d max hearts  ·  %d dash charges" % [
		1 + CampaignState.hero_attack_bonus() + int(combat["attack"]),
		3 + CampaignState.hero_health_bonus() + int(combat["health"]),
		3 + CampaignState.hero_dash_bonus() + int(combat["dash"]),
	])
	lines.append("\nEQUIPPED")
	for slot in [&"weapon", &"armor", &"boots"]:
		var item_id := str(CampaignState.equipped_gear.get(String(slot), ""))
		var item := _gear_by_id(item_id)
		lines.append("%s · %s" % [String(slot).to_upper(), item.display_name if item else "Empty"])
	lines.append("\nRELIQUARY · %d / %d items found" % [
			CampaignState.gear_inventory.size(), GEAR_CATALOG.size()
		])
	if CampaignState.gear_inventory.is_empty():
		lines.append(
			"No relics found yet. Hounds may carry gear; Lords guarantee rare or better."
		)
	else:
		for gear_id in CampaignState.gear_inventory:
			var item := _gear_by_id(gear_id)
			if item != null:
				lines.append("· %s  —  %s" % [item.display_name, item.bonus_summary()])
	return "\n".join(lines)


func _gear_comparison(gear: GearDefinition) -> String:
	var equipped_id := str(CampaignState.equipped_gear.get(String(gear.slot_name()), ""))
	var current := _gear_by_id(equipped_id)
	var current_attack := current.attack_bonus if current != null else 0
	var current_health := current.health_bonus if current != null else 0
	var current_dash := current.dash_bonus if current != null else 0
	var comparison := "Damage %s%d · Hearts %s%d · Dash %s%d" % [
		"+" if gear.attack_bonus >= current_attack else "",
		gear.attack_bonus - current_attack,
		"+" if gear.health_bonus >= current_health else "",
		gear.health_bonus - current_health,
		"+" if gear.dash_bonus >= current_dash else "",
		gear.dash_bonus - current_dash,
	]
	if gear.dash_recharge_bonus > 0.0:
		comparison += " · %.0f%% faster recharge" % (gear.dash_recharge_bonus * 100.0)
	return comparison


func _character_gear_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for gear_id in CampaignState.gear_inventory:
		var item := _gear_by_id(gear_id)
		if item == null:
			continue
		var slot := String(item.slot_name())
		items.append({
			"id": String(item.id),
			"name": item.display_name,
			"slot": slot,
			"power": item.power,
			"rarity": item.rarity,
			"summary": item.bonus_summary(),
			"comparison": _gear_comparison(item),
			"equipped": str(CampaignState.equipped_gear.get(slot, "")) == String(item.id),
		})
	return items


func _refresh_character_sheet() -> void:
	hud.show_character_sheet(_character_sheet_summary(), _character_gear_items())


func _on_character_requested() -> void:
	if state != State.MENU:
		return
	hud.hide_panels()
	_refresh_character_sheet()


func _on_gear_equip_requested(gear_id: String) -> void:
	if state != State.MENU:
		return
	var item := _gear_by_id(gear_id)
	if item == null or not CampaignState.equip_gear(item):
		return
	_apply_hero_progression()
	audio.play("pickup")
	_refresh_character_sheet()


func _on_character_closed() -> void:
	if state == State.MENU:
		hud.show_start_panel(_best_text())


func _gear_by_id(gear_id: String) -> GearDefinition:
	for item: GearDefinition in GEAR_CATALOG:
		if String(item.id) == gear_id:
			return item
	return null


func _equipped_gear_bonuses() -> Dictionary:
	var bonuses := {"attack": 0, "health": 0, "dash": 0}
	for gear_id in CampaignState.equipped_gear.values():
		var item := _gear_by_id(str(gear_id))
		if item == null:
			continue
		bonuses["attack"] += item.attack_bonus
		bonuses["health"] += item.health_bonus
		bonuses["dash"] += item.dash_bonus
	return bonuses


func _apply_hero_progression() -> void:
	var gear := _equipped_gear_bonuses()
	player._set_max_hp(3 + CampaignState.hero_health_bonus() + int(gear["health"]))
	player.attack_damage = 1 + sharpen_level + CampaignState.hero_attack_bonus() + int(gear["attack"])
	player.dash_charges = 3 + CampaignState.hero_dash_bonus() + int(gear["dash"])
	player.set_sharpness(sharpen_level)
	hud.set_character_progress(
		CampaignState.hero_level,
		CampaignState.hero_xp,
		CampaignState.xp_for_next_level(),
		CampaignState.unspent_attribute_points
	)


func _notify_level_up(levels_gained: int) -> void:
	if levels_gained <= 0:
		return
	var unit := "point" if CampaignState.unspent_attribute_points == 1 else "points"
	hud.show_message(
		"LEVEL UP · %d · %d attribute %s to spend before the next run."
		% [CampaignState.hero_level, CampaignState.unspent_attribute_points, unit],
		3.0
	)


func _on_attribute_chosen(attribute: StringName) -> void:
	if not CampaignState.spend_attribute_point(attribute):
		return
	_apply_hero_progression()
	if CampaignState.unspent_attribute_points > 0:
		hud.show_attribute_choices(
			CampaignState.unspent_attribute_points,
			CampaignState.might,
			CampaignState.vitality,
			CampaignState.agility
		)
		return
	hud.hide_attribute_choices()
	get_tree().paused = false
	if _start_after_attributes:
		_start_after_attributes = false
		call_deferred("start_run")


func start_run() -> void:
	if test_stage == null and CampaignState.unspent_attribute_points > 0:
		_start_after_attributes = true
		state = State.MENU
		hud.hide_panels()
		hud.show_attribute_choices(
			CampaignState.unspent_attribute_points,
			CampaignState.might,
			CampaignState.vitality,
			CampaignState.agility
		)
		get_tree().paused = true
		return
	player.set_test_invincible(test_stage != null and test_invincible)
	if campaign_stage != null and test_stage == null:
		CampaignState.set_current_stage(campaign_stage.id)
	_hits_taken = 0
	_campaign_stage_marked = false
	_campaign_outro_playing = false
	_campaign_outro_finished = false
	get_viewport().gui_release_focus()
	_configure_run_seed()
	# A run can be started FROM the pause card, so every switch the pause turned
	# off has to be turned back on here rather than only in _set_paused(false).
	# Leaving them would start a run with the audio frozen and the HUD clocks
	# stopped, which looks like the game has hung.
	audio.set_paused(false)
	hud.set_time_frozen(false)
	hud.hide_pause_panel()
	# reset_player() restores `active`; it knows nothing about the pause flag,
	# and a run started from the pause card would freeze him on the spot.
	player.is_paused = false
	audio.play("click")
	_clear_container(enemies_node)
	_clear_container(pickups_node)
	_clear_container(rocks_node)

	souls_collected = 0
	clean_waves = 0
	_wave_hit_taken = false
	_last_bite_warning_msec = -1000
	_last_hazard_warning_msec = -1000
	_boss_checkpoint_unlocked = false
	run_time = 0.0
	_last_zone = -1
	_lord = null
	hud.set_boss(false)
	if test_stage == null:
		_runs_played += 1
		_save_best()
	director.reset()
	# The director is switched off on death; a run that never re-armed it would
	# be a corridor with no fight in it.
	director.active = true
	sharpen_level = 0
	_apply_hero_progression()
	_reset_shrines()

	_place_portal()
	level.set_exit_guidance(false)
	player.reset_player(PLAYER_SPAWN)
	player.set_legacy_mark(_wins > 0)
	for child in story_npcs_node.get_children():
		var npc := child as StoryNPC
		if npc != null:
			npc.reset_for_run()

	# Souls first: rubble avoids their halos, and it can only avoid pickups that
	# already exist. Swapping these two lines silently disables that rule.
	_spawn_souls()
	_spawn_rocks()
	# No hounds at the start: the first arena spawns them. The corridor is the
	# rest, and the opening seconds are the only place the player can learn the
	# controls without being bitten.
	state = State.PLAYING
	if biome_definition != null and biome_definition.music != null:
		audio.play_music_stream(biome_definition.music)
	else:
		audio.play_music("chase")
	hud.hide_panels()
	hud.set_souls(souls_collected, souls_required)
	hud.set_time(0.0)
	if _lord != null and is_instance_valid(_lord):
		hud.set_boss_fraction(_lord.health_fraction())

	hud.set_objective("Reach the first arena")
	hud.set_wave(
		director.wave_index,
		director.total_waves(),
		director.current_wave_name(),
		0,
		director.arena_index + 1
	)
	var run_label := "Run %08d" % _active_seed
	if test_stage != null:
		run_label = "TEST · " + run_label
		if test_invincible:
			run_label += " · INVINCIBLE"
	if HUD.daily_challenge:
		run_label = ("TEST · " if test_stage != null else "") + "Daily %08d" % _active_seed
	if HUD.hard_mode:
		run_label += " · Relentless"
	if HUD.story_assist:
		run_label += " · Story assist"
	if campaign_stage != null:
		var world_label := _campaign_world_label(campaign_stage)
		run_label = "%s · %s · %s" % [world_label, campaign_stage.title, run_label]
		hud.show_chapter_title(
			world_label,
			("BOSS · " if campaign_stage.boss_stage else "") + campaign_stage.title,
			_campaign_mechanic_hint(campaign_stage)
		)
	hud.show_message(
		run_label + " · " + dialogue_catalog.text("run.start", "The sea remembers."), 3.0
	)
	if HUD.tutorial_tips and _runs_played == 1:
		get_tree().create_timer(3.2).timeout.connect(
			func() -> void:
				if state == State.PLAYING:
					(
						hud
						. show_message(
							"Combat tip: watch for the hound's eye-flare, then dash away or hold brace.",
							4.5
						)
					)
		)
	var regional_tip := level.mechanic_tip()
	var region_tip_flag := StringName(
		"seen_region_tip:%d" % floori(float(level.route_profile) / 5.0)
	)
	if (
		HUD.tutorial_tips
		and not regional_tip.is_empty()
		and not CampaignState.has_flag(region_tip_flag)
	):
		get_tree().create_timer(5.2).timeout.connect(
			func() -> void:
				if state == State.PLAYING:
					hud.show_message(regional_tip, 4.5)
					CampaignState.add_flag(region_tip_flag)
		)


func _configure_run_seed() -> void:
	if HUD.daily_challenge:
		var date := Time.get_date_dict_from_system()
		_active_seed = int(date["year"]) * 10000 + int(date["month"]) * 100 + int(date["day"])
	else:
		_rng.randomize()
		_active_seed = _rng.randi()
	_rng.seed = _active_seed
	# Enemies and a few effects use the global RNG; resetting both generators
	# makes a daily run reproducible, not merely its pickup placements.
	seed(_active_seed)


func _retry_boss_checkpoint() -> void:
	## A boss loss retries the final encounter in-place: retain souls and shrine
	## choice, restore the player, and make the gate lit again. R still restarts
	## the complete run when the player wants the full challenge.
	if state != State.DEAD or not _boss_checkpoint_unlocked:
		return
	_clear_container(enemies_node)
	_lord = null
	director.active = false
	state = State.PLAYING
	player.is_paused = false
	player.reset_player(
		Vector3(
			PORTAL_POSITION.x - 4.2, level.ground_height_at(PORTAL_POSITION.x - 4.2), Level.PLAY_Z
		)
	)
	player.attack_damage = (
		1 + sharpen_level + CampaignState.hero_attack_bonus()
		+ int(_equipped_gear_bonuses()["attack"])
	)
	player.set_sharpness(sharpen_level)
	portal.set_lit()
	hud.set_objective("Reach the lit gate")
	hud.set_boss(false)
	hud.hide_panels()
	hud.set_time_frozen(false)
	audio.set_paused(false)
	audio.play_music("lord")
	hud.show_message("Lord's arena retry · " + dialogue_catalog.text("run.retry"), 3.0)


func _reset_shrines() -> void:
	## Every shrine offers both altars, every run. Rotating the offer would make
	## the choice a lottery on the level's order rather than a decision about the
	## fight ahead - and the whole point of the shrine is that the player, not
	## the layout, picks cost over quality.
	for child in shrines_node.get_children():
		var shrine := child as Shrine
		if shrine != null:
			shrine.reset()


func _place_portal() -> void:
	## The portal stands on whatever solid it was authored over, so moving the
	## platform moves the portal with it.
	var ground: float = level.ground_height_at(PORTAL_POSITION.x)
	portal.global_position = PORTAL_POSITION + Vector3(0.0, ground, 0.0)
	portal.set_closed()


func _on_player_footstep(at: Vector3) -> void:
	if HUD.reduced_particles:
		return
	if level == null:
		return
	var zone := level.zone_at(at.x)
	var print_mesh := SphereMesh.new()
	print_mesh.radius = 0.09
	print_mesh.height = 0.04
	var print_material := StandardMaterial3D.new()
	print_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	print_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	print_material.albedo_color = Color(0.06, 0.075, 0.09, 0.2)
	var footprint := MeshInstance3D.new()
	footprint.name = "FadingFootprint"
	footprint.mesh = print_mesh
	footprint.material_override = print_material
	footprint.scale = Vector3(1.0, 0.25, 0.62)
	footprint.position = Vector3(at.x, level.ground_height_at(at.x) + 0.018, at.z + 0.12)
	footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	level.add_child(footprint)
	var print_fade := create_tween()
	print_fade.tween_interval(1.0)
	print_fade.tween_property(print_material, "albedo_color:a", 0.0, 4.0)
	print_fade.tween_callback(footprint.queue_free)
	var tints: Array[Color] = [
		Color(0.56, 0.59, 0.66, 0.72),
		Color(0.56, 0.78, 0.9, 0.72),
		Color(0.72, 0.52, 0.32, 0.74),
		Color(0.26, 0.62, 0.68, 0.68),
	]
	var puff := CPUParticles3D.new()
	puff.name = "FootstepSurface_%d" % zone
	puff.one_shot = true
	puff.explosiveness = 0.85
	puff.amount = 7 if zone != 3 else 9
	puff.lifetime = 0.42 if zone != 1 else 0.62
	puff.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puff.emission_sphere_radius = 0.055
	puff.direction = Vector3(0.0, 0.8, 0.0)
	puff.spread = 68.0
	puff.initial_velocity_min = 0.18
	puff.initial_velocity_max = 0.72 if zone != 3 else 0.95
	puff.gravity = Vector3(0.0, -0.72 if zone != 1 else -0.12, 0.0)
	puff.scale_amount_min = 0.55
	puff.scale_amount_max = 1.25
	var fleck := SphereMesh.new()
	fleck.radius = 0.035
	fleck.height = 0.07
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tints[zone]
	material.emission_enabled = true
	material.emission = Color(tints[zone].r, tints[zone].g, tints[zone].b) * 0.18
	fleck.material = material
	puff.mesh = fleck
	level.add_child(puff)
	puff.global_position = Vector3(at.x, level.ground_height_at(at.x) + 0.035, at.z)
	puff.emitting = true
	get_tree().create_timer(0.8).timeout.connect(puff.queue_free)


func _spawn_cold_breath() -> void:
	if HUD.reduced_particles:
		return
	var breath := CPUParticles3D.new()
	breath.name = "ColdBreathWisp"
	breath.one_shot = true
	breath.explosiveness = 1.0
	breath.amount = 5
	breath.lifetime = 0.82
	breath.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	breath.emission_sphere_radius = 0.035
	breath.direction = Vector3(signf(player.velocity.x) * 0.16, 0.42, 0.0)
	breath.spread = 24.0
	breath.initial_velocity_min = 0.06
	breath.initial_velocity_max = 0.18
	breath.gravity = Vector3(0.0, 0.04, 0.0)
	breath.scale_amount_min = 0.45
	breath.scale_amount_max = 1.1
	var mist := SphereMesh.new()
	mist.radius = 0.07
	mist.height = 0.12
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.66, 0.82, 0.95, 0.2)
	mist.material = material
	breath.mesh = mist
	level.add_child(breath)
	breath.global_position = player.global_position + Vector3(0.18, 1.35, 0.16)
	breath.emitting = true
	get_tree().create_timer(1.0).timeout.connect(breath.queue_free)


func _spawn_water_splash() -> void:
	if HUD.reduced_particles:
		return
	var splash := CPUParticles3D.new()
	splash.name = "WaterDeathSplash"
	splash.one_shot = true
	splash.explosiveness = 1.0
	splash.amount = 26
	splash.lifetime = 0.62
	splash.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	splash.emission_sphere_radius = 0.28
	splash.direction = Vector3(0.0, 1.0, 0.0)
	splash.spread = 155.0
	splash.initial_velocity_min = 1.4
	splash.initial_velocity_max = 4.0
	splash.gravity = Vector3(0.0, -7.0, 0.0)
	splash.scale_amount_min = 0.025
	splash.scale_amount_max = 0.085
	var droplet := SphereMesh.new()
	droplet.radius = 0.05
	droplet.height = 0.1
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.22, 0.78, 0.9, 0.88)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(0.08, 0.48, 0.66)
	droplet.material = material
	splash.mesh = droplet
	level.add_child(splash)
	splash.global_position = Vector3(
		player.global_position.x, Level.FALL_Y, player.global_position.z
	)
	splash.emitting = true
	get_tree().create_timer(0.9).timeout.connect(splash.queue_free)
	var ripple := MeshInstance3D.new()
	ripple.name = "WaterImpactRipple"
	var ripple_mesh := TorusMesh.new()
	ripple_mesh.inner_radius = 0.2
	ripple_mesh.outer_radius = 0.24
	ripple.mesh = ripple_mesh
	var ripple_material := StandardMaterial3D.new()
	ripple_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ripple_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ripple_material.albedo_color = Color(0.26, 0.82, 0.92, 0.65)
	ripple_material.emission_enabled = true
	ripple_material.emission = Color(0.08, 0.5, 0.65)
	ripple.material_override = ripple_material
	level.add_child(ripple)
	ripple.global_position = Vector3(
		player.global_position.x, Level.FALL_Y + 0.015, player.global_position.z
	)
	var ripple_tween := create_tween()
	ripple_tween.parallel().tween_property(ripple, "scale", Vector3(5.0, 1.0, 5.0), 0.62)
	ripple_tween.parallel().tween_property(ripple, "transparency", 1.0, 0.62)
	ripple_tween.tween_callback(ripple.queue_free)


func _on_fell_out_of_level() -> void:
	## Continuous causeways prevent ordinary falls. If physics ever drops the
	## player through one, restore them to the nearest route height without harm.
	if state != State.PLAYING:
		return
	hud.show_message("You catch your footing and scramble back onto the path.", 1.4)
	_spawn_water_splash()
	if camera_rig != null:
		camera_rig.add_shake(0.25)
	player.recover_from_fall(level.ground_height_at(player.global_position.x))


func _on_vaulted() -> void:
	## Air going up. The roll already owns the low whoosh, so the leap must be
	## a different sound entirely or the two most different verbs in the game
	## sound identical.
	audio.play("leap")
	if camera_rig != null:
		camera_rig.add_shake(0.5)
	hud.show_message("Vaulted!", 0.9)


func _on_smote() -> void:
	## Steel on hide, not a body taking a blow: the swing has its own voice now
	## so a fight is legible with your eyes on the hound instead of the bar.
	_trigger_arena_pulse(player.global_position.x)
	audio.play("sword")
	if camera_rig != null:
		camera_rig.add_shake(0.45)


func _on_brace_absorbed() -> void:
	player.play_brace_flash()
	audio.play("hit")
	hud.show_message("Braced!", 0.8)
	if camera_rig != null:
		camera_rig.add_shake(0.3)


func _react_lights_to_impact(origin: Vector3) -> void:
	for light in get_tree().get_nodes_in_group("reactive_lights"):
		if light.has_method("react_to_combat"):
			light.react_to_combat(origin)


func _trigger_arena_pulse(origin_x: float) -> void:
	## Make the nearest rune boundary answer a combat impact with a restrained
	## outward pulse. It is a visual-only tween on the floor ornament.
	var closest: MeshInstance3D = null
	var nearest_distance := 8.0
	for node in get_tree().get_nodes_in_group("arena_marks"):
		var ring := node as MeshInstance3D
		if ring == null:
			continue
		var distance := absf(ring.global_position.x - origin_x)
		if distance < nearest_distance:
			nearest_distance = distance
			closest = ring
	if closest == null:
		return
	var tween := create_tween()
	(
		tween
		. tween_property(closest, "scale", Vector3.ONE * 1.09, 0.12)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_OUT)
	)
	tween.tween_property(closest, "scale", Vector3.ONE, 0.32).set_trans(Tween.TRANS_SINE).set_ease(
		Tween.EASE_IN_OUT
	)


func _on_health_changed(current: int, _maximum: int) -> void:
	if vignette == null:
		return
	var target := Color(1.0, 0.48, 0.52, 0.88) if current <= 1 else Color(1.0, 1.0, 1.0, 0.72)
	if HUD.reduced_flashes:
		vignette.modulate = target
		return
	var tween := create_tween()
	tween.tween_property(vignette, "modulate", target, 0.28).set_trans(Tween.TRANS_SINE)


func _on_player_hit() -> void:
	_hits_taken += 1
	_rumble(0.45, 0.8, 0.18)
	if director != null and not director.waiting_for_arena:
		_wave_hit_taken = true
	_react_lights_to_impact(player.global_position)
	_trigger_arena_pulse(player.global_position.x)
	audio.play("hit")
	if camera_rig != null:
		camera_rig.add_shake(0.9)
	hud.show_message(dialogue_catalog.text("run.caught"), 1.2)


func _rumble(weak: float, strong: float, duration: float) -> void:
	if not HUD.controller_vibration or HUD.reduced_motion:
		return
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, weak, strong, duration)


func _on_player_died() -> void:
	state = State.DEAD
	hud.set_objective("")
	hud.flash_end_transition(Color(0.7, 0.19, 0.24))
	# The fight stops with him. Without this a live arena keeps spawning hounds
	# behind the death panel, and a restart inherits them.
	director.active = false
	# Let the lose sting land in silence, then the calm bed comes back under the
	# panel so the end screen is not a dead room.
	audio.stop_music()
	audio.play("lose")
	if camera_rig != null:
		camera_rig.add_shake(1.4)
	_freeze_enemies()
	if test_stage == null:
		if souls_collected > _best_souls:
			_best_souls = souls_collected
		_save_best()
	hud.set_best(_best_text())
	# Let the death animation play before the panel covers the shelf.
	await get_tree().create_timer(death_panel_delay).timeout
	if state != State.DEAD:
		return
	# `%` binds tighter than `+`, so it applied to the SECOND string only - which
	# has no format specifiers - and the engine refused with "not all arguments
	# converted during string formatting". The concat has to be one expression
	# before the operator sees it.
	var death_footer := "Press R or click below for a new floor."
	if _boss_checkpoint_unlocked:
		death_footer += "\nPress B to retry the Lord's arena with your current build."
	_pending_dead_stats = (
		(
			"The hounds took you.\nSouls carried:  %d\nClean rooms:  %d\nHits taken:  %d\n"
			+ "Time:  %s\nSeed:  %08d\n\n%s\n\n%s"
		)
		% [
			souls_collected,
			clean_waves,
			_hits_taken,
			_format_time(run_time),
			_active_seed,
			_best_text(),
			death_footer
		]
	)
	hud.show_dead_panel(_pending_dead_stats)
	audio.play_music("menu")


func _on_portal_entered() -> void:
	## Only an OPEN gate ends the run. A lit one summons; a shut one is scenery.
	if state != State.PLAYING or not portal.is_open:
		return
	state = State.WIN
	hud.set_objective("")
	hud.flash_end_transition(Color(0.28, 0.75, 0.93))
	audio.stop_music()
	audio.play("win")
	if test_stage == null:
		_wins += 1
		if _best_time <= 0.0 or run_time < _best_time:
			_best_time = run_time
		if souls_collected > _best_souls:
			_best_souls = souls_collected
		_save_best()
	player.active = false
	_freeze_enemies()
	hud.set_best(_best_text())
	var outcome_line := "Every room held, and the Lord is down."
	if campaign_stage != null and not campaign_stage.boss_stage:
		outcome_line = "Stage cleared: %s." % campaign_stage.title
	var stage_mark := "CLEARED"
	if clean_waves >= director.total_waves():
		stage_mark = "CLEAN"
	if _hits_taken == 0:
		stage_mark = "PERFECT"
	var stats := (
		(
			# No instruction line: the button is right there wearing its own key.
			# "Press R or click below" told the player to do the thing the visible
			# control already invites, and "Blade sharpened: yes" read like a debug
			# dump rather than a result. The sharpening now only appears when it
			# happened, which also makes it mean something.
			outcome_line
			+ "\n"
			+ '"I run to the rock, and the rock was a-crying."\n\n'
			+ "Time:  %s\nSouls carried:  %d\nClean rooms:  %d\nSeed:  %08d\n"
			+ "Runs played:  %d\n\n%s%s%s\nStage mark: %s · Hits taken: %d"
		)
		% [
			_format_time(run_time),
			souls_collected,
			clean_waves,
			_active_seed,
			_runs_played,
			_best_text(),
			"",
			"\n\nYou leave this floor sharper than you found it." if sharpen_level > 0 else "",
			stage_mark,
			_hits_taken
		]
	)
	_pending_win_stats = stats
	if test_stage != null:
		_finish_ending()
		return
	if campaign_stage != null and not campaign_stage.boss_stage:
		if campaign_stage.outro_cutscene != null:
			_campaign_outro_playing = true
			cutscene_player.play_sequence(campaign_stage.outro_cutscene)
			if not cutscene_player.is_playing():
				_campaign_outro_playing = false
				_finish_ending()
		else:
			_finish_ending()
		return
	# Intermediate world bosses get their own chapter outro, then the story
	# moves straight into the next world's arrival. Reserve the long epilogue
	# for the final campaign boss.
	if campaign_stage != null and campaign_stage.boss_stage:
		if campaign_map.next_stage_after(campaign_stage) != null:
			_finish_ending()
			return
	hud.begin_ending(dialogue_catalog.lines("ending.epilogue"))


func _finish_ending() -> void:
	if state != State.WIN:
		return
	if test_stage != null:
		## A Godot test run proves the selected stage but never advances or writes
		## campaign unlocks, medals, or best-run records.
		hud.show_win_panel(_pending_win_stats, true)
		return
	if (
		campaign_stage != null
		and campaign_stage.boss_stage
		and campaign_stage.outro_cutscene != null
		and not _campaign_outro_playing
		and not _campaign_outro_finished
	):
		_campaign_outro_playing = true
		cutscene_player.play_sequence(campaign_stage.outro_cutscene)
		if cutscene_player.is_playing():
			return
		_campaign_outro_playing = false
	if campaign_stage != null and not _campaign_stage_marked:
		var stage_xp := 125 if campaign_stage.boss_stage else 45
		var levels_gained := CampaignState.award_hero_xp(stage_xp)
		_apply_hero_progression()
		_notify_level_up(levels_gained)
		CampaignState.record_stage_result(
			campaign_stage.id, run_time, clean_waves, director.total_waves(), _hits_taken
		)
		CampaignState.complete_stage(campaign_stage.id, campaign_stage.grant_flags)
		_campaign_stage_marked = true
		var next_stage := campaign_map.next_stage_after(campaign_stage)
		if next_stage != null:
			call_deferred("_advance_campaign_stage", next_stage)
			return
	var allow_replay := (
		campaign_stage == null or not CampaignState.is_stage_complete(campaign_stage.id)
	)
	hud.show_win_panel(_pending_win_stats, allow_replay)


func _advance_campaign_stage(next_stage: CampaignStage) -> void:
	## Keep progression automatic within a world; use the map as a travel hub
	## after a world boss, before the next world's opening stage.
	if state != State.WIN or next_stage == null:
		return
	if (
		campaign_stage != null
		and campaign_stage.boss_stage
		and (
			campaign_map.world_index_for_stage(campaign_stage)
			!= campaign_map.world_index_for_stage(next_stage)
		)
	):
		# Once the prior world is complete, leave WIN before opening the travel
		# map so selecting the next world's intro can hand off into a new run.
		state = State.MENU
		player.active = false
		hud.hide_panels()
		campaign_map.open_map_for_stage(next_stage)
		return
	_on_campaign_stage_selected(next_stage)


func _on_pickup_collected(pickup: Pickup) -> void:
	if state != State.PLAYING:
		return
	if pickup.kind == Pickup.Kind.SOUL:
		souls_collected += 1
		audio.play("pickup")
		hud.set_souls(souls_collected, souls_required)
		# Souls no longer open the gate. They are the currency for the shrine
		# between arenas - the gate opens when the last wave falls, so the goal
		# of the level and its climax are the same moment.
		hud.show_message("Soul: %d" % souls_collected, 1.2)
	elif pickup.kind == Pickup.Kind.HEART:
		player.heal(1)
		audio.play("heart")
		hud.show_message("A heart! You feel stronger.", 1.5)
	elif pickup.kind == Pickup.Kind.GEAR and pickup.gear != null:
		var item := pickup.gear
		var improved := CampaignState.acquire_gear(item)
		_apply_hero_progression()
		audio.play("pickup")
		var summary := item.bonus_summary()
		if improved:
			hud.show_message("EQUIPPED · %s · %s" % [item.display_name, summary], 3.0)
		else:
			hud.show_message("FOUND · %s · stored in your reliquary" % item.display_name, 2.5)


func _start_soft_title_transition() -> void:
	if vignette == null:
		return
	var color := vignette.modulate
	color.a = 1.0
	vignette.modulate = color
	var tween := create_tween()
	tween.tween_property(vignette, "modulate:a", 0.72, 2.4).set_trans(Tween.TRANS_SINE).set_ease(
		Tween.EASE_OUT
	)


func _on_wave_started(index: int, total: int, hounds: int) -> void:
	if state != State.PLAYING:
		return
	audio.play("portal")
	if camera_rig != null:
		camera_rig.add_shake(0.4)
	_wave_hit_taken = false
	hud.set_objective("Defeat the hounds")
	var wave_name: String = director.current_wave_name()
	var wave_notice := "Wave %d of %d - %s\n%d hounds" % [index + 1, total, wave_name, hounds]
	if _current_arena_has_reliquary():
		wave_notice += " · watch the reliquary pulse before it crosses"
	if index == total - 1:
		wave_notice += " · plated bruiser"
	hud.show_message(wave_notice, 2.8)


func _current_arena_has_reliquary() -> bool:
	if level == null or director == null or director.arena_index < 0:
		return false
	var arenas := level.get_node_or_null("Arenas") as Node3D
	if arenas == null or director.arena_index >= arenas.get_child_count():
		return false
	var arena_x: float = arenas.get_child(director.arena_index).global_position.x
	for point in level.arena_hazard_positions:
		if absf(point.x - arena_x) <= 6.0:
			return true
	return false


func _on_wave_cleared(index: int, total: int) -> void:
	if state != State.PLAYING:
		return
	audio.play("win")
	var clean_bonus := not _wave_hit_taken
	if clean_bonus:
		clean_waves += 1
		souls_collected += 1
		hud.set_souls(souls_collected, souls_required)
	if index >= total - 1:
		return
	hud.set_objective("Travel to the next arena")
	# A rest, deliberately. The corridor between arenas is where the pressure
	# drops: without it the wave lengths would be one long climb and the arc
	# would have no valley to climb out of.
	var memory_keys: Array[String] = ["memory.bell", "memory.rope", "memory.choice"]
	var memory := dialogue_catalog.text(memory_keys[index]) if index < memory_keys.size() else ""
	var clear_notice := memory if not memory.is_empty() else "The next room waits ahead."
	if clean_bonus:
		clear_notice += " · clean room +1 soul"
	hud.show_message(clear_notice, 3.0)


func _on_all_waves_cleared() -> void:
	## Regular campaign stages open the way onward after their waves. The
	## world-ending boss stage keeps the three-state gate: lit summons the Lord,
	## and only his defeat opens it for the final exit.
	if state != State.PLAYING:
		return
	if campaign_stage != null and not campaign_stage.boss_stage:
		level.set_exit_guidance(true)
		hud.set_objective("Exit through the open gate")
		hud.show_message("Exit through the open gate →", 3.5)
		portal.open_portal()
		return
	portal.set_lit()
	hud.set_objective("Reach the lit gate")
	audio.play("portal")
	if camera_rig != null:
		camera_rig.add_shake(0.6)
	hud.show_message(dialogue_catalog.text("gate.lit"), 3.5)


func _on_gate_reached() -> void:
	## Standing in the lit gate calls him out. It does not end the run.
	if state != State.PLAYING or _lord != null:
		return
	if not portal.is_lit:
		return
	_summon_lord()


func _summon_lord() -> void:
	var lord := LordScene.instantiate() as Lord
	if lord == null:
		return
	_boss_checkpoint_unlocked = true
	_lord = lord
	# He arrives at the far end of the gate arena, on the floor the level
	# authored - not at a hardcoded height.
	var spawn_x: float = PORTAL_POSITION.x + Lord.SPAWN_OFFSET_X
	# ADD FIRST, THEN PLACE. `global_position` is derived from the parent's
	# transform, so setting it on a node that is not in the tree is a no-op:
	# the engine logs "!is_inside_tree()" and returns Transform3D(), and he
	# then appears wherever the scene's own origin is - hard against the player,
	# which is why the boss met you already inside his own bite range.
	lord.position = Vector3(spawn_x, level.ground_height_at(spawn_x) + 0.05, Level.PLAY_Z)
	lord.target = player
	lord.defeated.connect(_on_lord_defeated)
	lord.summoned.connect(_on_lord_summoned)
	# NOT connected to _on_hound_killed: the Lord is not a soul payout. His death
	# pays out a soul AND opens the gate, and 14 hp at a soul a kill made the
	# purse grow fastest for the one fight that is the point of the run.
	enemies_node.add_child(lord)
	if camera_rig != null:
		camera_rig.focus_lord()
	hud.set_boss(true, campaign_stage.title if campaign_stage != null else "THE LORD")
	hud.set_objective("Defeat the Lord")
	portal.set_closed()
	audio.play("hit")
	if camera_rig != null:
		camera_rig.add_shake(2.4)
	audio.play("lord")
	audio.play_music("lord")
	hud.show_message(dialogue_catalog.text("lord.arrival"), 4.2)


func _on_lord_summoned() -> void:
	_rumble(0.7, 1.0, 0.45)
	if camera_rig != null:
		camera_rig.add_shake(1.6)
	hud.show_message(dialogue_catalog.text("lord.summons"), 2.2)


func _on_lord_defeated() -> void:
	## Bosses guarantee a rare-or-better gear drop at the gate approach.
	_rumble(0.35, 0.75, 0.28)
	if test_stage == null and _lord != null and is_instance_valid(_lord):
		_spawn_gear_pickup(_lord.global_position, true)
	_lord = null
	hud.set_boss(false)
	audio.play_music("chase")
	hud.set_objective("Exit through the open gate")
	level.set_exit_guidance(true)
	portal.open_portal()
	audio.play("portal")
	if camera_rig != null:
		camera_rig.add_shake(1.0)
	hud.show_message(dialogue_catalog.text("lord.defeated"), 3.5)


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
	var spots: Array = level.soul_spots.duplicate()
	spots.shuffle()

	# One per ZONE first, so no run can finish without crossing all four
	# palettes — with twelve screens, one per screen would be 25 souls' worth of
	# route for five souls and the pick would be arbitrary.
	var chosen: Array = []
	for zone in 4:
		for spot in spots:
			var x: float = (spot as Vector3).x
			if level.zone_at(x) == zone and not chosen.has(spot):
				chosen.append(spot)
				break

	# Guarantee the optional stepping-stone route its reward. This replaces no
	# authored spot and leaves the main running jump available as the fast line.
	var route_marker := level.get_node_or_null("SoulSpots/OptionalRouteSoul") as Marker3D
	if route_marker != null and not chosen.has(route_marker.position):
		chosen.append(route_marker.position)

	# Then fill up to souls_required from whatever is left.
	for spot in spots:
		if chosen.size() >= souls_required:
			break
		if not chosen.has(spot):
			chosen.append(spot)

	for spot in chosen:
		_spawn_pickup(Pickup.Kind.SOUL, spot)

	for i in heart_count:
		if i < level.heart_spots.size():
			_spawn_pickup(Pickup.Kind.HEART, level.heart_spots[i])


func _spawn_pickup(kind: Pickup.Kind, pos: Vector3, gear: GearDefinition = null) -> void:
	var pickup := PickupScene.instantiate() as Pickup
	pickup.kind = kind
	pickup.gear = gear
	pickup.position = pos
	pickup.collected.connect(_on_pickup_collected)
	pickups_node.add_child(pickup)


func _spawn_gear_pickup(at: Vector3, boss_drop: bool = false) -> void:
	var candidates: Array[GearDefinition] = []
	var total_weight := 0
	for item: GearDefinition in GEAR_CATALOG:
		if boss_drop and item.rarity == 0:
			continue
		candidates.append(item)
		total_weight += _gear_drop_weight(item, boss_drop)
	if candidates.is_empty() or total_weight <= 0:
		return
	var roll := _rng.randi_range(1, total_weight)
	for item: GearDefinition in candidates:
		roll -= _gear_drop_weight(item, boss_drop)
		if roll <= 0:
			_spawn_pickup(Pickup.Kind.GEAR, at + Vector3(0.0, 0.3, 0.0), item)
			return


func _gear_drop_weight(item: GearDefinition, boss_drop: bool) -> int:
	match item.rarity:
		0: return 0 if boss_drop else 72
		1: return 25 if boss_drop else 24
		2: return 8 if boss_drop else 4
	return 0


func _on_shrine_armed() -> void:
	audio.play("arm")


func _on_shrine_purchase(kind: int, cost: int) -> void:
	## Standing at an altar ARMS it; E commits. Walking past must never spend a
	## soul - that version bought things the player had not chosen, which is the
	## worst kind of defect because it takes a decision away and turns the
	## currency into a hazard.
	if state != State.PLAYING:
		return
	var shrine: Shrine = _shrine_near(player.global_position)
	if shrine == null or not shrine.available:
		return

	if kind == Shrine.Purchase.MEND:
		if player.current_hp >= player.max_hp:
			_refuse_purchase("No wounds to mend. Keep the souls.")
			return
		if souls_collected < cost:
			_refuse_purchase("Mend needs %d souls.  %d / %d" % [cost, souls_collected, cost])
			return
		souls_collected -= cost
		player.heal(1)
		hud.set_health(player.current_hp, player.max_hp)
		hud.show_message("The ankh takes %d souls. A heart returns." % cost, 2.6)
	else:
		if sharpen_level >= max_sharpen_level:
			_refuse_purchase("The blade will take no more edge.")
			return
		if souls_collected < cost:
			_refuse_purchase("Sharpen needs %d souls.  %d / %d" % [cost, souls_collected, cost])
			return
		souls_collected -= cost
		sharpen_level += 1
		player.attack_damage = (
			1 + sharpen_level + CampaignState.hero_attack_bonus()
			+ int(_equipped_gear_bonuses()["attack"])
		)
		player.set_sharpness(sharpen_level)
		hud.show_message("The edge takes. A hound dies in one blow now.", 2.8)

	shrine.spend()
	audio.play("pickup")
	hud.set_souls(souls_collected, souls_required)


func _shrine_near(at: Vector3) -> Shrine:
	## Nearest shrine, or null. The reach test now lives in Shrine.arm(); this
	## only decides WHICH shrine to ask, so a corridor with two shrines in it
	## cannot arm both.
	var best: Shrine = null
	var best_distance: float = SHRINE_REACH
	for child in shrines_node.get_children():
		var shrine := child as Shrine
		if shrine == null:
			continue
		var d: float = shrine.global_position.distance_to(at)
		if d < best_distance:
			best_distance = d
			best = shrine
	return best


func _story_npc_near(at: Vector3) -> StoryNPC:
	## Nearest NPC in speaking distance. NPCs take E priority over shrines only
	## while their own visible LISTEN prompt is available.
	var best: StoryNPC = null
	var best_distance: float = 2.8
	for child in story_npcs_node.get_children():
		var npc := child as StoryNPC
		if npc == null or not npc.can_talk(at):
			continue
		var distance: float = npc.global_position.distance_to(at)
		if distance < best_distance:
			best = npc
			best_distance = distance
	return best


func _on_npc_dialogue(conversation_id: String) -> void:
	if state != State.PLAYING:
		return
	var lines := dialogue_catalog.lines(conversation_id)
	if lines.is_empty():
		hud.show_message("No dialogue found: %s" % conversation_id, 2.0)
		return
	_set_paused(true)
	hud.hide_pause_panel()
	hud.begin_conversation(lines)


func _on_conversation_finished() -> void:
	if state == State.PAUSED:
		_set_paused(false)


func _refuse_purchase(text: String) -> void:
	## A refused purchase must not burn the shrine: the player has to be able to
	## walk away, collect the difference, and come back.
	hud.show_message(text, 2.2)
	audio.play("hit")


func _connect_regional_hazard_warnings() -> void:
	for child in level.get_children():
		var hazard := child as RegionalHazard
		if hazard == null or hazard.warning_started.is_connected(_on_regional_hazard_warning):
			continue
		hazard.warning_started.connect(_on_regional_hazard_warning)


func _on_regional_hazard_warning(world_position: Vector3) -> void:
	## The environmental warning reinforces the glow, but only when the player
	## is close enough for it to matter. Throttle simultaneous hazard cycles.
	if absf(world_position.x - player.global_position.x) > 12.0:
		return
	var now := Time.get_ticks_msec()
	if now - _last_hazard_warning_msec < 650:
		return
	_last_hazard_warning_msec = now
	audio.play("hazard_warning")


func _on_bite_telegraph_started() -> void:
	## Add a restrained sound cue to the existing eye flare and floor ring.
	## Throttle overlapping hounds so a pack stays legible instead of noisy.
	var now := Time.get_ticks_msec()
	if now - _last_bite_warning_msec < 420:
		return
	_last_bite_warning_msec = now
	audio.play("bite_warning")


func _on_hound_killed(_hound: Enemy) -> void:
	if state != State.PLAYING:
		return
	## Kills now advance a persistent character profile in campaign play.
	if test_stage == null:
		var levels_gained := CampaignState.award_hero_xp(15)
		_apply_hero_progression()
		_notify_level_up(levels_gained)
		if _rng.randf() < 0.09:
			_spawn_gear_pickup(_hound.global_position)
	## A kill is worth a soul. This fuses the two loops that used to be separate:
	## you no longer collect souls by running around hounds, you collect them by
	## fighting them - and spend them at the shrine before the next arena.
	souls_collected += souls_per_kill
	# Two sounds, deliberately: the BODY falling under the CHIME of the soul it
	# just paid out. The chime alone made a kill sound like picking up a coin;
	# the death has to be audible or a fight reads as arithmetic.
	audio.play("kill")
	audio.play("pickup")
	_rumble(0.12, 0.28, 0.08)
	hud.set_souls(souls_collected, souls_required)
	if camera_rig != null:
		camera_rig.add_shake(0.15)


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
	# The run key. It does not belong in VERB_KEYS: those are one-shot verbs
	# with cooldowns, and this is a held pace with no animation window. Ctrl and
	# not Shift, because Shift already dashes and one key may not do two things.
	_add_key_action("run", [KEY_CTRL])
	_add_key_action("interact", [KEY_E])
	_add_key_action("menu_accept", [])
	_add_key_action("pause", [])
	# Standard gamepad layout: left stick moves; face buttons handle jump,
	# dash, attack, and interact; shoulders handle leap and brace.
	_add_joy_motion_action("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joy_motion_action("move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_joy_button_action("jump", JOY_BUTTON_A)
	_add_joy_button_action("menu_accept", JOY_BUTTON_A)
	_add_joy_button_action("pause", JOY_BUTTON_START)
	_add_joy_button_action("dash", JOY_BUTTON_B)
	_add_joy_button_action("attack", JOY_BUTTON_X)
	_add_joy_button_action("interact", JOY_BUTTON_Y)
	_add_joy_button_action("leap", JOY_BUTTON_LEFT_SHOULDER)
	_add_joy_button_action("brace", JOY_BUTTON_RIGHT_SHOULDER)
	_add_joy_motion_action("run", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_joy_motion_action("sheath", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	# The verb keys come from the player's own table, so the action map and the
	# player's physical-key fallback cannot drift apart.
	for action: String in Player.VERB_KEYS:
		_add_key_action(action, [Player.VERB_KEYS[action]])
	# Gameplay verbs, one per animation. This table and the bindings above must
	# agree: the old table still said "LMB / Space dash", which is how a single
	# space press ended up jumping and dashing at once.
	#   Space        jump   -> jump    (gravity; the verb you press most)
	#   Shift / RMB  dash   -> ROLL    (i-frames, 3.10 m; this is the roll)
	#   G            leap   -> jump    (long, vaults + staggers a hound)
	#   E            interact -> -     (armed altar only; not a player verb)
	#   Q (held)     brace  -> hit     (guard: eats one bite, then breaks)
	#   F     / LMB  attack -> attack  (knock a hound back)

	# No `restart` action: R is handled in main._unhandled_input(), and an action
	# nobody reads is a second binding waiting to disagree with the first.


func _add_key_action(action_name: String, keys: Array[Key]) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	for key_code in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key_code
		if not InputMap.action_has_event(action_name, event):
			InputMap.action_add_event(action_name, event)


func _add_joy_button_action(action_name: StringName, button: int) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var event := InputEventJoypadButton.new()
	event.button_index = button as JoyButton
	if not InputMap.action_has_event(action_name, event):
		InputMap.action_add_event(action_name, event)


func _add_joy_motion_action(action_name: StringName, axis: int, direction: float) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var event := InputEventJoypadMotion.new()
	event.axis = axis as JoyAxis
	event.axis_value = direction
	if not InputMap.action_has_event(action_name, event):
		InputMap.action_add_event(action_name, event)


# --- Save / best ------------------------------------------------------------


func _best_text() -> String:
	var best_time_text: String = _format_time(_best_time) if _best_time > 0.0 else "—"
	var record := "Best: %d souls · fastest %s · %d wins" % [_best_souls, best_time_text, _wins]
	if _wins > 0:
		record += " · Veteran sigil unlocked"
	return record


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
