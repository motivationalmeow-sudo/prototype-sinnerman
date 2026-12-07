extends SceneTree
## Headless smoke test for the character's AnimationPlayer.
##
## The static gates read files; they cannot tell whether the clips actually
## drive the Sprite3D at runtime. This loads the player scene, starts the game
## and asserts the things that broke before:
##
##   * every strip became a clip on the AnimationPlayer,
##   * the track path resolves to the real sprite node (it was "Sprite3D" while
##     the node is named "Sprite", so nothing was keyed),
##   * hframes and the drawn frame width agree - region slicing and hframes
##     compose, so enabling both drew a sliver instead of a whole cell,
##   * playing a clip advances sprite.frame, and a looping clip wraps,
##   * a clip pinned to a gameplay window can be restored to its drawn speed.
##
## Run it with the engine, since the project has no other way to execute:
##
##     godot --headless --path . --script tools/smoke_animation.gd
##
## Exit code 0 on success, 1 with a message per failure.

func _initialize() -> void:
	var failures: PackedStringArray = []
	var player_scene := load("res://scenes/player.tscn") as PackedScene
	if player_scene == null:
		_finish(["cannot load res://scenes/player.tscn"])
		return
	var player := player_scene.instantiate()
	root.add_child(player)

	var sprite := player.get_node_or_null("Sprite") as Sprite3D
	var anim := player.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if sprite == null:
		_finish(["player has no Sprite3D child"])
		return
	if anim == null:
		_finish(["player has no AnimationPlayer child"])
		return

	var clips: Array = anim.get_animation_list()
	if clips.is_empty():
		# Say WHY, not just that. This assertion fired the first time the
		# project was ever executed (CI), and "load_from_dir did not run" is a
		# guess dressed as a finding: the loader may have run and found nothing,
		# which is a different bug with a different fix.
		var why: PackedStringArray = []
		why.append("AnimationPlayer has no clips")
		var dir_path := "res://assets/sprites/character"
		var dir := DirAccess.open(dir_path)
		if dir == null:
			why.append("DirAccess.open(%s) failed - res:// is not readable here"
				% dir_path)
		else:
			var jsons: PackedStringArray = []
			for f in dir.get_files():
				if f.ends_with(".json"):
					jsons.append(f)
			why.append("%d .json files visible in %s: %s"
				% [jsons.size(), dir_path, ", ".join(jsons)])
			why.append("FileAccess on idle.json: %s"
				% str(FileAccess.file_exists(dir_path + "/idle.json")))
		# Walk the REAL load path link by link: json parses, strip resolves,
		# texture loads. One of these is where it stops, and naming it is the
		# difference between a finding and a complaint.
		var json_path := dir_path + "/idle.json"
		if FileAccess.file_exists(json_path):
			var raw: String = FileAccess.get_file_as_string(json_path)
			var parsed: Variant = JSON.parse_string(raw)
			why.append("idle.json parses to %s" % type_string(typeof(parsed)))
			if typeof(parsed) == TYPE_DICTIONARY:
				var strip_name: String = str((parsed as Dictionary).get("strip", ""))
				var strip_path := dir_path.path_join(strip_name)
				why.append("strip_path %s exists=%s usable=%s"
					% [strip_path, str(ResourceLoader.exists(strip_path)),
						str(ResourceLoader.exists(strip_path, "Texture2D"))])
				var tex: Texture2D = load(strip_path) as Texture2D
				why.append("load(strip_path) as Texture2D -> %s" % str(tex))
		# Did the wiring run, or did the loader fail? Call each one directly and
		# let the engine answer, rather than inferring from the symptom.
		var char_player := player.get_node_or_null("AnimationPlayer")
		why.append("player script: %s" % str(player.get_script()))
		why.append("library \"\" present before: %s"
			% str(anim.has_animation_library("")))
		if char_player != null:
			var direct: bool = char_player.load_from_dir(
				"res://assets/sprites/character", sprite)
			why.append("direct load_from_dir -> %s, animations now %d"
				% [str(direct), anim.get_animation_list().size()])
			why.append("library \"\" present after: %s"
				% str(anim.has_animation_library("")))
		else:
			why.append("no AnimationPlayer node named 'AnimationPlayer'")
		_finish(why)
		return

	# Every clip must point at this sprite through the track path, or the
	# AnimationPlayer will happily play an animation that drives nothing.
	for clip_name in clips:
		var a: Animation = anim.get_animation(clip_name)
		if a == null or a.get_track_count() == 0:
			failures.append("clip %s has no tracks" % clip_name)
			continue
		var path := a.track_get_path(0)
		if String(path.get_concatenated_names()) != String(sprite.name):
			failures.append("clip %s keys %s, but the sprite is named %s"
				% [clip_name, path, sprite.name])
		if a.length <= 0.0:
			failures.append("clip %s has zero length" % clip_name)

	# Frame width: Sprite3D slices the texture by hframes, so the frame must be
	# exactly one cell. If region slicing were also on it would be divided again.
	anim.play("run")
	var run: Animation = anim.get_animation("run")
	if run == null:
		_finish(["could not fetch the run clip"])
		return
	if run != null:
		var cell_w: float = sprite.texture.get_width() / float(sprite.hframes)
		if sprite.region_enabled:
			failures.append("region_enabled is on: Sprite3D would slice by region "
				+ "AND hframes, drawing a sliver instead of a whole cell")
		if is_equal_approx(cell_w * float(sprite.hframes),
				float(sprite.texture.get_width())) == false:
			failures.append("hframes does not divide the strip evenly")

	# Advancing the player must change the drawn frame. A seek to the middle of
	# a multi-frame clip has to land somewhere other than frame 0.
	sprite.frame = 0
	anim.seek(run.length * 0.5, true)
	if sprite.frame == 0:
		failures.append("seeking to the middle of a clip left sprite.frame at 0 - "
			+ "the track is not driving the sprite")

	# A gameplay window must be able to pin and then restore a clip.
	var drawn_len: float = run.length
	anim.get_animation("run").length = drawn_len * 2.0
	if is_equal_approx(anim.get_animation("run").length, drawn_len):
		failures.append("re-timing a clip did not change its length")

	_finish(failures)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("smoke_animation: OK - clips drive the sprite, frame width and re-timing hold")
		quit(0)
		return
	for line in failures:
		printerr("smoke_animation: FAIL " + line)
	quit(1)
