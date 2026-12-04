# Story data validation (Test Plan 4.1). Run before every merge that touches
# Scripts/scene*.gd. These checks read the story dictionaries directly; they
# don't run the game.
extends GutTest

const H = preload("res://test/story_helpers.gd")

# How many endings the script has (an ending = a line that leads into end_game).
# From Max's first draft: Normal Ending, FUN Ending, and two game overs (failed to slay
# The Dragon, failed to escape). Update this if the script adds or removes one.
const EXPECTED_ENDING_COUNT := 4

var nodes: Dictionary


func before_each():
	nodes = H.all_nodes()


func test_story_has_nodes():
	assert_gt(nodes.size(), 0, "No story nodes were loaded")


func test_start_node_exists():
	assert_true(nodes.has(H.START_ID), "Start node '%s' (used in main.gd) is missing" % H.START_ID)


func test_node_ids_are_unique_across_scene_files():
	# StoryData uses Dictionary.merge(), which silently drops a node whose ID
	# already exists in an earlier scene file.
	var first_seen := {}
	var problems := []
	var sources := H.scene_sources()
	for file in sources:
		for id in sources[file]:
			if first_seen.has(id):
				problems.append("'%s' is in both %s and %s" % [id, first_seen[id], file])
			else:
				first_seen[id] = file
	assert_true(problems.is_empty(), H.report(problems))


func test_story_data_autoload_has_every_node():
	# Guards against a scene file being left out of Scripts/storyData.gd.
	var expected := 0
	for file_nodes in H.scene_sources().values():
		expected += file_nodes.size()
	assert_eq(StoryData.story_data.size(), expected,
		"StoryData has a different node count than the scene files combined")


func test_every_node_has_a_known_type():
	var problems := []
	for id in nodes:
		var type = nodes[id].get("type")
		if not H.REQUIRED_FIELDS.has(type):
			problems.append("%s: unknown type '%s'" % [id, type])
	assert_true(problems.is_empty(), H.report(problems))


func test_every_node_has_the_fields_its_type_needs():
	var problems := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		var fields: Dictionary = H.REQUIRED_FIELDS.get(node.get("type"), {})
		for field in fields:
			if not node.has(field):
				problems.append("%s: missing '%s'" % [id, field])
			elif typeof(node[field]) != fields[field]:
				problems.append("%s: '%s' has the wrong type" % [id, field])
		if node.get("type") == "character" and node.get("position") is Dictionary:
			var pos: Dictionary = node["position"]
			if not (pos.has("x") and pos.has("y")):
				problems.append("%s: position needs both x and y" % id)
		if node.get("type") == "choice" and node.get("choices") is Array:
			for i in node["choices"].size():
				var option = node["choices"][i]
				if not (option is Dictionary and option.get("text") is String and option.get("next") is String):
					problems.append("%s: option %d needs 'text' and 'next'" % [id, i + 1])
				elif option["text"].strip_edges() == "":
					problems.append("%s: option %d has no button text" % [id, i + 1])
	assert_true(problems.is_empty(), H.report(problems))


