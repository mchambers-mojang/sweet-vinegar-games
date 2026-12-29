extends GutTest

## Tests for unified desktop keyboard shortcuts centralized in GameScreen
## and delegated cleanly by puzzle Game Screens.

const ROOT := "user://test_desktop_keyboard_shortcuts/"
const ReplayStore := preload("res://scripts/autoload/replay_system.gd")
const SaveStore := preload("res://scripts/autoload/game_save_manager.gd")
const StatsStore := preload("res://scripts/autoload/game_stats_manager.gd")

const SCENES := {
	"sudoku": preload("res://scenes/sudoku_game.tscn"),
	"shikaku": preload("res://scenes/shikaku_game.tscn"),
	"crown_grid": preload("res://scenes/crown_grid_game.tscn"),
	"akari": preload("res://scenes/akari_game.tscn"),
	"blockudoku": preload("res://scenes/blockudoku_game.tscn"),
	"charge_grid": preload("res://scenes/charge_grid_game.tscn"),
	"domino_weave": preload("res://scenes/domino_weave_game.tscn"),
	"aquarium": preload("res://scenes/aquarium_game.tscn"),
	"eclipse_grid": preload("res://scenes/eclipse_grid_game.tscn"),
	"number_path": preload("res://scenes/number_path_game.tscn"),
}

var _replays: ReplayStore
var _saves: SaveStore
var _stats: StatsStore
var _orig_save_path: String
var _orig_stats_path: String
var _orig_submission_enabled: bool
var _orig_sudoku_error_mode: Variant
var _orig_sudoku_input_mode: Variant


# ---------------------------------------------------------------------------
# Lightweight GameScreen harness for scene-tree-less and modal/focus tests
# ---------------------------------------------------------------------------

class NoopService:
	func register_state_provider(_cb: Callable) -> void: pass
	func unregister_state_provider(_cb: Callable) -> void: pass
	func register_user_action(_action: String, _meta: Dictionary = {}) -> void: pass
	func log_event(_name: String, _params: Dictionary = {}) -> void: pass
	func track(_key: String, _val: int = 1, _on_result := Callable()) -> void: pass
	func check_stats(_on_result := Callable()) -> void: pass
	func save_game(_id: String, _data: Dictionary, _mark: bool = false) -> void: pass
	func clear_save(_id: String) -> void: pass
	func has_saved_game(_id: String) -> bool: return false
	func load_game(_id: String) -> Dictionary: return {}
	func increment_counter(_cat: String, _key: String, _amt: int = 1) -> void: pass
	func play_select() -> void: pass
	func vibrate_light() -> void: pass
	func start_session(_id: String, _seed: int, _init_state: Dictionary, _settings: Dictionary = {}) -> String: return ""
	func resume_session(_game_mode: String, _data: Dictionary) -> bool: return false
	func active_frame_count() -> int: return 0
	func flush_active_replay() -> void: pass
	func save_replay(_completed: Dictionary) -> void: pass


class ShortcutTestScreen extends GameScreen:
	var initialized := true
	var completed := false
	var paused := false

	var undo_count := 0
	var redo_count := 0
	var pause_count := 0
	var hint_count := 0

	var undo_btn: Button
	var redo_btn: Button
	var pause_btn: Button
	var hint_btn: Button

	func _init() -> void:
		var noop := NoopService.new()
		super(noop, noop, noop, noop, noop, noop, noop, noop, noop)
		undo_btn = _make_button("UndoButton", func() -> void: undo_count += 1)
		redo_btn = _make_button("RedoButton", func() -> void: redo_count += 1)
		pause_btn = _make_button("PauseButton", func() -> void:
			pause_count += 1
			paused = not paused
		)
		hint_btn = _make_button("HintButton", func() -> void: hint_count += 1)

	func _make_button(btn_name: String, on_pressed: Callable) -> Button:
		var btn := Button.new()
		btn.name = btn_name
		btn.unique_name_in_owner = true
		add_child(btn)
		btn.owner = self
		btn.pressed.connect(on_pressed)
		return btn

	func _get_game_id() -> String:
		return "shortcut_test"

	func _get_save_adapter() -> GameSaveAdapter:
		return null

	func _is_initialized() -> bool:
		return initialized

	func _is_completed() -> bool:
		return completed

	func _should_tick_timer() -> bool:
		return initialized and not completed and not paused


# ---------------------------------------------------------------------------
# Lifecycle & input helpers
# ---------------------------------------------------------------------------

