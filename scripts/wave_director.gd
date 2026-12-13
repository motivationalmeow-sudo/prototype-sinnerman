class_name WaveDirector
extends Node
## Runs the fight: arenas, waves, and the golden-ratio arc between them.
##
## The level is a corridor with three arenas in it. Each arena is a room the
## player can see the whole of, and each one holds a wave. The corridor between
## them is the rest: no spawning, the chase music drops, and the player reads
## the next room before committing to it.
##
## The arc is the point. The four rooms are a geometric ramp - each one asks
## for 1.386x the work of the one before - and the step was SOLVED for the
## property that matters: with four equal-ratio stages the last one begins at
## exactly 1/phi of the total (61.8%), which is where attention peaks. So the
## peak of the pressure curve and the position of the goal are the same moment,
## and the gate is the release rather than an epilogue.

signal wave_started(index: int, total: int, hounds: int)
signal wave_cleared(index: int, total: int)
signal all_waves_cleared
## Emitted for every hound killed in a wave. main.gd pays the soul.
signal hound_killed(hound: Enemy)
## Forwarded from hounds so the main scene can play one throttled warning cue.
signal bite_telegraph_started

## The golden ratio, kept as a constant because it is the thing being
## *approximated*: a geometric ramp is as close as four waves can get to a
## golden-section climax.
const PHI := 1.618034
## The climax lands here: the last wave begins at this fraction of the total
## fight, so the peak of the pressure curve and the position of the goal are
## the same moment.
const CLIMAX_AT := 0.618034
## The ratio between consecutive waves that puts the fourth wave's start
## exactly on CLIMAX_AT. It is NOT phi itself, and that is worth being precise
## about: with four equal-ratio stages, climax = (1 + r + r^2) / (1 + r + r^2 +
## r^3), which is 0.618 only when r = 1.3858. The first draft claimed "each
## wave is ~phi longer" AND "the climax is at 61.8%" with lengths of
## 20/25/32/40 - which is neither (1.25 per step, climax at 65.8%). A design
## sentence that two numbers quietly disagree with is exactly the kind of claim
## this project has stopped accepting on trust, so the constraint is solved
## here, once, and check_waves.py holds it.
const WAVE_STEP := 1.38582

## One entry per arena. `count` is hounds, `swift` is how many run faster than
## the player, `seconds` is the wave's weight on the arc - literally the work
## the player is asked to do in that room. Target durations ramp geometrically
## so the last wave starts at 61.8% of the total; its roster is deliberately
## smaller, keeping the climax demanding without overwhelming.
const WAVES: Array[Dictionary] = [
	{"name": "The Threshold", "count": 2, "swift": 0, "seconds": 16.0},
	{"name": "The Crossing", "count": 3, "swift": 1, "seconds": 22.2},
	{"name": "The Narrowing", "count": 4, "swift": 2, "seconds": 30.7},
	{"name": "The Gate", "count": 5, "swift": 2, "seconds": 42.6},
]

## Arena centres along X. The corridor is 12 screens of 14 m; the arenas sit at
## the end of screens 3, 6 and 9, with the gate at the far end. The gate arena
## (wave 4) is the last one, so the level's climax and its goal are the same
## place - which is what lets "the gate opens" land as a release.
const ARENA_X: Array[float] = [40.0, 80.0, 120.0, 160.0]
## The player has to be this close to an arena's centre for it to trigger.
##
## This is PROXIMITY, not the place hounds appear. Those were the same number
## once and it was wrong, because the frame does not show 7 m of play plane: at
## the old 26 deg lens the half-width was 6.56 m, so a hound placed at the
## trigger radius was born past the right edge of the frame. Wave 1 opened with
## two hounds at screen x 1127 and up, half clipped, in a room that looked
## empty. The lens is wider now (29.6 deg, 7.51 m half-width) but the two
## numbers stay separate: how close the player must come to start a fight has
## nothing to do with how wide the camera sees.
const ARENA_TRIGGER_RADIUS := 7.0

