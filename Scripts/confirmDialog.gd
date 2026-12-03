extends Control

# A yes/no question over the current screen, in the same text-menu style as the start screen.
# Usage: add ConfirmDialog.tscn to a scene, connect "confirmed", then call
#   ask("Title?", "One or two lines of detail.", "Do It")
# Cancel is selected first, so pressing Enter by accident never does the risky thing.
# Escape and clicking outside the box both cancel.

signal confirmed

@onready var title_label = %DialogTitle
@onready var body_label = %DialogBody
@onready var confirm_button = %ConfirmButton
@onready var cancel_button = %CancelButton

var focus_before = null

func _ready():
	hide()
	MenuRows.wire([confirm_button, cancel_button])
	# Keep arrow keys and Tab inside the dialog, so they can't select the menu behind it.
	for button in [confirm_button, cancel_button]:
		var other = cancel_button if button == confirm_button else confirm_button
		for side in ["focus_neighbor_top", "focus_neighbor_bottom", "focus_neighbor_left", "focus_neighbor_right", "focus_next", "focus_previous"]:
			button.set(side, button.get_path_to(other))
	confirm_button.pressed.connect(_on_confirm)
	cancel_button.pressed.connect(close)
	$Dim.gui_input.connect(_on_dim_input)

# The start screen's New Game and Game Over's Restart ask the same question, so they share it.
func ask_restart():
	ask("Restart from the beginning?",
		"You'll lose your current place in the story, and from now on the game saves your new playthrough instead. Your Story Map keeps everything you've already discovered.",
		"Restart")

func ask(title, body, confirm_text):
	title_label.text = title
	body_label.text = body
	body_label.visible = body != ""
	confirm_button.text = confirm_text
	focus_before = get_viewport().gui_get_focus_owner()
	show()
	cancel_button.grab_focus()

func close():
	hide()
	if is_instance_valid(focus_before) and focus_before.is_visible_in_tree():
		focus_before.grab_focus()

func _on_confirm():
	hide()
	confirmed.emit()

func _on_dim_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()

# The dialog is the last child of its screen, so it hears Escape before the screen does.
func _unhandled_input(event):
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