func before_each() -> void:
	_orig_save_path = GameSaveManager.save_path
	_orig_stats_path = GameStatsManager.save_path
	_orig_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "global_saves.cfg"
	GameStatsManager.save_path = ROOT + "global_stats.cfg"
	GameStatsManager.clear_all()

	_orig_sudoku_error_mode = GameRulesRegistry.get_rule("sudoku", "error_mode", "free")
	_orig_sudoku_input_mode = GameRulesRegistry.get_rule("sudoku", "input_mode", "cell_first")

	_replays = ReplayStore.new()
	_replays.active_replay_path = ROOT + "active.json"
	_replays.replays_dir = ROOT
	_replays.index_path = ROOT + "index.json"
	_replays.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replays)
	_saves = autofree(SaveStore.new())
	_saves.save_path = ROOT + "saves.cfg"
	_stats = autofree(StatsStore.new())
	_stats.save_path = ROOT + "stats.cfg"


func after_each() -> void:
	GameRulesRegistry.set_rule("sudoku", "error_mode", _orig_sudoku_error_mode)
	GameRulesRegistry.set_rule("sudoku", "input_mode", _orig_sudoku_input_mode)
	PlayerIdentity.leaderboard_data_enabled = _orig_submission_enabled
	GameStatsManager.clear_all()
	GameSaveManager.save_path = _orig_save_path
	GameStatsManager.save_path = _orig_stats_path
	GameStatsManager._load_all()
	var dir := DirAccess.open(ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(ROOT + filename)
		DirAccess.remove_absolute(ROOT)


func _key(
	keycode: Key,
	ctrl: bool = false,
	shift: bool = false,
	alt: bool = false,
	meta: bool = false,
	echo: bool = false,
	pressed: bool = true
) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	ev.meta_pressed = meta
	ev.echo = echo
	ev.pressed = pressed
	return ev


func _push_key(
	viewport: Viewport,
	keycode: Key,
	ctrl: bool = false,
	shift: bool = false,
	alt: bool = false,
	meta: bool = false,
	echo: bool = false
) -> void:
	viewport.push_input(_key(keycode, ctrl, shift, alt, meta, echo, true), true)


func _push_key_press_and_release(viewport: Viewport, keycode: Key) -> void:
	viewport.push_input(_key(keycode, false, false, false, false, false, true), true)
	viewport.push_input(_key(keycode, false, false, false, false, false, false), true)


func test_escape_uses_only_the_visible_menu_back_action() -> void:
	for path in [Scenes.PIPES_MENU, Scenes.SETTINGS, Scenes.THEME_EDITOR, Scenes.PIPES_STATS,
			Scenes.LEADERBOARD, Scenes.REPLAYS, Scenes.REPLAY_VIEWER, Scenes.COLLECTION_STATS, Scenes.ACHIEVEMENTS]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(390, 844)
		add_child_autofree(viewport)
		var page := load(path).instantiate() as Control
		viewport.add_child(page)
		var back := page.get_node("%BackButton") as Button
		for connection in back.pressed.get_connections():
			back.pressed.disconnect(connection.callable)
		var presses := [0]
		back.pressed.connect(func() -> void: presses[0] += 1)
		await wait_process_frames(2)
		_push_key(viewport, KEY_ESCAPE, true)
		_push_key(viewport, KEY_ESCAPE, false, false, false, false, true)
		back.disabled = true
		_push_key_press_and_release(viewport, KEY_ESCAPE)
		back.disabled = false
		page.hide()
		_push_key_press_and_release(viewport, KEY_ESCAPE)
		page.show()
		assert_eq(presses[0], 0, path)
		_push_key_press_and_release(viewport, KEY_ESCAPE)
		assert_eq(presses[0], 1, path)


func test_escape_dismisses_the_guide_before_the_menu_or_running_puzzle() -> void:
	for path in [Scenes.PIPES_MENU, Scenes.PIPES_GAME]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(390, 844)
		add_child_autofree(viewport)
		var page := load(path).instantiate() as Control
		viewport.add_child(page)
		if page is GameScreen:
			page.launch_practice(PuzzleCode.parse("PIPES-4C-42"), Scenes.GAME_PICKER)
			await wait_until(page._is_initialized, 4.0)
		var back := page.get_node("%BackButton") as Button
		for connection in back.pressed.get_connections():
			back.pressed.disconnect(connection.callable)
		watch_signals(back)
		var guide := MicroTutorial.present(page, "pipes", Callable(), false)
		await wait_process_frames(2)
		_push_key_press_and_release(viewport, KEY_ESCAPE)
		await wait_process_frames(2)
		assert_false(is_instance_valid(guide), path)
		assert_signal_not_emitted(back, "pressed")
		if page is GameScreen:
			assert_true(page._should_tick_timer(), "Closing a guide must not also pause the game")


func test_escape_cancels_only_the_current_carom_panel() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var menu := CaromOnlineMenu.new()
	viewport.add_child(menu)
	watch_signals(menu)
	menu._show_bot()
	_push_key_press_and_release(viewport, KEY_ESCAPE)
	assert_true(menu._lobby_view.visible)
	assert_signal_not_emitted(menu, "cancelled")
	menu._show_join()
	await wait_process_frames(2)
	_push_key_press_and_release(viewport, KEY_ESCAPE)
	assert_signal_emit_count(menu, "cancelled", 1)
	menu.hide()
	var overlay := load("res://carom/scenes/carom_connection_overlay.tscn").instantiate() as CaromConnectionOverlay
	viewport.add_child(overlay)
	watch_signals(overlay)
	overlay.show_status("waiting")
	_push_key_press_and_release(viewport, KEY_ESCAPE)
	assert_signal_emit_count(overlay, "back_requested", 1)
	assert_signal_emit_count(menu, "cancelled", 1)


func _mount_scene(game_id: String) -> GameScreen:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var scene: PackedScene = SCENES[game_id]
	var screen := scene.instantiate() as GameScreen
	screen._recorder = _replays
	screen._storage = _replays
	screen._saves = _saves
	screen._stats = _stats
	viewport.add_child(screen)
	if screen._save_adapter != null:
		screen._save_adapter._store = _saves
	screen.set_process(false)
	return screen


# ---------------------------------------------------------------------------
# Group A: GameScreen base shortcut unit tests
# ---------------------------------------------------------------------------

func test_gamescreen_unit_shortcuts_work_without_scene_tree() -> void:
	var screen: ShortcutTestScreen = autofree(ShortcutTestScreen.new())
	assert_null(screen.get_viewport(), "Harness should run without a scene tree")

	# Undo: Ctrl+Z, Cmd+Z (without Shift), and ui_undo autoremap
	screen._unhandled_key_input(_key(KEY_Z, true))
	screen._unhandled_key_input(_key(KEY_Z, false, false, false, true))
	var ui_undo := InputEventKey.new()
	ui_undo.keycode = KEY_Z
	ui_undo.pressed = true
	ui_undo.command_or_control_autoremap = true
	screen._unhandled_key_input(ui_undo)
	assert_eq(screen.undo_count, 3)

	# Redo: Ctrl+Y, Cmd+Y, Ctrl+Shift+Z, Cmd+Shift+Z, and ui_redo autoremap (must not trigger Undo)
	screen._unhandled_key_input(_key(KEY_Y, true))
	screen._unhandled_key_input(_key(KEY_Y, false, false, false, true))
	screen._unhandled_key_input(_key(KEY_Z, true, true))
	screen._unhandled_key_input(_key(KEY_Z, false, true, false, true))
	var ui_redo := InputEventKey.new()
	ui_redo.keycode = KEY_Z
	ui_redo.shift_pressed = true
	ui_redo.pressed = true
	ui_redo.command_or_control_autoremap = true
	screen._unhandled_key_input(ui_redo)
	assert_eq(screen.redo_count, 5)
	assert_eq(screen.undo_count, 3, "Ctrl/Cmd+Shift+Z must not fire Undo")

	# Key repeats (echo): allowed for Undo/Redo, ignored for Pause/Hint
	screen._unhandled_key_input(_key(KEY_Z, true, false, false, false, true))
	screen._unhandled_key_input(_key(KEY_Y, true, false, false, false, true))
	assert_eq(screen.undo_count, 4)
	assert_eq(screen.redo_count, 6)
	screen._unhandled_key_input(_key(KEY_P, false, false, false, false, true))
	screen._unhandled_key_input(_key(KEY_ESCAPE, false, false, false, false, true))
	screen._unhandled_key_input(_key(KEY_H, false, false, false, false, true))
	assert_eq(screen.pause_count, 0)
	assert_eq(screen.hint_count, 0)

	# Hint: plain H only (modifiers rejected)
	screen._unhandled_key_input(_key(KEY_H))
	screen._unhandled_key_input(_key(KEY_H, true))
	screen._unhandled_key_input(_key(KEY_H, false, true))
	screen._unhandled_key_input(_key(KEY_H, false, false, true))
	assert_eq(screen.hint_count, 1)

	# Pause / Resume: plain P and plain Escape (modifiers rejected)
	screen._unhandled_key_input(_key(KEY_P, true))
	screen._unhandled_key_input(_key(KEY_P, false, true))
	screen._unhandled_key_input(_key(KEY_ESCAPE, true))
	assert_eq(screen.pause_count, 0)
	screen._unhandled_key_input(_key(KEY_P))
	assert_true(screen.paused)
	assert_eq(screen.pause_count, 1)
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	assert_false(screen.paused)
	assert_eq(screen.pause_count, 2)

	# Key release events must never trigger shortcuts
	screen._unhandled_key_input(_key(KEY_Z, true, false, false, false, false, false))
	screen._unhandled_key_input(_key(KEY_Y, true, false, false, false, false, false))
	screen._unhandled_key_input(_key(KEY_P, false, false, false, false, false, false))
	screen._unhandled_key_input(_key(KEY_H, false, false, false, false, false, false))
	assert_eq(screen.undo_count, 4)
	assert_eq(screen.redo_count, 6)
	assert_eq(screen.pause_count, 2)
	assert_eq(screen.hint_count, 1)


func test_gamescreen_respects_uninitialized_completed_paused_disabled_and_hidden() -> void:
	var screen: ShortcutTestScreen = autofree(ShortcutTestScreen.new())

	# Uninitialized blocks everything
	screen.initialized = false
	for ev in [_key(KEY_Z, true), _key(KEY_Y, true), _key(KEY_P), _key(KEY_ESCAPE), _key(KEY_H)]:
		screen._unhandled_key_input(ev)
	assert_eq(screen.undo_count + screen.redo_count + screen.pause_count + screen.hint_count, 0)
	screen.initialized = true

	# Completed blocks everything
	screen.completed = true
	for ev in [_key(KEY_Z, true), _key(KEY_Y, true), _key(KEY_P), _key(KEY_ESCAPE), _key(KEY_H)]:
		screen._unhandled_key_input(ev)
	assert_eq(screen.undo_count + screen.redo_count + screen.pause_count + screen.hint_count, 0)
	screen.completed = false

	# Paused blocks Undo/Redo/Hint even if buttons are enabled, while P/Escape unpauses
	screen.paused = true
	screen._unhandled_key_input(_key(KEY_Z, true))
	screen._unhandled_key_input(_key(KEY_Y, true))
	screen._unhandled_key_input(_key(KEY_Z, true, true))
	screen._unhandled_key_input(_key(KEY_H))
	assert_eq(screen.undo_count, 0)
	assert_eq(screen.redo_count, 0)
	assert_eq(screen.hint_count, 0)
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	assert_false(screen.paused)
	assert_eq(screen.pause_count, 1)

	# Disabled buttons are skipped
	screen.undo_btn.disabled = true
	screen.redo_btn.disabled = true
	screen.pause_btn.disabled = true
	screen.hint_btn.disabled = true
	for ev in [_key(KEY_Z, true), _key(KEY_Y, true), _key(KEY_P), _key(KEY_H)]:
		screen._unhandled_key_input(ev)
	assert_eq(screen.undo_count, 0)
	assert_eq(screen.redo_count, 0)
	assert_eq(screen.pause_count, 1)
	assert_eq(screen.hint_count, 0)
	screen.undo_btn.disabled = false
	screen.redo_btn.disabled = false
	screen.pause_btn.disabled = false
	screen.hint_btn.disabled = false

	# Hidden buttons are skipped
	screen.pause_btn.visible = false
	screen.hint_btn.visible = false
	screen._unhandled_key_input(_key(KEY_P))
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	screen._unhandled_key_input(_key(KEY_H))
	assert_eq(screen.pause_count, 1)
	assert_eq(screen.hint_count, 0)
	screen.pause_btn.visible = true
	screen.hint_btn.visible = true

	# Hidden screen skips everything
	screen.visible = false
	screen._unhandled_key_input(_key(KEY_Z, true))
	screen._unhandled_key_input(_key(KEY_P))
	assert_eq(screen.undo_count, 0)
	assert_eq(screen.pause_count, 1)


func test_gamescreen_blocks_shortcuts_when_modal_window_or_popup_visible() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var screen := ShortcutTestScreen.new()
	viewport.add_child(screen)

	# Visible AcceptDialog blocks Escape, P, H, Undo, Redo
	var dialog := AcceptDialog.new()
	screen.add_child(dialog)
	dialog.visible = true
	for ev in [_key(KEY_ESCAPE), _key(KEY_P), _key(KEY_H), _key(KEY_Z, true), _key(KEY_Y, true)]:
		screen._unhandled_key_input(ev)
		assert_false(viewport.is_input_handled(), "Shortcuts must not mark input handled while modal is open")
	assert_eq(screen.pause_count, 0)
	assert_eq(screen.hint_count, 0)
	assert_eq(screen.undo_count, 0)
	assert_eq(screen.redo_count, 0)

	# Hiding the dialog re-enables Escape and shortcuts
	dialog.visible = false
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	assert_true(screen.paused)
	assert_eq(screen.pause_count, 1)
	dialog.queue_free()

	# Visible PopupPanel also blocks shortcuts
	var popup := PopupPanel.new()
	screen.add_child(popup)
	popup.visible = true
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	screen._unhandled_key_input(_key(KEY_P))
	assert_true(screen.paused, "Popup must prevent Escape/P from toggling pause")
	assert_eq(screen.pause_count, 1)
	popup.queue_free()
	await wait_process_frames(1)

	screen._unhandled_key_input(_key(KEY_P))
	assert_false(screen.paused)
	assert_eq(screen.pause_count, 2)


func test_gamescreen_blocks_shortcuts_when_text_input_focused() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var screen := ShortcutTestScreen.new()
	viewport.add_child(screen)

	var line_edit := LineEdit.new()
	screen.add_child(line_edit)
	line_edit.grab_focus()
	assert_same(viewport.gui_get_focus_owner(), line_edit)
	for ev in [_key(KEY_Z, true), _key(KEY_Y, true), _key(KEY_P), _key(KEY_ESCAPE), _key(KEY_H)]:
		screen._unhandled_key_input(ev)
	assert_eq(screen.undo_count + screen.redo_count + screen.pause_count + screen.hint_count, 0)

	var text_edit := TextEdit.new()
	screen.add_child(text_edit)
	text_edit.grab_focus()
	assert_same(viewport.gui_get_focus_owner(), text_edit)
	for ev in [_key(KEY_Z, true), _key(KEY_Z, true, true), _key(KEY_P), _key(KEY_ESCAPE), _key(KEY_H)]:
		screen._unhandled_key_input(ev)
	assert_eq(screen.undo_count + screen.redo_count + screen.pause_count + screen.hint_count, 0)

	text_edit.release_focus()
	screen._unhandled_key_input(_key(KEY_H))
	assert_eq(screen.hint_count, 1)


# ---------------------------------------------------------------------------
# Group B: Puzzle screen integration tests
# ---------------------------------------------------------------------------

func test_sudoku_shortcuts_preserve_existing_keys_and_add_unified_controls() -> void:
	GameRulesRegistry.set_rule("sudoku", "error_mode", "free")
	GameRulesRegistry.set_rule("sudoku", "input_mode", "cell_first")

	var screen := _mount_scene("sudoku")
	screen.start_new_game(0)
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	var empty_idx := -1
	for i in screen.logic.grid_cells:
		if screen.logic.puzzle[i] == 0:
			empty_idx = i
			break
	assert_gte(empty_idx, 0)
	var digit: int = screen.logic.solution[empty_idx]

	# Existing 1-9 / numpad number entry and Backspace / Delete erase
	screen._on_cell_selected(empty_idx)
	_push_key(viewport, KEY_0 + digit)
	assert_eq(screen.logic.current_grid[empty_idx], digit, "Number key should place digit")
	_push_key(viewport, KEY_BACKSPACE)
	assert_eq(screen.logic.current_grid[empty_idx], 0, "Backspace should erase cell")
	_push_key(viewport, KEY_KP_0 + digit)
	assert_eq(screen.logic.current_grid[empty_idx], digit, "Numpad key should place digit")
	_push_key(viewport, KEY_DELETE)
	assert_eq(screen.logic.current_grid[empty_idx], 0, "Delete should erase cell")

	# Undo (Ctrl+Z) & Redo (Ctrl+Y and Ctrl+Shift+Z)
	_push_key(viewport, KEY_0 + digit)
	assert_eq(screen.logic.current_grid[empty_idx], digit)
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.current_grid[empty_idx], 0, "Ctrl+Z should undo")
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.current_grid[empty_idx], digit, "Ctrl+Y should redo")
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.current_grid[empty_idx], 0)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.current_grid[empty_idx], digit, "Ctrl+Shift+Z should redo")

	# N toggles notes mode
	assert_false(screen.notes_mode)
	_push_key(viewport, KEY_N)
	assert_true(screen.notes_mode, "N should enable notes mode")
	assert_true(screen.notes_button.button_pressed)
	_push_key(viewport, KEY_N)
	assert_false(screen.notes_mode, "N should disable notes mode")

	# H applies hint once, then respects disabled hint button
	assert_eq(screen.logic.hints_used, 0)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.hints_used, 1, "H should trigger hint")
	assert_true(screen.hint_button.disabled)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.hints_used, 1, "Disabled hint button should ignore H")

	# P pauses; Undo/Redo/Notes/digits ignored while paused; Escape unpauses
	var filled_before_pause: int = screen.logic.count_filled_cells()
	_push_key(viewport, KEY_P)
	assert_true(screen.is_paused, "P should pause")
	assert_false(screen.board.visible)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_N)
	_push_key(viewport, KEY_BACKSPACE)
	assert_eq(screen.logic.count_filled_cells(), filled_before_pause, "Paused state must ignore board edits/undo")
	assert_false(screen.notes_mode, "Paused state must ignore N")
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen.is_paused, "Escape should unpause when no modal is open")
	assert_true(screen.board.visible)

	# Open HowToPlay (GameDialog) prevents Escape from toggling pause
	screen._show_help()
	await wait_process_frames(1)
	screen._unhandled_key_input(_key(KEY_ESCAPE))
	assert_false(screen.is_paused, "Escape must not toggle pause while a dialog is visible")
	for child in screen.get_children():
		if child is Window:
			child.queue_free()
	await wait_process_frames(1)

	# Existing Ctrl+Shift+Q cheat shortcut remains intact
	assert_false(screen._cheat_active)
	_push_key(viewport, KEY_Q, true, true)
	assert_true(screen._cheat_active, "Ctrl+Shift+Q should toggle Sudoku cheat on")
	_push_key(viewport, KEY_Q, true, true)
	assert_false(screen._cheat_active, "Ctrl+Shift+Q should toggle Sudoku cheat off")

	# Completed state blocks shortcuts (including Pause/Notes/Undo)
	screen.logic.is_completed = true
	_push_key(viewport, KEY_P)
	_push_key(viewport, KEY_ESCAPE)
	_push_key(viewport, KEY_N)
	_push_key(viewport, KEY_Z, true)
	assert_false(screen.is_paused)
	assert_false(screen.notes_mode)
	assert_eq(screen.logic.current_grid[empty_idx], digit)


