class_name StoryNPC
extends Node3D
## A quiet shore-echo the player can approach and question with E.
##
## These figures are non-blocking environmental actors. They do not move or
## trigger dialogue automatically: the player chooses to stop and listen, so a
## line never competes with an attack tell or interrupts combat.

signal dialogue_requested(speaker: String, line: String)

const TALK_REACH: float = 2.8

@export var speaker: String = "THE DROWNED"
@export_multiline var dialogue: String = "The sea remembers."
@export var tint: Color = Color(0.44, 0.76, 0.82, 1.0)

var _player: Player
var _spoken: bool = false
var _time: float = 0.0
var _base_y: float = 0.0
var _prompt: Label3D


func _ready() -> void:
	add_to_group("story_npcs")
	_base_y = position.y
	_build_figure()


func bind_player(player: Player) -> void:
	_player = player


func can_talk(from: Vector3) -> bool:
	if _spoken or _player == null or not _player.active:
		return false
	var dx: float = global_position.x - from.x
	var dy: float = global_position.y - from.y
	return Vector2(dx, dy).length() <= TALK_REACH


func interact() -> void:
	if _spoken or _player == null or not _player.active:
		return
	_spoken = true
	_prompt.hide()
	dialogue_requested.emit(speaker, dialogue)


func reset_for_run() -> void:
	_spoken = false
	_update_prompt()


func _process(delta: float) -> void:
	_time += delta
	if HUD.reduced_motion:
		position.y = _base_y
	else:
		position.y = _base_y + sin(_time * 1.15) * 0.045
	_update_prompt()


func _update_prompt() -> void:
	if _prompt == null:
		return
	_prompt.visible = can_talk(_player.global_position) if _player != null else false


func _build_figure() -> void:
	## A small translucent, low-poly figure: clearly human-shaped, but made of
	## the same spectral light as the souls rather than looking like a fourth
	## combatant. Each placed echo has its own cool/warm tint.
	var ghost_material := StandardMaterial3D.new()
	ghost_material.albedo_color = Color(tint.r, tint.g, tint.b, 0.62)
	ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost_material.emission_enabled = true
	ghost_material.emission = tint * 0.22
	ghost_material.roughness = 1.0

	var robe := CylinderMesh.new()
	robe.top_radius = 0.12
	robe.bottom_radius = 0.31
	robe.height = 1.18
	robe.radial_segments = 7
	_add_piece(robe, ghost_material, Vector3(0.0, 0.75, 0.0))

	var head := SphereMesh.new()
	head.radius = 0.19
	head.height = 0.36
	head.radial_segments = 8
	head.rings = 4
	_add_piece(head, ghost_material, Vector3(0.0, 1.48, 0.0))

	for side in [-1.0, 1.0]:
		var arm := CapsuleMesh.new()
		arm.radius = 0.065
		arm.height = 0.58
		var limb := _add_piece(arm, ghost_material,
			Vector3(side * 0.29, 0.95, 0.0))
		limb.rotation.z = side * -0.62

	var light := OmniLight3D.new()
	light.name = "EchoLight"
	light.position.y = 1.25
	light.light_color = tint
	light.light_energy = 0.42
	light.omni_range = 2.2
	light.shadow_enabled = false
	add_child(light)

	var name_tag := Label3D.new()
	name_tag.name = "Name"
	name_tag.text = speaker
	name_tag.position.y = 2.05
	name_tag.font_size = 36
	name_tag.outline_size = 8
	name_tag.modulate = tint.lightened(0.12)
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.no_depth_test = true
	add_child(name_tag)

	_prompt = Label3D.new()
	_prompt.name = "TalkPrompt"
	_prompt.text = "E  LISTEN"
	_prompt.position.y = 2.38
	_prompt.font_size = 32
	_prompt.outline_size = 8
	_prompt.modulate = Color(0.94, 0.88, 0.7, 1.0)
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.no_depth_test = true
	_prompt.hide()
	add_child(_prompt)


func _add_piece(mesh: PrimitiveMesh, material: Material, at: Vector3) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	piece.position = at
	add_child(piece)
	return piece
