class_name SwordState
extends Node
## Whether the sword is in the Sinnerman's hand, and what that costs him.
##
## One button, two states, and the trade is the whole point:
##   * SHEATHED he moves a step quicker and cannot kill anything;
##   * DRAWN he kills, and moves at his full weight.
##
## A hound runs 2.85 m/s (swift 3.48) against the player's 4.4, so the sheathed
## bonus stays well under "outrun everything": it buys distance and a better
## starting position, never immunity. That is deliberate - the hounds exist to
## make the sword mandatory, and a reward that let you skip combat entirely
## would delete the combat the slice is built around.
##
## Why a separate node rather than more lines in player.gd: the state is one
## boolean with one consequence, and player.gd is at the size limit that keeps
## it reviewable. This also makes the rule testable without a running game.
##
## It owns the ANIMATION SET the character draws from. Each animation exists
## twice on disk - `character/` armed, `character_unarmed/` bare - because they
## are separate imports of separate drawings. Swapping the set is exact: nothing
## has to infer which pose has a sword in it, which is the inference that keeps
## going wrong when it is attempted from ink statistics.

signal changed(armed: bool)
## Emitted when the state did not actually change (already out, already away),
## so the HUD can say "it is already in your hand" instead of going quiet.
signal refused(armed: bool)

## Strike frame for the BARE-HANDED set. The two drawings are different moves,
## not one move with a sword in it: the swing is 6 frames and lands with the
## blade out, the punch is 13 and lands much later. One shared number put the
## bare-handed hit during the wind-up, where the arm has not started forward.
const BARE_HIT_FRAME: int = 8


const ARMED_DIR := "res://assets/placeholders/sprites/character"
const UNARMED_DIR := "res://assets/placeholders/sprites/character_unarmed"

## How much faster he moves with the sword away.
##
## 1.10 of 4.4 m/s is 4.84 m/s. A swift hound runs 3.48, so this is still a
## clear advantage on open ground - it buys distance and a better start, which
## is what the toggle is for - but it is deliberately not enough to make combat
## optional. check_sword_toggle.py caps it at 4.0 m/s for exactly that reason.
@export var sheathed_speed_scale: float = 1.10
## Start armed. The rooms, the wave timings and the on-screen prompts all assume
## the blade is out; a player who never finds the button would be stuck in the
## first wave, and a vertical slice cannot afford that.
@export var start_armed: bool = true

var _armed: bool = true


func _ready() -> void:
	_armed = start_armed


static func knock_scale(state: SwordState) -> float:
	## A bare hand still lands, and shoves harder: with no blade to finish with,
	## buying room IS the move, so it has to be worth pressing. 1.7 rather than
	## 2.0 or more: it stays a shove and never becomes a weapon.
	return 1.0 if armed_now(state) else 1.7


static func hit_frame(state: SwordState, armed_frame: int) -> int:
	## Which drawn frame connects, for the art set this state uses.
	return armed_frame if armed_now(state) else BARE_HIT_FRAME


static func armed_now(state: SwordState) -> bool:
	## Can he kill right now? A missing node means the scene was built before
	## this rule existed, and the old behaviour (always armed) is the safe answer
	## - an unarmed player who cannot kill would be stuck, not challenged.
	return state == null or state.can_kill()


func is_armed() -> bool:
	return _armed


func toggle() -> bool:
	## Flip the state. Returns true if it changed, false if it was already so.
	return _apply(not _armed)


func set_sheath(armed: bool) -> bool:
	return _apply(armed)


func _apply(armed: bool) -> bool:
	## Not named `_set`: Godot reserves that for the Object virtual
	## `_set(StringName, Variant) -> bool`, so a one-argument function with that
	## name fails to compile. Nothing here could catch it - gdlint reads the
	## name, and check_api compares calls against the class reference, not the
	## signatures of virtuals I happen to collide with.
	if armed == _armed:
		refused.emit(armed)
		return false
	_armed = armed
	changed.emit(_armed)
	return true


func anim_dir() -> String:
	## Directory the character should load its clips from for the current state.
	return ARMED_DIR if _armed else UNARMED_DIR


func speed_scale() -> float:
	## Multiplier applied to move_speed. Drawn is the baseline.
	return 1.0 if _armed else sheathed_speed_scale


func can_kill() -> bool:
	## The one thing the sword buys. Everything else is movement.
	return _armed


func state_text() -> String:
	return "Sword out - you can kill, and you move at full weight." \
		if _armed else "Sword away - a step quicker, a longer jump, " \
			+ "but nothing you swing at will die."
