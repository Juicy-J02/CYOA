# Timed scenes / QTEs (R12: "Clicking in time takes the success branch; timing out
# takes the failed path, every time"). A QTE is a timing bar: a marker sweeps back and
# forth, and pressing in green (perfect) or orange (hit) succeeds; red or never pressing fails.
#
# The first half drives StoryManager with a fake story and a fake clock (tick_qte), so
# the tests are instant. The result delay is 0 there, so the story moves on at once.
# The second half checks the timing bar and result pop in the real Main scene.
# Saving is sandboxed, so your own save isn't touched.
extends GutTest

const SaveSandbox = preload("res://test/save_sandbox.gd")
const StoryManagerScript = preload("res://Scripts/storyManager.gd")
const MainScene = preload("res://Scenes/Main.tscn")

const FAKE_STORY := {
	"line": {"type": "dialogue", "speaker": "", "text": "Watch out!", "next": "q"},
	"q": {"type": "qte", "map": "Test QTE", "prompt": "SHOOT", "next": "hit", "fail": "missed"},
	"q_hard": {"type": "qte", "map": "Hard QTE", "prompt": "STAB", "difficulty": 3, "next": "hit", "fail": "missed"},
	"hit": {"type": "dialogue", "speaker": "", "text": "Got it.", "next": "the_end"},
	"missed": {"type": "dialogue", "speaker": "", "text": "Too slow.", "next": "the_end"},
	"the_end": {"type": "end_game"},
}

var sm
var real_delay


func before_all():
	SaveSandbox.protect()
	real_delay = StoryManager.qte_result_delay


func after_all():
	StoryManager.cancel_qte()
	StoryManager.qte_result_delay = real_delay
	SaveSandbox.restore()


func before_each():
	SaveSandbox.clear()
	sm = partial_double(StoryManagerScript).new()
	stub(sm, "end_game").to_do_nothing()
	sm.story_data = FAKE_STORY.duplicate(true)
	sm.qte_result_delay = 0.0
	autofree(sm)
	watch_signals(sm)


func after_each():
	StoryManager.cancel_qte()
	StoryManager.qte_result_delay = real_delay
	InputManager.input_blocked = false


# Moves the fake clock so the marker sits at `spot` (0 = left end, 1 = right end) on the
# given pass across the bar (0 = the first one, left to right).
func _tick_to(manager, spot, pass_index = 0):
	var along = spot if pass_index % 2 == 0 else 1.0 - spot
	manager.tick_qte(manager.qte_pass_time * (pass_index + along) - manager.qte_elapsed)


# Halfway between the edge of green and the edge of orange, right of the middle.
func _orange_spot(manager):
	return 0.5 + (manager.qte_green_now + manager.qte_orange_now) / 4.0


# --- Starting a QTE -------------------------------------------------------------

func test_defaults():
	assert_eq(sm.qte_sweep_seconds, 1.3, "qte_sweep_seconds in storyManager.gd tunes every QTE")
	assert_eq(sm.qte_sweeps, 3)


func test_qte_starts_with_its_prompt_and_the_marker_at_the_left():
	sm.play_node("q")
	assert_true(sm.is_qte_active())
	assert_signal_emitted_with_parameters(sm, "qte_requested", ["SHOOT", 1.3 * 3])
	assert_almost_eq(sm.qte_marker(), 0.0, 0.001)


func test_marker_sweeps_right_then_back():
	sm.play_node("q")
	sm.tick_qte(sm.qte_pass_time * 0.25)
	assert_almost_eq(sm.qte_marker(), 0.25, 0.001)
	sm.tick_qte(sm.qte_pass_time)
	assert_almost_eq(sm.qte_marker(), 0.75, 0.001, "On the way back")


# --- Pressing in each zone -------------------------------------------------------------

func test_green_is_perfect_and_takes_the_success_branch():
	sm.play_node("q")
	_tick_to(sm, 0.5)
	sm.qte_hit()
	assert_eq(sm.current_node_id, "hit")
	assert_false(sm.is_qte_active())
	assert_signal_emitted_with_parameters(sm, "qte_finished", ["perfect"])


func test_orange_is_a_hit_and_takes_the_success_branch():
	sm.play_node("q")
	_tick_to(sm, _orange_spot(sm))
	sm.qte_hit()
	assert_eq(sm.current_node_id, "hit")
	assert_signal_emitted_with_parameters(sm, "qte_finished", ["hit"])


func test_red_is_a_miss_and_takes_the_fail_branch():
	sm.play_node("q")
	_tick_to(sm, 0.05)
	sm.qte_hit()
	assert_eq(sm.current_node_id, "missed")
	assert_signal_emitted_with_parameters(sm, "qte_finished", ["miss"])


func test_green_on_the_last_pass_still_counts():
	sm.play_node("q")
	_tick_to(sm, 0.5, sm.qte_sweeps - 1)
	sm.qte_hit()
	assert_eq(sm.current_node_id, "hit")


