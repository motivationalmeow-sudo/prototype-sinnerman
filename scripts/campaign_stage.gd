class_name CampaignStage
extends Resource
## Editor-authored campaign stage data. A stage can point to a scene once it is built.

@export var id: StringName
@export var title: String = "Untitled Stage"
@export_multiline var summary: String = ""
@export var scene: PackedScene
@export var biome: BiomeDefinition
@export var boss_stage: bool = false
@export var boss_id: StringName
@export var intro_cutscene: CutsceneDefinition
@export var outro_cutscene: CutsceneDefinition
@export var required_flags: Array[StringName] = []
@export var grant_flags: Array[StringName] = []
@export_range(0, 99, 1) var souls_required: int = 0
@export var wave_profile: Resource
