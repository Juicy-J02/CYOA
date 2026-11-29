extends CanvasLayer

@onready var text_box = $Panel/MarginContainer/RichTextLabel
@onready var choice_buttons = $Panel/MarginContainer/HBoxContainer
@onready var name_plate = $Panel/NamePlate
@onready var name_label = $Panel/NamePlate/NameLabel

# The QTE: the action word with pips for the passes left, the timing bar under it (red,
# orange and green zones that a marker sweeps across), and a hint that any click counts.
# On the last pass the bar's border and the word pulse red. When it's pressed, the marker
# freezes, the zone it landed in lights up, and a result pops up: PERFECT!, HIT or MISS,
# with a flash, plus a shake on a miss. Built in code so Main.tscn doesn't need new nodes.
var qte_box
var qte_button   # the action word; not styled as a button, but focused so Space/Enter work
var qte_pips
var qte_meter
var qte_hint
var qte_frozen_at = -1.0  # where the marker stopped, or -1 while it's moving
var qte_lit_zone = ""     # the zone the marker landed in ("perfect", "hit", "miss"), lit up
var qte_glow = 0.0        # how brightly it's lit, fading after the press
var pop_label
var flash
var shake_tween
var pop_tween
var glow_tween

const ZONE_RED = Color(0.55, 0.18, 0.16)
const ZONE_ORANGE = Color(0.80, 0.48, 0.18)
const ZONE_GREEN = Color(0.36, 0.62, 0.30)
const GOLD = Color(0.6313726, 0.44313726, 0.2)       # the theme's border gold
const BRIGHT_GOLD = Color(0.8784314, 0.6901961, 0.3764706)
const CREAM = Color(0.93333334, 0.9019608, 0.83137256)
const MISS_RED = Color(0.88, 0.32, 0.26)
const PIP_EMPTY = Color(0.29, 0.31, 0.35)

const RESULTS = {
	"perfect": {"text": "PERFECT!", "color": BRIGHT_GOLD, "flash": Color(1.0, 0.85, 0.5, 0.22)},
	"hit": {"text": "HIT", "color": CREAM, "flash": Color(1, 1, 1, 0.0)},
	"miss": {"text": "MISS", "color": MISS_RED, "flash": Color(0.8, 0.1, 0.05, 0.32)},
}

func _ready():
	StoryManager.dialogue_requested.connect(update_dialogue)
	StoryManager.choices_requested.connect(update_choice)
	StoryManager.pause_request.connect(pause)
	StoryManager.qte_requested.connect(show_qte)
	StoryManager.qte_finished.connect(finish_qte)
	build_qte()
	build_feedback()

func build_qte():
	qte_box = VBoxContainer.new()
	qte_box.add_theme_constant_override("separation", 4)
	qte_box.hide()

	var top = HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 14)
	qte_box.add_child(top)

	qte_button = Button.new()
	qte_button.flat = true
	qte_button.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go through InputManager
	qte_button.add_theme_font_override("font", load("res://Fonts/Cinzel-Bold.ttf"))
	qte_button.add_theme_font_size_override("font_size", 26)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		qte_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	qte_button.pressed.connect(StoryManager.qte_hit)
	top.add_child(qte_button)

	qte_pips = Control.new()
	qte_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	qte_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qte_pips.draw.connect(draw_pips)
	top.add_child(qte_pips)

	qte_meter = Control.new()
	qte_meter.custom_minimum_size = Vector2(0, 18)
	qte_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qte_meter.draw.connect(draw_meter)
	qte_box.add_child(qte_meter)

	qte_hint = Label.new()
	qte_hint.text = "Click anywhere or press Space"
	qte_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qte_hint.add_theme_font_size_override("font_size", 15)
	qte_hint.modulate = Color(1, 1, 1, 0.65)
	qte_box.add_child(qte_hint)

	# Side padding, so the bar doesn't run right up to the edges of the dialogue box.
	var padding = MarginContainer.new()
	padding.add_theme_constant_override("margin_left", 28)
	padding.add_theme_constant_override("margin_right", 28)
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(qte_box)
	$Panel/MarginContainer.add_child(padding)

