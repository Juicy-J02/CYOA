class_name MenuRows

# Shared behavior for the text menus (start screen, Game Over, the confirm dialog).
# Each menu button sits in an HBoxContainer row next to a "Marker" label that shows "›" while
# that button is selected. Hovering a button selects it, the same as the arrow keys do, so only
# one item ever looks selected, and Enter presses the selected one.

static func wire(buttons):
	for button in buttons:
		button.mouse_entered.connect(button.grab_focus)
		var marker = button.get_parent().get_node_or_null("Marker")
		if marker:
			button.focus_entered.connect(func(): marker.text = "›")
			button.focus_exited.connect(func(): marker.text = "")

# Selects the first button that's showing.
static func focus_first(buttons):
	for button in buttons:
		if button.is_visible_in_tree():
			button.grab_focus()
			return

# Hides a button, or its whole row when it sits in a row with a marker.
static func set_shown(button, shown):
	if button.get_parent().has_node("Marker"):
		button.get_parent().visible = shown
	else:
		button.visible = shown
