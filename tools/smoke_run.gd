extends SceneTree
## Play an actual run, headless, from Start to the win panel.
##
## Every defect the user has reported in the last several rounds was found by a
## human running the game. CI already loads the project, parses every script,
## checks for engine warnings and drives the character's AnimationPlayer - but it
## has never PLAYED a run, so nothing in the build today has ever verified that a
## run can be finished. That is the one claim the whole design rests on: four
## rooms, four waves, a gate that opens, and an ending. If any link in that chain
## stops working, every gate here stays green and the player is stuck.
##
## This drives the real scenes through the real engine:
##
##   1. press Start, and require the run clock to advance (a game that loads but
##      does not start is the failure that looks most like nothing at all);
##   2. walk him into every arena and kill each wave through the hounds' own
##      hurt() - the same call the sword makes, so this exercises wave bookkeeping,
##      the liveness count and the signal chain, not a shortcut around them;
##   3. require the gate to LIGHT when the last wave dies, then SUMMON the Lord,
##      kill him, and require the gate to OPEN;
##   4. walk into the open gate, require the win state, advance all five
##      dialogue beats, and require the results panel;
##   5. pause mid-run, check the world actually stops, and resume.
##
## It is not a difficulty test: damage is applied directly rather than by
## swinging, because the fight's tuning is measured by check_smite.py and
## check_boss.py and a headless bot playing it well would be measuring the bot.
##
## Run it with the engine:
##
##     godot --headless --path . --script tools/smoke_run.gd
##
## Exit code 0 when the run completes, 1 with one message per broken link.
##
## A NOTE ON LIFECYCLE. A `--script` SceneTree does not call the instantiated
## node's _ready() before _initialize() returns, which cost smoke_animation.gd
## five CI runs to establish. So nothing here asserts anything in _initialize():
## the scene is added, and every check runs later from _process(), which only
## fires once the tree is live.

## The engine's "N resources still in use at exit" line is expected, and the
## number moves.
##
## Godot reports class-level preload() references as in use because the SCRIPT
## holds them: a freed node cannot release what it never owned. Which of those
## are still counted depends on which scenes the run instantiated, so a run that
## stops early says 2 and a finished run says 4 or 5. That variance is why there
## is no assertion on the number anywhere - an earlier version of this file
## pinned it at 4 and a static check compared it to main.gd's preload count,
## which is a precise-looking test of something the engine does not guarantee.
##
## The line is left alone deliberately: it describes teardown, all four/five of
## them are preloaded scenes, and none of it is a leak. If it ever reports
## resources the game never loaded, that is a different conversation.
## Wall-clock budget for the whole run. The game's own delays add up to about
## fifteen seconds (the death panel alone is nearly a second, held twice), so
## this is generous - but it is a budget, not a timeout: a harness that cannot
## finish is worse than no harness, which is the lesson tools/shoot.gd taught
## when it timed out of CI and was removed. Computed rather than guessed; see
## the arithmetic in the commit that added the death stages.
const MAX_SECONDS := 40.0
## How long to let the engine settle after each state change before judging it.
const SETTLE := 6
## stage name -> the method that advances it. A table rather than a match because
## gdlint caps a function at six returns and a match with a return per arm is the
## natural shape for a state machine - the cap was right to push back, and this
## is the version that reads better anyway: the whole run is one list.
const STAGES := {
	"start": "_stage_start",
	"pause": "_stage_pause",
	"resumed": "_stage_resumed",
	"waves": "_stage_waves",
	"gate_lit": "_stage_gate_lit",
	"summon": "_stage_summon",
	"lord_fight": "_stage_lord_fight",
	"gate_open": "_stage_gate_open",
	"enter_gate": "_stage_enter_gate",
	"walk_in": "_stage_walk_in",
	## After the win: the other half of a roguelike. A death must stop the
	## fight, freeze the hounds, save the best, and — the part that only a
	## playthrough shows — a run started from that panel must ARRIVE CLEAN.
	"death": "_stage_death",
	"dead": "_stage_dead",
	"restart": "_stage_restart",
	"clean": "_stage_clean",
	"win": "_stage_win",
}