func test_a_click_on_the_story_is_a_try_not_a_skip():
	sm.play_node("q")
	assert_true(InputManager.input_blocked)
	_tick_to(sm, 0.05)
	sm.play_next_node()
	assert_eq(sm.current_node_id, "missed", "A click in red is a miss, not a way past the QTE")


func test_hitting_many_times_only_counts_once():
	sm.play_node("q")
	_tick_to(sm, 0.5)
	sm.qte_hit()
	sm.qte_hit()
	sm.qte_hit()
	assert_signal_emit_count(sm, "qte_finished", 1)
	assert_eq(sm.current_node_id, "hit")


func test_story_clicks_work_again_after_the_qte():
	sm.play_node("q")
	_tick_to(sm, 0.5)
	sm.qte_hit()
	assert_false(InputManager.input_blocked)


# --- Running out of time ---------------------------------------------------------------

func test_never_pressing_takes_the_fail_branch():
	sm.play_node("q")
	sm.tick_qte(sm.qte_total_time + 0.01)
	assert_eq(sm.current_node_id, "missed")
	assert_false(sm.is_qte_active())
	assert_signal_emitted_with_parameters(sm, "qte_finished", ["miss"])


func test_running_out_exactly_at_the_limit_is_a_miss():
	sm.play_node("q")
	sm.tick_qte(sm.qte_total_time)
	assert_eq(sm.current_node_id, "missed")


func test_time_adds_up_frame_by_frame():
	sm.play_node("q")
	var frames = int(sm.qte_total_time / 0.1)
	for i in frames - 1:
		sm.tick_qte(0.1)
	assert_eq(sm.current_node_id, "q", "Not out of time yet")
	sm.tick_qte(0.2)
	assert_eq(sm.current_node_id, "missed")


func test_hitting_after_time_ran_out_does_nothing():
	sm.play_node("q")
	sm.tick_qte(sm.qte_total_time + 1.0)
	sm.qte_hit()
	assert_eq(sm.current_node_id, "missed")
	assert_signal_emit_count(sm, "qte_finished", 1)


func test_same_result_every_time():
	for attempt in 3:
		sm.play_node("q")
		_tick_to(sm, 0.5)
		sm.qte_hit()
		assert_eq(sm.current_node_id, "hit", "Attempt %d" % (attempt + 1))
		sm.play_node("q")
		sm.tick_qte(sm.qte_total_time + 0.5)
		assert_eq(sm.current_node_id, "missed", "Attempt %d" % (attempt + 1))


# --- Tuning and difficulty ---------------------------------------------------------------

func test_changing_the_sweep_time_changes_every_qte():
	sm.qte_sweep_seconds = 0.5
	sm.play_node("q")
	assert_signal_emitted_with_parameters(sm, "qte_requested", ["SHOOT", 0.5 * 3])
	sm.tick_qte(1.6)
	assert_eq(sm.current_node_id, "missed")


func test_difficulty_makes_it_faster_with_a_smaller_green_zone():
	sm.play_node("q")
	var easy_pass = sm.qte_pass_time
	var easy_green = sm.qte_green_now
	sm.cancel_qte()
	sm.play_node("q_hard")
	assert_lt(sm.qte_pass_time, easy_pass)
	assert_lt(sm.qte_green_now, easy_green)
	assert_lt(sm.qte_green_now, sm.qte_orange_now, "Green stays inside orange")


func test_real_fights_get_harder_as_they_go():
	var data = StoryData.story_data
	var stab_1 = data["act3_scene1_ueo_qte_stab_1"].get("difficulty", 0)
	var stab_4 = data["act3_scene1_ueo_qte_stab_4"].get("difficulty", 0)
	assert_gt(stab_4, stab_1)


# --- Saving, Retry and leaving -------------------------------------------------------------

func test_qte_is_saved_and_is_the_retry_point():
	sm.play_node("line")
	sm.play_next_node()  # reaches the QTE
	assert_eq(SaveManager.load_game().get("node_id"), "q")
	assert_eq(sm.last_choice.get("node_id"), "q", "Retry Last Choice should bring back a missed QTE")


func test_continue_restarts_the_qte_from_the_beginning():
	sm.play_node("q")
	sm.tick_qte(2.0)
	var save = SaveManager.load_game()
	var fresh = partial_double(StoryManagerScript).new()
	stub(fresh, "end_game").to_do_nothing()
	fresh.story_data = FAKE_STORY.duplicate(true)
	autofree(fresh)
	fresh.continue_story(save)
	assert_true(fresh.is_qte_active())
	assert_eq(fresh.qte_elapsed, 0.0)


func test_cancel_stops_the_timer():
	# Escape to the main menu calls this, so the QTE can't time out behind the menu.
	sm.play_node("q")
	sm.cancel_qte()
	sm.tick_qte(10.0)
	assert_eq(sm.current_node_id, "q")
	assert_false(sm.is_qte_active())


