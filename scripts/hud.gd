class_name HUD
extends CanvasLayer
## All HUD / menu UI is built in code so the .tscn stays tiny and
## the whole look can be tweaked here (colours, fonts, layout).
## In the Godot editor you can also select this CanvasLayer and
## add your own Control children — they will sit alongside these.

signal start_requested
signal restart_requested
signal campaign_requested
signal continue_requested
signal rebind_requested(action: String)
signal ending_finished
signal dialogue_finished
signal attribute_chosen(attribute: StringName)
signal character_requested
signal character_closed
signal gear_equip_requested(gear_id: String)

static var reduced_flashes: bool = false
static var reduced_particles: bool = false
static var reduced_glow: bool = false
static var reduced_motion: bool = false
static var controller_vibration: bool = true
static var daily_challenge: bool = false
static var hard_mode: bool = false
static var story_assist: bool = false
static var tutorial_tips: bool = true
static var movement_speed_scale: float = 1.0
static var movement_accel_scale: float = 1.0
static var hold_to_run: bool = true
static var music_volume: float = 0.8
static var effects_volume: float = 0.85
static var ambience_volume: float = 0.65
const AUDIO_SETTINGS_PATH := "user://audio_settings.cfg"
const VISUAL_SETTINGS_PATH := "user://visual_settings.cfg"
const RUN_SETTINGS_PATH := "user://run_settings.cfg"

## Compact radial ability cooldown icons are implemented in cooldown_icon.gd.
var _health_label: Label
var _souls_label: Label
var _souls_icon: Label
var _wave_label: Label
var _weapon_label: Label
var _time_label: Label
var _best_label: Label
var _dash_icon: CooldownIcon
var _leap_icon: CooldownIcon
var _brace_icon: CooldownIcon
var _attack_icon: CooldownIcon
## The Lord's health. A boss fight with no bar is a fight you cannot read: the
## player has no way to know whether the last ten seconds did anything, which
## turns a phase break into a random difficulty spike instead of progress.
var _boss_bar: ProgressBar
var _boss_caption: Label
var _boss_card: Panel
var _message_label: Label
var _message_backplate: Panel
var _message_timer: float = 0.0
var _low_health_tween: Tween
var _last_boss_fraction: float = 1.0
var _region_label: Label
var _region_tween: Tween
var _objective_label: Label
var _objective_backplate: Panel
var _hero_level_label: Label
var _hero_xp_bar: ProgressBar
var _chapter_card: Panel
var _chapter_heading: Label
var _chapter_stage: Label
var _chapter_hint: Label
var _chapter_timer: float = 0.0
var _attribute_panel: PanelContainer
var _attribute_header: Label
var _attribute_summary: Label
var _attribute_buttons: Dictionary = {}
var _character_panel: PanelContainer
var _character_summary: Label
var _character_gear_list: VBoxContainer
var _character_sheet_scroll: ScrollContainer
var _character_sheet_items: Array[Dictionary] = []
var _character_sheet_selected_slot: String = "weapon"
## Hold the message clock while the world is paused. Set by main.gd through
## set_time_frozen().
var _message_frozen: bool = false

var _start_panel: PanelContainer
var _win_panel: PanelContainer
var _win_restart_button: Button
var _dead_panel: PanelContainer
## The pause card. It exists because R restarts mid-run and there was no way to
## stop: a player who wanted to quit, alt-tab or just breathe had to either die
## or throw the run away without meaning to.
var _pause_panel: PanelContainer
## Each panel's full-screen centring wrapper. Hidden and shown WITH its panel:
## a wrapper is a Control filling the viewport, so hiding only the inner panel
## would leave an invisible overlay swallowing every click in the game.
var _panel_wrappers: Dictionary = {}
var _win_stats: Label
var _dead_stats: Label
var _start_body_label: Label
var _continue_button: Button
var _rebind_buttons: Dictionary = {}
var _visual_toggles: Dictionary = {}
var _ending_panel: PanelContainer
var _ending_caption: Label
var _ending_body: Label
var _ending_hint: Label
var _ending_index: int = -1
var _ending_lines: Array[Dictionary] = []
var _dialogue_title: String = ""
var _dialogue_is_ending: bool = false
var title_sequence_active: bool = false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_visual_settings()
	_load_run_settings()
	_load_audio_settings()
	_build_bottom_bar()
	_build_boss_bar()
	_build_objective()
	_build_character_progress()
	_build_message()
	_build_chapter_card()
	_build_panels()
	_build_attribute_panel()
	_build_character_panel()
	_build_help()
	_apply_visual_settings()
	_apply_audio_settings()


func _process(delta: float) -> void:
	# The HUD keeps running while the world is paused - it is a CanvasLayer, not
	# part of the world - so the message timer has to be stopped here or a line
	# like "Hold the line." would expire behind the pause card and be gone the
	# moment the player came back.
	if _message_frozen:
		return
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0:
			_message_label.text = ""
			_message_backplate.hide()
	if _chapter_timer > 0.0:
		_chapter_timer -= delta
		if _chapter_timer <= 0.0:
			_chapter_card.hide()


# --- Public API (called by main.gd) -------------------------------------

## Show / hide the Lord's bar. Called with the fight's start and its end.
func set_boss(visible_now: bool, caption: String = "") -> void:
	if _boss_bar != null:
		_boss_bar.visible = visible_now
	if _boss_caption != null:
		_boss_caption.visible = visible_now
	if _boss_card != null:
		_boss_card.visible = visible_now
	if _boss_caption != null:
		if visible_now:
			_boss_caption.text = caption
	set_boss_fraction(1.0)


func set_boss_fraction(fraction: float) -> void:
	if _boss_bar == null or not _boss_bar.visible:
		return
	var current := clampf(fraction, 0.0, 1.0)
	if current < _last_boss_fraction and not reduced_flashes and not reduced_motion:
		var hit_tween := create_tween()
		_boss_bar.modulate = Color(1.0, 0.68, 0.42, 1.0)
		hit_tween.tween_property(_boss_bar, "modulate", Color.WHITE, 0.24)
	_last_boss_fraction = current
	_boss_bar.value = current * 100.0


func show_region_title(title: String, tint: Color) -> void:
	if _region_label == null:
		_region_label = _make_label("", 23, Vector2(0, 64), tint)
		_region_label.size = Vector2(1152, 36)
		_region_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_region_label.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.04, 0.95))
		_region_label.add_theme_constant_override("outline_size", 4)
	if _region_tween != null and _region_tween.is_running():
		_region_tween.kill()
	_region_label.text = title
	if reduced_motion:
		_region_label.modulate = Color(tint, 0.88)
		get_tree().create_timer(2.6).timeout.connect(func() -> void:
			if _region_label != null and _region_label.text == title:
				_region_label.modulate.a = 0.0)
		return
	_region_label.modulate = Color(tint, 0.0)
	_region_tween = create_tween()
	_region_tween.tween_property(_region_label, "modulate:a", 0.88, 0.35)
	_region_tween.tween_interval(2.0)
	_region_tween.tween_property(_region_label, "modulate:a", 0.0, 0.75)


