extends SceneTree
## Render the actual game and save PNGs, so visual work can be looked at.
##
## `tools/preview_level.py` draws the level with PIL from the same data. It is a
## composition check, and it is useful, but it is not the game: its colours,
## lighting and layering are an approximation written by hand. Visual decisions
## made against it are decisions made against a drawing of the drawing.
##
## This runs the real project through the real renderer and saves what a player
## would see. On a machine with no GPU it needs a software rasteriser and a
## virtual display:
##
##     xvfb-run -s "-screen 0 1280x720x24" \
##       godot --path . --rendering-driver vulkan \
##       --script tools/shoot.gd -- --out res://preview/shots
##
## Arguments after `--`:
##     --out <dir>      where to write shot_<n>_<name>.png
##     --frames <n>     frames to let the scene settle before each shot (default 30)
##
## Exit code 0 when every shot was written, 1 with a message per failure.

## x positions to photograph. The four arenas are at 40, 80, 120, 160 and the
## corridor starts at 0; the camera follows the player, so moving the player is
## how the view is aimed.
const STOPS := [
	{"name": "start", "x": 4.0},
	{"name": "arena1", "x": 40.0},
	{"name": "gap", "x": 72.6},
	{"name": "arena2", "x": 80.0},
	{"name": "arena3", "x": 120.0},
	{"name": "gate", "x": 163.0},
]

var _out_dir: String = "res://preview/shots"
var _settle: int = 30
var _shot: int = -1
var _wait: int = 0
var _main: Node = null
var _player: Node3D = null
var _written: int = 0
var _started: bool = false
var _fail: PackedStringArray = []


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			_out_dir = args[i + 1]
		elif args[i] == "--frames" and i + 1 < args.size():
			_settle = maxi(1, int(args[i + 1]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))

	var scene := load("res://scenes/main.tscn") as PackedScene
	if scene == null:
		_finish(["cannot load res://scenes/main.tscn"])
		return
	_main = scene.instantiate()
	root.add_child(_main)
	_player = _main.get_node_or_null("Player") as Node3D
	if _player == null:
		_finish(["main.tscn has no Player node, so the camera cannot be aimed"])
		return
	# The windows in this project are 1280x720; the HUD scales from there.
	DisplayServer.window_set_size(Vector2i(1280, 720))
	# The start panel covers most of the screen, and it is the one thing the
	# player has already seen. Start the run, or every shot is a shot of the menu.
	# start_run() is called on the FIRST frame, not here. Called straight after
	# add_child() it runs before Main._ready() has finished setting up, the
	# panel is shown afterwards, and every shot is a shot of the menu - which is
	# exactly what happened the first time this shipped.


func _advance() -> void:
	_shot += 1
	_wait = 0
	if _shot >= STOPS.size():
		_finish(_fail)
		return
	var stop: Dictionary = STOPS[_shot]
	# Aim the shot: the camera rig follows the player, so put him there.
	_player.global_position.x = float(stop["x"])


func _process(_delta: float) -> bool:
	if _main == null:
		return true
	if not _started:
		_started = true
		if _main.has_method("start_run"):
			_main.call("start_run")
			# start_run() under a `--script` SceneTree may not reach its own
			# hud.hide_panels(): the menu run does file I/O on user:// and spawns
			# pickups, and a failure part-way aborts the call with the panel
			# still up. The overlay is not what these shots are for, so it is
			# dismissed again explicitly rather than trusted.
			var hud := _main.get_node_or_null("HUD")
			if hud == null:
				_fail.append("no HUD node - the overlay cannot be dismissed")
			elif not hud.has_method("hide_panels"):
				_fail.append("HUD has no hide_panels()")
			else:
				hud.call("hide_panels")
				# Say whether it took. This is the third attempt at dismissing
				# the panel and the previous two were silent, so the next one
				# reports rather than guesses.
				var shown: PackedStringArray = []
				for layer in [hud]:
					for child in (layer as CanvasLayer).get_children():
						if child is Control and (child as Control).visible:
							shown.append(child.name)
				print("shoot: hide_panels() called; visible HUD children: %s"
					% (", ".join(shown) if shown.size() > 0 else "none"))
		else:
			_fail.append("main.tscn has no start_run(), so the shots would all "
				+ "be of the menu")
		return false
	if _shot < 0 or _shot >= STOPS.size():
		return true
	_wait += 1
	# Let the lighting, the particle beds and the camera's own follow settle
	# before the frame is taken. A shot of frame 0 is a shot of the loadscreen.
	if _wait < _settle:
		return false
	var stop: Dictionary = STOPS[_shot]
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		_fail.append("viewport produced no image at %s" % str(stop["name"]))
	else:
		var path := "%s/shot_%02d_%s.png" % [_out_dir, _shot, stop["name"]]
		var err := img.save_png(ProjectSettings.globalize_path(path))
		if err != OK:
			_fail.append("could not write %s (error %d)" % [path, err])
		else:
			_written += 1
			print("shoot: wrote %s  (%dx%d)" % [path, img.get_width(),
				img.get_height()])
	_advance()
	return false


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty() and _written > 0:
		print("shoot: %d shots written to %s" % [_written, _out_dir])
		quit(0)
		return
	for line in failures:
		printerr("shoot: FAIL " + line)
	quit(1)