func test_shikaku_shortcuts_preserve_cheat_and_support_unified_controls() -> void:
	var screen := _mount_scene("shikaku")
	var model := ShikakuLogic.new()
	model.init_new_game(5, 5, 42)
	screen.resume_game(model.serialize())
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	# Hint, Undo, Redo (Ctrl+Y and Ctrl+Shift+Z)
	assert_eq(screen.logic.placed_rects.size(), 0)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.placed_rects.size(), 1, "H should apply a Shikaku hint")
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.placed_rects.size(), 0, "Ctrl+Z should undo")
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.placed_rects.size(), 1, "Ctrl+Y should redo")
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.placed_rects.size(), 0)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.placed_rects.size(), 1, "Ctrl+Shift+Z should redo")

	# Pause / Resume & paused guard
	_push_key(viewport, KEY_P)
	assert_true(screen.is_paused)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.placed_rects.size(), 1)
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen.is_paused)

	# Existing Ctrl+Shift+Q cheat preserved
	assert_false(screen._cheat_active)
	_push_key(viewport, KEY_Q, true, true)
	assert_true(screen._cheat_active)
	_push_key(viewport, KEY_Q, true, true)
	assert_false(screen._cheat_active)


func test_crown_grid_shortcuts() -> void:
	var screen := _mount_scene("crown_grid")
	var gen := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 42)
	var model := CrownGridLogic.new()
	model.init_new_game(gen["size"], gen["regions"], gen["solution"])
	var save := model.serialize()
	save["tier"] = CrownGridGenerator.TIER_EASY
	screen.resume_game(save)
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	# Hint
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.hints_used, 1, "H should apply a Crown Grid hint")

	# Tap cell to create an undoable move, then Undo / Redo
	var target_cell := Vector2i(0, 0)
	for r in screen.logic.size:
		for c in screen.logic.size:
			if screen.logic.get_cell(c, r) == CrownGridLogic.CELL_EMPTY:
				target_cell = Vector2i(c, r)
				break
	screen._on_cell_tapped(target_cell)
	var state_after_tap: int = screen.logic.get_cell(target_cell.x, target_cell.y)
	assert_ne(state_after_tap, CrownGridLogic.CELL_EMPTY)

	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.get_cell(target_cell.x, target_cell.y), CrownGridLogic.CELL_EMPTY)
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.get_cell(target_cell.x, target_cell.y), state_after_tap)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.get_cell(target_cell.x, target_cell.y), state_after_tap)

	# Pause / Resume
	_push_key(viewport, KEY_P)
	assert_true(screen._is_paused)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.get_cell(target_cell.x, target_cell.y), state_after_tap)
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen._is_paused)

	# Inspect mode disables undo/redo/hint buttons -> shortcuts no-op
	screen.inspect_button.button_pressed = true
	screen._on_inspect_toggled(true)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.get_cell(target_cell.x, target_cell.y), state_after_tap)
	assert_eq(screen.logic.hints_used, 1)