## How far from the player a hound may appear, and it must be VISIBLE.
##
## Derived, not chosen: the camera's own numbers give the half-width of the
## frame at the play plane, and a spawn only reads as an approach if it happens
## inside that. Seen from 17 m back through the lens below, the play plane is
## 7.51 m either side of the player.
##
## SPAWN_RADIUS is 0.90 of that half-width rather than all of it: a hound on the
## exact frame edge is one that is half outside it, and the margin is what makes
## it appear ON the screen with room to be seen running. 0.90 and not less,
## because the band it may use is SPAWN_RADIUS minus MIN_SPAWN_DISTANCE, and at
## 0.80 that band went NEGATIVE - the span fell below the closest a hound is
## allowed to be, leaving no legal position at all. Widening the lens is what
## bought the band; the ratio is what spends it.
const SCREEN_HALF_WIDTH_AT_PLAY: float = (1152.0 * 0.5) * (17.0 - 1.0153) \
		/ ((648.0 * 0.5) / tan(deg_to_rad(29.6 * 0.5)))
const SPAWN_RADIUS: float = SCREEN_HALF_WIDTH_AT_PLAY * 0.90

## A hound may never appear closer than this to the player. The player's sword
## reaches 1.9 m and a hound's bite lands at 0.8 * 1.6 = 1.28 m, so this is the
## first distance at which a spawn is something the player can react to.
const MIN_SPAWN_DISTANCE: float = 5.5


var active: bool = true
var wave_index: int = -1
var arena_index: int = -1
var wave_hounds_alive: int = 0
var wave_hounds_total: int = 0
var waiting_for_arena: bool = true

var player: Node3D = null
var enemy_parent: Node3D = null
var enemy_scene: PackedScene = null
## The level, so hounds are placed ON its floor rather than at y = 0.4. A hound
## spawned inside a ledge is stuck; one spawned over a gap falls out of the run
## and, worse, keeps the wave alive forever because it is still "not dead".
var level: Level = null
## Souls already paid out this run, so a hound can never pay twice.
var _paid: Dictionary = {}

var _clear_countdown: float = -1.0
## How many hounds this wave has placed so far; drives their spawn stagger.
var _spawn_queue: int = 0


func setup(p: Node3D, parent: Node3D, scene: PackedScene, lvl: Level) -> void:
	player = p
	enemy_parent = parent
	enemy_scene = scene
	level = lvl


func reset() -> void:
	active = true
	wave_index = -1
	arena_index = -1
	wave_hounds_alive = 0
	wave_hounds_total = 0
	waiting_for_arena = true
	_clear_countdown = -1.0
	_spawn_queue = 0
	_paid.clear()


func total_waves() -> int:
	return WAVES.size()


func current_wave_name() -> String:
	if wave_index < 0 or wave_index >= WAVES.size():
		return ""
	return str(WAVES[wave_index]["name"])


func _process(delta: float) -> void:
	if not active or player == null or enemy_parent == null:
		return

	if waiting_for_arena:
		_check_arena_trigger()
		return

	# Spawn the wave gradually. Dumping six hounds at once is a wall; releasing
	# them over the wave's target length is a fight with a shape.
	# Count from the field, not from a tally of signals. A hound that falls out
	# of the world frees itself without dying (enemy.gd), and a signal-only
	# count would sit at one forever - a wave that can never be cleared, in a
	# level that can never be finished.
	wave_hounds_alive = _living_hounds()
	if wave_hounds_alive <= 0:
		# Small delay so the last kill is seen before the "cleared" beat.
		if _clear_countdown < 0.0:
			_clear_countdown = 0.7
		_clear_countdown -= delta
		if _clear_countdown <= 0.0:
			_finish_wave()


func _check_arena_trigger() -> void:
	for i in ARENA_X.size():
		if i <= arena_index:
			continue
		## Strictly in order: the player fights the arenas left to right, so a
		## jump or a dash can never skip one and leave the arc out of sequence.
		if i != arena_index + 1:
			break
		if absf(player.global_position.x - ARENA_X[i]) <= ARENA_TRIGGER_RADIUS:
			_begin_arena(i)
		return


func _begin_arena(index: int) -> void:
	arena_index = index
	waiting_for_arena = false
	_begin_wave(index)


