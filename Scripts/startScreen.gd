extends Control

# The start screen: the statue on the left, and the title and a text menu on the right.
# The menu rows (marker, hover and keyboard selection) work through MenuRows. Buttons are found
# by their unique names (%ContinueButton etc.), so they can be moved around in the scene
# without changing this script.

@onready var continue_button = %ContinueButton
@onready var start_button = %StartButton
@onready var map_button = %MapButton
@onready var quit_button = %QuitButton
@onready var confirm_dialog = $ConfirmDialog

func _ready():
	MusicManager.play(MusicManager.menu_track)
	# load_game() returns {} for a missing or unreadable save, so a damaged file just hides Continue.
	var save = SaveManager.load_game()
	MenuRows.set_shown(continue_button, not save.is_empty())
	if save.get("checkpoint", false):
		continue_button.text = "Retry Last Choice"

	# A browser tab can't be closed by the game, so Quit would do nothing there.
	MenuRows.set_shown(quit_button, not OS.has_feature("web"))

	var buttons = [continue_button, start_button, map_button, quit_button]
	MenuRows.wire(buttons)
	# Start with the first visible button selected (Continue, or New Game with no save).
	MenuRows.focus_first(buttons)

	confirm_dialog.confirmed.connect(start_new_game)

func _on_continue_button_pressed():
	SaveManager.pending_load = SaveManager.load_game()
	get_tree().change_scene_to_file("res://Scenes/Main.tscn")

# With a game to continue, ask first: the new game's autosave takes Continue's place.
func _on_start_button_pressed() -> void:
	if continue_button.is_visible_in_tree():
		confirm_dialog.ask_restart()
	else:
		start_new_game()

func start_new_game():
	SaveManager.delete_save()
	get_tree().change_scene_to_file("res://Scenes/Main.tscn")

func _on_map_button_pressed():
	get_tree().change_scene_to_file("res://Scenes/MapScreen.tscn")

# The story autosaves at every line, so quitting loses nothing and Continue works next launch.
func _on_quit_button_pressed():
	get_tree().quit()