func test_akari_shortcuts() -> void:
	var screen := _mount_scene("akari")
	var puzzle := AkariGenerator.generate(5, 42)
	var model := AkariLogic.new(puzzle)
	screen.resume_game(model.serialize())
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.hints_used, 1)
	var lit_after_hint: int = screen.logic.lit_count
	assert_gt(lit_after_hint, 0)

	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.lit_count, 0)
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.lit_count, lit_after_hint)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.lit_count, lit_after_hint)

	_push_key(viewport, KEY_P)
	assert_true(screen.is_paused)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.lit_count, lit_after_hint)
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen.is_paused)


func test_blockudoku_shortcuts_respect_hidden_pause_and_hint() -> void:
	var screen := _mount_scene("blockudoku")
	screen.start_new_game()
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	assert_false(screen.get_node("%PauseButton").visible)
	assert_false(screen.get_node("%HintButton").visible)

	# Hidden Pause/Hint cleanly no-op without marking input handled
	for code in [KEY_P, KEY_ESCAPE, KEY_H]:
		screen._unhandled_key_input(_key(code))
		assert_false(viewport.is_input_handled())

	# Place the first available block in a valid cell and commit move
	var shape: Array = screen.logic.available_blocks[0]
	var placed := false
	for y in BlockudokuBoard.GRID_SIZE:
		for x in BlockudokuBoard.GRID_SIZE:
			var res: BlockudokuLogic.PlaceResult = screen.logic.try_place(
				0, Vector2i(x, y), screen.board.get_state(), {"rng_state": screen._rng.state}
			)
			if res.valid:
				screen.board.place_block(shape, x, y, BlockudokuShapes.get_shape_color(shape))
				screen.logic.commit_move(screen.board.get_state(), {"rng_state": screen._rng.state})
				screen._update_score_display()
				screen._update_undo_redo_buttons()
				placed = true
				break
		if placed:
			break
	assert_true(placed)
	var score_after_place: int = screen.logic.score
	assert_gt(score_after_place, 0)

	# Undo / Redo shortcuts work
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.score, 0, "Ctrl+Z should undo Blockudoku placement")
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.score, score_after_place, "Ctrl+Y should redo Blockudoku placement")
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.score, 0)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.score, score_after_place, "Ctrl+Shift+Z should redo Blockudoku placement")

	# Active drag blocks Ctrl+Z
	screen._dragging = true
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.score, score_after_place, "Ctrl+Z must not undo mid-drag")
	screen._dragging = false