func _load_audio_settings() -> void:
	var config := ConfigFile.new()
	if config.load(AUDIO_SETTINGS_PATH) != OK:
		return
	music_volume = clampf(float(config.get_value("audio", "music", music_volume)), 0.0, 1.0)
	effects_volume = clampf(float(config.get_value("audio", "effects", effects_volume)), 0.0, 1.0)
	ambience_volume = clampf(float(config.get_value("audio", "ambience", ambience_volume)), 0.0, 1.0)


func _save_audio_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "music", music_volume)
	config.set_value("audio", "effects", effects_volume)
	config.set_value("audio", "ambience", ambience_volume)
	config.save(AUDIO_SETTINGS_PATH)
	_apply_audio_settings()


func _apply_audio_settings() -> void:
	var manager := get_parent().get_node_or_null("AudioManager") as AudioManager
	if manager != null:
		manager.set_mix_levels(music_volume, effects_volume, ambience_volume)


func set_rebind_status(action: String, status: String) -> void:
	var button := _rebind_buttons.get(action) as Button
	if button != null:
		button.text = status


func refresh_rebind_labels() -> void:
	for action in _rebind_buttons:
		var button := _rebind_buttons[action] as Button
		button.text = KeyBindings.binding_label(String(action))


func _make_rebind_settings(parent: VBoxContainer) -> void:
	var heading := Label.new()
	heading.text = "Gameplay keyboard bindings · pause Esc, restart R, menu Enter stay fixed"
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(heading)
	var action_names := {
		"move_left": "Move left", "move_right": "Move right", "jump": "Jump",
		"run": "Run", "dash": "Dash", "leap": "Leap", "brace": "Brace",
		"attack": "Attack", "interact": "Interact", "sheath": "Draw / sheathe",
	}
	for action in KeyBindings.REMAPPABLE_ACTIONS:
		var row := HBoxContainer.new()
		parent.add_child(row)
		var label := Label.new()
		label.text = action_names[action]
		label.custom_minimum_size.x = 140.0
		row.add_child(label)
		var button := Button.new()
		button.text = KeyBindings.binding_label(action)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: rebind_requested.emit(action))
		row.add_child(button)
		_rebind_buttons[action] = button


