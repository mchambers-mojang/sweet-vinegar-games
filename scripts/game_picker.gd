extends Control

## Hub — dynamically builds game buttons from GameRegistry.
## To add a new game, create a GameEntry .tres and add it to GameRegistry.ENTRIES;
## this script never needs editing.

const GameCard := preload("res://scripts/menu/game_card.gd")
const GameOrderDialog := preload("res://scripts/menu/game_order_dialog.gd")
const HubResumeDrawerScript := preload("res://scripts/menu/resume_drawer.gd")
const THREE_COLUMN_WIDTH := 520
const FOUR_COLUMN_WIDTH := 840

static var _last_surprise_id: String = ""

@onready var title_label: Label = %TitleLabel
@onready var subtitle_label: Label = %SubtitleLabel
@onready var game_buttons_container: GridContainer = %GameButtonsContainer
@onready var game_scroll: ScrollContainer = %GameScroll
@onready var games_button: Button = %Footer/GamesButton
@onready var stats_button: Button = %Footer/StatsButton
@onready var surprise_button: Button = %SurpriseButton
@onready var settings_button: Button = %SettingsButton
@onready var replays_button: Button = %Footer/ReplaysButton
@onready var achievements_button: Button = %Footer/AchievementsButton
var resume_button: GameCard
var resume_drawer: HubResumeDrawer

## Buttons created for each game entry, keyed by entry id.
var _game_buttons: Dictionary = {}
var _resume_section: VBoxContainer
var _resumables: Array[Dictionary] = []

## Per-entry tap timestamps for "secret_tap" unlock, keyed by entry id.
var _mouse_taps: Dictionary = {}
var _touch_taps: Dictionary = {}


func _ready() -> void:
	# CLI bot launch skips first-boot name prompt and Hub directly into CaromArena.
	var bot_cfg := CaromBotConfig.from_cmdline()
	if bot_cfg.enabled:
		var params := LaunchParams.new()
		params.online = true
		params.bot_config = bot_cfg
		SceneTransition.navigate(Scenes.CAROM_ARENA, func(arena_scene: Node) -> void:
			arena_scene.launch(params)
		)
		return

	# Redirect to first-boot name prompt before showing the Hub.
	if not PlayerIdentity.is_setup_complete:
		SceneTransition.navigate(Scenes.NAME_PROMPT)
		return

	_build_game_buttons()
	_refresh_hub()
	# Settings is pushed over the Hub. On return the same cards re-enter the tree.
	tree_entered.connect(_refresh_hub)
	%Content.resized.connect(_layout_gallery)
	game_scroll.resized.connect(_size_cards)
	%Footer.setup(Scenes.GAME_PICKER, game_scroll)
	game_scroll.get_v_scroll_bar().changed.connect(_update_scroll_cue)
	game_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _update_scroll_cue())
	_layout_gallery()
	_size_cards()

	surprise_button.pressed.connect(_on_surprise_pressed)
	%PuzzleCodeButton.pressed.connect(_open_puzzle_code)
	%ChooseGamesButton.pressed.connect(func() -> void:
		var dialog := GameOrderDialog.new()
		dialog.saved.connect(_refresh_hub)
		dialog.open(self)
	)
	title_label.resized.connect(_fit_wordmark)
	settings_button.pressed.connect(func() -> void:
		var SettingsScreen := load("res://scripts/settings_screen.gd")
		SettingsScreen.return_scene = Scenes.GAME_PICKER
		SceneTransition.push(Scenes.SETTINGS)
	)
	# Hidden debug trigger: taps on the title area reveal secret entries.
	title_label.mouse_filter = Control.MOUSE_FILTER_STOP
	subtitle_label.mouse_filter = Control.MOUSE_FILTER_STOP
	title_label.gui_input.connect(_on_title_gui_input)
	subtitle_label.gui_input.connect(_on_title_gui_input)
	AppTheme.bind_theme_changed(self, _apply_theme)