func test_starting_a_new_story_cancels_an_old_qte():
	sm.play_node("q")
	sm.start_story("line")
	sm.tick_qte(10.0)
	assert_eq(sm.current_node_id, "line")


# --- Story Map --------------------------------------------------------------------------------

func test_hit_and_miss_are_recorded_for_the_map():
	sm.play_node("q")
	assert_true(SaveManager.has_seen_group("Test QTE"))
	_tick_to(sm, 0.5)
	sm.qte_hit()
	assert_true(SaveManager.has_picked_option("Test QTE", "SHOOT"))
	sm.play_node("q")
	sm.tick_qte(sm.qte_total_time + 1.0)
	assert_true(SaveManager.has_picked_option("Test QTE", "Miss"))


# --- The timing bar on screen (real Main scene and story) -----------------------------------------

const REAL_QTE := "act3_scene1_ueo_qte_shoot"


func _open_main(delay = 0.0):
	StoryManager.qte_result_delay = delay
	var main = add_child_autofree(MainScene.instantiate())
	return main.get_node("UI")


func test_prompt_shows_with_the_timing_bar():
	var ui = _open_main()
	assert_true(StoryData.story_data.has(REAL_QTE), "Pick a QTE that exists in scene7.gd for this test")
	StoryManager.play_node(REAL_QTE)
	assert_true(ui.qte_box.visible)
	assert_true(ui.qte_meter.is_visible_in_tree())
	assert_eq(ui.qte_button.text, "SHOOT!")
	assert_false(ui.text_box.visible, "Dialogue text should hide during a QTE")
	assert_true(ui.qte_button.has_focus(), "Focused, so Space or Enter works too")


func test_pips_count_down_the_passes_left():
	var ui = _open_main()
	StoryManager.play_node(REAL_QTE)
	assert_eq(StoryManager.qte_passes_left(), StoryManager.qte_sweeps)
	assert_false(ui.qte_urgent(), "Not urgent on the first pass")
	_tick_to(StoryManager, 0.5, StoryManager.qte_sweeps - 1)
	assert_eq(StoryManager.qte_passes_left(), 1)
	assert_true(ui.qte_urgent(), "The last pass warns the player")


func test_the_zone_you_hit_lights_up():
	var ui = _open_main(0.3)
	StoryManager.play_node(REAL_QTE)
	_tick_to(StoryManager, _orange_spot(StoryManager))
	StoryManager.qte_hit()
	assert_eq(ui.qte_lit_zone, "hit", "Orange lights up")
	assert_gt(ui.qte_glow, 0.0)
	assert_false(ui.qte_urgent(), "No warning once it's been pressed")


func test_running_out_of_time_lights_no_zone():
	var ui = _open_main(0.3)
	StoryManager.play_node(REAL_QTE)
	StoryManager.tick_qte(StoryManager.qte_total_time + 0.01)
	assert_eq(ui.qte_lit_zone, "")


func test_pressing_the_prompt_in_green_hits_and_pops_perfect():
	var ui = _open_main()
	StoryManager.play_node(REAL_QTE)
	_tick_to(StoryManager, 0.5)
	ui.qte_button.pressed.emit()
	assert_eq(StoryManager.current_node_id, StoryData.story_data[REAL_QTE].next)
	assert_eq(ui.pop_label.text, "PERFECT!")
	assert_false(ui.qte_box.visible)
	assert_true(ui.text_box.visible)


func test_running_out_of_time_pops_miss_and_shows_the_fail_path():
	var ui = _open_main()
	StoryManager.play_node(REAL_QTE)
	StoryManager.tick_qte(StoryManager.qte_total_time + 0.1)
	assert_eq(ui.pop_label.text, "MISS")
	assert_false(ui.qte_box.visible)
	assert_eq(ui.text_box.text, "Game Over.")


func test_result_stays_on_screen_before_the_story_moves_on():
	var ui = _open_main(0.3)
	StoryManager.play_node(REAL_QTE)
	_tick_to(StoryManager, 0.5)
	StoryManager.qte_hit()
	assert_eq(StoryManager.current_node_id, REAL_QTE, "Waits so the player sees the result")
	assert_true(ui.qte_box.visible, "The bar stays up with the marker where it landed")
	await wait_seconds(0.45)
	assert_eq(StoryManager.current_node_id, StoryData.story_data[REAL_QTE].next)


func test_escape_during_the_result_doesnt_move_the_story_on():
	_open_main(0.3)
	StoryManager.play_node(REAL_QTE)
	_tick_to(StoryManager, 0.5)
	StoryManager.qte_hit()
	StoryManager.cancel_qte()  # what Escape does
	await wait_seconds(0.45)
	assert_eq(StoryManager.current_node_id, REAL_QTE)
