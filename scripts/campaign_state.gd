extends Node
## Persistent campaign progress, narrative flags, and cutscene accessibility settings.
## Saved separately from run records so starting a fresh run does not erase the campaign.

const SAVE_PATH := "user://campaign_progress.cfg"

var completed_stages: Array[String] = []
var narrative_flags: Array[String] = []
var seen_cutscenes: Array[String] = []
var current_stage_id: String = "world_01_level_01"
var progress_started: bool = false
var cutscene_text_speed: float = 1.0
var reduced_cutscene_motion: bool = false


func _ready() -> void:
	_load()


func set_current_stage(stage_id: StringName) -> void:
	if String(stage_id).is_empty():
		return
	current_stage_id = String(stage_id)
	progress_started = true
	_save()


func has_progress_save() -> bool:
	return progress_started


func is_stage_unlocked(stage: CampaignStage, previous_stage_id: StringName = &"") -> bool:
	if stage == null:
		return false
	if not String(previous_stage_id).is_empty() and not is_stage_complete(previous_stage_id):
		return false
	for requirement in stage.required_flags:
		if not has_flag(requirement):
			return false
	return true


func complete_stage(stage_id: StringName, granted_flags: Array[StringName] = []) -> void:
	var id := String(stage_id)
	if not completed_stages.has(id):
		completed_stages.append(id)
	add_flag(StringName("stage_complete:" + id))
	for flag in granted_flags:
		add_flag(flag)
	_save()


func is_stage_complete(stage_id: StringName) -> bool:
	return completed_stages.has(String(stage_id))


func add_flag(flag: StringName) -> void:
	var value := String(flag)
	if value.is_empty() or narrative_flags.has(value):
		return
	narrative_flags.append(value)
	_save()


func has_flag(flag: StringName) -> bool:
	return narrative_flags.has(String(flag))


func mark_cutscene_seen(cutscene_id: StringName) -> void:
	var value := String(cutscene_id)
	if value.is_empty() or seen_cutscenes.has(value):
		return
	seen_cutscenes.append(value)
	_save()


func has_seen_cutscene(cutscene_id: StringName) -> bool:
	return seen_cutscenes.has(String(cutscene_id))


func set_cutscene_accessibility(text_speed: float, reduce_motion: bool) -> void:
	cutscene_text_speed = clampf(text_speed, 0.5, 2.0)
	reduced_cutscene_motion = reduce_motion
	_save()


func _load() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return
	completed_stages.assign(config.get_value("campaign", "completed_stages", []))
	narrative_flags.assign(config.get_value("campaign", "narrative_flags", []))
	seen_cutscenes.assign(config.get_value("campaign", "seen_cutscenes", []))
	current_stage_id = str(config.get_value("campaign", "current_stage_id", current_stage_id))
	progress_started = bool(config.get_value(
		"campaign", "progress_started",
		config.has_section_key("campaign", "current_stage_id") or not completed_stages.is_empty()))
	cutscene_text_speed = clampf(float(config.get_value("accessibility", "text_speed", 1.0)), 0.5, 2.0)
	reduced_cutscene_motion = bool(config.get_value("accessibility", "reduced_motion", false))


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("campaign", "completed_stages", completed_stages)
	config.set_value("campaign", "narrative_flags", narrative_flags)
	config.set_value("campaign", "seen_cutscenes", seen_cutscenes)
	config.set_value("campaign", "current_stage_id", current_stage_id)
	config.set_value("campaign", "progress_started", progress_started)
	config.set_value("accessibility", "text_speed", cutscene_text_speed)
	config.set_value("accessibility", "reduced_motion", reduced_cutscene_motion)
	config.save(SAVE_PATH)
