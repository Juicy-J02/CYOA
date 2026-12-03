extends CanvasLayer

# The volume control in the top-right corner of every screen (autoload: VolumeControl).
#
# A round speaker button opens a small panel with a slider; drag it (or use the mouse wheel or
# arrow keys) to set the volume. It controls the Master audio bus, so it covers all sound, and
# the setting is saved in user://settings.cfg so it's the same next launch. Clicks on the button
# or panel never advance the story or count as a QTE try (InputManager asks takes_click first).
# Built in code with the project's colors, so no scene file is needed.

const SETTINGS_PATH = "user://settings.cfg"

# --- Settings ---
var default_volume = 80     # percent, for a first launch
var wheel_step = 5          # percent per mouse-wheel notch

# The project's palette (same values as Themes/mainTheme.tres).
const NAVY = Color(0.11764706, 0.16078432, 0.23137255)
const NAVY_HOVER = Color(0.22745098, 0.3019608, 0.41960785)
const NAVY_DARK = Color(0.07265624, 0.10476253, 0.15730706)
const GOLD = Color(0.6313726, 0.44313726, 0.2)
const GOLD_LIGHT = Color(0.8784314, 0.6901961, 0.3764706)
const CREAM = Color(0.93333334, 0.9019608, 0.83137256)

const EDGE = 16          # gap from the screen's top and right edges
const BUTTON_SIZE = 52

var volume = 80          # 0 to 100
var button
var icon
var panel
var slider
var percent_label

func _ready():
	layer = 50  # above every screen, including dialogs
	process_mode = Node.PROCESS_MODE_ALWAYS
	volume = load_volume()
	build()
	set_volume(volume, false)

# --- Volume ---

func set_volume(percent, save = true):
	volume = clampi(int(round(percent)), 0, 100)
	var bus = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(bus, volume == 0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(volume / 100.0) if volume > 0 else -80.0)
	if slider and slider.value != volume:
		slider.set_value_no_signal(volume)
	if percent_label:
		percent_label.text = "%d%%" % volume
	if icon:
		icon.queue_redraw()
	if save:
		save_volume()

func load_volume():
	var config = ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return default_volume
	var value = config.get_value("audio", "volume", default_volume)
	return clampi(int(value), 0, 100) if value is int or value is float else default_volume

func save_volume():
	var config = ConfigFile.new()
	config.load(SETTINGS_PATH)  # keep any other settings in the file
	config.set_value("audio", "volume", volume)
	config.save(SETTINGS_PATH)

# How much room a screen should leave free in its top-right corner for the button, measured
# from a right margin of `screen_margin` pixels.
func reserved_width(screen_margin):
	return max(EDGE + BUTTON_SIZE + 12 - screen_margin, 0)

# --- Opening and closing ---

func is_open():
	return panel.visible

func open():
	panel.show()
	slider.grab_focus()

func close():
	panel.hide()

func toggle():
	if is_open():
		close()
	else:
		open()

# InputManager calls this for every left click before it advances the story. True means the
# click belongs to the volume control: it's on the button or panel, or it's the click that
# closes the open panel. Either way the story should ignore it.
func takes_click(position):
	if button.get_global_rect().has_point(position):
		return true
	if is_open():
		if not panel.get_global_rect().has_point(position):
			close()
		return true
	return false

func _input(event):
	if not is_open():
		return
	# Escape closes the panel before the screen sees it (so it doesn't also leave the story).
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func _on_wheel(event):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_volume(volume + wheel_step)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_volume(volume - wheel_step)
			get_viewport().set_input_as_handled()

# --- Building the UI ---