func _make_audio_settings(parent: VBoxContainer) -> void:
	var heading := Label.new()
	heading.text = "Audio mix"
	heading.add_theme_font_size_override("font_size", 16)
	parent.add_child(heading)
	for setting in [
		{"name": "Music", "key": "music", "value": music_volume},
		{"name": "Effects", "key": "effects", "value": effects_volume},
		{"name": "Ambience", "key": "ambience", "value": ambience_volume},
	]:
		var row := HBoxContainer.new()
		parent.add_child(row)
		var label := Label.new()
		label.text = setting["name"]
		label.custom_minimum_size.x = 90.0
		row.add_child(label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value = float(setting["value"]) * 100.0
		row.add_child(slider)
		slider.value_changed.connect(func(value: float) -> void:
			match String(setting["key"]):
				"music": music_volume = value / 100.0
				"effects": effects_volume = value / 100.0
				"ambience": ambience_volume = value / 100.0
			_save_audio_settings())


func _load_visual_settings() -> void:
	var config := ConfigFile.new()
	if config.load(VISUAL_SETTINGS_PATH) != OK:
		return
	reduced_flashes = bool(config.get_value("visual", "reduced_flashes", false))
	reduced_particles = bool(config.get_value("visual", "reduced_particles", false))
	reduced_glow = bool(config.get_value("visual", "reduced_glow", false))
	reduced_motion = bool(config.get_value("visual", "reduced_motion", false))
	controller_vibration = bool(config.get_value("visual", "controller_vibration", true))


func _save_visual_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("visual", "reduced_flashes", reduced_flashes)
	config.set_value("visual", "reduced_particles", reduced_particles)
	config.set_value("visual", "reduced_glow", reduced_glow)
	config.set_value("visual", "reduced_motion", reduced_motion)
	config.set_value("visual", "controller_vibration", controller_vibration)
	config.save(VISUAL_SETTINGS_PATH)
	_apply_visual_settings()


func _load_run_settings() -> void:
	var config := ConfigFile.new()
	if config.load(RUN_SETTINGS_PATH) == OK:
		daily_challenge = bool(config.get_value("run", "daily_challenge", false))
		hard_mode = bool(config.get_value("run", "hard_mode", false))
		story_assist = bool(config.get_value("run", "story_assist", false))
		tutorial_tips = bool(config.get_value("run", "tutorial_tips", true))
		movement_speed_scale = clampf(float(config.get_value("movement", "speed", 1.0)), 0.8, 1.2)
		movement_accel_scale = clampf(float(config.get_value("movement", "acceleration", 1.0)), 0.7, 1.4)
		hold_to_run = bool(config.get_value("movement", "hold_to_run", true))


func _save_run_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("run", "daily_challenge", daily_challenge)
	config.set_value("run", "hard_mode", hard_mode)
	config.set_value("run", "story_assist", story_assist)
	config.set_value("run", "tutorial_tips", tutorial_tips)
	config.set_value("movement", "speed", movement_speed_scale)
	config.set_value("movement", "acceleration", movement_accel_scale)
	config.set_value("movement", "hold_to_run", hold_to_run)
	config.save(RUN_SETTINGS_PATH)


func _apply_visual_settings() -> void:
	if _health_label != null:
		var hearts_visible := _health_label.text.count("♥")
		if reduced_flashes or reduced_motion:
			if _low_health_tween != null and _low_health_tween.is_running():
				_low_health_tween.kill()
			_health_label.modulate = Color(1.0, 0.34, 0.38, 1.0) if hearts_visible <= 1 else Color(0.86, 0.59, 0.59, 1.0)
		elif hearts_visible <= 1:
			set_health(hearts_visible, 3)
	var current_scene := get_tree().current_scene
	if current_scene != null:
		var world_environment := current_scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
		if world_environment != null and world_environment.environment != null:
			world_environment.environment.glow_intensity = 0.38 if reduced_glow else 0.78
	for node in get_tree().get_nodes_in_group("environment_particles"):
		var particles := node as CPUParticles3D
		if particles == null or not particles.has_meta("default_amount"):
			continue
		var full_amount := int(particles.get_meta("default_amount"))
		particles.amount = maxi(1, int(round(float(full_amount) * (0.4 if reduced_particles else 1.0))))


func set_health(current: int, _maximum: int) -> void:
	var hearts := ""
	for i in 3:
		hearts += "♥" if i < current else "♡"
	_health_label.text = hearts
	if current <= 1:
		if reduced_flashes or reduced_motion:
			if _low_health_tween != null and _low_health_tween.is_running():
				_low_health_tween.kill()
			# Keep the warning legible without animation for either accessibility mode.
			_health_label.modulate = Color(1.0, 0.34, 0.38, 1.0)
		elif _low_health_tween == null or not _low_health_tween.is_running():
			_low_health_tween = create_tween().set_loops()
			_low_health_tween.tween_property(_health_label, "modulate", Color(1.0, 0.24, 0.28, 1.0), 0.34).set_trans(Tween.TRANS_SINE)
			_low_health_tween.tween_property(_health_label, "modulate", Color(0.72, 0.18, 0.22, 1.0), 0.34).set_trans(Tween.TRANS_SINE)
	else:
		if _low_health_tween != null and _low_health_tween.is_running():
			_low_health_tween.kill()
		_health_label.modulate = Color(0.86, 0.59, 0.59, 1.0)


func flash_damage_direction(direction: float) -> void:
	if reduced_flashes:
		return
	## A thin red edge flash points back toward the hit source without obscuring
	## the playfield or adding text to the bottom HUD.
	var strip := ColorRect.new()
	strip.name = "DirectionalDamageFlash"
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.color = Color(0.86, 0.1, 0.16, 0.0)
	strip.z_index = 90
	strip.anchor_top = 0.0
	strip.anchor_bottom = 1.0
	if direction < 0.0:
		strip.anchor_left = 0.0
		strip.anchor_right = 0.0
		strip.offset_left = 0.0
		strip.offset_right = 12.0
	else:
		strip.anchor_left = 1.0
		strip.anchor_right = 1.0
		strip.offset_left = -12.0
		strip.offset_right = 0.0
	add_child(strip)
	var tween := create_tween()
	strip.color.a = 0.34
	tween.tween_property(strip, "color:a", 0.0, 0.42).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(strip.queue_free)


func set_weapon(armed: bool) -> void:
	## Drawn or bare. `armed` is the only thing the player needs to know about
	## the sword, but the CONSEQUENCE is what changes his plan, so both are
	## stated: with the blade away a swing still shoves a hound and never kills.
	if _weapon_label == null:
		return
	if armed:
		_weapon_label.text = "SWORD DRAWN  - kills"
		_weapon_label.modulate = Color(0.91, 0.74, 0.55, 1.0)
	else:
		_weapon_label.text = "FISTS  - faster, kills nothing"
		_weapon_label.modulate = Color(0.68, 0.72, 0.68, 1.0)


func set_souls(collected: int, _required: int) -> void:
	## `_required` is kept for the call sites, but souls no longer open anything,
	## so there is no denominator to show. The shrine prices are what matter, and
	## those are on the altars themselves.
	_souls_label.text = str(collected)
	if reduced_motion:
		_souls_label.modulate = Color.WHITE
		_souls_label.scale = Vector2.ONE
		return
	# A short scale-and-colour pop makes currency gains visible without a
	# distracting screen-wide notification.
	if is_node_ready():
		var tween := create_tween()
		tween.tween_property(_souls_label, "scale", Vector2(1.28, 1.28), 0.09)
		tween.tween_property(_souls_label, "scale", Vector2.ONE, 0.18)
		_souls_label.modulate = Color(0.55, 1.0, 1.0, 1.0)
		tween.parallel().tween_property(_souls_label, "modulate", Color.WHITE, 0.28)


func set_wave(index: int, total: int, wave_name: String, hounds: int,
		held: int) -> void:
	## The wave readout, centre of the top bar under the clock. `index` is -1
	## between arenas, which is the rest state and should read as one - and it
	## says how many rooms are already held, so the corridor has a destination.
	if _wave_label == null:
		return
	if index < 0 or index >= total:
		_wave_label.text = "Rooms held  %d / %d - next room ahead" % [held, total]
		_wave_label.modulate = Color(0.69, 0.72, 0.68, 1.0)
		return
	_wave_label.text = "Wave %d / %d - %s%s" % [
		index + 1, total, wave_name,
		"" if hounds <= 0 else "   %d left" % hounds]
	# The last wave is the climax, so it is the only one that changes colour.
	_wave_label.modulate = Color(0.86, 0.65, 0.43, 1.0) if index >= total - 1 \
			else Color(0.69, 0.72, 0.68, 1.0)


func set_time(seconds: float) -> void:
	var total: int = int(seconds)
	# `int()` on the division, not a plain `/`: a bare integer division is what
	# the compiler warns about, and the cast states the truncation on purpose.
	var minutes: int = int(total / 60.0)
	_time_label.text = "%02d:%02d" % [minutes, total % 60]


func set_best(text: String) -> void:
	_best_label.text = text


func set_dash_fraction(fraction: float) -> void:
	if _dash_icon != null:
		_dash_icon.set_charge(fraction)


func set_ability_fractions(leap: float, brace: float, attack: float) -> void:
	if _leap_icon != null:
		_leap_icon.set_charge(leap)
	if _brace_icon != null:
		_brace_icon.set_charge(brace)
	if _attack_icon != null:
		_attack_icon.set_charge(attack)


func set_time_frozen(frozen: bool) -> void:
	## Freeze the HUD's own clocks: the message timer here and the run clock that
	## main.gd feeds. One call so a pause cannot stop one and not the other.
	_message_frozen = frozen


func show_chapter_title(world_title: String, stage_title: String, mechanic_hint: String) -> void:
	## A centered, short-lived chapter card makes world changes unmistakable,
	## even when an intro cutscene was skipped or the run began from test mode.
	_chapter_heading.text = world_title
	_chapter_stage.text = stage_title
	_chapter_hint.text = mechanic_hint
	_chapter_card.show()
	_chapter_card.modulate.a = 1.0
	_chapter_timer = 3.4


func show_message(text: String, duration: float = 3.0) -> void:
	_message_label.text = text
	var font := _message_label.get_theme_default_font()
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var plate_width := clampf(text_width + 40.0, 190.0, 640.0)
	_message_backplate.size.x = plate_width
	_message_backplate.position.x = (1152.0 - plate_width) * 0.5
	_message_backplate.show()
	_message_timer = duration


func hide_panels() -> void:
	for wrapper in _panel_wrappers.values():
		(wrapper as Control).hide()


func _reveal(panel: PanelContainer) -> void:
	panel.show()
	var wrapper := _panel_wrappers.get(panel) as Control
	if wrapper != null:
		wrapper.show()


func set_start_copy(text: String) -> void:
	if _start_body_label != null:
		_start_body_label.text = text


func set_continue_available(available: bool) -> void:
	if _continue_button != null:
		_continue_button.disabled = not available
		_continue_button.tooltip_text = "No saved campaign progress yet." if not available else "Continue your saved campaign."


func play_title_sequence(best_text: String) -> void:
	## A brief branded splash, then the menu's title-card reveal.
	title_sequence_active = true
	var splash := ColorRect.new()
	splash.name = "SplashScreen"
	splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	splash.color = Color("#090d17")
	splash.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(splash)
	var title := Label.new()
	title.text = "SINNERMAN"
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 58)
	title.add_theme_color_override("font_color", Color("#e7d4a2"))
	title.modulate.a = 0.0
	title.scale = Vector2(0.94, 0.94)
	splash.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "THE SEA REMEMBERS"
	subtitle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	subtitle.position.y = 72.0
	subtitle.add_theme_font_size_override("font_size", 16)
	subtitle.add_theme_color_override("font_color", Color("#8d9aaa"))
	subtitle.modulate.a = 0.0
	splash.add_child(subtitle)
	var intro := create_tween()
	intro.set_parallel(true)
	intro.tween_property(title, "modulate:a", 1.0, 0.8).set_trans(Tween.TRANS_SINE)
	intro.tween_property(title, "scale", Vector2.ONE, 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	intro.tween_property(subtitle, "modulate:a", 1.0, 0.65).set_delay(0.4)
	intro.tween_interval(1.65)
	intro.set_parallel(false)
	intro.tween_property(splash, "modulate:a", 0.0, 0.55)
	intro.tween_callback(func() -> void:
		title_sequence_active = false
		splash.queue_free()
		show_start_panel(best_text))


func show_start_panel(best_text: String) -> void:
	hide_panels()
	_reveal(_start_panel)
	# A restrained title-card reveal doubles as the opening intro animation.
	var wrapper := _panel_wrappers.get(_start_panel) as Control
	if wrapper != null:
		wrapper.modulate.a = 0.0
		var intro := create_tween()
		intro.tween_property(wrapper, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if best_text != "":
		_best_label.text = best_text


func show_win_panel(stats_text: String, allow_restart: bool = true) -> void:
	hide_panels()
	_win_stats.text = stats_text
	if _win_restart_button != null:
		_win_restart_button.visible = allow_restart
	_reveal(_win_panel)


func begin_ending(lines: Array[Dictionary]) -> void:
	## A player-paced epilogue loaded from the dialogue catalog.
	_begin_dialogue("THE ROAD AHEAD", lines, true)


func begin_conversation(lines: Array[Dictionary]) -> void:
	## Optional NPC dialogue uses the same reader, but ends by resuming gameplay.
	_begin_dialogue("", lines, false)


func _begin_dialogue(title: String, lines: Array[Dictionary], ending: bool) -> void:
	if lines.is_empty():
		return
	_dialogue_title = title
	_dialogue_is_ending = ending
	_ending_lines = lines.duplicate()
	_ending_index = 0
	if _ending_panel == null:
		_build_ending_panel()
	_ending_panel.show()
	_update_ending_line()


func dialogue_active() -> bool:
	return _ending_index >= 0


func advance_dialogue() -> void:
	if _ending_index < 0:
		return
	_ending_index += 1
	if _ending_index >= _ending_lines.size():
		_ending_index = -1
		_ending_panel.hide()
		if _dialogue_is_ending:
			ending_finished.emit()
		else:
			dialogue_finished.emit()
		return
	_update_ending_line()


func advance_ending() -> void:
	## Kept as a descriptive alias for the run smoke harness.
	advance_dialogue()


func close_dialogue() -> void:
	## Esc may dismiss optional conversations; the epilogue must be read through.
	if _ending_index < 0 or _dialogue_is_ending:
		return
	_ending_index = -1
	_ending_panel.hide()
	dialogue_finished.emit()


func _update_ending_line() -> void:
	var line := _ending_lines[_ending_index]
	var speaker := str(line.get("speaker", ""))
	_ending_caption.text = speaker if not speaker.is_empty() else _dialogue_title
	_ending_body.text = str(line.get("text", ""))
	_ending_hint.text = "%02d / %02d     Enter or Space to continue" % [
		_ending_index + 1, _ending_lines.size()]
	var tween := create_tween()
	_ending_body.modulate.a = 0.0
	tween.tween_property(_ending_body, "modulate:a", 1.0, 0.3)


func _build_ending_panel() -> void:
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 30
	add_child(overlay)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.color = Color(0.012, 0.018, 0.04, 0.38)
	overlay.add_child(shade)
	_ending_panel = PanelContainer.new()
	_ending_panel.anchor_left = 0.08
	_ending_panel.anchor_right = 0.92
	_ending_panel.anchor_top = 0.68
	_ending_panel.anchor_bottom = 0.96
	_ending_panel.add_theme_stylebox_override("panel", _panel_style())
	overlay.add_child(_ending_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_ending_panel.add_child(box)
	_ending_caption = Label.new()
	_ending_caption.text = "THE ROAD AHEAD"
	_ending_caption.add_theme_font_size_override("font_size", 16)
	_ending_caption.add_theme_color_override("font_color", Color(0.77, 0.65, 0.43))
	box.add_child(_ending_caption)
	_ending_body = Label.new()
	_ending_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ending_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ending_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ending_body.add_theme_font_size_override("font_size", 22)
	_ending_body.add_theme_color_override("font_color", Color(0.94, 0.92, 0.86))
	box.add_child(_ending_body)
	_ending_hint = Label.new()
	_ending_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ending_hint.add_theme_font_size_override("font_size", 13)
	_ending_hint.add_theme_color_override("font_color", Color(0.68, 0.7, 0.73))
	box.add_child(_ending_hint)
	_ending_panel.hide()


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.032, 0.05, 0.94)
	style.border_color = Color(0.72, 0.59, 0.38, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 12.0
	return style


func show_pause_panel() -> void:
	## Deliberately does NOT call hide_panels(): pausing from inside a run has no
	## other panel up, and clearing them would also hide the start card if the
	## pause ever became reachable from the menu.
	_reveal(_pause_panel)


func hide_pause_panel() -> void:
	var wrapper := _panel_wrappers.get(_pause_panel) as Control
	if wrapper != null:
		wrapper.hide()


func flash_end_transition(tint: Color) -> void:
	if reduced_flashes:
		return
	## A brief tinted wash punctuates a run ending without leaving a dark veil
	## over the results card or swallowing menu clicks.
	var wash := ColorRect.new()
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wash.z_index = 100
	wash.color = Color(tint.r, tint.g, tint.b, 0.0)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wash)
	var peak := Color(tint.r, tint.g, tint.b, 0.28)
	var clear := Color(tint.r, tint.g, tint.b, 0.0)
	var tween := create_tween()
	tween.tween_property(wash, "color", peak, 0.12)
	tween.tween_property(wash, "color", clear, 0.42)
	tween.tween_callback(wash.queue_free)


func show_dead_panel(stats_text: String) -> void:
	hide_panels()
	_dead_stats.text = stats_text
	_reveal(_dead_panel)


# --- Building the UI ------------------------------------------------------

func _make_label(text: String, font_size: int, pos: Vector2, color: Color = Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.015, 0.025, 0.07, 0.96))
	label.add_theme_constant_override("outline_size", 1 if font_size <= 14 else (2 if font_size <= 20 else 3))
	add_child(label)
	return label


func _make_hud_card(rect: Rect2, accent: Color) -> Panel:
	var card := Panel.new()
	card.position = rect.position
	card.size = rect.size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.018, 0.022, 0.032, 0.72)
	style.border_color = accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	card.add_theme_stylebox_override("panel", style)
	add_child(card)
	return card


