# Music: the MusicManager player, the story's "music" cues, and music surviving
# save / Continue / Retry. Saving is sandboxed, so your own save isn't touched.
extends GutTest

const SaveSandbox = preload("res://test/save_sandbox.gd")
const StoryManagerScript = preload("res://Scripts/storyManager.gd")

const A := "The Bow.mp3"
const B := "The Wig.mp3"
const ONCE := "Failure.mp3"

const FAKE_STORY := {
	"start": {"type": "background", "background": "", "music": A, "next": "line1"},
	"line1": {"type": "dialogue", "speaker": "", "text": "First song.", "next": "line2"},
	"line2": {"type": "dialogue", "speaker": "", "text": "Still the first song.", "next": "ask"},
	"ask": {"type": "choice", "choices": [
		{"text": "Left", "next": "left"},
		{"text": "Right", "next": "right"},
	]},
	"left": {"type": "dialogue", "speaker": "", "text": "New song.", "music": B, "next": "the_end"},
	"right": {"type": "dialogue", "speaker": "", "text": "Same song.", "next": "the_end"},
	"quiet": {"type": "dialogue", "speaker": "", "text": "Silence.", "music": "", "next": "the_end"},
	"the_end": {"type": "end_game"},
}

var sm
var real_fade


func before_all():
	SaveSandbox.protect()
	real_fade = MusicManager.fade_seconds


func after_all():
	MusicManager.fade_seconds = real_fade
	MusicManager.stop()
	SaveSandbox.restore()


func before_each():
	SaveSandbox.clear()
	MusicManager.fade_seconds = 0.0  # switch instantly so volumes can be checked
	MusicManager.stop()
	sm = partial_double(StoryManagerScript).new()
	stub(sm, "end_game").to_do_nothing()
	sm.story_data = FAKE_STORY.duplicate(true)
	autofree(sm)


func after_each():
	InputManager.input_blocked = false


# --- MusicManager ----------------------------------------------------------------

func test_play_starts_the_track_at_the_set_volume():
	MusicManager.play(A)
	assert_eq(MusicManager.current_track, A)
	assert_true(MusicManager.is_playing())
	var player = MusicManager.players[MusicManager.active]
	assert_eq(player.stream.resource_path, MusicManager.MUSIC_DIR + A)
	assert_eq(player.volume_db, MusicManager.volume_db)


func test_asking_for_the_same_track_does_not_restart_it():
	MusicManager.play(A)
	var player = MusicManager.players[MusicManager.active]
	MusicManager.play(A)
	assert_eq(MusicManager.players[MusicManager.active], player, "Same player, so the song keeps going")


func test_a_new_track_replaces_the_old_one():
	MusicManager.play(A)
	var first = MusicManager.players[MusicManager.active]
	MusicManager.play(B)
	assert_eq(MusicManager.current_track, B)
	assert_ne(MusicManager.players[MusicManager.active], first)
	assert_false(first.playing, "The old track should stop (fades out when fade_seconds > 0)")


func test_songs_loop_and_game_over_stings_play_once():
	MusicManager.play(A)
	assert_true(MusicManager.players[MusicManager.active].stream.loop)
	MusicManager.play(ONCE)
	assert_false(MusicManager.players[MusicManager.active].stream.loop)


func test_missing_file_keeps_the_current_track():
	MusicManager.play(A)
	MusicManager.play("Not A Real Song.mp3")
	assert_eq(MusicManager.current_track, A)
	assert_true(MusicManager.is_playing())


func test_stop_leaves_silence():
	MusicManager.play(A)
	MusicManager.stop()
	assert_eq(MusicManager.current_track, "")
	assert_false(MusicManager.is_playing())


func test_changing_the_volume_applies_right_away():
	var real = MusicManager.volume_db
	MusicManager.play(A)
	MusicManager.volume_db = -20.0
	assert_eq(MusicManager.players[MusicManager.active].volume_db, -20.0)
	MusicManager.volume_db = real


func test_crossfade_ends_with_only_the_new_track_playing():
	MusicManager.fade_seconds = 0.1
	MusicManager.play(A)
	var first = MusicManager.players[MusicManager.active]
	MusicManager.play(B)
	await wait_seconds(0.3)
	assert_false(first.playing)
	assert_almost_eq(MusicManager.players[MusicManager.active].volume_db, MusicManager.volume_db, 0.5)


