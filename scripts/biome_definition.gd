class_name BiomeDefinition
extends Resource
## Presentation and rules profile for a campaign world; editable in the Inspector.

@export var id: StringName
@export var display_name: String = "Untitled Biome"
@export_multiline var description: String = ""
@export var sky_color: Color = Color(0.02, 0.03, 0.08)
@export var fog_color: Color = Color(0.04, 0.05, 0.08)
@export_range(0.0, 0.2, 0.001) var fog_density: float = 0.016
@export_range(0.0, 2.0, 0.01) var ambient_energy: float = 0.7
@export var ambient_color: Color = Color(0.3, 0.32, 0.38)
@export var background_layers: Array[Texture2D] = []
@export var music: AudioStream
@export var ambient_audio: AudioStream
@export var hazard_ids: Array[StringName] = []
@export var accent_color: Color = Color(0.75, 0.65, 0.4)


func apply_to(world_environment: WorldEnvironment) -> void:
	if world_environment == null:
		return
	var environment: Environment = Environment.new()
	if world_environment.environment != null:
		environment = world_environment.environment.duplicate(true) as Environment
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = sky_color
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = ambient_color
	environment.ambient_light_energy = ambient_energy
	environment.fog_enabled = fog_density > 0.0
	environment.fog_light_color = fog_color
	environment.fog_density = fog_density
	world_environment.environment = environment