func _build_bottom_bar() -> void:
	# Persistent status is kept in one shallow lower-third band so the playfield
	# above it stays open. The middle cluster is the clock and room progress.
	var bar := ColorRect.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.color = Color(0.012, 0.015, 0.03, 0.8)
	bar.position = Vector2(0, 570)
	bar.size = Vector2(1152, 78)
	add_child(bar)
	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = Color(0.56, 0.49, 0.34, 0.35)
	line.position = Vector2(0, 569)
	line.size = Vector2(1152, 1)
	add_child(line)
	_make_hud_card(Rect2(14, 578, 374, 46), Color(0.62, 0.55, 0.4, 0.34))
	_make_hud_card(Rect2(392, 578, 368, 46), Color(0.58, 0.57, 0.52, 0.3))
	_make_hud_card(Rect2(778, 578, 362, 46), Color(0.5, 0.57, 0.52, 0.32))

	# Exactly three hearts; no health abbreviation or numeric fraction.
	_health_label = _make_label("♥♥♥", 24, Vector2(26, 585), Color(0.86, 0.59, 0.59))
	# A simple faceted gem glyph is much more legible at HUD scale than the
	# softly blurred pickup sprite, while still reading as the soul currency.
	_souls_icon = _make_label("◆", 22, Vector2(143, 587), Color(0.38, 0.84, 0.91))
	_souls_icon.size = Vector2(24, 26)
	_souls_label = _make_label("0", 18, Vector2(170, 588), Color(0.82, 0.78, 0.65))
	_weapon_label = _make_label("", 13, Vector2(218, 592), Color(0.82, 0.69, 0.49))
	_weapon_label.size = Vector2(160, 24)
	_weapon_label.clip_text = true

	# Clock and room progress share a viewport-centred column.
	_time_label = _make_label("00:00", 23, Vector2(0, 578), Color(0.9, 0.87, 0.78))
	_time_label.size = Vector2(1152, 29)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_label = _make_label("", 13, Vector2(0, 605), Color(0.69, 0.72, 0.69))
	_wave_label.size = Vector2(1152, 20)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Cooldown rings only: the bottom control legend already names the keys.
	_dash_icon = _make_cooldown_badge(802, "roll", Color(0.48, 0.68, 0.61))
	_leap_icon = _make_cooldown_badge(883, "leap", Color(0.66, 0.69, 0.58))
	_brace_icon = _make_cooldown_badge(964, "guard", Color(0.75, 0.62, 0.39))
	_attack_icon = _make_cooldown_badge(1045, "swing", Color(0.72, 0.49, 0.42))