var _main: Node = null
var _player: Node3D = null
var _director: Node = null
var _tick: int = 0
var _stage: String = ""
var _stage_tick: int = 0
var _elapsed: float = 0.0
var _fail: PackedStringArray = []
var _checked: PackedStringArray = []
var _started: bool = false
var _reported_pause: bool = false
var _pause_wave_before: int = -1
var _checked_objective_phases: Array[String] = []
var _finishing: bool = false


func _initialize() -> void:
	var scene := load("res://scenes/main.tscn") as PackedScene
	if scene == null:
		_finish(["cannot load res://scenes/main.tscn"])
		return
	_main = scene.instantiate()
	root.add_child(_main)
	_player = _main.get_node_or_null("Player") as Node3D
	if _player == null:
		_finish(["main.tscn has no Player node"])
		return
	# Deliberately NOT calling DisplayServer.window_set_size(). Under --headless
	# there is no window to size, and a call that errors on some builds would
	# fail this harness for a reason that has nothing to do with the run. The
	# project's own viewport is 1152x648 already, which is what the HUD's layout
	# maths is tuned for.
	_enter("start")


func _enter(stage: String) -> void:
	_stage = stage
	_stage_tick = _tick


func _ticks_in_stage() -> int:
	## Ticks since _enter(). Read by stages that wait on the physics rather than
	## on a fixed number of frames.
	return _tick - _stage_tick


func _settled() -> bool:
	return _tick - _stage_tick >= SETTLE


## The state enum is declared on main.gd; read it rather than repeating numbers.
func _state() -> int:
	return int(_main.get("state"))


func _check_objective(phase: String, expected: String) -> bool:
	if _checked_objective_phases.has(phase):
		return true
	var label := _main.get_node_or_null("HUD/ObjectiveLabel") as Label
	if label == null:
		_fail.append("HUD has no persistent objective label during %s" % phase)
		return false
	var actual := str(label.text)
	if not actual.contains(expected):
		_fail.append("objective during %s is '%s', expected '%s'" % [phase, actual, expected])
		return false
	_checked_objective_phases.append(phase)
	_checked.append("objective: %s → %s" % [phase, expected if not expected.is_empty() else "cleared"])
	return true


func _state_name(wanted: String) -> bool:
	# Enum names are not readable from an int at runtime, so compare through the
	# script's own enum dictionary. This is what makes the failure messages say
	# "still MENU" instead of "still 0".
	var script: Script = _main.get_script()
	if script == null:
		return false
	var table: Dictionary = script.get_script_constant_map()
	var states: Dictionary = table.get("State", {})
	return int(states.get(wanted, -1)) == _state()


func _state_label() -> String:
	var script: Script = _main.get_script()
	if script == null:
		return str(_state())
	var states: Dictionary = script.get_script_constant_map().get("State", {})
	for key in states:
		if int(states[key]) == _state():
			return str(key)
	return str(_state())


func _hounds() -> Array:
	var out: Array = []
	var enemies := _main.get_node_or_null("Enemies")
	if enemies == null:
		return out
	for child in enemies.get_children():
		if child.has_method("hurt") and not bool(child.get("dead")):
			out.append(child)
	return out


func _clear_enemies() -> int:
	## Kill everything the way the sword does, so deaths go through _die(), emit
	## their signal and update the director's liveness count.
	var killed: int = 0
	for enemy in _hounds():
		# Well over any hound's hp and the Lord's 14, so one call is lethal.
		enemy.call("hurt", 99, float(_player.global_position.x), 0.0)
		killed += 1
	return killed


