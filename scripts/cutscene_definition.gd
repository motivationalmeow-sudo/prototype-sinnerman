class_name CutsceneDefinition
extends Resource
## Reusable visual-novel sequence. Add/remove/reorder beats directly in the Inspector.

@export var id: StringName
@export var title: String = ""
@export var skippable: bool = true
@export var replayable: bool = true
@export var require_flags: Array[StringName] = []
@export var grant_flags_on_complete: Array[StringName] = []
@export var beats: Array[CutsceneBeat] = []
