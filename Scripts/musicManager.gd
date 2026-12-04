extends Node

# Plays the game's music (autoload: MusicManager).
#
# A story entry starts a track with "music": "The Scar.mp3" (a file in Assets/Music). The track
# keeps playing until another entry names a different one, so writers only mark the spots where
# the music changes. "music": "" fades to silence (the intro uses this). Asking for the track that's already playing does nothing, so it never
# restarts mid-song. Tracks loop, except the short ones listed in play_once.

const MUSIC_DIR = "res://Assets/Music/"

# --- Settings: change these to tune the music for the whole game ---
var volume_db = -6.0:         # music volume: 0 is full, -80 is silent
	set(value):
		volume_db = value
		if is_playing():
			players[active].volume_db = value
var fade_seconds = 1.0        # how long one track takes to fade into the next
var menu_track = "Main Menu.mp3"   # the start screen and Story Map play this
# Short stings that play once instead of looping (the game overs).
var play_once = ["Failure.mp3", "Keep Trying.mp3"]

const SILENT_DB = -80.0

var current_track = ""
var players = []      # two players, so one can fade out while the next fades in
var active = 0        # index of the player with the current track
var fade_tween = null

func _ready():
	# Keep playing while the game is paused or between scene changes.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		var player = AudioStreamPlayer.new()
		player.volume_db = SILENT_DB
		add_child(player)
		players.append(player)

func play(track):
	if track == "":
		stop()
		return
	if track == current_track:
		return
	var path = MUSIC_DIR + track
	if not ResourceLoader.exists(path):
		# A typo in a "music" field shouldn't stop the game; the old track keeps going.
		push_warning("Music not found: " + path)
		return
	var stream = load(path)
	if "loop" in stream:
		stream.loop = not track in play_once

	current_track = track
	var old_player = players[active]
	active = 1 - active
	var new_player = players[active]
	new_player.stream = stream
	new_player.play()
	fade(new_player, old_player)

# Fades the music out and leaves silence.
func stop():
	current_track = ""
	fade(null, players[active])

func is_playing():
	return current_track != "" and players[active].playing

func fade(fade_in, fade_out):
	if fade_tween:
		fade_tween.kill()
	if fade_seconds <= 0.0:
		if fade_in:
			fade_in.volume_db = volume_db
		if fade_out and fade_out != fade_in:
			fade_out.stop()
			fade_out.volume_db = SILENT_DB
		return
	var fading_out = fade_out != null and fade_out != fade_in and fade_out.playing
	if fade_in == null and not fading_out:
		return  # already silent: nothing to fade
	fade_tween = create_tween().set_parallel(true)
	if fade_in:
		fade_in.volume_db = SILENT_DB
		fade_tween.tween_property(fade_in, "volume_db", volume_db, fade_seconds)
	if fading_out:
		fade_tween.tween_property(fade_out, "volume_db", SILENT_DB, fade_seconds)
		fade_tween.chain().tween_callback(fade_out.stop)
