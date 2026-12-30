extends Control
class_name GameMenu

## Base class for all game menus. Handles shared ceremony (theme, safe area,
## settings navigation, back navigation, How-to-Play) and the
## continue/new-game/abandon flow.
##
## Config-driven mode (preferred): assign a MenuConfig .tres to `config` in
## _init().  All virtual methods then read from the resource; per-game
## subclasses reduce to a single _init() that preloads the .tres.
##
## Legacy mode: leave config null and override the virtual methods below
## directly.  Existing subclasses work without changes.

const GameCard := preload("res://scripts/menu/game_card.gd")

## Assign a MenuConfig resource to enable config-driven behaviour.
## When set, all virtual methods below delegate to the resource.
@export var config: MenuConfig = null

# Cached save adapter — set in _ready() via _get_save_adapter().
# null for games that have not yet migrated to the adapter contract.
var _save_adapter: GameSaveAdapter = null
var _resume_preview: Panel
var _choices: MenuChoices
var _accent: Color
var _prefetch_key: String = ""

# --- Virtual methods (config-driven defaults; override in legacy subclasses) ---

## Unique game identifier (e.g. "sudoku", "shikaku")
func _get_game_id() -> String:
	return config.game_id if config else ""


## Display name shown in the menu title
func _get_display_name() -> String:
	return config.display_name if config else ""


## Scene path for this menu (used as settings return target)
func _get_menu_scene_path() -> String:
	return config.menu_scene_path if config else ""


## Scene path for the game screen
func _get_game_scene_path() -> String:
	return config.game_scene_path if config else ""


## Scene path for the stats screen (empty = no stats button wiring)
func _get_stats_scene_path() -> String:
	return config.stats_scene_path if config else ""


## Help topic name (empty = no How-to-Play button)
func _get_help_topic() -> String:
	return config.help_topic if config else ""


func _show_help() -> void:
	HowToPlay.show_for(self, _get_help_topic(), _get_game_id())


## Whether this menu supports save/continue flow
func _has_save_support() -> bool:
	return config.has_save_support if config else true


## Return a GameSaveAdapter for this game, or null to fall back to direct
## GameSaveManager calls. Defaults to resolving the adapter registered for
## _get_game_id() in GameRegistry; override only for custom construction.
func _get_save_adapter() -> GameSaveAdapter:
	return GameRegistry.create_save_adapter(_get_game_id())


## Called after base _ready() completes.
## Config-driven menus: restores the selected tile and registers game rules.
## Legacy subclasses: override to wire game-specific UI.
func _on_menu_ready() -> void:
	if not config:
		return
	# Register game rules defaults (no-op on subsequent calls)
	if not config.game_rules.is_empty():
		GameRulesRegistry.register_rules(config.game_id, config.game_rules)
	if _choices:
		var saved_idx := _load_last_option_index()
		if not config.retired_tier_modes.is_empty():
			saved_idx = config.option_values.find(saved_idx)
		var count := _choices.labels.size()
		var idx := saved_idx if saved_idx >= 0 and saved_idx < count else config.option_default_index
		if idx >= 0 and idx < count:
			_choices.selected = idx
		else:
			push_warning("MenuConfig: option_default_index %d is out of bounds (item_count=%d) for %s" % [
				config.option_default_index, count, config.game_id
			])
		_choices.item_selected.connect(_on_option_changed)


## Build leaderboard mode/label lists and the pre-selected index matching the
## current menu selection. Returns:
##   { "modes": PackedStringArray, "labels": PackedStringArray, "selected_index": int }
## Override in subclasses that append variant modes (e.g. Sudoku, Shikaku).
func _get_leaderboard_entries() -> Dictionary:
	var modes: PackedStringArray = PackedStringArray()
	var labels: PackedStringArray = PackedStringArray()
	if not config or config.leaderboard_modes.is_empty():
		return {"modes": modes, "labels": labels, "selected_index": 0}
	for i in range(config.leaderboard_modes.size()):
		var m: String = config.leaderboard_modes[i]
		if m.is_empty():
			continue
		modes.append(m)
		if _choices and i < _choices.labels.size():
			labels.append(_choices.get_item_text(i))
		else:
			labels.append(m.capitalize())
	var current_opt_idx := _get_current_option_index()
	var selected_lb_idx := 0
	# Map the selected tile to our filtered modes list.
	if current_opt_idx >= 0 and current_opt_idx < config.leaderboard_modes.size():
		var current_mode: String = config.leaderboard_modes[current_opt_idx]
		for j in range(modes.size()):
			if modes[j] == current_mode:
				selected_lb_idx = j
				break
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": selected_lb_idx,
	}