func _fit_wordmark() -> void:
	var font := title_label.get_theme_font("font")
	var font_size := 22
	while font_size > 13 and font.get_string_size(title_label.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > title_label.size.x:
		font_size -= 1
	title_label.add_theme_font_size_override("font_size", font_size)


func _open_puzzle_code() -> void:
	var current: PuzzleCode
	if not _resumables.is_empty():
		var recent := _resumables[0]
		current = PuzzleCode.from_state(recent.entry.id, recent.data)
	PuzzleCodeDialog.open(self, Scenes.GAME_PICKER, current)


func _build_game_buttons() -> void:
	GameRegistry.begin_hub_visit()
	for entry: GameEntry in GameRegistry.ENTRIES:
		var btn := GameCard.new(entry)
		btn.add_theme_font_override("font", title_label.get_theme_font("font"))
		btn.visible = false
		btn.pressed.connect(func() -> void:
			if not btn.visible:
				return
			if ResourceLoader.exists(entry.menu_scene_path):
				SceneTransition.navigate(entry.menu_scene_path)
			else:
				push_warning("Game menu scene is missing: %s" % entry.menu_scene_path)
		)
		game_buttons_container.add_child(btn)
		_game_buttons[entry.id] = btn
		if entry.unlock_rule == "secret_tap":
			_mouse_taps[entry.id] = []
			_touch_taps[entry.id] = []


func _refresh_hub() -> void:
	var order := GameRegistry.hub_order()
	var hidden := GameRegistry.hidden_hub_games()
	var visibility_changed := false
	var has_codes := false
	for index in order.size():
		var card := _game_buttons[order[index]] as GameCard
		var shown := GameRegistry.is_visible_in_hub(card.entry, hidden)
		if card.visible != shown:
			card.visible = shown
			visibility_changed = true
		if shown and not has_codes:
			has_codes = PuzzleCode.supports(card.entry)
		if card.get_index() != index:
			game_buttons_container.move_child(card, index)
			game_scroll.scroll_vertical = 0
	%PuzzleCodeButton.visible = has_codes
	if visibility_changed:
		game_scroll.scroll_vertical = 0
		_resumables = _collect_resumable_saves()
		_sync_resume()


func _build_resume_section() -> void:
	_resume_section = VBoxContainer.new()
	_resume_section.name = "ResumeSection"
	_resume_section.size_flags_horizontal = SIZE_EXPAND_FILL
	_resume_section.mouse_filter = MOUSE_FILTER_PASS
	_resume_section.add_theme_constant_override("separation", 8)
	%Cards.add_child(_resume_section)
	%Cards.move_child(_resume_section, 0)


func _collect_resumable_saves() -> Array[Dictionary]:
	var recent := GameSaveManager.get_recent_played()
	if recent.is_empty():
		return []
	var ordered: Array[Dictionary] = []
	var seen: Dictionary = {}
	for game_id: String in recent:
		if seen.has(game_id):
			continue
		var card := _game_buttons.get(game_id) as GameCard
		if not card or not card.visible:
			continue
		var entry := card.entry
		if not entry.menu_config or not entry.menu_config.has_save_support:
			continue
		var adapter := GameRegistry.create_save_adapter(entry.id)
		if not adapter:
			continue
		var data := adapter.restore_if_resumable()
		if data.is_empty():
			continue
		ordered.append({"entry": entry, "data": data})
		seen[game_id] = true
	return ordered


func _sync_in_progress_badges() -> void:
	var active_ids: Dictionary = {}
	for item in _resumables:
		active_ids[(item["entry"] as GameEntry).id] = true
	for game_id: String in _game_buttons:
		var card := _game_buttons[game_id] as GameCard
		if card:
			card.set_in_progress(active_ids.has(game_id))


func _mount_hero_resume(item: Dictionary) -> void:
	var entry := item["entry"] as GameEntry
	var data := item["data"] as Dictionary
	resume_button = GameCard.new(entry, data)
	resume_button.add_theme_font_override("font", title_label.get_theme_font("font"))
	resume_button.pressed.connect(_resume_game.bind(entry, data))
	_resume_section.add_child(resume_button)
	_resume_section.move_child(resume_button, 0)


func _ensure_resume_drawer() -> void:
	if resume_drawer:
		return
	resume_drawer = HubResumeDrawerScript.new()
	resume_drawer.resume_requested.connect(_resume_game)
	resume_drawer.quit_requested.connect(_on_drawer_quit_requested)
	resume_drawer.layout_changed.connect(_on_resume_layout_changed)
	_resume_section.add_child(resume_drawer)


func _resume_game(entry: GameEntry, data: Dictionary) -> void:
	if entry and entry.menu_config and _game_buttons[entry.id].visible:
		var preview: Control
		if resume_button and resume_button.entry == entry:
			preview = resume_button._preview
		elif resume_drawer:
			preview = resume_drawer.get_row(entry.id).get("preview")
		entry.menu_config.resume_game(data, preview)


func _on_drawer_quit_requested(entry: GameEntry, data: Dictionary) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Quit %s?" % entry.title
	dialog.dialog_text = "Quit %s?\nYou'll lose your current progress." % entry.title
	dialog.ok_button_text = "Quit game"
	dialog.cancel_button_text = "Cancel"
	MenuStyle.destructive_confirmation(self, dialog, func() -> void:
		var adapter := GameRegistry.create_save_adapter(entry.id)
		if not adapter or data.is_empty() or not adapter.clear(data):
			return
		if entry.menu_config:
			entry.menu_config.record_abandon(data)
		ReplaySystem.abandon_saved_session(data)
		_dismiss_resumable(entry.id)
	)


func _dismiss_resumable(game_id: String) -> void:
	for i in range(_resumables.size() - 1, -1, -1):
		if (_resumables[i]["entry"] as GameEntry).id == game_id:
			_resumables.remove_at(i)
	_sync_resume()


func _sync_resume() -> void:
	_sync_in_progress_badges()

	if _resumables.is_empty():
		if _resume_section:
			_resume_section.hide()
			_resume_section.queue_free()
			_resume_section = null
			resume_button = null
			resume_drawer = null
		_on_resume_layout_changed()
		return

	if not _resume_section:
		_build_resume_section()
	var primary := _resumables[0]
	if not resume_button or resume_button.entry.id != (primary["entry"] as GameEntry).id:
		if resume_button:
			_resume_section.remove_child(resume_button)
			resume_button.queue_free()
			resume_button = null
		_mount_hero_resume(primary)

	if _resumables.size() > 1:
		_ensure_resume_drawer()
		resume_drawer.set_entries(_resumables.slice(1))
	elif resume_drawer:
		resume_drawer.set_entries([])
	_on_resume_layout_changed()


func _on_resume_layout_changed() -> void:
	_size_cards()
	_update_scroll_cue.call_deferred()


func _layout_gallery() -> void:
	var width: float = %Content.size.x
	var compact := width < 330
	$MarginContainer/Content/Stack/Header.add_theme_constant_override("separation", 5 if compact else 8)
	$MarginContainer/Content/Stack/Header/Logo.custom_minimum_size = Vector2.ONE * (36 if compact else 48)
	var columns := 2
	if width >= FOUR_COLUMN_WIDTH:
		columns = 4
	elif width >= THREE_COLUMN_WIDTH:
		columns = 3
	game_buttons_container.columns = columns
	var gap := 12 + (columns - 2) * 2
	game_buttons_container.add_theme_constant_override("h_separation", gap)
	game_buttons_container.add_theme_constant_override("v_separation", gap)
	%Cards.add_theme_constant_override("separation", gap)
	# Keep short phones from stretching two covers across a tablet-sized row.
	var padding := maxi(0, floori((width - 400) * 0.5)) if columns == 2 else 0
	%Content.add_theme_constant_override("margin_left", padding)
	%Content.add_theme_constant_override("margin_right", padding)


func _size_cards() -> void:
	var columns := game_buttons_container.columns
	var gap := game_buttons_container.get_theme_constant("v_separation")
	var width := (game_scroll.size.x - (columns - 1) * gap) / columns
	var available := game_scroll.size.y
	if resume_button:
		var banner_height := clampf(game_scroll.size.x * 0.51, 144, 194) if columns == 2 else 166.0
		resume_button.custom_minimum_size.y = banner_height
		available -= banner_height + gap
		if resume_drawer and resume_drawer.visible:
			available -= _resume_drawer_height() + 8.0
	var visible_count := 0
	for button: Button in game_buttons_container.get_children():
		if button.visible:
			visible_count += 1
	%EmptyGallery.visible = visible_count == 0
	game_buttons_container.visible = visible_count > 0
	surprise_button.visible = visible_count > 0
	var rows := maxi(1, ceili(float(visible_count) / columns))
	# Fit complete rows when possible. Otherwise reveal part of the next row.
	var min_height := maxf(114, floorf(width * 0.8))
	var height := floorf((available + gap) / rows - gap)
	if height < min_height:
		var full_rows := maxf(0.0, floorf((available + gap) / (width + gap)))
		height = floorf((available + gap) / (full_rows + 0.6) - gap)
	height = clampf(height, min_height, maxf(min_height, width))
	for button: Button in game_buttons_container.get_children():
		button.custom_minimum_size.y = height


func _resume_drawer_height() -> float:
	if not resume_drawer or not resume_drawer.visible:
		return 0.0
	var h := resume_drawer.get_combined_minimum_size().y
	return h if h > 0.0 else 44.0


func _update_scroll_cue() -> void:
	var bar := game_scroll.get_v_scroll_bar()
	%ScrollCue.visible = bar.value + bar.page < bar.max_value - 1


func _apply_theme() -> void:
	var neon := MenuStyle.neon()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("080d1d") if neon else AppTheme.get_color("background")
	add_theme_stylebox_override("panel", style)
	$Sky.visible = neon
	# Keep illustrated highlights below the neon environment's bloom threshold.
	%Content.modulate = Color(0.81, 0.81, 0.81) if AppTheme.uses_glow() else Color.WHITE
	%ScrollCue.modulate = style.bg_color
	title_label.add_theme_color_override("font_color", MenuStyle.ink())
	subtitle_label.add_theme_color_override("font_color", MenuStyle.accent())
	MenuStyle.circle(surprise_button)
	MenuStyle.circle(%PuzzleCodeButton)
	MenuStyle.circle(settings_button)
	%EmptyTitle.add_theme_color_override("font_color", MenuStyle.ink())
	MenuStyle.primary(%ChooseGamesButton, MenuStyle.accent())
	MenuStyle.pad_button(%ChooseGamesButton, 20)
	if resume_button:
		resume_button.queue_redraw()
	if resume_drawer:
		resume_drawer.apply_theme()
	for card in _game_buttons.values():
		if card is GameCard and (card as GameCard).in_progress:
			(card as GameCard).queue_redraw()


func _eligible_surprise_entries() -> Array[GameEntry]:
	var eligible: Array[GameEntry] = []
	for entry: GameEntry in GameRegistry.ENTRIES:
		if entry == null:
			continue
		var btn := _game_buttons.get(entry.id) as Button
		if btn == null or not btn.visible:
			continue
		if entry.menu_scene_path.is_empty() or not ResourceLoader.exists(entry.menu_scene_path):
			continue
		eligible.append(entry)
	return eligible


func pick_surprise_entry(rng: RandomNumberGenerator = null) -> GameEntry:
	var eligible := _eligible_surprise_entries()
	if eligible.is_empty():
		return null
	var pool: Array[GameEntry] = eligible
	if eligible.size() >= 2 and not _last_surprise_id.is_empty():
		var filtered: Array[GameEntry] = []
		for entry: GameEntry in eligible:
			if entry.id != _last_surprise_id:
				filtered.append(entry)
		if not filtered.is_empty():
			pool = filtered
	var picker_rng := rng
	if picker_rng == null:
		picker_rng = RandomNumberGenerator.new()
		picker_rng.randomize()
	var picked := pool[picker_rng.randi_range(0, pool.size() - 1)]
	_last_surprise_id = picked.id
	return picked


func _on_surprise_pressed() -> void:
	if SceneTransition.is_transitioning:
		return
	var entry := pick_surprise_entry()
	if entry == null:
		return
	SceneTransition.navigate(entry.menu_scene_path)


func _on_title_gui_input(event: InputEvent) -> void:
	if not _is_title_tap_release(event):
		return
	var is_touch := event is InputEventScreenTouch
	DebugOverlay.register_version_label_tap()
	_handle_unlock_taps(Time.get_ticks_msec() / 1000.0, is_touch)


func _is_title_tap_release(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		return mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		return not st.pressed
	return false


func _handle_unlock_taps(now_sec: float, is_touch: bool) -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		if entry.unlock_rule == "secret_tap":
			_register_secret_tap(entry, now_sec, is_touch)


func _register_secret_tap(entry: GameEntry, now_sec: float, is_touch: bool) -> void:
	var taps: Array = _touch_taps[entry.id] if is_touch else _mouse_taps[entry.id]
	var window: float = entry.tap_touch_window_sec if is_touch else entry.tap_mouse_window_sec
	var required: int = entry.tap_touch_count if is_touch else entry.tap_mouse_count

	taps.append(now_sec)
	while taps.size() > 0 and now_sec - taps[0] > window:
		taps.remove_at(0)
	if taps.size() < required:
		return

	taps.clear()
	var btn := _game_buttons.get(entry.id) as Button
	if btn and not btn.visible:
		GameRegistry.reveal_for_visit(entry)
		btn.visible = true
		if is_inside_tree():
			_size_cards()
			# Let the grid place the new row and the scroller update its range.
			await game_buttons_container.sort_children
			await get_tree().process_frame
			game_scroll.ensure_control_visible(btn)