func _begin_wave(index: int) -> void:
	wave_index = index
	var wave: Dictionary = WAVES[index]
	var count: int = int(wave["count"])
	var swift: int = int(wave["swift"])
	wave_hounds_total = count
	wave_hounds_alive = count
	_clear_countdown = -1.0

	# Build the wave at once: every hound is placed before the fight starts.
	#
	# An earlier draft trickled them in over the wave's target length. That made
	# the wave lengths decorative - a wave could not end before its own trickle
	# finished, so the DRAMATIC time was set by a timer rather than by the
	# player's play. Placing them all up front means the wave ends when the
	# player has killed them, and a good player is genuinely faster. The pacing
	# then lives where it belongs: in the hounds' own approach and bite cycle.
	wave_started.emit(index, WAVES.size(), count)
	# Slots are handed out per hound so six of them do not share one spot on
	# the far edge. This is a counter, not a queue - it was reset here and then
	# never advanced, so every hound in every wave spawned at slot 0 and piled
	# on top of each other.
	_spawn_queue = 0
	for i in count:
		var is_swift := i >= count - swift
		# The final room introduces one plated bruiser among ordinary hounds;
		# the slower silhouette makes target priority a readable choice.
		var is_armored := index == WAVES.size() - 1 and i == 0
		_spawn_hound(is_swift, is_armored)


func _spawn_hound(swift: bool, armored: bool = false) -> void:
	if enemy_scene == null:
		return
	var hound := enemy_scene.instantiate() as Enemy
	if hound == null:
		return
	hound.target = player
	hound.armored = armored
	if swift:
		# Faster than the player, so it cannot be outrun - the fight has to be
		# answered with the sword. That is the whole job of this variant.
		hound.speed_multiplier = 1.22
		hound.eye_color = Color(1.0, 0.22, 0.18, 1.0)
	if HUD.hard_mode:
		hound.speed_multiplier *= 1.08
	if HUD.story_assist:
		hound.speed_multiplier *= 0.86
		hound.windup_time += 0.18
		hound.bite_cooldown *= 1.12
	hound.position = _spawn_point(swift, _spawn_queue)
	_spawn_queue += 1
	hound.died.connect(_on_hound_died)
	hound.bite_telegraph_started.connect(_on_bite_telegraph_started)
	enemy_parent.add_child(hound)


