class_name CampaignMap
extends CanvasLayer
## Campaign selection screen generated from CampaignDefinition resources.

signal stage_selected(stage: CampaignStage)
signal map_closed

@export var campaign: CampaignDefinition

var _world_index: int = 0
var _root: Control
var _world_name: Label
var _synopsis: Label
var _stage_list: VBoxContainer
var _world_tabs: HBoxContainer
var _cutscene_list: VBoxContainer
var _cutscene_player: CutscenePlayer


func _ready() -> void:
	_build_ui()
	_cutscene_player = CutscenePlayer.new()
	_cutscene_player.layer = 40
	add_child(_cutscene_player)
	_root.hide()
	hide()


func open_map() -> void:
	if campaign == null or campaign.worlds.is_empty():
		push_error("CampaignMap needs a CampaignDefinition resource")
		return
	_world_index = clampi(_world_index, 0, campaign.worlds.size() - 1)
	_refresh()
	_root.show()
	show()


func open_map_for_stage(stage: CampaignStage) -> void:
	var target_world := world_index_for_stage(stage)
	if target_world >= 0:
		_world_index = target_world
	open_map()


func close_map(restore_context: bool = true) -> void:
	_root.hide()
	hide()
	if restore_context:
		map_closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		close_map()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	for child in _world_tabs.get_children():
		child.queue_free()
	for index in campaign.worlds.size():
		var tab_world: WorldDefinition = campaign.worlds[index]
		var tab := Button.new()
		tab.text = "%02d  %s" % [index + 1, tab_world.display_name]
		tab.disabled = index != _world_index and not _world_unlocked(index)
		tab.pressed.connect(_select_world.bind(index))
		_world_tabs.add_child(tab)
	var world := campaign.worlds[_world_index]
	_world_name.text = world.display_name
	_synopsis.text = world.synopsis
	var biome_color := world.biome.accent_color if world.biome != null else Color.WHITE
	_world_name.add_theme_color_override("font_color", biome_color)
	for child in _stage_list.get_children():
		child.queue_free()
	for index in world.stages.size():
		var stage := world.stages[index]
		if stage == null:
			continue
		var previous_id: StringName = &""
		if index > 0:
			previous_id = world.stages[index - 1].id
		elif _world_index > 0:
			var previous_world: WorldDefinition = campaign.worlds[_world_index - 1]
			if not previous_world.stages.is_empty() and previous_world.stages[-1] != null:
				previous_id = previous_world.stages[-1].id
		var unlocked := CampaignState.is_stage_unlocked(stage, previous_id)
		var completed := CampaignState.is_stage_complete(stage.id)
		var button := Button.new()
		var kind := "BOSS" if stage.boss_stage else "STAGE %d" % (index + 1)
		var status := CampaignState.stage_record_label(stage.id) if completed else ("READY" if unlocked else "LOCKED")
		if stage.scene == null and not completed:
			status = "SCENE NEEDED" if unlocked else status
		button.text = "%s   %s   %s" % [kind, stage.title, status]
		# Campaign progress is one-way for now: a cleared chapter remains visible
		# in the chronicle but cannot be selected for a repeat run.
		button.disabled = completed or not unlocked or stage.scene == null
		button.pressed.connect(_select_stage.bind(stage))
		_stage_list.add_child(button)
	for child in _cutscene_list.get_children():
		child.queue_free()
	var world_cutscenes: Array[CutsceneDefinition] = []
	if world.world_intro != null:
		world_cutscenes.append(world.world_intro)
	if world.world_outro != null:
		world_cutscenes.append(world.world_outro)
	for cutscene_stage in world.stages:
		if cutscene_stage == null:
			continue
		if cutscene_stage.intro_cutscene != null:
			world_cutscenes.append(cutscene_stage.intro_cutscene)
		if cutscene_stage.outro_cutscene != null:
			world_cutscenes.append(cutscene_stage.outro_cutscene)
	for cutscene: CutsceneDefinition in world_cutscenes:
		if not cutscene.replayable:
			continue
		var replay := Button.new()
		var display_title: String = "Untitled Cutscene"
		if not cutscene.title.is_empty():
			display_title = cutscene.title
		else:
			display_title = str(cutscene.id)
		replay.text = "Replay cutscene: " + display_title
		replay.pressed.connect(_cutscene_player.play_sequence.bind(cutscene))
		_cutscene_list.add_child(replay)


func _world_unlocked(index: int) -> bool:
	if index == 0:
		return true
	var prior: WorldDefinition = campaign.worlds[index - 1]
	if prior.stages.is_empty() or prior.stages[-1] == null:
		return false
	return CampaignState.is_stage_complete(prior.stages[-1].id)


func _select_world(index: int) -> void:
	_world_index = index
	_refresh()


func _select_stage(stage: CampaignStage) -> void:
	if stage.scene != null and not CampaignState.is_stage_complete(stage.id):
		stage_selected.emit(stage)


func world_index_for_stage(stage: CampaignStage) -> int:
	if campaign == null or stage == null:
		return -1
	for world_index in campaign.worlds.size():
		for candidate in campaign.worlds[world_index].stages:
			if candidate == stage:
				return world_index
	return -1


func next_stage_after(stage: CampaignStage) -> CampaignStage:
	## Return the next chapter in world/stage order, or null after the last boss.
	if campaign == null or stage == null:
		return null
	for world_index in campaign.worlds.size():
		var world := campaign.worlds[world_index]
		for stage_index in world.stages.size():
			if world.stages[stage_index].id != stage.id:
				continue
			if stage_index + 1 < world.stages.size():
				return world.stages[stage_index + 1]
			if world_index + 1 < campaign.worlds.size():
				var next_world := campaign.worlds[world_index + 1]
				if not next_world.stages.is_empty():
					return next_world.stages[0]
			return null
	return null


func next_available_stage() -> CampaignStage:
	## Return the earliest unfinished chapter whose predecessor is complete.
	if campaign == null:
		return null
	for world_index in campaign.worlds.size():
		var world := campaign.worlds[world_index]
		for stage_index in world.stages.size():
			var stage := world.stages[stage_index]
			if stage == null or CampaignState.is_stage_complete(stage.id):
				continue
			var previous_id: StringName = &""
			if stage_index > 0:
				previous_id = world.stages[stage_index - 1].id
			elif world_index > 0:
				var previous_world := campaign.worlds[world_index - 1]
				if not previous_world.stages.is_empty():
					previous_id = previous_world.stages[-1].id
			if CampaignState.is_stage_unlocked(stage, previous_id):
				return stage
	return null


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.025, 0.035, 0.06, 0.96)
	_root.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	_root.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	margin.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	var title := Label.new()
	title.text = "THE ROAD AHEAD"
	title.add_theme_font_size_override("font_size", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var back := Button.new()
	back.text = "Back  (Esc)"
	back.pressed.connect(close_map)
	top.add_child(back)
	_world_tabs = HBoxContainer.new()
	_world_tabs.add_theme_constant_override("separation", 8)
	column.add_child(_world_tabs)
	_world_name = Label.new()
	_world_name.add_theme_font_size_override("font_size", 32)
	column.add_child(_world_name)
	_synopsis = Label.new()
	_synopsis.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_synopsis)
	var content_scroll := ScrollContainer.new()
	content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(content_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	content_scroll.add_child(content)
	_stage_list = VBoxContainer.new()
	_stage_list.add_theme_constant_override("separation", 8)
	content.add_child(_stage_list)
	_cutscene_list = VBoxContainer.new()
	_cutscene_list.add_theme_constant_override("separation", 6)
	content.add_child(_cutscene_list)