func _open_leaderboard() -> void:
	var entries := _get_leaderboard_entries()
	var return_path := _get_menu_scene_path()
	SceneTransition.navigate(Scenes.LEADERBOARD, func(screen: Node) -> void:
		screen.setup(config.game_id, entries.modes, entries.labels, config.leaderboard_is_time_based,
				entries.selected_index, return_path)
	)


func _open_settings(setup: Callable = Callable()) -> void:
	var SettingsScreen := load("res://scripts/settings_screen.gd")
	SettingsScreen.return_scene = _get_menu_scene_path()
	SceneTransition.push(Scenes.SETTINGS, setup)


## Build LaunchParams for starting a new game with the given resolved option value.
## Override in subclasses that carry extra launch options (e.g. rule_set).
func _build_launch_params(option_value: int) -> LaunchParams:
	if not config:
		return LaunchParams.new()
	return config.build_launch_params(option_value)


## Called when starting a new game.
## Builds a LaunchParams via _build_launch_params() and calls
## game_scene.launch(params).
func _start_game() -> void:
	if not config:
		return
	var params := _build_launch_params(_get_current_option_value())
	SceneTransition.navigate(config.game_scene_path, func(game_scene: Node) -> void:
		game_scene.launch(params)
	)


## Called when resuming a saved game.
## Config-driven: loads game_scene_path and calls resume_game(data).
## Legacy: override to load scene and resume.
func _resume_game(data: Dictionary) -> void:
	if config:
		config.resume_game(data, _resume_preview)


func _saved_game() -> Dictionary:
	return _save_adapter.restore() if _save_adapter else GameSaveManager.load_game(_get_game_id())


func _on_abandon_confirmed(data: Dictionary = _saved_game()) -> bool:
	if data.is_empty():
		return false
	if _save_adapter:
		if not _save_adapter.clear(data):
			return false
	elif _saved_game() != data or not GameSaveManager.clear_save(_get_game_id()):
		return false
	if config:
		config.record_abandon(data)
	ReplaySystem.abandon_saved_session(data)
	return true


## Apply game-specific theme.
## Config-driven: applies title_color_key to the TitleLabel when set.
## Legacy: override to apply colours (base provides a default panel background).
func _apply_game_theme() -> void:
	if config and not config.title_color_key.is_empty() and not AppTheme.is_neon:
		var title_lbl := get_node_or_null("%TitleLabel") as Label
		if title_lbl:
			title_lbl.add_theme_color_override("font_color", AppTheme.get_color(config.title_color_key))


# --- Base lifecycle ---

func _ready() -> void:
	# Cache the save adapter (null for games not yet using the adapter contract)
	_save_adapter = _get_save_adapter()
	if config and not config.option_button_unique_name.is_empty():
		_choices = get_node("%" + config.option_button_unique_name) as MenuChoices

	# Set title
	var title_lbl := get_node_or_null("%TitleLabel") as Label
	if title_lbl and not _get_display_name().is_empty():
		title_lbl.text = _get_display_name()

	# Wire standard buttons.
	# _find_button tries the subclass @onready property first (legacy mode), then
	# falls back to the unique-name scene lookup (config-driven / simplified mode).
	var continue_btn := _find_button("continue_button", "ContinueButton")
	var stats_btn := _find_button("stats_button", "StatsButton")
	var settings_btn := _find_button("settings_button", "SettingsButton")
	var back_btn := _find_button("back_button", "BackButton")
	var start_btn := _find_start_button()
	if start_btn and config and not config.start_button_text.is_empty():
		start_btn.text = config.start_button_text

	if back_btn:
		MenuStyle.bind_back_shortcut(back_btn)
		back_btn.pressed.connect(func() -> void:
			_cancel_owned_prefetch()
			SceneTransition.navigate(Scenes.GAME_PICKER)
		)

	if settings_btn:
		settings_btn.pressed.connect(_open_settings)

	if stats_btn and not _get_stats_scene_path().is_empty():
		stats_btn.pressed.connect(func() -> void:
			SceneTransition.navigate(_get_stats_scene_path())
		)
	elif stats_btn:
		stats_btn.visible = false

	# Save/continue flow
	if continue_btn:
		var saved := {}
		if _has_save_support():
			saved = _save_adapter.restore_if_resumable() if _save_adapter else GameSaveManager.load_game(_get_game_id())
		var resumable := not saved.is_empty()
		continue_btn.visible = resumable
		var row := get_node_or_null("%SavedGameRow") as HBoxContainer
		if row:
			row.visible = resumable
			%QuitButton.pressed.connect(_show_abandon_dialog.bind(false))
		if resumable:
			continue_btn.pressed.connect(_on_continue_pressed)
			if row:
				_show_save(saved)

	# Wire start/play button (connected regardless of save support so that
	# games with no saves, e.g. Carom, still work via _on_new_game_pressed).
	if start_btn:
		start_btn.pressed.connect(_on_new_game_pressed)

	_on_menu_ready()
	_warm_prefetch()
	# Settings temporarily removes this menu, cancelling unfinished work.
	tree_entered.connect(_warm_prefetch)
	if has_node("%MenuScroll"):
		_sync_puzzle_code_button()
		tree_entered.connect(_sync_puzzle_code_button)
		%PuzzleCodeButton.pressed.connect(_open_puzzle_code)
		%LeaderboardButton.visible = not _get_leaderboard_entries().modes.is_empty()
		%LeaderboardButton.pressed.connect(_open_leaderboard)
		%HelpButton.visible = not _get_help_topic().is_empty()
		%HelpButton.pressed.connect(_show_help)
		%MenuFooter.visible = %HelpButton.visible or %StatsButton.visible or %LeaderboardButton.visible
		%MenuScroll.resized.connect(_fit_menu)
		_fit_menu()
	AppTheme.bind_theme_changed(self, _apply_theme_internal)