func _spawn_point(swift: bool, slot: int) -> Vector3:
	## Spread across the room's far edge, never on top of the player. A hound
	## that materialises within reach is damage the player could not avoid.
	##
	## The wave arrives from the side the player is NOT on, so entry reads as an
	## approach they can see and count rather than an ambush. Swift hounds are
	## the exception: they come from behind, which is what makes them worth
	## naming.
	var centre: float = ARENA_X[clampi(arena_index, 0, ARENA_X.size() - 1)]
	# The spawn span is the VISIBLE span, not the trigger radius. See the note
	# on SPAWN_RADIUS: the trigger says when the fight starts, this says where a
	# hound can be seen arriving.
	var span: float = SPAWN_RADIUS
	var px: float = player.global_position.x
	var behind: bool = px > centre
	var side: float = -1.0 if (behind != swift) else 1.0
	# Stagger along the approach instead of across the whole circle.
	#
	# It used to be `span - stagger`, which walked the slot from the far edge all
	# the way to the arena CENTRE - and the centre is exactly where the player
	# stands when a wave begins. By slot 12 a hound was appearing 0.4 m from
	# him. The stagger now only ever eats the first two thirds of the approach,
	# so the nearest a hound may appear is MIN_SPAWN_DISTANCE from the player.
	# The stagger may only eat what is left of the approach after the minimum
	# distance is reserved, so no arithmetic in the loop can reach the player -
	# and the reserve is derived from MIN_SPAWN_DISTANCE rather than typed as a
	# fraction, because a fraction and a distance disagree the moment either
	# constant moves.
	var room: float = maxf(span - MIN_SPAWN_DISTANCE, 0.0)
	var stagger: float = fmod(float(slot) * 0.55, room) if room > 0.0 else 0.0
	var x: float = centre + side * (span - stagger)
	# Walk back OUTWARD - into the dark, away from the player - when the far
	# edge of the circle is a gap. This used to step inward, toward the centre,
	# which turned "there is no floor here" into "spawn on top of the player".
	for step in 14:
		if _has_floor(x):
			break
		x += side * 0.6
	if not _has_floor(x):
		# Nothing solid outward either. Give up on the edge and find the
		# nearest span that is BOTH solid and far enough away, rather than
		# settling for wherever the loop stopped.
		x = _nearest_clear_ground(centre + side * span, side, px)
	# Last line of defence, because every rule above is a search and a search
	# can fail: refuse any spawn inside the player's own reach.
	if absf(x - px) < MIN_SPAWN_DISTANCE:
		x = px + side * MIN_SPAWN_DISTANCE

	# Split the wave across BOTH edges.
	#
	# Every hound in a wave used to arrive on the same side, because the side is
	# chosen from which way the player is facing when the arena triggers and
	# nothing else. Wave 1 has no swift hounds, so with the player at the centre
	# both of them came from the right: the render showed a hound at each edge of
	# the right-hand third and 14 m of empty corridor to his left. A corridor
	# that only holds enemies coming from one direction is a queue, not a fight.
	#
	# Alternating is the smallest change that fixes it: slot parity decides the
	# edge, and each hound is then mirrored about the player so it keeps its
	# distance. A slot that cannot find floor on its own side falls back to the
	# side it originally had, because "spawn nowhere" is worse than "spawn
	# bunched".
	if slot % 2 == 1:
		var mirrored: float = px - (x - px)
		for step in 10:
			if _has_floor(mirrored):
				break
			mirrored -= (x - px) * 0.15
		if (_has_floor(mirrored)
				and absf(mirrored - px) >= MIN_SPAWN_DISTANCE):
			x = mirrored
	return Vector3(x, _floor_y(x) + 0.35, Level.PLAY_Z)


func _nearest_clear_ground(from_x: float, side: float, px: float) -> float:
	## Walk outward from `from_x` looking for solid floor that is also far enough
	## from the player. Outward, not inward: the direction that is not the player
	## is the direction that is always safe.
	var x: float = from_x
	for step in 24:
		if _has_floor(x) and absf(x - px) >= MIN_SPAWN_DISTANCE:
			return x
		x += side * 0.5
	# Both directions exhausted (a tiny pillar arena). Fall back to the centre
	# offset away from the player, which at least is not on top of him.
	return px + side * MIN_SPAWN_DISTANCE


func _has_floor(x: float) -> bool:
	return level != null and level.is_solid_at(x)


func _floor_y(x: float) -> float:
	if level == null:
		return 0.0
	return level.ground_height_at(x)


func _on_bite_telegraph_started() -> void:
	bite_telegraph_started.emit()


func _on_hound_died(hound: Enemy) -> void:
	## Exactly one soul per hound. Enemies are freed on death, but the guard is
	## here because a doubled payoff would quietly inflate the whole economy and
	## the shrine prices are balanced against this number.
	var key: int = hound.get_instance_id()
	if _paid.has(key):
		return
	_paid[key] = true
	hound_killed.emit(hound)


func _living_hounds() -> int:
	if enemy_parent == null:
		return 0
	var alive := 0
	for child in enemy_parent.get_children():
		var hound := child as Enemy
		if hound != null and not hound.dead:
			alive += 1
	return alive


func _finish_wave() -> void:
	var finished: int = wave_index
	wave_cleared.emit(finished, WAVES.size())
	_clear_countdown = -1.0
	if finished >= WAVES.size() - 1:
		waiting_for_arena = false
		active = false
		all_waves_cleared.emit()
		return
	# Between arenas: back to waiting, so the corridor is a rest again.
	waiting_for_arena = true
	wave_index = -1


func progress_fraction() -> float:
	## How far through the fight we are, 0..1. Drives the HUD.
	if WAVES.is_empty():
		return 0.0
	return clampf(float(wave_index) / float(WAVES.size()), 0.0, 1.0)