func test_charge_grid_shortcuts() -> void:
	var screen := _mount_scene("charge_grid")
	screen.start_new_game(0, 42)
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	# H previews hint, H again hides hint
	assert_false(screen.board.showing_hint)
	_push_key(viewport, KEY_H)
	assert_true(screen.board.showing_hint, "H should show Charge Grid hint preview")
	assert_eq(screen.logic.hints_used, 1)

	# Apply the hinted move, then Undo / Redo
	screen._on_play_hint()
	var after_move: Array = screen.logic.values.duplicate()
	assert_ne(after_move, screen.logic.initial)
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.values, screen.logic.initial)
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.values, after_move)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.values, after_move)

	# Pause / Resume
	_push_key(viewport, KEY_P)
	assert_true(screen.is_paused)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.values, after_move)
	assert_false(screen.board.showing_hint)
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen.is_paused)


func test_domino_weave_shortcuts_and_rotate_r() -> void:
	var screen := _mount_scene("domino_weave")
	screen.resume_game({
		"size": 7, "random_seed": 42, "hints_used": 0, "undo": [], "redo": [],
		"pieces": [[0, 0], [4, 5], [3, 4], [3, 6], [1, 1], [2, 5], [5, 5]],
		"placements": [[-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1]],
		"clues": [
			{"cells": [4, 9], "kind": "free", "target": 0},
			{"cells": [10, 15], "kind": "distinct", "target": 0},
			{"cells": [13], "kind": "more", "target": 4},
			{"cells": [2, 3], "kind": "sum", "target": 4},
			{"cells": [1], "kind": "sum", "target": 4},
			{"cells": [14], "kind": "less", "target": 3},
			{"cells": [16], "kind": "less", "target": 5},
			{"cells": [11, 12], "kind": "sum", "target": 3},
			{"cells": [17, 18], "kind": "sum", "target": 5},
		],
	})
	await wait_process_frames(2)
	var viewport := screen.get_viewport()

	# R rotates selected tray tile once via viewport (no double-rotate) and direct _unhandled_key_input
	screen.board.select_tile(2)
	assert_false(screen.board.vertical)
	_push_key_press_and_release(viewport, KEY_R)
	await wait_process_frames(1)
	assert_true(screen.board.vertical, "R via viewport should rotate selected tile once")
	screen._unhandled_key_input(_key(KEY_R))
	assert_false(screen.board.vertical, "R via _unhandled_key_input should rotate selected tile once")

	# Hint, Undo, Redo (Ctrl+Y and Ctrl+Shift+Z)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.placed_count, 1)
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_Z, true)
	assert_eq(screen.logic.placed_count, 0)
	_push_key(viewport, KEY_Y, true)
	assert_eq(screen.logic.placed_count, 1)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_Z, true, true)
	assert_eq(screen.logic.placed_count, 1)

	# Pause blocks R/Undo/Hint; Escape unpauses
	_push_key(viewport, KEY_P)
	assert_true(screen.is_paused)
	_push_key(viewport, KEY_Z, true)
	_push_key(viewport, KEY_H)
	assert_eq(screen.logic.placed_count, 1)
	assert_eq(screen.logic.hints_used, 1)
	_push_key(viewport, KEY_ESCAPE)
	assert_false(screen.is_paused)