func build():
	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE  # only the button and panel take clicks
	add_child(root)

	button = Button.new()
	button.tooltip_text = "Volume"
	button.focus_mode = Control.FOCUS_NONE  # so Space/Enter keep working for the story and QTEs
	button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	button.offset_left = -EDGE - BUTTON_SIZE
	button.offset_right = -EDGE
	button.offset_top = EDGE
	button.offset_bottom = EDGE + BUTTON_SIZE
	button.add_theme_stylebox_override("normal", round_box(NAVY, GOLD))
	button.add_theme_stylebox_override("hover", round_box(NAVY_HOVER, GOLD))
	button.add_theme_stylebox_override("pressed", round_box(NAVY_DARK, GOLD_LIGHT))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.pressed.connect(toggle)
	button.gui_input.connect(_on_wheel)
	root.add_child(button)

	icon = Control.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(draw_icon)
	button.add_child(icon)

	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -EDGE
	panel.offset_top = EDGE + BUTTON_SIZE + 8
	var panel_style = StyleBoxFlat.new()
	panel_style.bg_color = NAVY
	panel_style.set_border_width_all(3)
	panel_style.border_color = GOLD
	panel_style.set_corner_radius_all(10)
	panel_style.content_margin_left = 18
	panel_style.content_margin_right = 18
	panel_style.content_margin_top = 12
	panel_style.content_margin_bottom = 14
	panel_style.shadow_color = Color(0, 0, 0, 0.35)
	panel_style.shadow_size = 12
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.gui_input.connect(_on_wheel)
	panel.hide()
	root.add_child(panel)

	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var header = HBoxContainer.new()
	box.add_child(header)
	var title = Label.new()
	title.text = "Volume"
	title.theme_type_variation = "MapTitle"  # Cinzel, like the Story Map's titles
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	percent_label = Label.new()
	percent_label.add_theme_font_size_override("font_size", 20)
	percent_label.add_theme_color_override("font_color", GOLD_LIGHT)
	header.add_child(percent_label)

	slider = HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.custom_minimum_size = Vector2(220, 24)
	var track = StyleBoxFlat.new()
	track.bg_color = NAVY_DARK
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var filled = StyleBoxFlat.new()
	filled.bg_color = GOLD
	filled.set_corner_radius_all(4)
	var filled_hover = filled.duplicate()
	filled_hover.bg_color = GOLD_LIGHT
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", filled)
	slider.add_theme_stylebox_override("grabber_area_highlight", filled_hover)
	slider.add_theme_icon_override("grabber", knob(GOLD_LIGHT))
	slider.add_theme_icon_override("grabber_highlight", knob(CREAM))
	slider.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	slider.value_changed.connect(func(value): set_volume(value))
	slider.gui_input.connect(_on_wheel)
	box.add_child(slider)

func round_box(fill, border):
	var style = StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(3)
	style.border_color = border
	style.set_corner_radius_all(BUTTON_SIZE / 2)
	return style

# A round slider knob with a navy outline.
func knob(color):
	var size = 20
	var image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center = Vector2(size / 2.0 - 0.5, size / 2.0 - 0.5)
	for y in size:
		for x in size:
			var d = Vector2(x, y).distance_to(center)
			if d <= size / 2.0 - 3.0:
				image.set_pixel(x, y, color)
			elif d <= size / 2.0 - 1.0:
				image.set_pixel(x, y, NAVY_DARK)
	return ImageTexture.create_from_image(image)

# The speaker icon: a cone, then 0-3 sound waves for the volume, or an X when muted.
func draw_icon():
	var s = icon.size
	var c = s / 2.0
	var u = s.x / 52.0  # scale with the button
	var body = PackedVector2Array([
		c + Vector2(-13, -5) * u, c + Vector2(-7, -5) * u, c + Vector2(1, -12) * u,
		c + Vector2(1, 12) * u, c + Vector2(-7, 5) * u, c + Vector2(-13, 5) * u,
	])
	icon.draw_colored_polygon(body, CREAM)
	if volume == 0:
		icon.draw_line(c + Vector2(6, -6) * u, c + Vector2(16, 6) * u, CREAM, 3 * u, true)
		icon.draw_line(c + Vector2(6, 6) * u, c + Vector2(16, -6) * u, CREAM, 3 * u, true)
		return
	var waves = 1 if volume < 34 else (2 if volume < 67 else 3)
	for i in waves:
		var radius = (7 + 5 * i) * u
		icon.draw_arc(c + Vector2(1, 0) * u, radius, -PI / 3.6, PI / 3.6, 12, CREAM, 2.5 * u, true)
