class_name CutscenePlayer
extends CanvasLayer
## Reusable, editor-authored visual-novel player. Call play_sequence(resource).

signal sequence_finished(cutscene_id: StringName, was_skipped: bool)

@export var animation_duration: float = 0.28

var _sequence: CutsceneDefinition
var _index: int = -1
var _generation: int = 0
var _was_skipped: bool = false
var _typing_tween: Tween
var _auto_timer: Timer
var _background: TextureRect
var _portrait: TextureRect
var _speaker: Label
var _body: RichTextLabel
var _counter: Label
var _hint: Label
var _continue_button: Button
var _root: Control


func _ready() -> void:
	_build_ui()
	_root.hide()
	hide()


func play_sequence(sequence: CutsceneDefinition) -> void:
	if sequence == null or sequence.beats.is_empty():
		return
	for requirement in sequence.require_flags:
		if not CampaignState.has_flag(requirement):
			return
	_sequence = sequence
	_index = -1
	_was_skipped = false
	_generation += 1
	_hint.text = _hint_text()
	_root.show()
	show()
	_continue_button.grab_focus()
	_advance()


func is_playing() -> bool:
	return _sequence != null and _index >= 0


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_playing() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		if _sequence.skippable:
			_finish(true)
			get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_T:
		var speeds := [0.5, 1.0, 1.5, 2.0]
		var current := speeds.find(CampaignState.cutscene_text_speed)
		CampaignState.set_cutscene_accessibility(
			float(speeds[(current + 1) % speeds.size()]),
			CampaignState.reduced_cutscene_motion)
		_hint.text = _hint_text()
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_M:
		CampaignState.set_cutscene_accessibility(
			CampaignState.cutscene_text_speed,
			not CampaignState.reduced_cutscene_motion)
		_hint.text = _hint_text()
		get_viewport().set_input_as_handled()
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_advance_cutscene()
		get_viewport().set_input_as_handled()


func _advance_cutscene() -> void:
	if not is_playing():
		return
	if _body.visible_characters < _body.get_total_character_count():
		_finish_typing()
	else:
		_advance()


func _advance() -> void:
	_auto_timer.stop()
	_index += 1
	if _index >= _sequence.beats.size():
		_finish(false)
		return
	_generation += 1
	var generation := _generation
	var beat := _sequence.beats[_index]
	_background.texture = beat.background
	_portrait.texture = beat.portrait
	_speaker.text = beat.speaker
	_body.text = beat.text
	_body.visible_characters = 0
	_counter.text = "%02d / %02d" % [_index + 1, _sequence.beats.size()]
	_portrait.modulate.a = 1.0
	_portrait.position.x = 0.0
	_portrait.scale = Vector2.ONE
	_root.modulate.a = 1.0
	if not CampaignState.reduced_cutscene_motion and beat.motion != CutsceneBeat.Motion.NONE:
		var tween := create_tween().set_parallel(true)
		_root.modulate.a = 0.0
		tween.tween_property(_root, "modulate:a", 1.0, animation_duration)
		if beat.motion == CutsceneBeat.Motion.ENTER_LEFT \
				or beat.motion == CutsceneBeat.Motion.ENTER_RIGHT:
			var direction := -1.0 if beat.motion == CutsceneBeat.Motion.ENTER_LEFT else 1.0
			_portrait.position.x = 48.0 * direction
			tween.tween_property(_portrait, "position:x", 0.0, animation_duration)
		elif beat.motion == CutsceneBeat.Motion.FOCUS:
			_portrait.scale = Vector2(1.08, 1.08)
			tween.tween_property(_portrait, "scale", Vector2.ONE, animation_duration)
	var char_count := _body.get_total_character_count()
	var seconds := maxf(0.15, float(char_count) / (48.0 * CampaignState.cutscene_text_speed))
	if _typing_tween != null:
		_typing_tween.kill()
	_typing_tween = create_tween()
	_typing_tween.tween_property(_body, "visible_characters", char_count, seconds)
	if beat.auto_advance_seconds > 0.0:
		_auto_timer.start(maxf(beat.auto_advance_seconds, seconds))
	if not beat.voice == null:
		$Voice.stream = beat.voice
		$Voice.play()
	for flag in beat.narrative_flags:
		CampaignState.add_flag(flag)
	if generation != _generation:
		return


func _finish_typing() -> void:
	if _typing_tween != null and _typing_tween.is_running():
		_typing_tween.kill()
	_body.visible_characters = _body.get_total_character_count()


func _finish(skipped: bool) -> void:
	if not is_playing():
		return
	_was_skipped = skipped
	var finished_id := _sequence.id
	for flag in _sequence.grant_flags_on_complete:
		CampaignState.add_flag(flag)
	CampaignState.mark_cutscene_seen(finished_id)
	_sequence = null
	_index = -1
	_auto_timer.stop()
	if _typing_tween != null:
		_typing_tween.kill()
	_root.hide()
	hide()
	sequence_finished.emit(finished_id, _was_skipped)


func _hint_text() -> String:
	var skip_text := "Esc skip" if _sequence == null or _sequence.skippable else ""
	var motion_text := "reduced" if CampaignState.reduced_cutscene_motion else "full"
	return "Enter / Space · %s · T %.1fx · M %s" % [
		skip_text, CampaignState.cutscene_text_speed, motion_text]


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.02, 0.04, 0.95)
	_root.add_child(shade)
	_background = TextureRect.new()
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_background)
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.015, 0.02, 0.04, 0.46)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(veil)
	_portrait = TextureRect.new()
	_portrait.position = Vector2(68, 80)
	_portrait.size = Vector2(390, 480)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_portrait)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.08
	panel.anchor_top = 0.69
	panel.anchor_right = 0.92
	panel.anchor_bottom = 0.93
	_root.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 22)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	_speaker = Label.new()
	_speaker.add_theme_font_size_override("font_size", 20)
	column.add_child(_speaker)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = false
	_body.fit_content = true
	_body.scroll_active = false
	_body.add_theme_font_size_override("normal_font_size", 25)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_body)
	var footer := HBoxContainer.new()
	column.add_child(footer)
	_counter = Label.new()
	_counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_counter)
	_hint = Label.new()
	_hint.text = _hint_text()
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	footer.add_child(_hint)
	_continue_button = Button.new()
	_continue_button.text = "Continue"
	_continue_button.pressed.connect(_advance_cutscene)
	footer.add_child(_continue_button)
	_auto_timer = Timer.new()
	_auto_timer.one_shot = true
	_auto_timer.timeout.connect(_advance)
	add_child(_auto_timer)
	var voice := AudioStreamPlayer.new()
	voice.name = "Voice"
	add_child(voice)
