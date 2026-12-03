extends Node

signal dialogue_requested(speaker, text)
signal choices_requested(choices)
signal background_request(background_path)
signal character_request(character_paht, position)
signal pause_request
signal qte_requested(prompt, seconds)
# result is "perfect" (green), "hit" (orange) or "miss" (red, or never pressed).
signal qte_finished(result)

# QTEs are a timing bar: a marker sweeps back and forth over red, orange and green zones,
# and the player presses when it's in the middle. Green and orange both succeed ("next");
# red, or running out of sweeps, fails ("fail"). Tune every QTE with these numbers.
var qte_sweep_seconds = 1.3   # one pass of the marker across the bar
var qte_sweeps = 3            # passes before it counts as a miss (left, right, left)
var qte_green = 0.14          # width of the green zone, as a fraction of the bar
var qte_orange = 0.46         # width of orange + green together
# A QTE's "difficulty" field (0 = easiest) speeds the marker up and shrinks the zones by
# these factors per step, so a fight can get harder as it goes.
const QTE_SPEEDUP = 0.9
const QTE_GREEN_SHRINK = 0.85
const QTE_ORANGE_SHRINK = 0.95
# How long the result ("PERFECT!", "MISS") shows before the story moves on.
var qte_result_delay = 0.8

@onready var input_manager = $"../InputManager"

var current_node_id = ""
# The entry before the current one. When the story reaches end_game, this is the line that
# led there, which identifies the ending on the story map.
var previous_node_id = ""
var story_data = StoryData.story_data

# What's on screen right now, so a save can rebuild it.
var current_background = ""
var current_characters = []
# The music playing for the story (a file in Assets/Music), so a save can restart it.
var current_music = ""

# The most recent choice and the screen around it, for Game Over's "Retry Last Choice".
var last_choice = {}

# Node types where the story waits for the player. Background and character
# nodes move on immediately, so saving on them would be overwritten anyway.
const SAVE_TYPES = ["dialogue", "choice", "pause", "qte"]

# Node types the player decides at. They show on the Story Map, and "Retry Last Choice"
# goes back to the most recent one (so a missed QTE can be retried).
const DECISION_TYPES = ["choice", "qte"]

# The QTE on screen right now ({} when there isn't one), and its settings after difficulty.
var qte_node = {}
var qte_elapsed = 0.0
var qte_total_time = 0.0
var qte_pass_time = 0.0
var qte_green_now = 0.0
var qte_orange_now = 0.0
# Bumped by cancel_qte, so a result waiting to move the story on is dropped after Escape.
var qte_token = 0

func _ready():
	input_manager.left_click_sig.connect(play_next_node)

func _process(delta):
	tick_qte(delta)

func start_story(start_id):
	# StoryManager is an autoload, so it still holds the last playthrough's state.
	cancel_qte()
	current_background = ""
	current_characters = []
	current_music = ""
	last_choice = {}
	play_node(start_id)

func continue_story(save):
	cancel_qte()
	# A background that was renamed or removed since the save was made shows blank instead.
	current_background = save.background if ResourceLoader.exists(save.background) else ""
	current_characters = []
	# A save carries its last choice; a retried choice doesn't, and re-records itself below.
	last_choice = save.get("last_choice", {})
	background_request.emit(current_background)
	# Saves made before music was added have none; the menu music then keeps playing until
	# the story reaches its next track.
	current_music = save.get("music", "")
	if current_music != "":
		MusicManager.play(current_music)

	for character in save.characters:
		# Skip art that was renamed or removed since the save was made.
		if not ResourceLoader.exists(character.path):
			continue
		current_characters.append(character)
		character_request.emit(character.path, character.position)

	play_node(save.node_id)

func play_node(node_id):
	previous_node_id = current_node_id
	current_node_id = node_id

	if not story_data.has(node_id):
		push_error("Story node not found: " + node_id)
		return

	var node_data = story_data[node_id]

	# Any entry can change the music with "music": "File Name.mp3". It keeps playing
	# until another entry names a different track.
	if node_data.has("music"):
		current_music = node_data.music
		MusicManager.play(current_music)

	if node_data.type in SAVE_TYPES:
		if node_data.type in DECISION_TYPES:
			SaveManager.mark_group_seen(StoryMap.group_key(node_id, node_data))
			# Record the choice before saving, so the save includes it. duplicate(true)
			# copies the list, so characters added later don't change this snapshot.
			last_choice = {
				"node_id": node_id,
				"background": current_background,
				"characters": current_characters.duplicate(true),
				"music": current_music,
			}
		SaveManager.save_game(node_id, current_background, current_characters, last_choice, false, current_music)

	match node_data.type:
		"dialogue":
			play_dialogue(node_data)
		
		"choice":
			show_choices(node_data)
		
		"background":
			change_background(node_data)
		
		"character":
			insert_character(node_data)
		
		"pause":
			pause(node_data)
		
		"qte":
			start_qte(node_data)
		
		"end_game":
			end_game(node_data)