func _build_boss_bar() -> void:
	## Boss status appears just above the lower HUD band, never in the top sky.
	# _make_label() PARENTS the label, which is why the first version threw
	# "Can't add child to 'HUD', already has a parent 'HUD'" on its next
	# add_child() and aborted the rest of this builder - the bar's code was all
	# present and the bar never appeared. Take the label out of the tree and
	# parent it here instead, so this function alone decides what it adds.
	_boss_card = _make_hud_card(Rect2(376, 534, 400, 38), Color(0.69, 0.54, 0.34, 0.35))
	_boss_card.hide()
	_boss_caption = _make_label("", 14, Vector2(376, 536), Color(0.86, 0.75, 0.54))
	remove_child(_boss_caption)
	_boss_caption.size = Vector2(400, 18)
	_boss_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_boss_caption)
	_boss_bar = ProgressBar.new()
	_boss_bar.position = Vector2(388, 557)
	_boss_bar.size = Vector2(376, 10)
	_boss_bar.min_value = 0.0
	_boss_bar.max_value = 100.0
	_boss_bar.value = 100.0
	_boss_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.69, 0.54, 0.34, 1.0)
	fill.set_corner_radius_all(3)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.06, 0.05, 0.1, 0.85)
	back.set_corner_radius_all(3)
	_boss_bar.add_theme_stylebox_override("fill", fill)
	_boss_bar.add_theme_stylebox_override("background", back)
	add_child(_boss_bar)
	for phase_cut in 2:
		var marker := ColorRect.new()
		marker.name = "BossPhaseMarker_%d" % phase_cut
		marker.color = Color(0.018, 0.02, 0.032, 0.9)
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.position = Vector2(376.0 * float(phase_cut + 1) / 3.0 - 1.0, -1.0)
		marker.size = Vector2(2.0, 12.0)
		_boss_bar.add_child(marker)
	_boss_bar.visible = false
	_boss_caption.visible = false


func _make_cooldown_badge(x: float, glyph: String, tint: Color) -> CooldownIcon:
	var icon := CooldownIcon.new()
	icon.glyph = glyph
	icon.tint = tint
	icon.position = Vector2(x, 585)
	icon.size = Vector2(34, 34)
	add_child(icon)
	return icon


func set_objective(text: String) -> void:
	if _objective_label == null or _objective_backplate == null:
		return
	_objective_label.text = "OBJECTIVE · " + text if not text.is_empty() else ""
	_objective_label.visible = not text.is_empty()
	_objective_backplate.visible = not text.is_empty()


func set_character_progress(level: int, xp: int, next_level_xp: int, points: int = 0) -> void:
	if _hero_level_label == null or _hero_xp_bar == null:
		return
	_hero_level_label.text = "LV %02d" % level
	if points > 0:
		_hero_level_label.text += " · %d" % points
	_hero_xp_bar.max_value = maxi(1, next_level_xp)
	_hero_xp_bar.value = clampi(xp, 0, next_level_xp)


func show_attribute_choices(points: int, might: int, vitality: int, agility: int) -> void:
	_attribute_header.text = "LEVEL UP · %d ATTRIBUTE POINT(S)" % points
	_attribute_summary.text = "Choose a lasting build direction.\nChanges apply to the next run."
	_attribute_buttons["might"].text = "MIGHT  ·  %d\n+1 sword damage every 3 points" % might
	_attribute_buttons["vitality"].text = "VITALITY  ·  %d\n+1 maximum heart every 2 points" % vitality
	_attribute_buttons["agility"].text = "AGILITY  ·  %d\n+1 dash charge every 4 points" % agility
	_attribute_panel.show()


func hide_attribute_choices() -> void:
	if _attribute_panel != null:
		_attribute_panel.hide()


func show_character_sheet(summary: String, gear_items: Array[Dictionary]) -> void:
	_character_summary.text = summary
	_character_sheet_items = gear_items
	_render_character_gear()
	_character_panel.show()


func _render_character_gear() -> void:
	for child in _character_gear_list.get_children():
		child.queue_free()
	var slot_tabs := HBoxContainer.new()
	for slot in ["weapon", "armor", "boots"]:
		var tab := Button.new()
		tab.text = slot.capitalize()
		tab.toggle_mode = true
		tab.button_pressed = slot == _character_sheet_selected_slot
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(func() -> void:
			_character_sheet_selected_slot = slot
			_render_character_gear())
		slot_tabs.add_child(tab)
	_character_gear_list.add_child(slot_tabs)
	var found := 0
	for item in _character_sheet_items:
		if str(item.get("slot", "")) != _character_sheet_selected_slot:
			continue
		found += 1
		var button := Button.new()
		var gear_name := str(item.get("name", "Unknown"))
		var stats := str(item.get("summary", "No bonus"))
		var tiers := ["COMMON", "RARE", "LEGENDARY"]
		var rarity := clampi(int(item.get("rarity", 0)), 0, tiers.size() - 1)
		var power := int(item.get("power", 1))
		var marker := "EQUIPPED" if bool(item.get("equipped", false)) else "Equip"
		var comparison := str(item.get("comparison", ""))
		button.text = "%s  ·  %s  ·  P%d\n%s  ·  %s  ·  %s" % [
			gear_name, tiers[rarity], power, stats, comparison, marker
		]
		button.custom_minimum_size.y = 48.0
		button.tooltip_text = "%s\n%s\nPower %d · %s\nCompared with equipped: %s" % [
			gear_name, stats, power, tiers[rarity], comparison
		]
		button.disabled = bool(item.get("equipped", false))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			gear_equip_requested.emit(str(item.get("id", ""))))
		_character_gear_list.add_child(button)
	if found == 0:
		var empty := Label.new()
		empty.text = "No %s relics discovered yet." % _character_sheet_selected_slot
		_character_gear_list.add_child(empty)