func test_aquarium_eclipse_grid_and_number_path_shortcuts() -> void:
	# Aquarium: H triggers a hint; Undo/Redo/Pause work and H is ignored while paused
	var aq := _mount_scene("aquarium")
	aq.start_new_game(5, 42)
	await wait_process_frames(2)
	var aq_vp := aq.get_viewport()
	assert_true(aq.get_node("%HintButton").visible)
	_push_key(aq_vp, KEY_H)
	assert_eq(aq.logic.hints_used, 1)
	assert_true(aq.logic.history.can_undo())
	var levels_after_hint: Array = aq.logic.levels.duplicate()
	_push_key(aq_vp, KEY_Z, true)
	assert_false(aq.logic.history.can_undo())
	_push_key(aq_vp, KEY_Y, true)
	assert_eq(aq.logic.levels, levels_after_hint)
	_push_key(aq_vp, KEY_P)
	assert_true(aq.is_paused)
	_push_key(aq_vp, KEY_H)
	assert_eq(aq.logic.hints_used, 1)
	_push_key(aq_vp, KEY_ESCAPE)
	assert_false(aq.is_paused)

	# Eclipse Grid: H, Ctrl+Z, Ctrl+Y, Ctrl+Shift+Z, P, Escape
	var eg := _mount_scene("eclipse_grid")
	eg.start_new_game(4)
	await wait_process_frames(2)
	var eg_vp := eg.get_viewport()
	_push_key(eg_vp, KEY_H)
	assert_eq(eg.logic.hints_used, 1)
	var eg_cells: Array = eg.logic.cells.duplicate()
	_push_key(eg_vp, KEY_Z, true)
	assert_ne(eg.logic.cells, eg_cells)
	_push_key(eg_vp, KEY_Z, true, true)
	assert_eq(eg.logic.cells, eg_cells)
	_push_key(eg_vp, KEY_P)
	assert_true(eg.is_paused)
	_push_key(eg_vp, KEY_ESCAPE)
	assert_false(eg.is_paused)

	# Number Path: H, Ctrl+Z, Ctrl+Y, Ctrl+Shift+Z, P, Escape
	var np := _mount_scene("number_path")
	var np_gen := NumberPathGenerator.generate(NumberPathLogic.TIER_EASY, 100)
	var np_model := NumberPathLogic.new()
	np_model.init_new_game(np_gen["width"], np_gen["height"], NumberPathLogic.TIER_EASY, 100, np_gen)
	np.resume_game(np_model.serialize())
	await wait_process_frames(2)
	var np_vp := np.get_viewport()
	var initial_len: int = np.logic.current_path.size()
	_push_key(np_vp, KEY_H)
	assert_eq(np.logic.hints_used, 1)
	assert_gt(np.logic.current_path.size(), initial_len)
	var hinted_len: int = np.logic.current_path.size()
	_push_key(np_vp, KEY_Z, true)
	assert_eq(np.logic.current_path.size(), initial_len)
	_push_key(np_vp, KEY_Y, true)
	assert_eq(np.logic.current_path.size(), hinted_len)
	_push_key(np_vp, KEY_Z, true)
	_push_key(np_vp, KEY_Z, true, true)
	assert_eq(np.logic.current_path.size(), hinted_len)
	_push_key(np_vp, KEY_P)
	assert_true(np.is_paused)
	_push_key(np_vp, KEY_ESCAPE)
	assert_false(np.is_paused)