func _exit_tree() -> void:
	_cancel_owned_prefetch()


func _sync_puzzle_code_button() -> void:
	%PuzzleCodeButton.visible = PuzzleCode.supports(GameRegistry.get_entry(_get_game_id()))


func _open_puzzle_code() -> void:
	var saved := _save_adapter.restore_if_resumable() if _save_adapter else {}
	var current := PuzzleCode.from_state(_get_game_id(), saved)
	var params := _build_launch_params(_get_current_option_value())
	var example := PuzzleCode.example(GameRegistry.get_entry(_get_game_id()), params)
	PuzzleCodeDialog.open(self, _get_menu_scene_path(), current, example)


func _show_save(saved: Dictionary) -> void:
	_resume_preview = GameCard.add_preview(%Preview, GameRegistry.get_entry(_get_game_id()), saved)
	%Preview.visible = _resume_preview != null
	if _resume_preview:
		_resume_preview.scale = Vector2.ONE * (%Preview.custom_minimum_size.x / GameCard.PREVIEW_SIZE)
	_update_details(saved)
	PlatformSettings.settings_changed.connect(_update_details.bind(saved))


func _update_details(saved: Dictionary) -> void:
	%Details.text = GameCard.save_details(saved, config)
	%ContinueButton.accessibility_name = "Continue " + %Details.text


# --- Continue/New-game/Abandon orchestration ---

func _on_continue_pressed() -> void:
	var data := _saved_game()
	if data.is_empty():
		return
	_resume_game(data)


## Carry an explicit selection through confirmation and the guide without
## changing the next New Game if the player cancels.
func _on_new_game_pressed(start: Callable = _start_game) -> void:
	if _has_save_support():
		var status := _save_adapter.get_save_status() if _save_adapter else GameSaveManager.get_save_status(_get_game_id())
		if status == GameSaveManager.SaveStatus.UNAVAILABLE:
			return
		if status == GameSaveManager.SaveStatus.PRESENT:
			_show_abandon_dialog(true, start)
			return
	_start_with_guide(start)


func _start_with_guide(start: Callable) -> void:
	var id := _get_game_id()
	var topic := _get_help_topic()
	if MicroTutorial.is_supported(id) and not MicroTutorial.has_seen(MicroTutorial.guide_id(id, topic)):
		MicroTutorial.present(self, id, start, true, null, topic)
	else:
		start.call()


func _show_abandon_dialog(start_replacement := true, start: Callable = _start_game) -> void:
	var data := _saved_game()
	var dialog := ConfirmationDialog.new()
	dialog.title = "Start a new game?" if start_replacement else "Quit %s?" % _get_display_name()
	dialog.dialog_text = "%s\nYou'll lose your current progress." % dialog.title
	dialog.ok_button_text = "Start new game" if start_replacement else "Quit game"
	dialog.cancel_button_text = "Cancel"
	MenuStyle.destructive_confirmation(self, dialog, func() -> void:
		if not _on_abandon_confirmed(data):
			return
		if start_replacement:
			_start_with_guide(start)
		else:
			SceneTransition.navigate(Scenes.GAME_PICKER)
	)


# --- Option value helpers ---

## Returns the currently selected option value.
## If a MenuChoices grid is named in config, reads its selected index and maps it
## through config.option_values (if set).  Returns 0 when no option is present.
func _get_current_option_value() -> int:
	return _resolve_option_value(_get_current_option_index())