func _build_character_progress() -> void:
	_hero_level_label = _make_label("LV 01", 14, Vector2(346, 148), Color(0.92, 0.74, 0.42))
	_hero_level_label.size = Vector2(50, 20)
	_hero_xp_bar = ProgressBar.new()
	_hero_xp_bar.name = "CharacterXPBar"
	_hero_xp_bar.position = Vector2(402, 154)
	_hero_xp_bar.size = Vector2(404, 8)
	_hero_xp_bar.show_percentage = false
	_hero_xp_bar.min_value = 0.0
	_hero_xp_bar.max_value = 100.0
	_hero_xp_bar.value = 0.0
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.025, 0.035, 0.05, 0.9)
	track.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.82, 0.56, 0.24, 0.95)
	fill.set_corner_radius_all(4)
	_hero_xp_bar.add_theme_stylebox_override("background", track)
	_hero_xp_bar.add_theme_stylebox_override("fill", fill)
	_hero_xp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hero_xp_bar)


func _build_objective() -> void:
	## Persistent objective copy answers "what next?" after brief messages fade.
	_objective_backplate = Panel.new()
	_objective_backplate.name = "ObjectiveBackplate"
	_objective_backplate.position = Vector2(346, 108)
	_objective_backplate.size = Vector2(460, 32)
	_objective_backplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style := StyleBoxFlat.new()
	plate_style.bg_color = Color(0.025, 0.03, 0.04, 0.74)
	plate_style.border_color = Color(0.32, 0.52, 0.56, 0.58)
	plate_style.set_border_width_all(1)
	plate_style.set_corner_radius_all(6)
	_objective_backplate.add_theme_stylebox_override("panel", plate_style)
	_objective_backplate.hide()
	add_child(_objective_backplate)
	_objective_label = _make_label("", 16, Vector2(346, 111), Color(0.84, 0.9, 0.84))
	_objective_label.name = "ObjectiveLabel"
	_objective_label.size = Vector2(460, 24)
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_label.hide()


func _build_attribute_panel() -> void:
	_attribute_panel = PanelContainer.new()
	_attribute_panel.name = "AttributeAllocationPanel"
	_attribute_panel.position = Vector2(326, 158)
	_attribute_panel.size = Vector2(500, 340)
	_attribute_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.035, 0.055, 0.98)
	style.border_color = Color(0.82, 0.56, 0.24, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	style.content_margin_top = 18.0
	style.content_margin_bottom = 18.0
	_attribute_panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_attribute_panel.add_child(column)
	_attribute_header = Label.new()
	_attribute_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attribute_header.add_theme_font_size_override("font_size", 22)
	column.add_child(_attribute_header)
	_attribute_summary = Label.new()
	_attribute_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attribute_summary.add_theme_font_size_override("font_size", 15)
	column.add_child(_attribute_summary)
	var choices := [
		{"id": "might", "text": "MIGHT", "signal": &"might"},
		{"id": "vitality", "text": "VITALITY", "signal": &"vitality"},
		{"id": "agility", "text": "AGILITY", "signal": &"agility"},
	]
	for choice in choices:
		var button := Button.new()
		button.name = "Choose_%s" % choice["text"]
		button.custom_minimum_size = Vector2(0, 56)
		button.add_theme_font_size_override("font_size", 16)
		button.pressed.connect(attribute_chosen.emit.bind(choice["signal"]))
		column.add_child(button)
		_attribute_buttons[choice["id"]] = button
	_attribute_panel.hide()
	add_child(_attribute_panel)


func _build_character_panel() -> void:
	_character_panel = PanelContainer.new()
	_character_panel.name = "CharacterSheet"
	_character_panel.position = Vector2(276, 92)
	_character_panel.size = Vector2(600, 460)
	_character_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.035, 0.055, 0.98)
	style.border_color = Color(0.55, 0.68, 0.72, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 18.0
	_character_panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_character_panel.add_child(column)
	var heading := Label.new()
	heading.text = "CHARACTER"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 24)
	column.add_child(heading)
	_character_sheet_scroll = ScrollContainer.new()
	_character_sheet_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_character_sheet_scroll.custom_minimum_size.y = 310.0
	column.add_child(_character_sheet_scroll)
	var sheet_content := VBoxContainer.new()
	sheet_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet_content.add_theme_constant_override("separation", 8)
	_character_sheet_scroll.add_child(sheet_content)
	_character_summary = Label.new()
	_character_summary.name = "CharacterSummary"
	_character_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_character_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_character_summary.add_theme_font_size_override("font_size", 16)
	sheet_content.add_child(_character_summary)
	var gear_heading := Label.new()
	gear_heading.text = "RELIQUARY · SELECT TO EQUIP"
	gear_heading.add_theme_font_size_override("font_size", 17)
	sheet_content.add_child(gear_heading)
	_character_gear_list = VBoxContainer.new()
	_character_gear_list.add_theme_constant_override("separation", 5)
	_character_gear_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet_content.add_child(_character_gear_list)
	var close := Button.new()
	close.text = "Return"
	close.pressed.connect(func() -> void:
		_character_panel.hide()
		character_closed.emit())
	column.add_child(close)
	_character_panel.hide()
	add_child(_character_panel)


func _build_chapter_card() -> void:
	_chapter_card = Panel.new()
	_chapter_card.name = "ChapterTitleCard"
	_chapter_card.position = Vector2(236, 118)
	_chapter_card.size = Vector2(680, 146)
	_chapter_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.035, 0.055, 0.90)
	style.border_color = Color(0.72, 0.58, 0.32, 0.88)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	_chapter_card.add_theme_stylebox_override("panel", style)
	_chapter_heading = _make_label("", 18, Vector2(0, 10), Color(0.88, 0.69, 0.36))
	_chapter_heading.size = Vector2(680, 27)
	_chapter_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chapter_stage = _make_label("", 32, Vector2(0, 36), Color(0.94, 0.92, 0.84))
	_chapter_stage.size = Vector2(680, 45)
	_chapter_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chapter_hint = _make_label("", 16, Vector2(0, 88), Color(0.67, 0.78, 0.78))
	_chapter_hint.size = Vector2(680, 28)
	_chapter_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chapter_card.hide()
	# _make_label() parents labels directly to the HUD; detach each one before
	# placing it inside the card, otherwise Godot refuses the second parent.
	remove_child(_chapter_heading)
	remove_child(_chapter_stage)
	remove_child(_chapter_hint)
	add_child(_chapter_card)
	_chapter_card.add_child(_chapter_heading)
	_chapter_card.add_child(_chapter_stage)
	_chapter_card.add_child(_chapter_hint)


