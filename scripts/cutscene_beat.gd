class_name CutsceneBeat
extends Resource
## One visual-novel beat. Portraits, backgrounds, text, and timing are editor-authored.

enum Motion { NONE, ENTER_LEFT, ENTER_RIGHT, FOCUS, FADE }

@export var speaker: String = ""
@export_multiline var text: String = ""
@export var portrait: Texture2D
@export var background: Texture2D
@export var expression: StringName = &"default"
@export var motion: Motion = Motion.FADE
@export var voice: AudioStream
@export_range(0.0, 30.0, 0.1) var auto_advance_seconds: float = 0.0
@export var narrative_flags: Array[StringName] = []
