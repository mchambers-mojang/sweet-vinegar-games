class_name ReplayUI
extends RefCounted

## Both screens describe a recording from its header, without loading a board.
const BOOKMARK := preload("res://assets/icons/replays/bookmark.svg")
const BOOKMARKED := preload("res://assets/icons/replays/bookmarked.svg")
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const DIFFICULTIES := ["Easy", "Medium", "Hard", "Expert", "Evil"]


static func game(replay: Dictionary) -> GameEntry:
	return GameRegistry.get_entry(str(replay.get("header", {}).get("game_mode", "")))


static func title(replay: Dictionary) -> String:
	var entry := game(replay)
	return entry.title if entry else str(replay.get("header", {}).get("game_mode", "Unknown")).capitalize()


static func details(replay: Dictionary) -> String:
	var header: Dictionary = replay.get("header", {})
	var state: Dictionary = header.get("initial_state", {})
	var final: Dictionary = replay.get("footer", {}).get("final_state", {})
	var width := int(state.get("size", state.get("width", final.get("size", final.get("width", 0)))))
	var height := int(state.get("height", final.get("height", width)))
	var parts := PackedStringArray()
	var tier := int(state.get("tier", state.get("difficulty", final.get("tier", final.get("difficulty", -1)))))
	if header.get("game_mode") in MenuConfig.TIER_ONLY_GAMES:
		var entry := game(replay)
		return entry.menu_config.tier_label(tier, int(state.get("rule_set", -1))) if entry and entry.menu_config else ""
	match header.get("game_mode"):
		"sudoku":
			var rules := int(state.get("rule_set", SudokuVariants.STANDARD))
			match rules:
				SudokuVariants.MINI: return "Mini"
				SudokuVariants.KILLER: parts.append("Killer")
				SudokuVariants.STANDARD: parts.append("Standard")
				_: parts.append(SudokuVariants.label(rules))
		"aquarium":
			if AquariumLogic.SIZE_NAMES.has(width):
				parts.append(AquariumLogic.SIZE_NAMES[width].get_slice(" ", 0))
		"crown_grid":
			if int(state.get("rule_set", final.get("rule_set", 0))) == CrownGridLogic.RULE_DOUBLE:
				parts.append("Double Crown")
			var label := DeductionPuzzle.mode_name(game(replay).menu_config.leaderboard_modes, tier)
			if not label.is_empty():
				parts.append(label)
			tier = -1
		"domino_weave":
			if DominoWeaveLogic.in_range(width, DominoWeaveLogic.MIN_SAVED_TILES, DominoWeaveLogic.MAX_TILES):
				return "%d tiles" % width
			return ""
		"akari":
			var labels := {5: "Quick", 7: "Classic", 9: "Hard", 11: "Expert", 13: "Master"}
			if labels.has(width):
				parts.append(labels[width])
		"minesweeper":
			if MinesweeperPuzzle.SIZE_LABELS.has(width):
				parts.append(MinesweeperPuzzle.SIZE_LABELS[width])
		"harbor":
			if HarborPuzzle.SIZE_LABELS.has(width):
				parts.append(HarborPuzzle.SIZE_LABELS[width])
		"pipes":
			var rules := int(state.get("rule_set", final.get("rule_set", 0)))
			if rules in PipesPuzzle.RULES and rules != PipesPuzzle.RULE_CLASSIC:
				parts.append(PipesPuzzle.MODE_NAMES[rules])
			if PipesPuzzle.SIZE_LABELS.has(width):
				parts.append(PipesPuzzle.SIZE_LABELS[width])
		"islands", "tents":
			var labels := {5: "Quick", 7: "Classic", 9: "Challenge"}
			if labels.has(width):
				parts.append(labels[width])
		"calcudoku":
			var labels := {4: "Starter", 5: "Classic", 6: "Challenge", 7: "Expert"}
			if labels.has(width):
				parts.append(labels[width])
		"eclipse_grid":
			tier = [4, 6, 8, 10].find(width)
		"shikaku":
			var mode := int(state.get("mode", final.get("mode", ShikakuLogic.RULE_SET_STANDARD)))
			parts.append(ShikakuLogic.MODE_NAMES.get(mode, "Standard"))
		"blockudoku":
			parts.append("Standard")
	if tier >= 0 and tier < DIFFICULTIES.size():
		parts.append(DIFFICULTIES[tier])
	if width > 0 and height > 0:
		parts.append("%d×%d" % [width, height])
	return " · ".join(parts)