func _build_message() -> void:
	# A restrained backing keeps short status messages readable over both dark
	# ruins and busy scenery, without turning the notice into another full-width
	# HUD banner.
	_message_backplate = Panel.new()
	_message_backplate.name = "MessageBackplate"
	_message_backplate.position = Vector2(256, 600)
	_message_backplate.size = Vector2(640, 34)
	_message_backplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style := StyleBoxFlat.new()
	plate_style.bg_color = Color(0.025, 0.03, 0.04, 0.82)
	plate_style.border_color = Color(0.34, 0.31, 0.24, 0.7)
	plate_style.set_border_width_all(1)
	plate_style.set_corner_radius_all(6)
	_message_backplate.add_theme_stylebox_override("panel", plate_style)
	_message_backplate.hide()
	add_child(_message_backplate)
	_message_label = _make_label("", 20, Vector2(0, 602), Color(0.86, 0.82, 0.7))
	_message_label.size = Vector2(1152, 30)
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_help() -> void:
	var keys := _make_label(
		# Two spaces between verbs, not three: adding the pace key at the old
		# spacing pushed the legend to 649 px inside a 700 px slot, and the one
		# place this line may not go is off the right edge.
		#
		# Esc joined it with the pause, and the line went to 670 px. Shortening
		# "hold Q guard" to "hold Q" bought 46 of those, and the slot went 700 ->
		# 736, which is everything up to the Best label at 760. "Esc/R" was the
		# alternative and is worse: one column for two different verbs is the
		# sort of shorthand that reads as one control doing two things.
		"A/D  Ctrl run  RMB roll  Space jump  G leap  hold Q  "
		+ "F swing  E speak/use  X sword  Esc pause  R restart",
		14, Vector2(16, 628), Color(0.62, 0.68, 0.78))
	keys.size = Vector2(736, 18)
	keys.tooltip_text = "Gamepad: left stick move · A jump · B dash · X attack · Y interact · LB leap · RB brace"
	# Best run, clipped into its own slot so a long save string cannot collide
	# with the control legend on a narrow window.
	_best_label = _make_label("Best:  —", 13, Vector2(760, 628), Color(0.72, 0.74, 0.82))
	_best_label.size = Vector2(376, 18)
	_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_best_label.clip_text = true


func _make_panel(title: String, body: String, button_text: String, is_start: bool) -> Dictionary:
	# A CenterContainer fills the screen and centres its child at the child's
	# own minimum size. That is the whole fix.
	#
	# The panel used to be `position = (326, 204)` with `size` forced to
	# 500x240. A PanelContainer lays its children out at whatever height they
	# need, so that fixed size was a lie: the body grew past it, spilled off the
	# bottom of the 648px window and took the Start button with it. Shrink flags
	# do NOT fix this on their own - full-rect anchors force the rect and ignore
	# them - so the centring has to come from a container that has no such
	# conflict.
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)

	var panel := PanelContainer.new()
	# Width is capped, height is not: the box is 500 wide and as tall as its
	# copy, so no amount of text can push the button off the screen.
	panel.custom_minimum_size = Vector2(500, 0)
	# The panel's own background. Without this override it falls back to the
	# theme's box and the text sits on the game with no contrast at all.
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.14, 0.95)
	style.border_color = Color(0.4, 0.6, 0.9, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", style)
	# The panel MUST be parented to the centring wrapper. It was created,
	# styled and populated with a title, a body and a button - and then never
	# added to the tree, so it was never drawn and no button on it could be
	# pressed. A line-splice ate this call along with the style block above,
	# and the follow-up replace that should have restored it matched nothing.
	centre.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title_label := Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 36)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	title_label.add_theme_color_override("font_outline_color", Color(0.25, 0.1, 0.05, 0.85))
	title_label.add_theme_constant_override("outline_size", 6)
	vbox.add_child(title_label)

	var body_label := Label.new()
	body_label.text = body
	body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The wrap column, in pixels. Without a width the label never wraps and the
	# panel grows as wide as the longest line instead.
	body_label.custom_minimum_size = Vector2(452, 0)
	body_label.add_theme_font_size_override("font_size", 18)
	# The panel is centred, so a body taller than the window would grow off BOTH
	# ends and hide the button twice over. Clipping the text is a far better
	# failure than losing the only control on the screen.
	body_label.clip_text = false
	body_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body_label.add_theme_color_override("font_color", Color(0.9, 0.92, 1.0))
	vbox.add_child(body_label)

	var button := Button.new()
	button.text = button_text
	# Space is jump. A focused button would swallow it as a "press", so the
	# button is mouse/click only and Enter is handled explicitly by main.gd.
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 48)
	button.add_theme_font_size_override("font_size", 22)
	if is_start:
		button.pressed.connect(func() -> void: start_requested.emit())
	else:
		button.pressed.connect(func() -> void: restart_requested.emit())
	vbox.add_child(button)

	_panel_wrappers[panel] = centre
	return {"panel": panel, "body": body_label, "button": button}


func _build_panels() -> void:
	# A title card, not a manual.
	#
	# This panel used to be a 477 px wall of instructions, and it was the first
	# thing anyone saw. Two things were wrong with it. It repeated the control
	# legend that is already drawn along the bottom of the same screen, and its
	# paragraphs were narrow enough that single words fell onto their own line -
	# "opens.", "sword:", "dies.", "buys nothing." - each one centred, each one
	# reading as a mistake.
	#
	# So: the premise, one line of direction, and a line that says the controls
	# are already on screen. The keys themselves stay where they can be read for
	# the whole run. What the player needs before pressing Start is the pitch.
	var start := _make_panel(
		"SINNERMAN",
		"The sea remembers. Listen for its voices.\n\n"
		+ "The keys are along the bottom of the screen.",
		"▶   New Game", true)
	_start_panel = start["panel"] as PanelContainer
	_start_body_label = start["body"] as Label
	var start_box := _start_panel.get_child(0) as VBoxContainer
	var options_toggle := Button.new()
	options_toggle.text = "⚙  Settings & accessibility"
	options_toggle.focus_mode = Control.FOCUS_NONE
	options_toggle.add_theme_font_size_override("font_size", 16)
	start_box.add_child(options_toggle)
	_continue_button = Button.new()
	_continue_button.text = "Continue"
	_continue_button.focus_mode = Control.FOCUS_NONE
	_continue_button.pressed.connect(func() -> void: continue_requested.emit())
	start_box.add_child(_continue_button)
	var options_scroll := ScrollContainer.new()
	options_scroll.custom_minimum_size = Vector2(0.0, 220.0)
	options_scroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	options_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	options_scroll.visible = false
	start_box.add_child(options_scroll)
	var options_box := VBoxContainer.new()
	options_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	options_scroll.add_child(options_box)
	_make_visual_toggle(options_box, "Reduce screen flashes", "flashes", reduced_flashes)
	_make_visual_toggle(options_box, "Reduce particles", "particles", reduced_particles)
	_make_visual_toggle(options_box, "Reduce glow", "glow", reduced_glow)
	_make_visual_toggle(options_box, "Reduce motion", "motion", reduced_motion)
	_make_visual_toggle(options_box, "Controller vibration", "vibration", controller_vibration)
	_make_movement_settings(options_box)
	_make_challenge_selector(options_box)
	_make_audio_settings(options_box)
	_make_rebind_settings(options_box)
	var campaign_button := Button.new()
	campaign_button.text = "Replay a Level"
	campaign_button.focus_mode = Control.FOCUS_NONE
	campaign_button.pressed.connect(func() -> void: campaign_requested.emit())
	start_box.add_child(campaign_button)
	var character_button := Button.new()
	character_button.text = "Character & Equipment"
	character_button.focus_mode = Control.FOCUS_NONE
	character_button.pressed.connect(func() -> void: character_requested.emit())
	start_box.add_child(character_button)
	options_toggle.pressed.connect(func() -> void:
		options_scroll.visible = not options_scroll.visible
		options_toggle.text = "⚙  Hide settings" if options_scroll.visible else "⚙  Settings & accessibility")

	var win := _make_panel(
		"The gate opens",
		"", "↻   New Run  (R)", false)
	_win_panel = win["panel"] as PanelContainer
	_win_restart_button = win["button"] as Button
	_win_stats = win["body"] as Label
	_style_result_panel(_win_panel, "✦  The gate opens", Color(0.78, 0.62, 0.34), Color(1.0, 0.88, 0.58))

	var dead := _make_panel(
		"Caught by the hounds",
		"", "↻   Try Again  (R)", false)
	_dead_panel = dead["panel"] as PanelContainer
	_dead_stats = dead["body"] as Label
	_style_result_panel(_dead_panel, "✕  Caught by the hounds", Color(0.62, 0.25, 0.3), Color(0.9, 0.59, 0.6))

	# The pause card. Esc both opens and closes it; R is the only way out of a
	# run, so the card says so rather than making the player find out.
	var paused := _make_panel(
		"Paused",
		"Esc  resume\nR  abandon this run and start a new floor\n\n"
		+ "The clock is stopped, and so are the hounds.",
		"▶   Resume  (Esc)", false)
	_pause_panel = paused["panel"] as PanelContainer
	var pause_box := _pause_panel.get_child(0) as VBoxContainer
	_make_visual_toggle(pause_box, "Reduce screen flashes", "flashes", reduced_flashes)
	_make_visual_toggle(pause_box, "Reduce particles", "particles", reduced_particles)
	_make_visual_toggle(pause_box, "Reduce glow", "glow", reduced_glow)
	_make_visual_toggle(pause_box, "Reduce motion", "motion", reduced_motion)
	_make_visual_toggle(pause_box, "Controller vibration", "vibration", controller_vibration)
	_make_movement_settings(pause_box)