func _dead_panel() -> Control:
	## The death card, read off the HUD.
	##
	## `_dead_panel` is private to hud.gd, but it is a PanelContainer and its
	## visibility is exactly the question: is there anything on screen telling
	## the player the run is over and offering a new one? Reading a private
	## field is worse than reading a public one and much better than not asking.
	var hud := _main.get_node_or_null("HUD")
	if hud == null:
		return null
	var panel: Variant = hud.get("_dead_panel")
	return panel as Control


func _ticks_for_death_panel() -> int:
	## Ticks to wait for the death card, derived from main.gd's own delay.
	##
	## Hardcoding SETTLE * 8 here is how the panel went untested: 48 ticks is
	## 0.8 s at 60 fps, and main.gd waits 0.95 s. At twenty per second - which is
	## what a headless runner with a heavy first frame can do - 48 ticks is 2.4 s
	## and the number means nothing at all. The wait is a duration, so it is
	## expressed as one, in BOTH units the harness might be ticking at, plus a
	## settle so the frame that shows the panel is not the frame judged.
	var delay: float = float(_main.get("death_panel_delay"))
	var seconds: int = int(ceilf(delay * 60.0)) + SETTLE
	var at_twenty_hz: int = int(ceilf(delay * 20.0)) + SETTLE
	return maxi(seconds, at_twenty_hz)


func _director_flag(property: String) -> bool:
	## A boolean director property, read the same lazy way _director_value() does.
	_director_value("wave_index")
	return bool(_director.get(property)) if _director != null else false


func _director_value(property: String) -> int:
	if _director == null:
		_director = _main.get_node_or_null("WaveDirector")
	return int(_director.get(property)) if _director != null else -1


func _process(delta: float) -> bool:
	## One stage per call, each returning whether the run is over.
	##
	## This was a single match with a `return` in every arm, which is the natural
	## way to write a state machine and gdlint's six-return cap refuses it. Each
	## stage is now its own function, which is also how the failure messages stay
	## short enough to read: the stage that failed is the function that failed.
	_tick += 1
	_elapsed += delta
	if _elapsed > MAX_SECONDS:
		_fail.append("the run did not finish within %.0f s - stuck at stage '%s' "
			% [MAX_SECONDS, _stage]
			+ " (state %s, wave %d, arena %d)" % [
				_state_label(), _director_value("wave_index"),
				_director_value("arena_index")])
		_finish(_fail)
		return false
	# One dispatch, no per-arm return: the stage decides whether the run is over.
	#
	# AND `true` means FINISH HERE. The first version just returned it, which
	# stopped the SceneTree without ever calling _finish() - so a stage that
	# appended to _fail and ended the run produced no output and an exit code of
	# zero. The harness was green while testing nothing, which is worse than
	# failing, and it is the exact failure its own docstring warns about.
	var handler: Variant = STAGES.get(_stage)
	if handler is String and bool(call(str(handler))):
		_finish(_fail)
	# Always false: _process returning true stops the SceneTree on the spot,
	# before any teardown can run. _finish() frees the game and quits itself.
	return false


func _stage_start() -> bool:
	## The start panel is up and nothing else has happened. Press Start the way
	## the button does.
	if not _started:
		_started = true
		# Run the harness through non-persistent stage-test mode so its kills do
		# not alter campaign XP or stop later restarts for attribute allocation.
		_main.set("test_stage", _main.get("campaign_stage"))
		_main.call("start_run")
		return false
	if not _settled():
		return false
	if not _state_name("PLAYING"):
		_fail.append("pressing Start left the game in %s, not PLAYING "
			% _state_label())
	_check_objective("run start", "Reach the first arena")
	var clock: float = float(_main.get("run_time"))
	if clock <= 0.0:
		_fail.append("the run clock never advanced: the game loaded "
			+ "and did not start")
	else:
		_checked.append("start: state %s, clock %.2fs" % [_state_label(), clock])
	# If Start did not take, nothing after this can mean anything: end here so
	# the report names the actual cause instead of "stuck at stage 'waves'".
	if not _fail.is_empty():
		return true
	_enter("pause")
	return false