## Returns the selected option tile, or 0 if absent.
func _get_current_option_index() -> int:
	return _choices.selected if _choices else 0


## Maps a tile index to its configured integer value.
## When config.option_values is empty the index itself is returned.
func _resolve_option_value(idx: int) -> int:
	if not config:
		return idx
	if not config.option_values.is_empty() and idx >= 0 and idx < config.option_values.size():
		return config.option_values[idx]
	return idx


# --- Theme ---

func _fit_menu() -> void:
	var width: float = %MenuScroll.size.x
	var wide := width >= 740
	%Spread.vertical = not wide
	%Spread.add_theme_constant_override("separation", 52 if wide else 20)
	%UnderTitle.size_flags_vertical = SIZE_EXPAND_FILL if wide else SIZE_FILL
	%UnderTitle.size_flags_stretch_ratio = 0.46
	%UnderTitle.custom_minimum_size.y = 0 if wide else 10
	var column_width := (width - 52) * 0.5 if wide else width
	var inset := maxi(0, floori((column_width - 470) * 0.5))
	%Inset.add_theme_constant_override("margin_left", inset)
	%Inset.add_theme_constant_override("margin_right", inset)
	var title_size := clampi(roundi(column_width * 0.108), 32, 58)
	%TitleLabel.add_theme_font_size_override("font_size", title_size)
	%Description.add_theme_font_size_override("font_size", clampi(title_size / 3, 14, 18))
	$Illustration.queue_redraw()


func _apply_theme_internal() -> void:
	var bg := MenuStyle.background()
	if has_node("%MenuScroll"):
		var entry := GameRegistry.get_entry(_get_game_id())
		_accent = entry.accent if MenuStyle.neon() and entry else MenuStyle.accent()
		if MenuStyle.neon():
			bg = $Illustration.night
		$MarginContainer.modulate = MenuStyle.content_tint()
		_style_controls()
	add_theme_stylebox_override("panel", MenuStyle.panel(bg, 0))
	_apply_game_theme()


func _style_controls() -> void:
	var ink := MenuStyle.ink()
	var muted := MenuStyle.muted()
	for btn: Button in [%BackButton, %PuzzleCodeButton, %SettingsButton]:
		MenuStyle.circle(btn, true)
	%Games.add_theme_color_override("font_color", Color.WHITE)
	%Games.add_theme_color_override("font_shadow_color", Color("06101f"))
	%Games.add_theme_constant_override("shadow_offset_x", 0)
	%Games.add_theme_constant_override("shadow_offset_y", 1)
	for label: Label in [%TitleLabel, %Description, %ContinueLabel]:
		label.add_theme_color_override("font_color", ink)
	for label: Label in [%Details, %Section]:
		label.add_theme_color_override("font_color", muted)
	%Divider/Left.color = Color(ink, 0.16)
	%Divider/Right.color = Color(ink, 0.16)
	for child in %Options.get_children():
		if child is MenuChoices:
			child.apply_theme(_accent)
		elif child is Button:
			_style_secondary(child, ink)
	if %SavedGameRow.visible:
		MenuStyle.button(%ContinueButton, ink, Color(_accent, 0.09), Color(_accent, 0.35), 20)
		MenuStyle.button(%QuitButton, muted, Color(_accent, 0.09), Color(_accent, 0.35), 20)
		for state in ["normal", "hover", "pressed", "focus"]:
			var left := %ContinueButton.get_theme_stylebox(state) as StyleBoxFlat
			var right := %QuitButton.get_theme_stylebox(state) as StyleBoxFlat
			left.corner_radius_top_right = 0
			left.corner_radius_bottom_right = 0
			left.border_width_right = 0
			right.corner_radius_top_left = 0
			right.corner_radius_bottom_left = 0
			right.border_width_left = 0
		%Play.add_theme_stylebox_override("panel", MenuStyle.panel(_accent, 18))
		%Play/Icon.modulate = MenuStyle.on_accent(_accent)
	for btn: Button in %Actions.get_children():
		if btn == %NewGameButton and not %SavedGameRow.visible:
			MenuStyle.primary(btn, _accent, 17)
			var primary := btn.get_theme_stylebox("normal") as StyleBoxFlat
			primary.shadow_size = 10
			primary.shadow_offset = Vector2(0, 4)
			primary.shadow_color = Color(_accent, 0.12)
		else:
			_style_secondary(btn, _accent)
	var footer := MenuStyle.panel(Color.TRANSPARENT, 0)
	footer.border_width_top = 1
	footer.border_color = Color(ink, 0.16)
	footer.content_margin_top = 5
	footer.content_margin_bottom = 5
	%MenuFooter.add_theme_stylebox_override("panel", footer)
	for btn: Button in %Links.get_children():
		btn.size_flags_horizontal = SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 56
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 21)
		btn.add_theme_font_size_override("font_size", 13)
		MenuStyle.button(btn, muted)