func _make_movement_settings(parent: VBoxContainer) -> void:
	var speed_row := HBoxContainer.new()
	var speed_label := Label.new()
	speed_label.text = "Movement pace"
	speed_label.custom_minimum_size.x = 145
	speed_row.add_child(speed_label)
	var speed := HSlider.new()
	speed.min_value = 0.8
	speed.max_value = 1.2
	speed.step = 0.05
	speed.value = movement_speed_scale
	speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed.tooltip_text = "Adjust movement speed from relaxed to brisk. Combat abilities are unchanged."
	speed.value_changed.connect(func(value: float) -> void:
		movement_speed_scale = value
		_save_run_settings())
	speed_row.add_child(speed)
	parent.add_child(speed_row)

	var accel_row := HBoxContainer.new()
	var accel_label := Label.new()
	accel_label.text = "Acceleration"
	accel_label.custom_minimum_size.x = 145
	accel_row.add_child(accel_label)
	var acceleration := HSlider.new()
	acceleration.min_value = 0.7
	acceleration.max_value = 1.4
	acceleration.step = 0.1
	acceleration.value = movement_accel_scale
	acceleration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	acceleration.tooltip_text = "Choose weightier starts or more responsive acceleration."
	acceleration.value_changed.connect(func(value: float) -> void:
		movement_accel_scale = value
		_save_run_settings())
	accel_row.add_child(acceleration)
	parent.add_child(accel_row)

	var run_toggle := CheckButton.new()
	run_toggle.text = "Hold Ctrl to run (off = run by default)"
	run_toggle.button_pressed = hold_to_run
	run_toggle.tooltip_text = "Switch between walk-first and run-first movement."
	run_toggle.toggled.connect(func(enabled: bool) -> void:
		hold_to_run = enabled
		_save_run_settings())
	parent.add_child(run_toggle)


func _make_challenge_selector(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = "Run mode"
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.78, 0.82, 0.9))
	row.add_child(label)
	var selector := OptionButton.new()
	selector.add_item("Standard")
	selector.add_item("Daily seed")
	selector.add_item("Relentless")
	selector.add_item("Daily + Relentless")
	selector.tooltip_text = "Daily seed fixes the encounter and pickup randomness for today. Relentless hounds move 8% faster."
	selector.add_theme_font_size_override("font_size", 15)
	selector.selected = (1 if daily_challenge else 0) + (2 if hard_mode else 0)
	selector.item_selected.connect(func(index: int) -> void:
		daily_challenge = index == 1 or index == 3
		hard_mode = index >= 2
		_save_run_settings())
	row.add_child(selector)
	parent.add_child(row)
	var assist := CheckButton.new()
	assist.text = "Story assist: slower hounds, longer bite tells"
	assist.button_pressed = story_assist
	assist.tooltip_text = "Reduces enemy approach speed and gives more time to react. It does not change story content or campaign rewards."
	assist.toggled.connect(func(enabled: bool) -> void:
		story_assist = enabled
		_save_run_settings())
	parent.add_child(assist)
	var tips := CheckButton.new()
	tips.text = "Show first-run combat tips"
	tips.button_pressed = tutorial_tips
	tips.toggled.connect(func(enabled: bool) -> void:
		tutorial_tips = enabled
		_save_run_settings())
	parent.add_child(tips)


func _style_result_panel(panel: PanelContainer, title: String,
		border: Color, title_tint: Color) -> void:
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		var result_style := style.duplicate() as StyleBoxFlat
		result_style.border_color = border
		panel.add_theme_stylebox_override("panel", result_style)
	var panel_box := panel.get_child(0) as VBoxContainer
	if panel_box != null and panel_box.get_child_count() > 0:
		var title_label := panel_box.get_child(0) as Label
		if title_label != null:
			title_label.text = title
			title_label.add_theme_color_override("font_color", title_tint)


func _make_visual_toggle(parent: VBoxContainer, caption: String,
		setting: String, enabled_now: bool) -> void:
	var toggle := CheckButton.new()
	toggle.text = caption
	toggle.tooltip_text = {
		"flashes": "Suppress screen flashes and pulsing health feedback.",
		"particles": "Reduce weather, smoke, footsteps, and brief combat bursts.",
		"glow": "Lower bloom and emissive light intensity.",
		"motion": "Reduce camera shake, bobbing, and environmental sway.",
		"vibration": "Enable or disable controller rumble on impacts and kills.",
	}.get(setting, "Visual accessibility option.")
	toggle.button_pressed = enabled_now
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.add_theme_font_size_override("font_size", 16)
	toggle.add_theme_color_override("font_color", Color(0.84, 0.87, 0.94))
	if not _visual_toggles.has(setting):
		_visual_toggles[setting] = []
	(_visual_toggles[setting] as Array).append(toggle)
	toggle.toggled.connect(func(enabled: bool) -> void:
		match setting:
			"flashes": reduced_flashes = enabled
			"particles": reduced_particles = enabled
			"glow": reduced_glow = enabled
			"motion": reduced_motion = enabled
			"vibration": controller_vibration = enabled
		for peer in _visual_toggles[setting] as Array:
			if peer != toggle:
				(peer as CheckButton).set_pressed_no_signal(enabled)
		_save_visual_settings())
	parent.add_child(toggle)
