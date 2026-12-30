extends CollectionPage

const MORE := preload("res://assets/icons/replays/more.svg")
const PLAY := preload("res://assets/icons/play.svg")
const SHARE := preload("res://assets/icons/replays/share.svg")
const HISTORY := preload("res://assets/icons/replay_history.svg")

@onready var _feature: TextureRect = %Feature
var _featured: Dictionary
var _recent: VBoxContainer


func _ready() -> void:
	setup_page("Replays", Scenes.REPLAYS)
	back_button.pressed.connect(_go_home)
	%ChooseButton.pressed.connect(_go_home)
	%ImportButton.pressed.connect(_import_from_clipboard)
	%WatchButton.pressed.connect(func() -> void: _play_replay(_featured))
	%FeatureMore.pressed.connect(func() -> void: _show_options(_featured))
	_feature.resized.connect(_size_feature)
	_feature.draw.connect(_draw_film_strip)
	AppTheme.bind_theme_changed(self, _apply_theme)


func _go_home() -> void:
	SceneTransition.navigate(Scenes.GAME_PICKER)


func _apply_theme() -> void:
	MenuStyle.button(%ImportButton, MenuStyle.accent(), Color(MenuStyle.ink(), 0.05), Color(MenuStyle.ink(), 0.15))
	MenuStyle.circle(%FeatureMore, true)
	MenuStyle.pad_button(%ImportButton, 12)
	%Empty/Title.add_theme_color_override("font_color", MenuStyle.ink())
	%Empty/Message.add_theme_color_override("font_color", MenuStyle.muted())
	MenuStyle.primary(%ChooseButton, MenuStyle.accent())
	_build_ui()


func _build_ui(replays := ReplaySystem.get_recent_replays(50)) -> void:
	for child in %Bookmarks.get_children():
		%Bookmarks.remove_child(child)
		child.queue_free()
	if _recent:
		columns.remove_child(_recent)
		_recent.queue_free()
		_recent = null
	var bookmarked: Array[Dictionary] = []
	var recent: Array[Dictionary] = []
	for i in range(replays.size() - 1, -1, -1):
		var replay: Dictionary = replays[i]
		if replay.get("bookmarked", false):
			bookmarked.append(replay)
		else:
			recent.append(replay)

	%Empty.visible = replays.is_empty()
	_feature.visible = not replays.is_empty()
	%Bookmarks.visible = bookmarked.size() > 1
	if replays.is_empty():
		_featured = {}
		return

	_featured = recent.pop_front() if bookmarked.is_empty() else bookmarked.pop_front()
	_show_feature()
	if not bookmarked.is_empty():
		_fill_section(%Bookmarks, "Also bookmarked", bookmarked)
	_recent = VBoxContainer.new()
	_recent.name = "Recent"
	_recent.size_flags_horizontal = SIZE_EXPAND_FILL
	_recent.size_flags_vertical = SIZE_SHRINK_BEGIN
	_recent.add_theme_constant_override("separation", 0)
	columns.add_child(_recent)
	_fill_section(_recent, "Recent", recent)


func _show_feature() -> void:
	var entry := ReplayUI.game(_featured)
	var bookmarked := bool(_featured.get("bookmarked", false))
	var accent := entry.accent if entry else Color("8dfff7")
	_feature.texture = (entry.banner if entry.banner else entry.cover) if entry else null
	%Artwork.texture = entry.cover if entry and entry.banner else null
	%Tag/Icon.texture = ReplayUI.BOOKMARKED if bookmarked else HISTORY
	%Tag/Text.text = "BOOKMARKED" if bookmarked else "MOST RECENT"
	%Tag.modulate = accent
	%FeatureTitle.text = ReplayUI.title(_featured)
	%FeatureDetails.text = ReplayUI.details(_featured)
	var duration := float(_featured.get("footer", {}).get("duration", 0.0))
	_configure_play(%WatchButton, _featured)
	%WatchButton.text = "Unavailable" if %WatchButton.disabled else "Watch · " + TimeFormat.format_time(duration)
	MenuStyle.primary(%WatchButton, accent)
	MenuStyle.pad_button(%WatchButton, 12)
	_size_feature()
	_feature.queue_redraw()


func _size_feature() -> void:
	var wide := _feature.size.x >= 440
	_feature.custom_minimum_size.y = 208 if wide else 220
	var title: Label = %FeatureTitle
	var font := title.get_theme_font("font")
	var font_size := 32 if wide else 26
	var width: float = _feature.size.x * (%Copy.anchor_right - %Copy.anchor_left)
	while font_size > 18 and font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	title.add_theme_font_size_override("font_size", font_size)