func _stage_pause() -> bool:
	## Pause MID-RUN and require the world to stop. This is the check that would
	## have caught a pause that only switched `state`: the clock and the HUD stop
	## and the hounds keep walking.
	if not _reported_pause:
		_reported_pause = true
		_main.call("_set_paused", true)
		_pause_wave_before = _director_value("wave_index")
		return false
	if not _settled():
		return false
	if not _state_name("PAUSED"):
		_fail.append("_set_paused(true) left the game in %s" % _state_label())
	if bool(_player.get("active")):
		_fail.append("the player is still active while paused: he will keep "
			+ "moving under the card")
	if bool(_director.get("active")):
		_fail.append("the wave director is still active while paused")
	# Always resume, then decide. A pause that failed is exactly the state the
	# rest of this run cannot be trusted to continue from.
	_main.call("_set_paused", false)
	if not _fail.is_empty():
		return true
	_enter("resumed")
	return false


func _stage_resumed() -> bool:
	if not _settled():
		return false
	if not _state_name("PLAYING"):
		_fail.append("_set_paused(false) left the game in %s, not PLAYING"
			% _state_label())
	if not bool(_player.get("active")):
		_fail.append("resuming did not re-activate the player")
	if not _fail.is_empty():
		return true
	_checked.append("pause: world stopped and resumed")
	_enter("waves")
	return false


func _stage_waves() -> bool:
	## Walk him through the arenas, killing each wave as it arrives.
	var arena_index: int = _director_value("arena_index")
	# total_waves() is a METHOD, not a property: _director_value() would have
	# returned -1 and the fallback would have hidden a wrong wave count behind a
	# hardcoded 4 - the harness quietly testing something other than the game.
	var total: int = 0
	if _director != null and _director.has_method("total_waves"):
		total = int(_director.call("total_waves"))
	# The director spawns on proximity, so put him at the arena centre.
	var arenas := [40.0, 80.0, 120.0, 160.0]
	_player.global_position.x = float(arenas[clampi(arena_index + 1, 0, 3)])
	_clear_enemies()
	# Wait for the DIRECTOR to say it is done, not for the last hound to vanish.
	#
	# This stage used to fire on the tick the last hound died, which is 0.7 s
	# BEFORE _finish_wave() runs - the director holds a short beat
	# so the last kill is seen. Moving on that fast meant the gate was inspected
	# before all_waves_cleared had been emitted, so it could never be lit yet,
	# and the harness reported the gate as broken. The director clears `active`
	# and drops out of `waiting_for_arena` only when the last wave is truly
	# finished, which is the condition this stage actually wants.
	if _director_value("wave_index") >= 0:
		_check_objective("active combat", "Defeat the hounds")
	var waves_done: bool = not _director_flag("active") \
		and not _director_flag("waiting_for_arena")
	if waves_done and _hounds().is_empty() and _settled():
		_checked.append("waves: %d of %d cleared" % [
			_director_value("wave_index") + 1, total])
		_enter("gate_lit")
	# Report progress as it happens: when this stage fails, the report has to say
	# WHICH wave it was on and what was still standing, not just that the gate
	# never lit.
	elif _tick % 20 == 0:
		print("smoke_run: waves - state %s, wave %d/%d, arena %d, waiting %s, "
			% [_state_label(), _director_value("wave_index") + 1, total,
				_director_value("arena_index"),
				str(_director_flag("waiting_for_arena"))]
			+ "%d alive, player x %.1f" % [
				_hounds().size(), _player.global_position.x])
	return false


func _stage_gate_lit() -> bool:
	var portal := _main.get_node_or_null("ExitPortal") as Node3D
	if not _settled():
		return false
	if portal == null:
		_fail.append("main.tscn has no ExitPortal node")
		return true
	if not bool(portal.get("is_lit")):
		_fail.append("the last wave is dead but the gate is not lit: the run "
			+ "has nothing to walk toward")
	_check_objective("lit gate", "Reach the lit gate")
	_checked.append("gate: lit after the last wave")
	_enter("summon")
	return false


