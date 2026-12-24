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
		"akari":
			var labels := {5: "Quick", 7: "Classic", 9: "Hard"}
			if labels.has(width):
				parts.append(labels[width])
		"eclipse_grid":
			tier = [4, 6, 8, 10].find(width)
		"shikaku":
			parts.append("Shapes" if state.get("mode") == ShikakuLogic.RULE_SET_SHAPES else "Standard")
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


static func primary(button: Button, fill: Color, radius := 14) -> void:
	var ink := Color("051d32") if fill.srgb_to_linear().get_luminance() > 0.2 else Color.WHITE
	MenuStyle.button(button, ink, fill, Color.TRANSPARENT, radius)
	button.self_modulate = Color(0.85, 0.85, 0.85) if AppTheme.is_neon else Color.WHITE
	button.add_theme_font_override("font", MenuStyle.bold())


static func pad_button(button: Button, horizontal: int, vertical := 0) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var box := button.get_theme_stylebox(state) as StyleBoxFlat
		box.content_margin_left = horizontal
		box.content_margin_right = horizontal
		box.content_margin_top = vertical
		box.content_margin_bottom = vertical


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
	dialog.borderless = true
	dialog.dialog_text = message
	dialog.ok_button_text = "Delete replay"
	dialog.min_size = Vector2i(320, 0)
	var panel := MenuStyle.panel(MenuStyle.background().lerp(MenuStyle.ink(), 0.06), 0, Color(MenuStyle.ink(), 0.2))
	panel.set_content_margin_all(18)
	dialog.add_theme_stylebox_override("panel", panel)
	dialog.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.get_label().add_theme_color_override("font_color", MenuStyle.ink())
	dialog.get_label().add_theme_font_size_override("font_size", 15)
	dialog.get_ok_button().custom_minimum_size = Vector2(140, 46)
	dialog.get_cancel_button().custom_minimum_size = Vector2(110, 46)
	MenuStyle.button(dialog.get_ok_button(), Color("ff848d") if MenuStyle.neon() else AppTheme.get_color("text_error"))
	MenuStyle.button(dialog.get_cancel_button(), MenuStyle.ink(), Color(MenuStyle.ink(), 0.1))
	pad_button(dialog.get_ok_button(), 12, 10)
	pad_button(dialog.get_cancel_button(), 18, 10)
	screen.add_child(dialog)
	dialog.confirmed.connect(confirmed)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()
	dialog.get_cancel_button().grab_focus()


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