func _draw_film_strip() -> void:
	if not _feature.texture:
		_feature.draw_style_box(MenuStyle.panel(Color("112542"), 20), Rect2(Vector2.ZERO, _feature.size))
	for x in range(16, int(_feature.size.x) - 20, 16):
		_feature.draw_rect(Rect2(x, 7, 8, 5), Color(0.79, 0.91, 1, 0.27))


func _fill_section(stack: VBoxContainer, title: String, items: Array[Dictionary]) -> void:
	var heading := HBoxContainer.new()
	heading.custom_minimum_size.y = 31
	var label := MenuStyle.section(title)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(label)
	heading.add_child(MenuStyle.section(str(items.size())))
	stack.add_child(heading)
	if items.is_empty():
		stack.add_child(_row_label("No other replays.", 14, MenuStyle.muted()))
	for i in items.size():
		if i > 0:
			var line := ColorRect.new()
			line.custom_minimum_size.y = 1
			line.color = Color(MenuStyle.ink(), 0.14)
			line.mouse_filter = MOUSE_FILTER_IGNORE
			stack.add_child(line)
		stack.add_child(_replay_row(items[i]))


func _row_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _replay_row(replay: Dictionary) -> Control:
	var entry := ReplayUI.game(replay)
	var title := ReplayUI.title(replay)
	var details := ReplayUI.details(replay)
	var summary := ReplayUI.summary(replay)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var open := Button.new()
	open.custom_minimum_size.y = 82
	open.size_flags_horizontal = SIZE_EXPAND_FILL
	open.accessibility_name = "Play %s, %s, %s" % [title, details, summary]
	_configure_play(open, replay)
	open.pressed.connect(_play_replay.bind(replay))
	MenuStyle.button(open, MenuStyle.accent())
	row.add_child(open)

	# The thumbnail, copy and play affordance form a single tap/focus target.
	var content := HBoxContainer.new()
	content.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	content.add_theme_constant_override("separation", 12)
	open.add_child(content)
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var cover := TextureRect.new()
	cover.custom_minimum_size = Vector2(58, 58)
	cover.size_flags_vertical = SIZE_SHRINK_CENTER
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover.texture = entry.cover if entry and entry.cover else HISTORY
	content.add_child(cover)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 1)
	copy.size_flags_vertical = SIZE_SHRINK_CENTER
	copy.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_child(copy)
	var name_label := _row_label(title, 17, MenuStyle.ink())
	name_label.add_theme_font_override("font", MenuStyle.bold())
	copy.add_child(name_label)
	if not details.is_empty():
		copy.add_child(_row_label(details, 12, MenuStyle.muted()))
	copy.add_child(_row_label(summary, 12, MenuStyle.muted()))
	var play := PanelContainer.new()
	play.custom_minimum_size = Vector2(40, 40)
	play.size_flags_vertical = SIZE_SHRINK_CENTER
	play.add_theme_stylebox_override("panel", MenuStyle.panel(Color(MenuStyle.ink(), 0.05), 19, Color(MenuStyle.ink(), 0.16)))
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(21, 21)
	icon.size_flags_horizontal = SIZE_SHRINK_CENTER
	icon.size_flags_vertical = SIZE_SHRINK_CENTER
	icon.texture = PLAY
	icon.modulate = MenuStyle.accent()
	play.add_child(icon)
	play.modulate.a = 0.38 if open.disabled else 1.0
	content.add_child(play)

	var more := Button.new()
	more.icon = MORE
	more.accessibility_name = "%s replay options" % title
	more.pressed.connect(_show_options.bind(replay))
	MenuStyle.circle(more)
	MenuStyle.button(more, MenuStyle.muted(), Color.TRANSPARENT, Color.TRANSPARENT, 22)
	row.add_child(more)
	return row


func _configure_play(button: Button, replay: Dictionary) -> void:
	var supported := GameRegistry.supports_replay(str(replay.get("header", {}).get("game_mode", "")))
	button.disabled = not supported or int(replay.get("frame_count", -1)) == 0
	button.tooltip_text = ""
	if button.disabled:
		button.tooltip_text = "This replay has no recorded moves" if supported else "Playback not supported"