static func date(timestamp: int) -> String:
	if timestamp <= 0:
		return "Unknown"
	var local := timestamp + int(Time.get_time_zone_from_system().bias) * 60
	var day := Time.get_date_dict_from_unix_time(local)
	var now := Time.get_date_dict_from_system()
	var today := Time.get_unix_time_from_datetime_dict(now)
	if local >= today and local < today + 86400:
		return "Today"
	if local >= today - 86400 and local < today:
		return "Yesterday"
	var label := "%s %d" % [MONTHS[day.month - 1], day.day]
	return label if day.year == now.year else "%s, %d" % [label, day.year]


static func summary(replay: Dictionary) -> String:
	var footer: Dictionary = replay.get("footer", {})
	var result := str(footer.get("outcome", "")).capitalize()
	if result == "Win":
		result = "Solved"
	elif replay.get("header", {}).get("game_mode") == "blockudoku":
		var score := str(int(footer.get("final_score", 0)))
		for i in range(score.length() - 3, 0, -3):
			score = score.insert(i, ",")
		result = score + " pts"
	var parts := [date(int(replay.get("header", {}).get("timestamp", 0)))]
	if not result.is_empty():
		parts.append(result)
	parts.append(TimeFormat.format_time(footer.get("duration", 0.0)))
	return " · ".join(parts)


static func share(screen: Control, code: String) -> void:
	if code.is_empty():
		toast(screen, "Replay code could not be created")
		return
	DisplayServer.clipboard_set(code)
	toast(screen, "Replay code copied!")


static func toggle_bookmark(screen: Control, metadata: Dictionary, on_changed: Callable) -> void:
	var id := str(metadata.id)
	var save := not bool(metadata.get("bookmarked", false))
	var removed := not save and ReplaySystem.unbookmark_would_delete(id)
	var change := func() -> void:
		if not ReplaySystem.bookmark_replay(id, save):
			toast(screen, "Replay no longer available")
			return
		if not removed:
			toast(screen, "Replay bookmarked" if save else "Bookmark removed")
		on_changed.call(removed)
	if removed:
		confirm_delete(screen, "Only the latest %d replays are kept.\nRemoving this bookmark will\ndelete the recording." % ReplaySystem.MAX_AUTO_REPLAYS, change)
	else:
		change.call()


static func confirm_delete(screen: Control, message: String, confirmed: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Delete replay?"
	dialog.dialog_text = message
	dialog.ok_button_text = "Delete replay"
	MenuStyle.destructive_confirmation(screen, dialog, confirmed)


static func toast(screen: Control, message: String) -> void:
	var previous := screen.get_node_or_null("ReplayToast")
	if previous:
		screen.remove_child(previous)
		previous.queue_free()
	var margin := MarginContainer.new()
	margin.name = "ReplayToast"
	margin.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	margin.size_flags_vertical = Control.SIZE_SHRINK_END
	var bottom := 92 if screen is CollectionPage else 16
	margin.add_theme_constant_override("margin_bottom", bottom + int(SafeAreaManager.get_insets().bottom))
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = minf(320, screen.size.x - 40)
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var box := MenuStyle.panel(MenuStyle.background().lerp(MenuStyle.ink(), 0.12), 14, Color(MenuStyle.ink(), 0.2))
	box.set_content_margin_all(12)
	label.add_theme_stylebox_override("normal", box)
	label.add_theme_color_override("font_color", MenuStyle.ink())
	margin.add_child(label)
	screen.add_child(margin)
	var tween := margin.create_tween()
	tween.tween_interval(2.0)
	tween.tween_property(margin, "modulate:a", 0.0, 0.3)
	tween.tween_callback(margin.queue_free)