func _stage_summon() -> bool:
	## Walk him into the gate and WAIT for it to answer.
	##
	## The trigger is an Area3D, so the overlap has to survive a physics frame
	## before body_entered fires. One tick was not enough once: the run failed
	## here on a build that had passed the identical step minutes earlier, which
	## is a harness testing its own timing rather than the game. Standing still
	## for the whole stage is what a player does and cannot be raced.
	var portal := _main.get_node_or_null("ExitPortal") as Node3D
	if portal == null:
		return true
	_player.global_position = Vector3(portal.global_position.x,
		_player.global_position.y, _player.global_position.z)
	var lord: Variant = _main.get("_lord")
	if lord != null:
		_check_objective("Lord fight", "Defeat the Lord")
		_checked.append("lord: summoned by the lit gate")
		_enter("lord_fight")
		return false
	# Give the overlap a few physics frames, then report what the gate thought.
	if _ticks_in_stage() >= SETTLE * 3:
		_fail.append("standing in the lit gate did not summon the Lord after %.1f s "
			% (_ticks_in_stage() * (1.0 / 60.0))
			+ "(is_lit %s, player x %.1f, gate x %.1f) - the run has no ending"
			% [str(portal.get("is_lit")), _player.global_position.x,
				portal.global_position.x])
		return true
	return false


func _stage_lord_fight() -> bool:
	var lord: Variant = _main.get("_lord")
	if lord == null:
		# Already defeated; move on to the gate.
		_enter("gate_open")
		return false
	lord.call("hurt", 99, float(_player.global_position.x), 0.0)
	_enter("gate_open")
	return false


func _stage_gate_open() -> bool:
	if not _settled():
		return false
	var portal: Node = _main.get_node_or_null("ExitPortal")
	if portal == null:
		_fail.append("main.tscn has no ExitPortal node")
		return true
	if not bool(portal.get("is_open")):
		_fail.append("the Lord is down but the gate did not open: the run can "
			+ "never be finished")
		return true
	_check_objective("open gate", "Exit through the open gate")
	_checked.append("gate: opened when the Lord fell")
	_enter("enter_gate")
	return false


func _stage_enter_gate() -> bool:
	var portal := _main.get_node_or_null("ExitPortal") as Node3D
	if portal == null:
		_fail.append("main.tscn has no ExitPortal node")
		return true
	# Step OUT first, then in. He was already standing in the gate when he
	# killed the Lord, and `body_entered` is an edge: it will not fire again just
	# because the gate changed state underneath him. A player who has not moved
	# is in that same position, so this is not a workaround for the harness - it
	# is the walk the player has to make, and the new code in exit_portal.gd is
	# what makes it unnecessary for him to make it.
	_player.global_position = portal.global_position + Vector3(-3.0, 0.1, 0.0)
	_enter("walk_in")
	return false


func _stage_walk_in() -> bool:
	## The second half of the walk: back into the gate, now that it is open.
	var portal := _main.get_node_or_null("ExitPortal") as Node3D
	if portal == null:
		return true
	_player.global_position = portal.global_position + Vector3(0.0, 0.1, 0.0)
	_enter("win")
	return false


func _stage_win() -> bool:
	if not _settled():
		return false
	if not _state_name("WIN"):
		_fail.append("standing in the open gate left the game in %s, not WIN: "
			% _state_label() + "the run cannot be completed")
		return true
	_check_objective("run complete", "")
	if not _advance_ending_and_check():
		return true
	_enter("death")
	return false