func test_dialogue_text_is_not_empty():
	var problems := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") == "dialogue" and str(node.get("text", "")).strip_edges() == "":
			problems.append("%s: empty dialogue text" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_every_next_points_to_an_existing_node():
	var problems := []
	for id in nodes:
		for n in H.next_ids(nodes[id]):
			if not nodes.has(n):
				problems.append("%s -> '%s' (no such node)" % [id, n])
	assert_true(problems.is_empty(), H.report(problems))


# Single-button prompts ("Go through the portal", "Fight the Dragon"...) are allowed for now,
# since the script uses them on purpose. To require real choices again, set this to 2.
const MIN_CHOICE_OPTIONS := 1


func test_every_choice_has_enough_options():
	var problems := []
	var single := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") != "choice":
			continue
		var count: int = node.get("choices", []).size()
		if count < MIN_CHOICE_OPTIONS:
			problems.append("%s: only %d option(s)" % [id, count])
		if count == 1:
			single.append(id)
	if not single.is_empty():
		gut.p("Single-button prompts (allowed for now): %d" % single.size())
	assert_true(problems.is_empty(), H.report(problems))


func test_no_choice_is_empty():
	# A choice with no buttons would leave the player stuck, whatever the rule above says.
	var problems := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") == "choice" and node.get("choices", []).is_empty():
			problems.append("%s has no options" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_choice_options_lead_to_different_nodes():
	var problems := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") != "choice":
			continue
		var targets := H.next_ids(node)
		var unique := {}
		for t in targets:
			unique[t] = true
		if unique.size() != targets.size():
			problems.append("%s: two options go to the same node" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_every_node_is_reachable_from_start():
	var reachable := H.reachable_from(H.START_ID, nodes)
	var problems := []
	for id in nodes:
		if not reachable.has(id):
			problems.append("%s can never be reached" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_every_node_can_reach_an_ending():
	# Catches dead ends and loops with no way out. Loops that DO have an exit
	# (like a question hub) are fine.
	var good := H.can_reach_ending(nodes)
	var problems := []
	for id in nodes:
		if not good.has(id):
			problems.append("%s has no path to an ending (dead end or endless loop)" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_story_has_at_least_one_ending():
	var endings := nodes.keys().filter(func(id): return H.is_ending(nodes[id]))
	assert_gt(endings.size(), 0, "No ending nodes found")


func test_ending_count_matches_storyboard():
	var endings := H.ending_lines(nodes)
	gut.p("Endings found in the story data: %s" % ", ".join(endings))
	if EXPECTED_ENDING_COUNT < 0:
		pending("Found %d endings. Set EXPECTED_ENDING_COUNT to the storyboard's number to check it" % endings.size())
		return
	assert_eq(endings.size(), EXPECTED_ENDING_COUNT, "Ending count does not match the storyboard")


func test_every_qte_has_a_prompt_and_a_sensible_time():
	var problems := []
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") != "qte":
			continue
		if str(node.get("prompt", "")).strip_edges() == "":
			problems.append("%s: QTE has no prompt" % id)
		if node.get("next") == node.get("fail"):
			problems.append("%s: hitting and missing the QTE go to the same place" % id)
		if node.has("time") and not (typeof(node["time"]) in [TYPE_INT, TYPE_FLOAT] and node["time"] > 0):
			problems.append("%s: \"time\" must be a number of seconds above 0" % id)
	assert_true(problems.is_empty(), H.report(problems))


# --- Rules for writers (docs/save-system-decisions.md) ---------------------

func test_every_ending_has_a_title_for_the_story_map():
	# Rule 5: the last line before end_game needs "ending": "Title".
	var problems := []
	for id in H.ending_lines(nodes):
		if str(nodes[id].get("ending", "")).strip_edges() == "":
			problems.append("%s leads to end_game but has no \"ending\" title" % id)
	assert_true(problems.is_empty(), H.report(problems))


func test_choice_copies_with_the_same_map_name_match():
	# Rule 4: copies of a choice share a "map" name and must offer the same button text,
	# or the Story Map counts them as different options.
	var by_name := {}
	for id in nodes:
		var node: Dictionary = nodes[id]
		if node.get("type") == "choice" and node.has("map"):
			if not by_name.has(node["map"]):
				by_name[node["map"]] = []
			by_name[node["map"]].append(id)
	var problems := []
	for map_name in by_name:
		var ids: Array = by_name[map_name]
		var first: Array = nodes[ids[0]]["choices"].map(func(o): return o.get("text", ""))
		first.sort()
		for other_id in ids.slice(1):
			var texts: Array = nodes[other_id]["choices"].map(func(o): return o.get("text", ""))
			texts.sort()
			if texts != first:
				problems.append("\"%s\": %s and %s have different options" % [map_name, ids[0], other_id])
	assert_true(problems.is_empty(), H.report(problems))


func test_lists_scene_files_with_no_story_yet():
	# Not a failure; just a reminder of what's still unwritten.
	var empty := []
	var sources := H.scene_sources()
	for file in sources:
		if sources[file].is_empty():
			empty.append(file)
	if not empty.is_empty():
		gut.p("Scene files with no story yet: %s" % ", ".join(empty))
	assert_gt(sources.size(), 0, "No scene files found")
