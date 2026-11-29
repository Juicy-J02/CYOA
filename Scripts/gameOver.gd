extends Control

# Same text menu as the start screen (see MenuRows).
@onready var last_choice_button = %LastChoiceButton
@onready var confirm_dialog = $ConfirmDialog

func _ready():
	# Only offer a retry if the story reached a choice this playthrough.
	MenuRows.set_shown(last_choice_button, not StoryManager.last_choice.is_empty())
	var buttons = [last_choice_button, %RestartButton, %ExitButton]
	MenuRows.wire(buttons)
	MenuRows.focus_first(buttons)
	confirm_dialog.confirmed.connect(restart)

# With a checkpoint to retry, ask first: the new playthrough's autosave replaces it.
func _on_restart_button_pressed():
	if last_choice_button.is_visible_in_tree():
		confirm_dialog.ask_restart()
	else:
		restart()

func restart():
	get_tree().change_scene_to_file("res://Scenes/Main.tscn")

func _on_last_choice_button_pressed():
	SaveManager.pending_load = StoryManager.last_choice
	get_tree().change_scene_to_file("res://Scenes/Main.tscn")

func _on_exit_button_pressed():
	get_tree().change_scene_to_file("res://Scenes/StartScreen.tscn")
