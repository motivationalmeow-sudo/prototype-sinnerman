extends Node3D
## Standalone in-game sheet for checking placeholder art after replacement.

const ITEMS: Array[Dictionary] = [
	{"name": "Player", "path": "res://assets/placeholders/sprites/player.png"},
	{"name": "Hound", "path": "res://assets/placeholders/sprites/hound.png"},
	{"name": "Soul", "path": "res://assets/placeholders/sprites/soul.png"},
	{"name": "Heart", "path": "res://assets/placeholders/sprites/heart.png"},
	{"name": "Rock 1", "path": "res://assets/placeholders/sprites/rock_1.png"},
	{"name": "Rock 2", "path": "res://assets/placeholders/sprites/rock_2.png"},
	{"name": "Rock 3", "path": "res://assets/placeholders/sprites/rock_3.png"},
	{"name": "Gate closed", "path": "res://assets/placeholders/sprites/portal_closed.png"},
	{"name": "Gate open", "path": "res://assets/placeholders/sprites/portal_open.png"},
	{"name": "Armed idle", "path": "res://assets/placeholders/sprites/character/idle_strip.png", "frames": 4, "cell_width": 188, "cell_height": 236},
	{"name": "Armed run", "path": "res://assets/placeholders/sprites/character/run_strip.png", "frames": 8, "cell_width": 230, "cell_height": 196},
	{"name": "Unarmed idle", "path": "res://assets/placeholders/sprites/character_unarmed/idle_strip.png", "frames": 4, "cell_width": 188, "cell_height": 236},
	{"name": "Ground texture", "path": "res://assets/placeholders/textures/ground.png"},
	{"name": "Distant region", "path": "res://assets/placeholders/textures/backgrounds/far_plate.png"},
	{"name": "Midground", "path": "res://assets/placeholders/textures/backgrounds/mid_plate.png"},
	{"name": "Cliff texture", "path": "res://assets/placeholders/textures/backgrounds/cliff_strip.png"},
]

var _animated: Array[Dictionary] = []
var _frame_clock := 0.0


func _ready() -> void:
	var camera := Camera3D.new()
	camera.name = "GalleryCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 14.0
	camera.position = Vector3(0.0, 2.4, 16.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 2.4, 0.0), Vector3.UP)
	camera.current = true
	for i in ITEMS.size():
		_add_item(ITEMS[i], i)
	_add_title()


func _add_item(item: Dictionary, index: int) -> void:
	var texture := load(str(item["path"])) as Texture2D
	if texture == null:
		push_warning("Art gallery: missing asset " + str(item["path"]))
		return
	var column := index % 4
	var row := floori(float(index) / 4.0)
	var cell := Vector2(-5.7 + float(column) * 3.8, 5.3 - float(row) * 3.0)
	var frames := int(item.get("frames", 1))
	var cell_width := int(item.get("cell_width", texture.get_width()))
	var cell_height := int(item.get("cell_height", texture.get_height()))
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	sprite.hframes = frames
	sprite.pixel_size = minf(1.6 / float(cell_width), 1.55 / float(cell_height))
	sprite.position = Vector3(cell.x, cell.y, 0.0)
	add_child(sprite)
	var caption := Label3D.new()
	caption.text = str(item["name"])
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	caption.position = Vector3(cell.x, cell.y - 1.0, 0.0)
	caption.pixel_size = 0.006
	caption.font_size = 34
	caption.outline_size = 8
	caption.modulate = Color(0.82, 0.87, 0.95)
	add_child(caption)
	if frames > 1:
		_animated.append({"sprite": sprite, "frames": frames})


func _add_title() -> void:
	var title := Label3D.new()
	title.text = "PLACEHOLDER ART CHECK  ·  ESC TO RETURN"
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.position = Vector3(0.0, 7.15, 0.0)
	title.pixel_size = 0.009
	title.font_size = 42
	title.outline_size = 10
	title.modulate = Color(0.66, 0.83, 0.96)
	add_child(title)


func _process(delta: float) -> void:
	_frame_clock += delta
	if _frame_clock < 0.14:
		return
	_frame_clock = 0.0
	for entry in _animated:
		var sprite := entry["sprite"] as Sprite3D
		var frames := int(entry["frames"])
		sprite.frame = (sprite.frame + 1) % frames


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