# Full-screen pieces for the result: a colored flash and the PERFECT!/HIT/MISS text.
func build_feedback():
	flash = ColorRect.new()
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(1, 1, 1, 0)
	add_child(flash)

	pop_label = Label.new()
	pop_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	pop_label.offset_bottom = -140  # centered in the space above the dialogue box
	pop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pop_label.add_theme_font_override("font", load("res://Fonts/Cinzel-Bold.ttf"))
	pop_label.add_theme_font_size_override("font_size", 84)
	pop_label.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.1, 0.9))
	pop_label.add_theme_constant_override("outline_size", 14)
	pop_label.hide()
	add_child(pop_label)

# True while the marker is on its final pass, so the player can see time is nearly up.
func qte_urgent():
	return qte_frozen_at < 0.0 and StoryManager.is_qte_active() and StoryManager.qte_passes_left() <= 1

# 0..1, pulsing a few times a second, for the last-pass warning.
func urgency_pulse():
	return 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 14.0)

func _process(_delta):
	if not qte_box.visible:
		return
	qte_meter.queue_redraw()
	qte_pips.queue_redraw()
	var word_color = CREAM.lerp(MISS_RED, urgency_pulse()) if qte_urgent() else CREAM
	for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
		qte_button.add_theme_color_override(state, word_color)

func draw_pips():
	var count = StoryManager.qte_sweeps
	qte_pips.custom_minimum_size = Vector2(count * 14 - 4, 10)
	var left = StoryManager.qte_passes_left() if qte_frozen_at < 0.0 else 0
	for i in count:
		var color = BRIGHT_GOLD if i < left else PIP_EMPTY
		if i == left - 1 and qte_urgent():
			color = MISS_RED.lerp(BRIGHT_GOLD, urgency_pulse())
		qte_pips.draw_circle(Vector2(i * 14 + 5, 5), 5, color)

func draw_meter():
	var w = qte_meter.size.x
	var h = qte_meter.size.y
	var orange = StoryManager.qte_orange_now * w
	var green = StoryManager.qte_green_now * w
	# The bar's five slots, left to right: red, orange, green, orange, red.
	var edges = [0.0, (w - orange) / 2, (w - green) / 2, (w + green) / 2, (w + orange) / 2, w]
	var colors = [ZONE_RED, ZONE_ORANGE, ZONE_GREEN, ZONE_ORANGE, ZONE_RED]

	# Which slot the marker stopped in, if it's lit (-1 if nothing is).
	var lit = -1
	if qte_lit_zone != "" and qte_glow > 0.0:
		lit = 0
		while lit < 4 and qte_frozen_at * w >= edges[lit + 1]:
			lit += 1

	# While a slot is lit, the others dim so it stands out.
	for i in 5:
		var color = colors[i]
		if lit >= 0 and i != lit:
			color = color.darkened(0.55 * qte_glow)
		qte_meter.draw_rect(Rect2(edges[i], 0, edges[i + 1] - edges[i], h), color)

	# The lit slot: a tight halo just past its edges, then the slot at full brightness.
	if lit >= 0:
		var rect = Rect2(edges[lit], 0, edges[lit + 1] - edges[lit], h)
		var bright = brighten(colors[lit])
		for ring in range(3, 0, -1):
			qte_meter.draw_rect(rect.grow(ring * 1.5), Color(bright, 0.2 * qte_glow))
		qte_meter.draw_rect(rect, colors[lit].lerp(bright, qte_glow))

	if qte_urgent():
		qte_meter.draw_rect(Rect2(0, 0, w, h), GOLD.lerp(MISS_RED, urgency_pulse()), false, 3.0)
	else:
		qte_meter.draw_rect(Rect2(0, 0, w, h), GOLD, false, 2.0)

	var at = qte_frozen_at if qte_frozen_at >= 0.0 else StoryManager.qte_marker()
	var x = at * w
	qte_meter.draw_rect(Rect2(x - 5, -6, 10, h + 12), Color(0.02, 0.05, 0.1))
	qte_meter.draw_rect(Rect2(x - 3, -4, 6, h + 8), CREAM)

