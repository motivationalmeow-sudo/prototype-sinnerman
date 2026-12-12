class_name CampaignDefinition
extends Resource
## Top-level campaign registry. Edit this Resource in Godot to reorder/add worlds.

@export var id: StringName = &"main_campaign"
@export var display_name: String = "The Sinnerman's Road"
@export var worlds: Array[WorldDefinition] = []


func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if worlds.size() != 5:
		problems.append("Campaign must contain five worlds")
	var world_ids: Dictionary = {}
	var stage_ids: Dictionary = {}
	for world in worlds:
		if world == null:
			problems.append("Campaign contains an empty world slot")
			continue
		for problem in world.validate():
			problems.append(problem)
		if world_ids.has(world.id):
			problems.append("Duplicate world ID '%s'" % world.id)
		world_ids[world.id] = true
		for stage in world.stages:
			if stage == null:
				continue
			if stage_ids.has(stage.id):
				problems.append("Duplicate campaign stage ID '%s'" % stage.id)
			stage_ids[stage.id] = true
	return problems