func _show_options(replay: Dictionary) -> void:
	var dialog := GameDialog.new()
	dialog.popup_window = true
	dialog.exclusive = false
	var game_id := str(replay.get("header", {}).get("game_mode", ""))
	dialog.setup(self, game_id, ReplayUI.title(replay), "Watch replay", "Replay options")
	dialog.set_result("\n".join([ReplayUI.details(replay), ReplayUI.summary(replay)]).strip_edges())
	var watch := dialog.get_ok_button()
	_configure_play(watch, replay)
	if watch.disabled:
		dialog.ok_button_text = "Unavailable"
		dialog.add_section("", watch.tooltip_text)
	else:
		watch.icon = PLAY
		watch.expand_icon = true
		watch.add_theme_constant_override("icon_max_width", 21)
		MenuStyle.pad_button(watch, 16)
	var saved := bool(replay.get("bookmarked", false))
	_add_option(dialog, "Remove bookmark" if saved else "Bookmark", &"bookmark",
			ReplayUI.BOOKMARKED if saved else ReplayUI.BOOKMARK)
	_add_option(dialog, "Share replay code", &"share", SHARE)
	PuzzleCodeDialog.add_copy_action(dialog, PuzzleCode.from_replay(replay))
	if PlayerIdentity.can_submit_scores() and not LeaderboardManager.History.from_replay(replay).is_empty():
		_add_option(dialog, "Resubmit score", &"resubmit", null)
	_add_option(dialog, "Delete replay", &"delete", null)
	dialog.add_action("Cancel", &"cancel")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		if not watch.disabled:
			_play_replay(replay)
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		dialog.hide()
		dialog.queue_free()
		match action:
			&"bookmark":
				ReplayUI.toggle_bookmark(self, replay, func(_deleted: bool) -> void: _build_ui())
			&"share":
				ReplayUI.share(self, ReplaySystem.export_replay_code(replay.id))
			&"resubmit":
				ReplayUI.toast(self, LeaderboardManager.resubmit_replay(replay.id))
			&"delete":
				_confirm_delete(replay)
	)
	dialog.present()


func _add_option(dialog: GameDialog, caption: String, action: StringName, icon: Texture2D) -> void:
	var button := Button.new()
	button.text = caption
	button.icon = icon
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 21)
	button.add_theme_constant_override("h_separation", 9)
	button.custom_minimum_size.y = 46
	var ink := MenuStyle.warning() if action == &"delete" else MenuStyle.ink()
	MenuStyle.button(button, ink, Color(ink, 0.06), Color(ink, 0.21))
	MenuStyle.pad_button(button, 14)
	button.pressed.connect(func() -> void: dialog.custom_action.emit(action))
	dialog.add_custom_content(button)


func _confirm_delete(replay: Dictionary) -> void:
	var id := str(replay.id)
	ReplayUI.confirm_delete(self, "Delete this %s replay?\nThis can't be undone." % ReplayUI.title(replay), func() -> void:
		if ReplaySystem.delete_replay(id):
			_build_ui()
		else:
			ReplayUI.toast(self, "Replay could not be deleted")
	)


func _play_replay(metadata: Dictionary) -> void:
	var replay := ReplaySystem.get_replay_by_id(metadata.id)
	if replay.is_empty():
		ReplayUI.toast(self, "Replay data could not be loaded")
		return
	_open_viewer(replay, metadata)


func _import_from_clipboard() -> void:
	var code := DisplayServer.clipboard_get().strip_edges()
	if code.is_empty():
		ReplayUI.toast(self, "Clipboard is empty")
		return
	var replay := ReplaySystem.import_replay_code(code)
	if not replay.get("header") is Dictionary or not replay.get("frames") is Array:
		ReplayUI.toast(self, "Invalid replay code")
		return
	_open_viewer(replay, {}, code)


func _open_viewer(replay: Dictionary, metadata: Dictionary, code := "") -> void:
	var game_mode := str(replay.get("header", {}).get("game_mode", ""))
	if not GameRegistry.supports_replay(game_mode):
		ReplayUI.toast(self, "Unknown game mode: %s" % game_mode)
		return
	if replay.get("frames", []).is_empty():
		ReplayUI.toast(self, "This replay has no recorded moves")
		return
	ReplaySystem.set_pending_playback(replay)
	SceneTransition.navigate(Scenes.REPLAY_VIEWER, func(viewer: Node) -> void:
		viewer.setup_actions(metadata, code)
	)