# The same hue at full brightness and a little richer, not washed out toward white.
func brighten(color):
	return Color.from_hsv(color.h, min(color.s * 1.1, 1.0), 1.0)

func update_dialogue(speaker, text):
	$Panel.show()
	text_box.show()
	name_plate.show()
	choice_buttons.hide()
	qte_box.hide()
	if speaker != "":
		name_plate.show()
		name_label.text = speaker
		name_plate.reset_size()
	else:
		name_plate.hide()
	text_box.text = text

func update_choice(choices):
	$Panel.show()
	text_box.hide()
	name_plate.hide()
	qte_box.hide()
	choice_buttons.show()

	for child in choice_buttons.get_children():
		child.queue_free()

	for i in choices.size():
		var choice = choices[i]

		if i > 0:
			var divider = VSeparator.new()
			choice_buttons.add_child(divider)

		var button = Button.new()
		button.text = choice["text"]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice_buttons.add_child(button)
		button.pressed.connect(StoryManager.choice_selected.bind(choice["next"]))

func show_qte(prompt, _seconds):
	$Panel.show()
	text_box.hide()
	name_plate.hide()
	choice_buttons.hide()
	qte_button.text = prompt + "!"
	qte_frozen_at = -1.0
	qte_lit_zone = ""
	qte_glow = 0.0
	qte_hint.modulate.a = 0.65
	qte_box.show()
	# Focused, so Space or Enter works as well as a click.
	qte_button.grab_focus()

# Freezes the marker where it landed, lights up that zone, and shows the result until the
# story moves on. Running out of time lights nothing, since the marker wasn't stopped anywhere.
func finish_qte(result):
	var timed_out = StoryManager.qte_elapsed >= StoryManager.qte_total_time
	qte_frozen_at = StoryManager.qte_marker()
	qte_lit_zone = "" if timed_out else result
	qte_hint.modulate.a = 0.0  # fade it, not hide, so the bar doesn't jump
	if glow_tween:
		glow_tween.kill()
	qte_glow = 1.0
	glow_tween = create_tween()
	glow_tween.tween_property(self, "qte_glow", 0.7, max(StoryManager.qte_result_delay, 0.5))
	qte_meter.queue_redraw()
	qte_pips.queue_redraw()
	var look = RESULTS[result]
	var hold = max(StoryManager.qte_result_delay, 0.5)

	pop_label.text = look.text
	pop_label.add_theme_color_override("font_color", look.color)
	pop_label.pivot_offset = pop_label.size / 2
	pop_label.scale = Vector2(0.5, 0.5)
	pop_label.modulate.a = 1.0
	pop_label.show()
	if pop_tween:
		pop_tween.kill()
	pop_tween = create_tween()
	pop_tween.tween_property(pop_label, "scale", Vector2(1.15, 1.15), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_tween.tween_property(pop_label, "scale", Vector2.ONE, 0.1)
	pop_tween.tween_interval(hold * 0.45)
	pop_tween.tween_property(pop_label, "modulate:a", 0.0, hold * 0.3)
	pop_tween.tween_callback(pop_label.hide)

	flash.color = look.flash
	create_tween().tween_property(flash, "color:a", 0.0, hold * 0.6)

	if result == "miss":
		shake()

# Shakes the scene art and the dialogue box for a moment, then puts them back.
func shake():
	var world = get_parent().get_node_or_null("World")
	var targets = [$Panel]
	if world:
		targets.append(world)
	if shake_tween:
		shake_tween.kill()
	shake_tween = create_tween()
	var homes = {}
	for node in targets:
		homes[node] = node.position
	# Each step moves every target together (the first starts the step, the rest join it).
	# The last step (strength 0) puts them back where they were.
	for i in 7:
		var strength = 10.0 * (1.0 - i / 6.0)
		var offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength
		for j in targets.size():
			var tween = shake_tween.parallel() if j > 0 else shake_tween
			tween.tween_property(targets[j], "position", homes[targets[j]] + offset, 0.04)

func pause():
	$Panel.hide()