func _advance_ending_and_check() -> bool:
	var hud := _main.get_node_or_null("HUD")
	if hud == null:
		_fail.append("the win state has no HUD for the story ending")
		return false
	var ending_panel := hud.get("_ending_panel") as Control
	var ending_lines: Array = hud.get("_ending_lines")
	if ending_panel == null or not ending_panel.visible:
		_fail.append("the Lord is defeated, but the story dialogue is not visible")
		return false
	if ending_lines.size() != 5:
		_fail.append("the ending should present five player-paced story beats; found %d"
			% ending_lines.size())
		return false
	# Advance exactly as a player does with Enter/Space; the final line must hand
	# off to the results card rather than leaving the run in an endless epilogue.
	for _line in ending_lines.size():
		hud.call("advance_ending")
	var win_panel := hud.get("_win_panel") as Control
	if win_panel == null or not win_panel.visible:
		_fail.append("finishing the ending dialogue did not show the results panel")
		return false
	_checked.append("ending: five dialogue beats advance to the results panel")
	return true


func _stage_death() -> bool:
	## Kill him by the same door a bite uses, and require the DEATH to be real.
	##
	## Nothing in this project has ever tested dying. It is the loop a roguelike
	## player hits most, and every part of it is a place a run can be left in a
	## state that only shows up on the NEXT run: the director is switched off,
	## so a restart that forgets to re-arm it is a corridor with no fight in it.
	if not _settled():
		return false
	# START A LIVE RUN FIRST. Winning sets `player.active = false`, and
	# take_damage() returns immediately on an inactive player - so biting a won
	# game to death does nothing at all, and this stage would have reported
	# "still has 3 hp" as though the game were broken. Found by reading the
	# guard, not by running it: CI is currently blocked at the runner.
	#
	# R on the win panel is a real transition a player makes, so this is the
	# path, and it also means the death below happens in a run that began from
	# a win - which is exactly the restart the next stage goes on to check.
	_main.call("start_run")
	if _ticks_in_stage() < 2:
		return false
	if not bool(_player.get("active")):
		_fail.append("a run started from the win panel left the player inactive: "
			+ "he cannot be hurt, so the death path is unreachable from here")
		return true
	var hp: int = int(_player.get("current_hp"))
	# Bounded, because an unbounded loop in CI is the "check that cannot finish"
	# failure this whole harness was written to avoid - and because a bite that
	# silently stops costing a heart would otherwise hang the run instead of
	# failing it. max_hp is 3-ish; 40 is far past it.
	for _bite in 40:
		if int(_player.get("current_hp")) <= 0:
			break
		# Through take_damage, not by setting hp: the death has to come out of
		# the game's own path or this measures nothing.
		_player.call("take_damage", _player.global_position + Vector3(2.0, 0.0, 0.0))
		# i-frames: a second hit inside them is deliberately ignored.
		_player.set("_invuln_time_left", 0.0)
	if int(_player.get("current_hp")) > 0:
		_fail.append("the player still has %d hp after being bitten to death"
			% int(_player.get("current_hp")))
		return true
	_checked.append("death: %d hp taken down to 0 through take_damage()" % hp)
	_enter("dead")
	return false


func _stage_dead() -> bool:
	## judging the DEATH takes longer than a settle, because main.gd holds the
	## death panel back by `death_panel_delay` (0.95 s) so the fall is seen.
	##
	## This used to wait SETTLE * 8 = 48 ticks, which at 60 fps is 0.8 s - LESS
	## than the delay. So the panel was never on screen when it was judged, the
	## restart fired before it could appear, and the whole death screen went
	## untested while the stage reported that it had checked the death. The wait
	## now comes from main.gd's own value, so the two cannot drift apart again.
	if _ticks_in_stage() < _ticks_for_death_panel():
		return false
	if not _state_name("DEAD"):
		_fail.append("the player died but the state is %s, not DEAD"
			% _state_label())
		return true
	# The panel is the only thing the player sees at the end of a lost run.
	var panel: Control = _dead_panel()
	if panel == null:
		_fail.append("the HUD has no death panel to show")
	elif not panel.visible:
		_fail.append("the player is dead but no death panel is on screen: the run "
			+ "ended with nothing to read, and nothing offering a new floor")
	# The fight must stop WITH him. A live arena keeps spawning behind the panel
	# and a restart inherits the hounds.
	if _director_flag("active"):
		_fail.append("the wave director is still active while the player is dead: "
			+ "the arena keeps spawning behind the death panel")
	if _hounds().size() > 0:
		_fail.append("%d hound(s) are still active behind the death panel"
			% _hounds().size())
	# Every hound must be pointed at nothing, or one of them keeps walking into
	# the corpse through the card.
	var enemies := _main.get_node_or_null("Enemies")
	if enemies != null:
		for child in enemies.get_children():
			if child.has_method("hurt") and child.get("target") != null:
				_fail.append("a hound still has a target while the game is over")
				break
	_checked.append("death: the fight stopped, and the panel is up")
	_enter("restart")
	return false


