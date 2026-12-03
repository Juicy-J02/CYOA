# Art checks for the story (R4). A bad image path crashes world.gd mid-scene,
# so every path in the story data must load.
extends GutTest

const H = preload("res://test/story_helpers.gd")

# Background nodes that are allowed to have no image on purpose. Add a node ID here
# only if it's intentional, e.g. a full-screen scene image covers it, or the script
# asks for a fade to black.
const ALLOWED_EMPTY_BACKGROUNDS := [
	# A full-screen scene image (out_window, out_door, wig_browsing) covers these.
	"window_background",
	"back_door_background",
	"wig_background",
	# "(BACKGROUND: fade to black)" in the elevator.
	"act2_scene3_ueo_elevator",
	"act2_scene3_heo_elevator",
	"act2_scene3_ufo_elevator",
	"act2_scene3_hfo_elevator",
]

var nodes: Dictionary


func before_each():
	nodes = H.all_nodes()


func _nodes_of_type(type: String) -> Array:
	return nodes.keys().filter(func(id): return nodes[id].get("type") == type)


func test_every_background_image_is_set_and_exists():
	var problems := []
	for id in _nodes_of_type("background"):
		var path: String = nodes[id].get("background", "")
		if path == "":
			if not id in ALLOWED_EMPTY_BACKGROUNDS:
				problems.append("%s: no background image (shows a black screen)" % id)
		elif not ResourceLoader.exists(path):
			problems.append("%s: file not found '%s'" % [id, path])
		elif not load(path) is Texture2D:
			problems.append("%s: '%s' is not an image" % [id, path])
	assert_true(problems.is_empty(), H.report(problems))


func test_every_character_image_exists():
	var problems := []
	for id in _nodes_of_type("character"):
		var path: String = nodes[id].get("character", "")
		if path == "" or not ResourceLoader.exists(path):
			problems.append("%s: file not found '%s'" % [id, path])
		elif not load(path) is Texture2D:
			problems.append("%s: '%s' is not an image" % [id, path])
	assert_true(problems.is_empty(), H.report(problems))


func test_every_character_image_has_visible_pixels():
	# world.gd silently skips a fully transparent image, so it would never show.
	var problems := []
	for id in _nodes_of_type("character"):
		var path: String = nodes[id].get("character", "")
		if not ResourceLoader.exists(path):
			continue  # reported by the test above
		var image := (load(path) as Texture2D).get_image()
		if image == null or image.get_used_rect().size == Vector2i.ZERO:
			problems.append("%s: '%s' is fully transparent" % [id, path])
	assert_true(problems.is_empty(), H.report(problems))


func test_character_positions_are_on_screen():
	var width: int = ProjectSettings.get_setting("display/window/size/viewport_width")
	var height: int = ProjectSettings.get_setting("display/window/size/viewport_height")
	var problems := []
	for id in _nodes_of_type("character"):
		var pos = nodes[id].get("position", {})
		if not pos is Dictionary:
			continue  # reported by test_story_data
		var x = pos.get("x", -1)
		var y = pos.get("y", -1)
		if x < 0 or x > width or y < 0 or y > height:
			problems.append("%s: position (%s, %s) is off a %dx%d screen" % [id, x, y, width, height])
	assert_true(problems.is_empty(), H.report(problems))


func test_every_music_cue_has_a_file():
	# "music" can sit on any entry; each one must name a file in Assets/Music.
	var problems := []
	for id in nodes:
		if not nodes[id].has("music") or nodes[id]["music"] == "":
			continue  # "" means silence
		var path: String = MusicManager.MUSIC_DIR + str(nodes[id]["music"])
		if not ResourceLoader.exists(path):
			problems.append("%s: no music file '%s'" % [id, path])
		elif not load(path) is AudioStream:
			problems.append("%s: '%s' is not audio" % [id, path])
	assert_true(problems.is_empty(), H.report(problems))


func test_menu_music_exists():
	assert_true(ResourceLoader.exists(MusicManager.MUSIC_DIR + MusicManager.menu_track))


func test_the_story_says_what_plays_at_the_start():
	# The script's intro is "(MUSIC: none)", so the first entry has "music": "" to fade out
	# the menu music. Without a "music" field the menu track would keep playing.
	assert_true(nodes[H.START_ID].has("music"), "The first entry should set the music (\"\" for silence)")
	assert_eq(nodes[H.START_ID].get("music"), "", "The script says no music in the intro")


func test_lists_music_files_nothing_uses():
	# Not a failure; a reminder in case a track was forgotten.
	var used := {MusicManager.menu_track: true}
	for id in nodes:
		if nodes[id].has("music"):
			used[nodes[id]["music"]] = true
	var unused := []
	for file in DirAccess.get_files_at(MusicManager.MUSIC_DIR):
		if file.ends_with(".mp3") and not used.has(file):
			unused.append(file)
	if not unused.is_empty():
		gut.p("Music files nothing plays: %s" % ", ".join(unused))
	assert_true(true)
