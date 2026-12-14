extends Node
## Persistent campaign progress, narrative flags, and cutscene accessibility settings.
## Saved separately from run records so starting a fresh run does not erase the campaign.

const SAVE_PATH := "user://campaign_progress.cfg"
const HERO_LEVEL_CAP: int = 30

var completed_stages: Array[String] = []
var stage_records: Dictionary = {}
var narrative_flags: Array[String] = []
var seen_cutscenes: Array[String] = []
var current_stage_id: String = "world_01_level_01"
var progress_started: bool = false
var hero_level: int = 1
var hero_xp: int = 0
var unspent_attribute_points: int = 0
var might: int = 0
var vitality: int = 0
var agility: int = 0
var gear_inventory: Array[String] = []
var equipped_gear: Dictionary = {}
var equipped_gear_power: Dictionary = {}
var cutscene_text_speed: float = 1.0
var reduced_cutscene_motion: bool = false


func _ready() -> void:
	_load()


func xp_for_next_level() -> int:
	return 100 + (hero_level - 1) * 35


func award_hero_xp(amount: int) -> int:
	## Campaign XP persists through death. Return levels gained so the caller can
	## apply the growth and report the milestone to the player.
	if amount <= 0 or hero_level >= HERO_LEVEL_CAP:
		return 0
	hero_xp += amount
	var gained := 0
	while hero_level < HERO_LEVEL_CAP and hero_xp >= xp_for_next_level():
		hero_xp -= xp_for_next_level()
		hero_level += 1
		gained += 1
	if hero_level >= HERO_LEVEL_CAP:
		hero_xp = 0
	unspent_attribute_points += gained
	_save()
	return gained


func spend_attribute_point(attribute: StringName) -> bool:
	if unspent_attribute_points <= 0:
		return false
	match attribute:
		&"might": might = mini(12, might + 1)
		&"vitality": vitality = mini(12, vitality + 1)
		&"agility": agility = mini(12, agility + 1)
		_:
			return false
	unspent_attribute_points -= 1
	_save()
	return true


func hero_attack_bonus() -> int:
	return mini(4, floori(float(might) / 3.0))


func hero_health_bonus() -> int:
	return mini(6, floori(float(vitality) / 2.0))


func hero_dash_bonus() -> int:
	return mini(3, floori(float(agility) / 4.0))


func acquire_gear(gear: GearDefinition) -> bool:
	## Store every discovered item, and auto-equip only a higher-power item in
	## its own slot. Returns true when it changed the active build.
	if gear == null or gear.id == &"unnamed_gear":
		return false
	var gear_id := String(gear.id)
	if not gear_inventory.has(gear_id):
		gear_inventory.append(gear_id)
	var slot := String(gear.slot_name())
	var old_power := int(equipped_gear_power.get(slot, 0))
	var improved := not equipped_gear.has(slot) or gear.power > old_power
	if improved:
		equipped_gear[slot] = gear_id
		equipped_gear_power[slot] = gear.power
	_save()
	return improved


func equip_gear(gear: GearDefinition) -> bool:
	if gear == null or not gear_inventory.has(String(gear.id)):
		return false
	var slot := String(gear.slot_name())
	equipped_gear[slot] = String(gear.id)
	equipped_gear_power[slot] = gear.power
	_save()
	return true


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


func record_stage_result(
		stage_id: StringName, run_time: float, clean_waves: int,
		total_waves: int, hits_taken: int) -> void:
	var id := String(stage_id)
	var previous: Dictionary = stage_records.get(id, {})
	var best_time := minf(float(previous.get("best_time", run_time)), run_time)
	var best_clean := maxi(int(previous.get("best_clean_waves", 0)), clean_waves)
	var perfect := bool(previous.get("no_hit", false)) or hits_taken == 0
	stage_records[id] = {
		"best_time": best_time,
		"best_clean_waves": best_clean,
		"total_waves": maxi(int(previous.get("total_waves", 0)), total_waves),
		"no_hit": perfect,
	}
	_save()


func stage_record_label(stage_id: StringName) -> String:
	var record: Dictionary = stage_records.get(String(stage_id), {})
	if record.is_empty():
		return "CLEARED"
	var medal := "CLEARED"
	if bool(record.get("no_hit", false)):
		medal = "PERFECT"
	elif int(record.get("best_clean_waves", 0)) >= int(record.get("total_waves", 999)):
		medal = "CLEAN"
	var best_time := maxf(0.0, float(record.get("best_time", 0.0)))
	if best_time <= 0.0:
		return medal
	var minutes := int(best_time / 60.0)
	var seconds := int(best_time) % 60
	return "%s · PB %d:%02d" % [medal, minutes, seconds]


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
	stage_records = config.get_value("campaign", "stage_records", {})
	narrative_flags.assign(config.get_value("campaign", "narrative_flags", []))
	seen_cutscenes.assign(config.get_value("campaign", "seen_cutscenes", []))
	current_stage_id = str(config.get_value("campaign", "current_stage_id", current_stage_id))
	hero_level = clampi(int(config.get_value("character", "level", 1)), 1, HERO_LEVEL_CAP)
	hero_xp = maxi(0, int(config.get_value("character", "xp", 0)))
	if config.has_section_key("character", "attribute_points"):
		unspent_attribute_points = maxi(0, int(config.get_value("character", "attribute_points", 0)))
	else:
		# Migrate profiles from the first XP/level pass, before levels granted
		# spendable build points.
		unspent_attribute_points = maxi(0, hero_level - 1)
	might = clampi(int(config.get_value("character", "might", 0)), 0, 12)
	vitality = clampi(int(config.get_value("character", "vitality", 0)), 0, 12)
	agility = clampi(int(config.get_value("character", "agility", 0)), 0, 12)
	gear_inventory.assign(config.get_value("character", "gear_inventory", []))
	equipped_gear = config.get_value("character", "equipped_gear", {})
	equipped_gear_power = config.get_value("character", "equipped_gear_power", {})
	progress_started = bool(config.get_value(
		"campaign", "progress_started",
		config.has_section_key("campaign", "current_stage_id") or not completed_stages.is_empty()))
	cutscene_text_speed = clampf(float(config.get_value("accessibility", "text_speed", 1.0)), 0.5, 2.0)
	reduced_cutscene_motion = bool(config.get_value("accessibility", "reduced_motion", false))


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("campaign", "completed_stages", completed_stages)
	config.set_value("campaign", "stage_records", stage_records)
	config.set_value("campaign", "narrative_flags", narrative_flags)
	config.set_value("campaign", "seen_cutscenes", seen_cutscenes)
	config.set_value("campaign", "current_stage_id", current_stage_id)
	config.set_value("campaign", "progress_started", progress_started)
	config.set_value("character", "level", hero_level)
	config.set_value("character", "xp", hero_xp)
	config.set_value("character", "attribute_points", unspent_attribute_points)
	config.set_value("character", "might", might)
	config.set_value("character", "vitality", vitality)
	config.set_value("character", "agility", agility)
	config.set_value("character", "gear_inventory", gear_inventory)
	config.set_value("character", "equipped_gear", equipped_gear)
	config.set_value("character", "equipped_gear_power", equipped_gear_power)
	config.set_value("accessibility", "text_speed", cutscene_text_speed)
	config.set_value("accessibility", "reduced_motion", reduced_cutscene_motion)
	config.save(SAVE_PATH)