func _stage_restart() -> bool:
	## Press R on the death panel, exactly as the panel invites.
	_main.call("start_run")
	_enter("clean")
	return false


func _stage_clean() -> bool:
	## A run started from a death must be a FULL run, not a repaired one.
	if not _settled():
		return false
	if not _state_name("PLAYING"):
		_fail.append("restarting from the death panel left the game in %s, not "
			% _state_label() + "PLAYING: there is no way back into a run")
		return true
	if not _director_flag("active"):
		_fail.append("the wave director is still switched off after a restart: "
			+ "the corridor has no fight in it and the run cannot be finished")
	if not bool(_player.get("active")):
		_fail.append("the player is inactive after a restart")
	if int(_player.get("current_hp")) <= 0:
		_fail.append("the player restarted with %d hp" % int(_player.get("current_hp")))
	if float(_main.get("run_time")) > 1.0:
		_fail.append("the run clock was not reset on restart: %.2fs"
			% float(_main.get("run_time")))
	var enemies := _main.get_node_or_null("Enemies")
	if enemies != null and enemies.get_child_count() > 0:
		_fail.append("%d hound(s) survived the restart: the new floor starts "
			% enemies.get_child_count() + "with the old fight already in it")
	if not _fail.is_empty():
		return true
	_checked.append("restart: a new floor, clean, with the fight armed again")
	return true


func _release() -> void:
	## Free the game before quitting.
	##
	## Godot prints "N resources still in use at exit" when nodes outlive the
	## tree, and that line arrives as a CI annotation on a GREEN run - a warning
	## that describes this harness tearing down and not the game. The step also
	## treats SCRIPT ERROR as fatal, so a clean exit is worth insisting on: any
	## noise here should be a real problem next time.
	#
	# free(), not queue_free(). queue_free() defers to the end of the frame, and
	# running it after a `quit()` here left the game alive at exit: "4 resources
	# still in use". Freeing synchronously is safe at this point because nothing
	# reads the game again - the summary above is the last thing that needed it.
	for child in root.get_children():
		root.remove_child(child)
		child.free()
	_main = null
	_player = null
	_director = null
	# The engine prints its own "N resources still in use at exit" line; there is
	# no supported way to read that count before it does, so the expectation is
	# written down as FREE_AT_EXIT and checked against main.gd's preload() count
	# by check_run_harness.py instead of guessed at here.
	quit(0 if _fail.is_empty() else 1)


func _finish(failures: PackedStringArray) -> void:
	if _finishing:
		return
	_finishing = true
	for line in _checked:
		print("smoke_run: " + line)
	if failures.is_empty():
		print("smoke_run: OK - a run starts, pauses, survives four waves, "
			+ "light the gate, kills the Lord, opens the gate and wins")
		# The markers CI greps for. `quit(0)` on its own only says the harness
		# had no objection - it does not say it got to the end, because a run
		# that stops early with nothing to report also exits 0.
		print("smoke_run: DONE %d checks" % _checked.size())
		print("smoke_run: WON")
	else:
		for line in failures:
			printerr("smoke_run: FAIL " + line)
	_release()