func play_next_node():
	# During a QTE, a click anywhere is the player's try at the timing bar.
	if is_qte_active():
		qte_hit()
		return
	if InputManager.input_blocked:
		return
	if not story_data.has(current_node_id):
		return
	
	var node_data = story_data[current_node_id]
	play_node(node_data.next)

func choice_selected(next_node_id):
	# current_node_id is still the choice here, since choices wait for the player.
	var choice = story_data.get(current_node_id, {})
	for option in choice.get("choices", []):
		if option.next == next_node_id:
			SaveManager.record_option(StoryMap.group_key(current_node_id, choice), option.text)
			break
	play_node(next_node_id)

func play_dialogue(node_data):
	InputManager.input_blocked = false
	dialogue_requested.emit(node_data.speaker, node_data.text)

func show_choices(node_data):
	InputManager.input_blocked = true
	choices_requested.emit(node_data.choices)

func change_background(node_data):
	current_background = node_data.background
	# world.gd removes all characters when the background changes, so match it.
	current_characters = []
	background_request.emit(node_data.background)
	play_node(node_data.next)

func insert_character(node_data):
	var character_position = Vector2(node_data.position.x, node_data.position.y)
	current_characters.append({"path": node_data.character, "position": character_position})
	character_request.emit(node_data.character, character_position)
	play_node(node_data.next)

# --- QTEs ---
# A QTE shows a prompt (SHOOT, BLOCK...) over a timing bar. Clicks on the story don't skip
# it: any click (or Space/Enter on the focused prompt) is the player's one try.

func start_qte(node_data):
	InputManager.input_blocked = true
	qte_token += 1
	qte_node = node_data
	var difficulty = int(node_data.get("difficulty", 0))
	qte_pass_time = qte_sweep_seconds * pow(QTE_SPEEDUP, difficulty)
	qte_green_now = qte_green * pow(QTE_GREEN_SHRINK, difficulty)
	qte_orange_now = qte_orange * pow(QTE_ORANGE_SHRINK, difficulty)
	qte_total_time = qte_pass_time * qte_sweeps
	qte_elapsed = 0.0
	qte_requested.emit(node_data.prompt, qte_total_time)

func is_qte_active():
	return not qte_node.is_empty()

# Where the marker is: 0 at the left end of the bar, 1 at the right, bouncing between them.
func qte_marker():
	if qte_pass_time <= 0.0:
		return 0.0
	var t = fmod(qte_elapsed / qte_pass_time, 2.0)
	return t if t <= 1.0 else 2.0 - t

# How many passes of the marker are left, counting the one it's on (3, 2, then 1 = last).
func qte_passes_left():
	if qte_pass_time <= 0.0:
		return 0
	return max(qte_sweeps - int(qte_elapsed / qte_pass_time), 0)

# Which zone a marker position is in: "perfect", "hit" or "miss".
func qte_zone(position):
	var from_middle = abs(position - 0.5)
	if from_middle <= qte_green_now / 2.0:
		return "perfect"
	if from_middle <= qte_orange_now / 2.0:
		return "hit"
	return "miss"

# Moves the marker along. Runs every frame from _process; tests call it directly.
func tick_qte(delta):
	if not is_qte_active():
		return
	qte_elapsed += delta
	if qte_elapsed >= qte_total_time:
		finish_qte("miss")

# The player's one try: judged by where the marker is right now.
func qte_hit():
	if not is_qte_active():
		return
	finish_qte(qte_zone(qte_marker()))

func qte_missed():
	if not is_qte_active():
		return
	finish_qte("miss")

func finish_qte(result):
	var node_data = qte_node
	var group = StoryMap.group_key(current_node_id, node_data)
	var hit = result != "miss"
	qte_node = {}
	SaveManager.record_option(group, node_data.prompt if hit else StoryMap.QTE_MISS)
	qte_finished.emit(result)
	# Leave the result on screen for a moment before the story moves on.
	var token = qte_token
	if qte_result_delay > 0.0:
		await get_tree().create_timer(qte_result_delay).timeout
		if token != qte_token:
			return
	play_node(node_data.next if hit else node_data.fail)

# Stops a QTE without hitting or missing it, e.g. when Escape leaves for the main menu.
# The save still points at the QTE, so Continue starts it again from the beginning.
func cancel_qte():
	qte_token += 1
	qte_node = {}
	qte_elapsed = 0.0

func pause(_node_data):
	InputManager.input_blocked = false
	pause_request.emit()

func end_game(_node_data):
	InputManager.input_blocked = true
	SaveManager.record_ending(previous_node_id)

	# Keep a checkpoint at the last choice so players can come back and try another
	# option, even after closing the game. With no choice made yet, there's nothing to keep.
	if last_choice.is_empty():
		SaveManager.delete_save()
	else:
		SaveManager.save_game(last_choice.node_id, last_choice.background, last_choice.characters, {}, true, last_choice.get("music", ""))
	get_tree().change_scene_to_file("res://Scenes/GameOver.tscn")
	