func _style_secondary(btn: Button, color: Color) -> void:
	var ink := MenuStyle.ink()
	MenuStyle.button(btn, color, Color(ink, 0.05), Color(ink, 0.16), 17)
	if btn.icon:
		MenuStyle.pad_button(btn, 18)


# --- Helpers ---

## Returns the start/play button.
## Config-driven: uses config.start_button_unique_name (e.g. "PlayButton").
## Legacy: falls back to the "new_game_button" subclass property.
func _find_start_button() -> Button:
	if config:
		var btn := get_node_or_null("%" + config.start_button_unique_name) as Button
		if btn:
			return btn
		btn = find_child(config.start_button_unique_name, true, false) as Button
		if btn:
			return btn
	return _get_button("new_game_button")


## Finds a button by subclass property name, falling back to unique-name lookup.
## property_name — @onready property declared on the subclass (legacy convention).
## unique_name   — scene unique name used when no subclass property exists.
func _find_button(property_name: String, unique_name: String = "") -> Button:
	if property_name in self:
		var val = get(property_name)
		if val is Button:
			return val
	if not unique_name.is_empty():
		var btn := get_node_or_null("%" + unique_name) as Button
		if btn:
			return btn
		# Fall back to recursive find_child — handles instanced sub-scenes
		# where unique_name_in_owner is scoped to the sub-scene root.
		btn = find_child(unique_name, true, false) as Button
		if btn:
			return btn
	return null


## Gets a button by property name from the subclass (legacy convention).
## Kept for backward compatibility with existing subclasses.
func _get_button(property_name: String) -> Button:
	if property_name in self:
		var val = get(property_name)
		if val is Button:
			return val
	return null


# --- Background puzzle prefetch (opt-in per game menu) ---

## Override to opt into background pre-generation for the selected mode.
## Return {} (default) to keep prefetch disabled, or return:
##   { "key": String, "seed": int, "work": Callable }
## where work is func(cancel_check: Callable) -> Variant.
func _get_prefetch_spec() -> Dictionary:
	return {}


func _warm_prefetch() -> void:
	var spec := _get_prefetch_spec()
	if spec.is_empty():
		return
	var key: String = str(spec.get("key", ""))
	var work: Callable = spec.get("work", Callable())
	if key.is_empty() or not work.is_valid():
		return
	var puzzle_seed: int = int(spec.get("seed", 0))
	if puzzle_seed == 0:
		puzzle_seed = PuzzlePrefetchCache.create_seed()
	_prefetch_key = key
	PuzzlePrefetchCache.prefetch(key, puzzle_seed, work)


func _cancel_owned_prefetch() -> void:
	if not _prefetch_key.is_empty() and PuzzlePrefetchCache.is_generating(_prefetch_key):
		PuzzlePrefetchCache.cancel()


# --- Last-used option persistence ---

func _on_option_changed(index: int) -> void:
	if not config:
		return
	# Keep writing the original tier ID when earlier tiles have been retired.
	_save_last_option_index(index if config.retired_tier_modes.is_empty() else _resolve_option_value(index))
	_warm_prefetch()


func _save_last_option_index(index: int, key: String = "") -> void:
	PlatformSettings.set_section_value("last_mode", config.game_id if key.is_empty() else key, index)


func _load_last_option_index(key: String = "") -> int:
	if not config:
		return -1
	var option_key := config.game_id if key.is_empty() else key
	var saved: Variant = PlatformSettings.get_section_value("last_mode", option_key, -1)
	return saved if saved is int else -1


func _load_last_rule_set() -> int:
	var saved: Variant = PlatformSettings.get_section_value("last_rule_set", config.game_id, 0)
	return saved if saved is int else 0


func _on_rule_set_changed(rule_set: int) -> void:
	PlatformSettings.set_section_value("last_rule_set", config.game_id, rule_set)
	_warm_prefetch()


## For modes whose rule IDs are tile indices. Restore before the initial prefetch;
## only player selections should write preferences.
func _bind_rule_choices(choices: MenuChoices, apply_mode: Callable) -> void:
	var saved := _load_last_rule_set()
	if saved >= 0 and saved < choices.labels.size():
		choices.selected = saved
	apply_mode.call(choices.selected)
	choices.item_selected.connect(func(index: int) -> void:
		apply_mode.call(index)
		_on_rule_set_changed(index)
	)
