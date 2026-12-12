class_name WorldDefinition
extends Resource
## One world is five ordered stages: four regular stages and a boss stage.

@export var id: StringName
@export var display_name: String = "Untitled World"
@export_multiline var synopsis: String = ""
@export var biome: BiomeDefinition
@export var stages: Array[CampaignStage] = []
@export var map_art: Texture2D
@export var world_intro: CutsceneDefinition
@export var world_outro: CutsceneDefinition


func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if String(id).is_empty():
		problems.append("World ID is required")
	if biome == null:
		problems.append("World '%s' has no biome" % id)
	if stages.size() != 5:
		problems.append("World '%s' must contain four levels and one boss stage" % id)
	var stage_ids: Dictionary = {}
	for index in stages.size():
		var stage := stages[index]
		if stage == null:
			problems.append("World '%s' stage %d is empty" % [id, index + 1])
			continue
		if String(stage.id).is_empty():
			problems.append("World '%s' stage %d needs an ID" % [id, index + 1])
		elif stage_ids.has(stage.id):
			problems.append("World '%s' has duplicate stage ID '%s'" % [id, stage.id])
		else:
			stage_ids[stage.id] = true
		if stage.boss_stage != (index == 4):
			problems.append("World '%s' stage %d must %sbe the boss stage" % [
				id, index + 1, "" if index == 4 else "not "])
	return problems
