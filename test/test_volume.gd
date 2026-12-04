# The volume control in the top-right corner (Scripts/volumeControl.gd).
# Settings are sandboxed like saves, so your own volume setting isn't touched.
extends GutTest

const SaveSandbox = preload("res://test/save_sandbox.gd")


func before_all():
	SaveSandbox.protect()


func after_all():
	VolumeControl.close()
	SaveSandbox.restore()


func before_each():
	SaveSandbox.clear()
	VolumeControl.close()
	VolumeControl.set_volume(80, false)


func _master_db():
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))


func _master_muted():
	return AudioServer.is_bus_mute(AudioServer.get_bus_index("Master"))


func _click_event(position):
	var e = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = position
	return e


# --- Where it is ------------------------------------------------------------------

func test_button_sits_in_the_top_right_corner():
	var rect: Rect2 = VolumeControl.button.get_global_rect()
	var screen: Vector2 = VolumeControl.button.get_viewport_rect().size
	assert_lt(rect.position.y, 40.0, "Near the top")
	assert_gt(rect.end.x, screen.x - 40.0, "Near the right edge")
	assert_true(VolumeControl.button.visible)


func test_shows_above_every_screen():
	assert_gt(VolumeControl.layer, 10, "Its layer must be above the game's screens and dialogs")


# --- Opening ---------------------------------------------------------------------

func test_clicking_the_button_opens_and_closes_the_slider():
	assert_false(VolumeControl.is_open())
	VolumeControl.button.pressed.emit()
	assert_true(VolumeControl.is_open())
	VolumeControl.button.pressed.emit()
	assert_false(VolumeControl.is_open())


func test_escape_closes_the_slider():
	VolumeControl.open()
	var e = InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	VolumeControl._input(e)
	assert_false(VolumeControl.is_open())


# --- Changing the volume -------------------------------------------------------------

func test_dragging_the_slider_sets_the_volume():
	VolumeControl.slider.value = 50
	assert_eq(VolumeControl.volume, 50)
	assert_almost_eq(_master_db(), linear_to_db(0.5), 0.01)
	assert_eq(VolumeControl.percent_label.text, "50%")


func test_full_volume_is_zero_db():
	VolumeControl.slider.value = 100
	assert_almost_eq(_master_db(), 0.0, 0.01)
	assert_false(_master_muted())


func test_zero_mutes():
	VolumeControl.slider.value = 0
	assert_true(_master_muted())
	VolumeControl.slider.value = 10
	assert_false(_master_muted(), "Raising it again unmutes")


func test_volume_stays_between_0_and_100():
	VolumeControl.set_volume(150)
	assert_eq(VolumeControl.volume, 100)
	VolumeControl.set_volume(-20)
	assert_eq(VolumeControl.volume, 0)


func test_mouse_wheel_turns_it_up_and_down():
	var up = InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_WHEEL_UP
	up.pressed = true
	VolumeControl._on_wheel(up)
	assert_eq(VolumeControl.volume, 80 + VolumeControl.wheel_step)
	var down = InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	down.pressed = true
	VolumeControl._on_wheel(down)
	VolumeControl._on_wheel(down)
	assert_eq(VolumeControl.volume, 80 - VolumeControl.wheel_step)


func test_slider_follows_changes_from_elsewhere():
	VolumeControl.set_volume(35)
	assert_eq(VolumeControl.slider.value, 35.0)


# --- Remembered between launches --------------------------------------------------------

func test_volume_is_saved_for_next_launch():
	VolumeControl.slider.value = 30
	assert_eq(VolumeControl.load_volume(), 30)


func test_first_launch_uses_the_default():
	assert_false(FileAccess.file_exists(VolumeControl.SETTINGS_PATH))
	assert_eq(VolumeControl.load_volume(), VolumeControl.default_volume)


func test_damaged_settings_file_uses_the_default():
	var f := FileAccess.open(VolumeControl.SETTINGS_PATH, FileAccess.WRITE)
	f.store_string("[audio]\nvolume=\"loud\"\n")
	f.close()
	assert_eq(VolumeControl.load_volume(), VolumeControl.default_volume)


# --- Clicks don't leak into the story -------------------------------------------------------

func test_click_on_the_button_is_not_a_story_click():
	watch_signals(InputManager)
	InputManager._input(_click_event(VolumeControl.button.get_global_rect().get_center()))
	assert_signal_not_emitted(InputManager, "left_click_sig")


func test_click_on_the_open_panel_is_not_a_story_click():
	VolumeControl.open()
	await wait_process_frames(2)  # let the panel size itself
	watch_signals(InputManager)
	InputManager._input(_click_event(VolumeControl.panel.get_global_rect().get_center()))
	assert_signal_not_emitted(InputManager, "left_click_sig")
	assert_true(VolumeControl.is_open(), "Clicking inside the panel keeps it open")


func test_clicking_away_closes_the_panel_without_advancing_the_story():
	VolumeControl.open()
	await wait_process_frames(2)
	watch_signals(InputManager)
	InputManager._input(_click_event(Vector2(300, 400)))
	assert_signal_not_emitted(InputManager, "left_click_sig")
	assert_false(VolumeControl.is_open())


func test_other_clicks_still_advance_the_story():
	watch_signals(InputManager)
	InputManager._input(_click_event(Vector2(300, 400)))
	assert_signal_emitted(InputManager, "left_click_sig")


func test_button_never_takes_keyboard_focus():
	# Space/Enter must keep working for QTEs and menus.
	assert_eq(VolumeControl.button.focus_mode, Control.FOCUS_NONE)


# --- Icon ---------------------------------------------------------------------------------

func test_icon_redraws_when_the_volume_changes():
	# The icon shows waves for the level, or an X at 0; it must redraw on every change.
	watch_signals(VolumeControl.icon)
	VolumeControl.set_volume(0, false)
	await wait_process_frames(1)
	assert_signal_emitted(VolumeControl.icon, "draw")