# --- Music cues in the story -------------------------------------------------------

func test_an_entry_with_music_starts_that_track():
	sm.start_story("start")
	assert_eq(sm.current_music, A)
	assert_eq(MusicManager.current_track, A)


func test_music_keeps_playing_through_entries_without_a_cue():
	sm.start_story("start")
	sm.play_next_node()
	sm.play_next_node()
	assert_eq(MusicManager.current_track, A)


func test_a_cue_on_a_dialogue_line_changes_the_track():
	sm.start_story("start")
	sm.play_node("ask")
	sm.choice_selected("left")
	assert_eq(MusicManager.current_track, B)
	assert_eq(sm.current_music, B)


func test_new_game_forgets_the_old_music():
	sm.current_music = B
	sm.start_story("line1")
	assert_eq(sm.current_music, "")


# --- Saves, Continue and Retry ---------------------------------------------------------

func test_the_save_remembers_the_music():
	sm.start_story("start")
	assert_eq(SaveManager.load_game().get("music"), A)


func test_continue_restarts_the_saved_music():
	sm.start_story("start")
	var save = SaveManager.load_game()
	MusicManager.play(MusicManager.menu_track)  # what the start screen plays
	var fresh = partial_double(StoryManagerScript).new()
	stub(fresh, "end_game").to_do_nothing()
	fresh.story_data = FAKE_STORY.duplicate(true)
	autofree(fresh)
	fresh.continue_story(save)
	assert_eq(MusicManager.current_track, A)
	assert_eq(fresh.current_music, A)


func test_retry_last_choice_brings_back_the_choices_music():
	sm.start_story("start")
	sm.play_node("ask")
	assert_eq(sm.last_choice.get("music"), A)
	sm.choice_selected("left")  # music changes to B after the choice
	assert_eq(sm.last_choice.get("music"), A, "Retry should go back to the music at the choice")


func test_old_saves_without_music_still_load():
	var f := FileAccess.open(SaveManager.SAVE_PATH, FileAccess.WRITE)
	f.store_string("[save]\nnode_id=\"line1\"\nbackground=\"\"\ncharacters=[]\n")
	f.close()
	var save = SaveManager.load_game()
	assert_eq(save.node_id, "line1")
	assert_eq(save.music, "")


func test_bad_music_value_in_a_save_is_dropped():
	var f := FileAccess.open(SaveManager.SAVE_PATH, FileAccess.WRITE)
	f.store_string("[save]\nnode_id=\"line1\"\nmusic=42\n")
	f.close()
	assert_eq(SaveManager.load_game().music, "")


func test_ending_checkpoint_keeps_the_choices_music():
	SaveManager.save_game("ask", "", [], {}, true, A)
	var save = SaveManager.load_game()
	assert_true(save.checkpoint)
	assert_eq(save.music, A)


func test_an_empty_music_cue_means_silence():
	sm.start_story("start")
	sm.play_node("quiet")
	assert_eq(sm.current_music, "")
	assert_false(MusicManager.is_playing())


func test_continue_into_a_silent_part_stops_the_menu_music():
	sm.play_node("quiet")
	var save = SaveManager.load_game()
	MusicManager.play(MusicManager.menu_track)
	var fresh = partial_double(StoryManagerScript).new()
	stub(fresh, "end_game").to_do_nothing()
	fresh.story_data = FAKE_STORY.duplicate(true)
	autofree(fresh)
	fresh.continue_story(save)
	assert_false(MusicManager.is_playing())


func test_new_game_fades_out_the_menu_music():
	# The real story: the intro is silent, then Hanging Out starts with the friends.
	MusicManager.play(MusicManager.menu_track)
	var real = partial_double(StoryManagerScript).new()
	stub(real, "end_game").to_do_nothing()
	autofree(real)
	real.start_story("act1_scene1_background")
	assert_false(MusicManager.is_playing(), "Intro should be silent")


func test_asking_for_silence_when_already_silent_is_fine():
	# The silent intro does this right after a fade has finished; it must not log errors.
	MusicManager.fade_seconds = 0.2
	MusicManager.stop()
	MusicManager.play("")
	MusicManager.stop()
	await wait_process_frames(3)  # Godot reports an empty fade on the next frame
	assert_false(MusicManager.is_playing())
