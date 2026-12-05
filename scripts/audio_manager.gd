class_name AudioManager
extends Node
## Tiny sound effects generated with tools/generate_audio.py
## (plain WAV files in assets/audio/). No audio files = no crash:
## missing sounds are simply skipped. Edit the sounds by replacing
## the WAV files, or regenerate them with the Python tool.

const SOUND_PATHS := {
	"pickup": "res://assets/audio/pickup.wav",
	"heart": "res://assets/audio/heart.wav",
	"hit": "res://assets/audio/hit.wav",
	"dash": "res://assets/audio/dash.wav",
	"portal": "res://assets/audio/portal.wav",
	"win": "res://assets/audio/win.wav",
	"lose": "res://assets/audio/lose.wav",
	"click": "res://assets/audio/click.wav",
}

const PLAYER_COUNT := 6

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []


func _ready() -> void:
	for i in PLAYER_COUNT:
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_players.append(player)
	for sound_name in SOUND_PATHS:
		var path: String = str(SOUND_PATHS[sound_name])
		if ResourceLoader.exists(path):
			_streams[sound_name] = load(path)


func play(sound_name: String) -> void:
	if not _streams.has(sound_name):
		return
	for player in _players:
		if not player.playing:
			player.stream = _streams[sound_name]
			player.play()
			return
	# All busy: steal the first player.
	_players[0].stream = _streams[sound_name]
	_players[0].play()
