extends Control

## Hub — dynamically builds game buttons from GameRegistry.
## To add a new game, create a GameEntry .tres and add it to GameRegistry.ENTRIES;
## this script never needs editing.

const GameCard := preload("res://scripts/menu/game_card.gd")
const THREE_COLUMN_WIDTH := 520
const FOUR_COLUMN_WIDTH := 840

@onready var title_label: Label = %TitleLabel
@onready var subtitle_label: Label = %SubtitleLabel
@onready var game_buttons_container: GridContainer = %GameButtonsContainer
@onready var game_scroll: ScrollContainer = %GameScroll
@onready var games_button: Button = %Footer/GamesButton
@onready var settings_button: Button = %SettingsButton
@onready var replays_button: Button = %Footer/ReplaysButton
@onready var achievements_button: Button = %Footer/AchievementsButton
var resume_button: GameCard

## Buttons created for each game entry, keyed by entry id.
var _game_buttons: Dictionary = {}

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
	_apply_game_order()
	# Settings is pushed over the Hub. On return the same cards re-enter the tree.
	tree_entered.connect(_apply_game_order)
	_build_resume()
	%Content.resized.connect(_layout_gallery)
	game_scroll.resized.connect(_size_cards)
	%Footer.setup(Scenes.GAME_PICKER, game_scroll)
	game_scroll.get_v_scroll_bar().changed.connect(_update_scroll_cue)
	game_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _update_scroll_cue())
	_layout_gallery()
	_size_cards()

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


func _build_game_buttons() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		var btn := GameCard.new(entry)
		btn.add_theme_font_override("font", title_label.get_theme_font("font"))
		btn.visible = entry.unlock_rule != "secret_tap"
		btn.pressed.connect(func() -> void:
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


func _apply_game_order() -> void:
	var order := GameRegistry.hub_order()
	for index in order.size():
		var card := _game_buttons[order[index]] as GameCard
		if card.get_index() != index:
			game_buttons_container.move_child(card, index)
			game_scroll.scroll_vertical = 0


func _build_resume() -> void:
	var entry := GameRegistry.get_entry(GameSaveManager.get_last_played())
	if not entry or not entry.unlock_rule.is_empty() or not entry.menu_config or not entry.menu_config.has_save_support:
		return
	var adapter := GameRegistry.create_save_adapter(entry.id)
	if not adapter:
		return
	var data := adapter.restore_if_resumable()
	if data.is_empty():
		return
	resume_button = GameCard.new(entry, data)
	resume_button.add_theme_font_override("font", title_label.get_theme_font("font"))
	resume_button.pressed.connect(entry.menu_config.resume_game.bind(data))
	%Cards.add_child(resume_button)
	%Cards.move_child(resume_button, 0)


func _layout_gallery() -> void:
	var width: float = %Content.size.x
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
	var visible_count := 0
	for button: Button in game_buttons_container.get_children():
		if button.visible:
			visible_count += 1
	var rows := maxi(1, ceili(float(visible_count) / columns))
	# Fit complete rows when possible. Otherwise reveal part of the next row.
	var min_height := maxf(114, floorf(width * 0.8))
	var height := floorf((available + gap) / rows - gap)
	if height < min_height:
		var full_rows := floorf((available + gap) / (width + gap))
		height = floorf((available + gap) / (full_rows + 0.6) - gap)
	height = clampf(height, min_height, maxf(min_height, width))
	for button: Button in game_buttons_container.get_children():
		button.custom_minimum_size.y = height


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
	%Content.modulate = Color(0.81, 0.81, 0.81) if AppTheme.is_neon else Color.WHITE
	%ScrollCue.modulate = style.bg_color
	title_label.add_theme_color_override("font_color", MenuStyle.ink())
	subtitle_label.add_theme_color_override("font_color", MenuStyle.accent())
	MenuStyle.circle(settings_button)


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
		btn.visible = true
		if is_inside_tree():
			_size_cards()
			# Let the grid place the new row and the scroller update its range.
			await game_buttons_container.sort_children
			await get_tree().process_frame
			game_scroll.ensure_control_visible(btn)
