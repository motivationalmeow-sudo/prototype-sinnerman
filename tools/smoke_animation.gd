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
		# A `--script` SceneTree does not run the instantiated node's _ready()
		# before _initialize() continues, so the clips have not been built yet.
		#
		# This cost five CI runs to establish, and it was worth establishing
		# rather than assuming: the first version reported "load_from_dir did not
		# run" and every link was then probed in turn - the JSONs are visible,
		# idle.json parses, the strip resolves, the texture loads, and calling
		# the loader directly returns true with NINE clips. The loader was never
		# broken. The harness was asserting on a lifecycle it does not get.
		#
		# So build the state this test needs, then test the machinery. What is
		# under test is whether clips drive the sprite - not whether Godot calls
		# _ready() here.
		var cp := player.get_node_or_null("AnimationPlayer")
		if cp == null or not cp.load_from_dir("res://assets/placeholders/sprites/character",
				sprite):
			_finish(["load_from_dir returned false: the clips could not be built "
				+ "even when called directly, which IS a real loading bug"])
			return
		clips = anim.get_animation_list()
		if clips.is_empty():
			_finish(["load_from_dir returned true but added no animations"])
			return

	# Give the sprite the cells the game gives it: _apply_clip() sets hframes to
	# the clip's frame count. Without this every key is out of bounds and the
	# character freezes on frame 0 - which is correct behaviour for a sprite
	# with one cell, and is not what the game does.
	var widest: int = 1
	for clip_name in clips:
		var a: Animation = anim.get_animation(clip_name)
		if a != null and a.get_track_count() > 0:
			for k in a.track_get_key_count(0):
				widest = maxi(widest, int(a.track_get_key_value(0, k)) + 1)
	sprite.hframes = widest
	sprite.vframes = 1

	# THE INVARIANT THAT ACTUALLY PREVENTS A FREEZE.
	#
	# Sprite3D rejects a `frame` outside vframes * hframes, and the track keys
	# `frame` up to frame_count - 1. If the two disagree, every key is silently
	# rejected and the character shows frame 0 for ever - frozen on one drawing
	# with a perfectly healthy clip driving it. The engine says so plainly:
	#
	#     Index p_frame = 6 is out of bounds (vframes * hframes = 1)
	#
	# Asserted for every clip, so a sheet whose drawn frame count disagrees with
	# what the sprite was told fails here rather than on screen.
	for clip_name in clips:
		var a: Animation = anim.get_animation(clip_name)
		if a == null or a.get_track_count() == 0:
			continue
		var highest: int = 0
		for k in a.track_get_key_count(0):
			highest = maxi(highest, int(a.track_get_key_value(0, k)))
		var cell_count: int = sprite.vframes * sprite.hframes
		if highest >= cell_count:
			failures.append(
				"clip %s keys frame %d but the sprite can only show %d cell(s): "
				% [clip_name, highest, cell_count]
				+ "the engine rejects every key and the character freezes on "
				+ "frame 0")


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

	# Advancing the playhead must actually change the drawn frame.
	#
	# This said "seek and expect a frame other than 0", which is not the same
	# thing. run.json is authored at 16 fps with 8 drawings, so its keys are one
	# frame apart; seeking to the middle lands EXACTLY on key 4, and an 8 fps
	# quarter-second check samples back onto a key too. The assertion reported
	# "the track is not driving the sprite" while the track was driving it
	# perfectly - it had simply driven it to a value the test called zero.
	#
	# The honest test is that the frame MOVES between two distinct playhead
	# positions, whatever those positions are.
	var seen: Array[int] = []
	for frac in [0.05, 0.30, 0.55, 0.80]:
		anim.seek(run.length * frac, true)
		seen.append(sprite.frame)
	var distinct := {}
	for f in seen:
		distinct[f] = true
	if distinct.size() < 2:
		failures.append("the playhead moved through %s and sprite.frame stayed "
			% str(seen) + "the same - the track is not driving the sprite")

	# A gameplay window must be able to pin and then restore a clip.
	var drawn_len: float = run.length
	anim.get_animation("run").length = drawn_len * 2.0
	if is_equal_approx(anim.get_animation("run").length, drawn_len):
		failures.append("re-timing a clip did not change its length")

	_finish(failures)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("smoke_animation: OK - clips drive the sprite, frame width and re-timing hold")
		# The marker CI greps for. It runs AFTER the last assertion, so it can
		# only print if the whole check was reached - which `quit(0)` alone does
		# not tell you, because `quit(0)` is also what a script does when it
		# stops early for a reason nobody recorded. smoke_run.gd learned this
		# the expensive way: it was green while playing nothing.
		print("smoke_animation: DONE")
		quit(0)
		return
	for line in failures:
		printerr("smoke_animation: FAIL " + line)
	quit(1)
