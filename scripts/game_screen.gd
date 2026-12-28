extends Control
class_name GameScreen

const TimeFormat := preload("res://scripts/utils/time_format.gd")

## Base class for all Game Screens in the Collection.
## Handles the shared lifecycle ceremony: crash reporting, settings navigation,
## theme, safe area, help button, session persistence, replay, and analytics.
## Subclasses override virtual methods to provide game-specific behavior.
##
## Session ceremony is centralised in begin_session(). Subclasses call
## begin_session() (new game) or begin_session(saved_data) (resume) and
## implement the hooks below.
##
## All platform-service autoload calls (replay, crash, analytics, stats, save,
## sound, haptics) go through protected dependency variables rather than
## directly to the autoloads. Pass mock objects to _init() for unit testing —
## no scene tree needed.


# --- Injected dependencies (default to global autoloads) ---
# _recorder and _storage both default to ReplaySystem (merged autoload).
# _sound and _haptic both default to FeedbackManager (merged autoload).
# They remain separate parameters so unit tests can inject fine-grained mocks
# for recording behaviour vs. persistence, and sound vs. haptic, independently.

var _recorder: Object
var _storage: Object
var _crash: Object
var _analytics: Object
var _achievements: Object
var _saves: Object
var _stats: Object
var _sound: Object
var _haptic: Object


func _init(
	p_recorder: Object = null,
	p_storage: Object = null,
	p_crash: Object = null,
	p_analytics: Object = null,
	p_achievements: Object = null,
	p_saves: Object = null,
	p_stats: Object = null,
	p_sound: Object = null,
	p_haptic: Object = null
) -> void:
	_recorder = p_recorder if p_recorder != null else ReplaySystem
	_storage = p_storage if p_storage != null else ReplaySystem
	_crash = p_crash if p_crash != null else CrashCollector
	_analytics = p_analytics if p_analytics != null else AnalyticsManager
	_achievements = p_achievements if p_achievements != null else AchievementEngine
	_saves = p_saves if p_saves != null else GameSaveManager
	_stats = p_stats if p_stats != null else GameStatsManager
	_sound = p_sound if p_sound != null else FeedbackManager
	_haptic = p_haptic if p_haptic != null else FeedbackManager


# --- Session state (owned by base) ---

var elapsed_time: float = 0.0
var random_seed: int = 0
var replay_id: String = ""
var _generator_version := 1

var _practice_code: PuzzleCode
var _practice_origin := ""
var _practice_position: Dictionary = {}
var _launch_seed: int:
	get: return _practice_code.seed_value if _practice_code else -1

# Cached save adapter — set in _ready() via _get_save_adapter().
# null for games that have not yet migrated to the adapter contract.
var _save_adapter: GameSaveAdapter = null

## Set by a subclass before _try_auto_resume fires to prevent a deferred
## auto-resume from overwriting an explicit (failed) launch state.
## Typically set in _setup_game() when generation fails.
var _suppress_auto_resume: bool = false
var _last_displayed_second: int = -1
var _timer_started: bool = false
var _interrupting := false

@onready var timer_label: Label = get_node_or_null("%TimerLabel") as Label


# --- Virtual methods (lifecycle / serialisation) ---

## Return the game_id used for saves, stats, analytics, replay.
func _get_game_id() -> String:
	return ""


## Return the scene path for this game screen (used for settings return).
func _get_scene_path() -> String:
	return ""


## Serialize the current game state for saving.
func _serialize_state() -> Dictionary:
	return {}


## Restore game state from a saved Dictionary.
func _deserialize_state(_data: Dictionary) -> void:
	pass


## Start a new game with the provided launch parameters.
## Called by GameMenu after the scene is added to the tree.
## Subclasses implement this to extract the relevant fields from params
## (e.g. params.option_value for difficulty or grid size) and call begin_session().
func launch(_params: LaunchParams) -> void:
	pass


func _launch_version(option: int, rules := 0) -> int:
	if _practice_code:
		return _practice_code.generator_version
	return PuzzleCode.current_version(_get_game_id(), option, rules)


func launch_practice(code: PuzzleCode, origin: String, replay_position: Dictionary = {}) -> void:
	if not code.can_play() or code.entry.id != _get_game_id():
		push_error("Puzzle code does not match this game")
		return
	_suppress_auto_resume = true
	_practice_code = code
	_practice_origin = origin
	_practice_position = replay_position.duplicate(true)
	PuzzleCodeDialog.mark_practice(self, not _practice_position.is_empty())
	if not _practice_position.is_empty():
		_practice_position["random_seed"] = code.seed_value
		_restart_practice()
		return
	var params := code.entry.menu_config.build_launch_params(code.option)
	params.rule_set = code.rules
	launch(params)


func _restart_practice() -> void:
	if _practice_position.is_empty():
		_practice_code.play(_practice_origin)
	else:
		_deserialize_state(_practice_position.duplicate(true))


func _leave_practice() -> void:
	if _practice_position.is_empty():
		SceneTransition.navigate(_practice_origin)
	else:
		SceneTransition.pop()


func puzzle_code() -> PuzzleCode:
	if _practice_code:
		return _practice_code
	if not _is_initialized() or not PuzzleCode.supports(GameRegistry.get_entry(_get_game_id())):
		return null
	return PuzzleCode.from_state(_get_game_id(), _serialize_state())


## Return true if the game has been explicitly initialized (from menu).
## Used to decide whether auto-resume should fire.
func _is_initialized() -> bool:
	return false


## Return true if the game is completed (don't save completed games).
func _is_completed() -> bool:
	return false


## Return crash state dictionary for CrashCollector.
func _get_crash_state() -> Dictionary:
	return {"game": _get_game_id()}


## Return the help topic string for HowToPlay.
func _get_help_topic() -> String:
	return _get_game_id()


## Return a GameSaveAdapter for this game, or null to fall back to direct
## GameSaveManager calls. Defaults to resolving the adapter registered for
## _get_game_id() in GameRegistry; override only for custom construction.
func _get_save_adapter() -> GameSaveAdapter:
	return GameRegistry.create_save_adapter(_get_game_id())


## Called after the base lifecycle setup is complete.
## Subclass should wire its own buttons and signals here.
func _on_game_screen_ready() -> void:
	pass


## Apply visual theme. Called on ready and on theme changes.
func _apply_game_theme() -> void:
	pass


# --- Virtual methods (session ceremony hooks) ---

## Return the board / puzzle state dict for the replay session header.
## Called after _setup_game(), so game state is fully initialised.
func _get_initial_state() -> Dictionary:
	return {}


## Return a snapshot of relevant settings for the replay session header.
## Called after _setup_game(), so game state is fully initialised.
func _get_settings_snapshot() -> Dictionary:
	return {}


## Perform the game-specific board initialisation for a new or resumed session.
## Called by begin_session() after elapsed_time, random_seed, and replay_id are set.
## saved_data is empty for a new game, or the full save dict for a resume.
func _setup_game(_saved_data: Dictionary) -> void:
	pass


## Increment game-specific play-count statistics. Called only for new games.
func _increment_stats() -> void:
	pass


## Return event parameters for the "game_started" analytics event.
## Called only for new games.
func _get_analytics_params() -> Dictionary:
	return {}


## Return extra metadata for the crash action registered on start_new_game.
func _get_start_crash_params() -> Dictionary:
	return {}


## Return extra metadata for the crash action registered on resume_game.
func _get_resume_crash_params(_saved_data: Dictionary) -> Dictionary:
	return {}


## Return true while gameplay is active (unpaused, uncompleted). Subclasses
## also use this to gate player actions; actual clock advancement additionally
## waits for the first player move unless _wait_for_first_move() is overridden.
func _should_tick_timer() -> bool:
	return true


## Settle screen-owned input before the app backgrounds or Settings detaches us.
func _finish_interaction() -> void:
	pass


## The same toggle used by this Game's Pause/Resume button.
func _on_pause() -> void:
	pass


## Return true when elapsed_time should hold at 00:00 until the player makes
## their first move (or resumes a session with prior elapsed time).
func _wait_for_first_move() -> bool:
	return true


## Return true once the session clock has been started.
func is_timer_started() -> bool:
	return _timer_started


## Start advancing elapsed_time after the player's first move.
func start_timer() -> void:
	if _is_initialized() and not _is_completed():
		_timer_started = true


func _on_game_move_made(game_id: String, _move_data: Dictionary) -> void:
	if game_id == _get_game_id():
		start_timer()


## A previous regular game may still own the global replay recorder.
func _emit_move(data: Dictionary) -> void:
	if _practice_code:
		start_timer()
	else:
		GameEvents.move_made.emit(_get_game_id(), data)


func _record_input(event_type: String, payload: Dictionary) -> void:
	if not _practice_code:
		_recorder.record_input(elapsed_time, event_type, payload)


func _log_game_over(data: Dictionary) -> void:
	if not _practice_code:
		_analytics.log_event("game_over", data)


## Return the difficulty level for the game_started domain event.
## Override in game screens with explicit difficulty (e.g. Sudoku).
## Returns -1 for games without an explicit difficulty level.
func _get_difficulty() -> int:
	return -1


# --- Lifecycle ---

func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_FOCUS_OUT and what != NOTIFICATION_APPLICATION_PAUSED:
		return
	if not is_node_ready() or is_queued_for_deletion() or not _is_initialized() \
			or _is_completed() or not _should_tick_timer():
		return
	# Always settle gestures. Only coalesce their saves when auto-pause
	# will write a final snapshot after the board has settled.
	_interrupting = PlatformSettings.pause_on_app_switch
	_finish_interaction()
	var pause := _interrupting and _timer_started and not _is_completed()
	if pause:
		_on_pause()
	_interrupting = false
	if pause:
		_save_current_state()


func _enter_tree() -> void:
	if is_instance_valid(PlatformSettings) and not PlatformSettings.settings_changed.is_connected(_sync_timer_visibility):
		PlatformSettings.settings_changed.connect(_sync_timer_visibility)
	if is_instance_valid(GameEvents) and not GameEvents.move_made.is_connected(_on_game_move_made):
		GameEvents.move_made.connect(_on_game_move_made)
	if is_node_ready():
		_sync_timer_visibility()


func _ready() -> void:
	# Cache the save adapter (null for games not yet using the adapter contract)
	_save_adapter = _get_save_adapter()

	# Crash reporting
	_crash.register_state_provider(_get_crash_state)
	_crash.register_user_action("%s_screen_opened" % _get_game_id())

	# Settings button
	var settings_btn := _find_settings_button()
	if settings_btn:
		settings_btn.pressed.connect(_on_settings_pressed)

	# Help button
	_setup_help_button()

	# Theme
	AppTheme.bind_theme_changed(self, _apply_game_theme)

	# Timer visibility (updated reactively on settings_changed / tree re-entry)
	_sync_timer_visibility()

	# Let subclass do its own setup
	_on_game_screen_ready()
	var paused := get_node_or_null("%Paused") as Label
	if paused:
		paused.visibility_changed.connect(_update_pause_code.bind(paused))

	# Auto-resume (deferred so subclass _ready and explicit init can happen first)
	_try_auto_resume.call_deferred()


func _exit_tree() -> void:
	_crash.unregister_state_provider(_get_crash_state)
	if is_instance_valid(PlatformSettings) and PlatformSettings.settings_changed.is_connected(_sync_timer_visibility):
		PlatformSettings.settings_changed.disconnect(_sync_timer_visibility)
	if is_instance_valid(GameEvents) and GameEvents.move_made.is_connected(_on_game_move_made):
		GameEvents.move_made.disconnect(_on_game_move_made)


func _process(delta: float) -> void:
	if _should_tick_timer() and (_timer_started or not _wait_for_first_move()):
		elapsed_time += delta
		_update_timer_display()


# --- Keyboard shortcuts ---

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	if not _can_handle_shortcuts():
		return

	var key := event as InputEventKey
	var handled := false
	if _is_redo_shortcut(key):
		if not _is_shortcut_paused():
			handled = _handle_shortcut_redo()
	elif _is_undo_shortcut(key):
		if not _is_shortcut_paused():
			handled = _handle_shortcut_undo()
	elif not key.echo and _has_no_modifiers(key):
		var code := _effective_keycode(key)
		if code == KEY_P or code == KEY_ESCAPE:
			handled = _handle_shortcut_pause()
		elif code == KEY_H:
			if not _is_shortcut_paused():
				handled = _handle_shortcut_hint()

	if handled:
		_mark_input_handled()


## Return true while gameplay is paused (blocks Undo/Redo/Hint shortcuts
## while still allowing Pause/Resume).
func _is_shortcut_paused() -> bool:
	return _is_initialized() and not _is_completed() and not _should_tick_timer()


## Virtual shortcut hooks. Return true if the shortcut was handled.
func _handle_shortcut_undo() -> bool:
	if _is_shortcut_paused():
		return false
	return _trigger_shortcut_button("%UndoButton")


func _handle_shortcut_redo() -> bool:
	if _is_shortcut_paused():
		return false
	return _trigger_shortcut_button("%RedoButton")


func _handle_shortcut_pause() -> bool:
	return _trigger_shortcut_button("%PauseButton")


func _handle_shortcut_hint() -> bool:
	if _is_shortcut_paused():
		return false
	return _trigger_shortcut_button("%HintButton")


func _can_handle_shortcuts() -> bool:
	if is_inside_tree():
		if not is_visible_in_tree():
			return false
	elif not visible:
		return false
	if not _is_initialized() or _is_completed():
		return false
	if _has_visible_modal() or _has_text_input_focus():
		return false
	return true


func _has_visible_modal() -> bool:
	return has_node(MicroTutorial.LAYER_NAME) or _has_visible_window_descendant(self)


func _has_visible_window_descendant(root: Node) -> bool:
	for child in root.get_children(true):
		if child is Window:
			var win := child as Window
			if win.visible and not win.is_queued_for_deletion():
				return true
		if _has_visible_window_descendant(child):
			return true
	return false


func _has_text_input_focus() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var focused := vp.gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit


func _trigger_shortcut_button(node_path: NodePath) -> bool:
	var btn := get_node_or_null(node_path) as BaseButton
	if btn == null or btn.disabled or not _is_control_visible(btn):
		return false
	btn.pressed.emit()
	return true


func _is_control_visible(ctrl: Control) -> bool:
	if ctrl == null:
		return false
	if ctrl.is_inside_tree():
		return ctrl.is_visible_in_tree()
	var cur: Node = ctrl
	while cur != null:
		if cur is CanvasItem and not (cur as CanvasItem).visible:
			return false
		if cur == self:
			break
		cur = cur.get_parent()
	return true


func _effective_keycode(key: InputEventKey) -> Key:
	return key.keycode if key.keycode != KEY_NONE else key.physical_keycode


func _has_cmd_or_ctrl(key: InputEventKey) -> bool:
	return key.ctrl_pressed or key.meta_pressed or key.command_or_control_autoremap


func _has_no_modifiers(key: InputEventKey) -> bool:
	return not _has_cmd_or_ctrl(key) and not key.alt_pressed and not key.shift_pressed


func _is_redo_shortcut(key: InputEventKey) -> bool:
	if key.is_action_pressed("ui_redo", true, true):
		return true
	if not _has_cmd_or_ctrl(key) or key.alt_pressed:
		return false
	var code := _effective_keycode(key)
	return (code == KEY_Y and not key.shift_pressed) \
			or (code == KEY_Z and key.shift_pressed)


func _is_undo_shortcut(key: InputEventKey) -> bool:
	if key.is_action_pressed("ui_undo", true, true):
		return true
	if not _has_cmd_or_ctrl(key) or key.alt_pressed or key.shift_pressed:
		return false
	return _effective_keycode(key) == KEY_Z


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _sync_timer_visibility() -> void:
	if timer_label == null:
		return
	var show_timer := PlatformSettings.show_timer
	timer_label.visible = show_timer
	if show_timer:
		_update_timer_display(true)


func _update_timer_display(force: bool = false) -> void:
	if timer_label == null or not PlatformSettings.show_timer:
		return
	var whole_second := int(maxf(0.0, elapsed_time))
	if not force and whole_second == _last_displayed_second:
		return
	_last_displayed_second = whole_second
	timer_label.text = TimeFormat.format_time(elapsed_time)


# --- Session ceremony ---

## Orchestrates the session-start ceremony. Subclasses call this at the end of
## start_new_game() and resume_game() after setting their game-specific variables.
## Pass an empty dictionary (the default) for a new game, or the full save
## dictionary for a resume.
## For async-generated puzzles where a non-zero seed was chosen before calling
## begin_session(), pass that seed as preset_seed so random_seed and the replay
## header record it directly instead of creating a throwaway seed.
func begin_session(saved_data: Dictionary = {}, preset_seed: int = 0) -> void:
	var is_resuming := not saved_data.is_empty()
	var game_id := _get_game_id()

	if is_resuming:
		_generator_version = _practice_code.generator_version if _practice_code else saved_data.get("generator_version", 1)
		random_seed = int(saved_data.get("random_seed", 0))
		elapsed_time = saved_data.get("elapsed_time", 0.0)
		replay_id = str(saved_data.get("replay_id", ""))
		_timer_started = elapsed_time > 0.0 or not _wait_for_first_move()
		_crash.register_user_action(
				game_id + "_resume_game",
				_get_resume_crash_params(saved_data))
	else:
		random_seed = preset_seed if preset_seed != 0 or _practice_code else _create_session_seed()
		elapsed_time = 0.0
		replay_id = ""
		_timer_started = not _wait_for_first_move()
		_crash.register_user_action(
				game_id + "_start_new_game",
				_get_start_crash_params())

	# Tents can record newly applied auto-grass during setup. A fresh recording,
	# on the other hand, needs the fully initialized board and any legacy seed.
	var resumed_replay: bool = is_resuming and not _practice_code and _recorder.resume_session(game_id, saved_data)
	_setup_game(saved_data)
	if not _is_initialized():
		push_error("GameScreen: %s setup failed to initialize game state" % game_id)
		return
	_update_timer_display(true)
	if _practice_code:
		return

	if not resumed_replay:
		var initial := _get_initial_state()
		if _generator_version > 1:
			initial["generator_version"] = _generator_version
		replay_id = _recorder.start_session(
				game_id, random_seed, initial, _get_settings_snapshot())

	if not is_resuming:
		_increment_stats()
		_stats.increment_counter("general", "games_played")
		GameEvents.game_started.emit(game_id, _get_difficulty(), _get_analytics_params())

	_achievements.track("general.game_started.%s" % game_id)
	_achievements.check_stats()
	_save_current_state(true)


## Orchestrates the end-of-session ceremony: emits domain events, finalises and
## persists the active replay, and clears the in-progress save.
## Pass a non-empty leaderboard_mode to also emit leaderboard_score_ready.
func complete_session(
	outcome: String,
	final_score: int,
	final_state: Dictionary = {},
	leaderboard_mode: String = "",
	leaderboard_value: float = 0.0
) -> void:
	if _practice_code:
		return
	var game_id := _get_game_id()
	GameEvents.game_ended.emit(game_id, outcome, elapsed_time)
	if not leaderboard_mode.is_empty():
		GameEvents.leaderboard_score_ready.emit(game_id, leaderboard_mode, leaderboard_value)
	var completed: Dictionary = _recorder.finish_session(outcome, final_score, elapsed_time, final_state)
	_storage.save_replay(completed)
	clear_save()


## Build, attach, and display the standard completion AcceptDialog with
## Play Again (ok_text), Menu, and Save Replay actions. Omit menu_text
## with an empty string when the primary action already returns to the menu.
func show_completion_dialog(
	title: String,
	body_text: String,
	menu_scene: String,
	on_play_again: Callable,
	ok_text: String = "Play Again",
	menu_text: String = "Menu"
) -> AcceptDialog:
	var dialog := GameDialog.new()
	if _practice_code:
		ok_text = "Play this puzzle again" if _practice_position.is_empty() else "Retry from here"
		menu_text = "Back" if _practice_position.is_empty() else "Back to replay"
	dialog.setup(self, _get_game_id(), title, ok_text)
	dialog.set_result(body_text)
	PuzzleCodeDialog.add_copy_action(dialog, puzzle_code())
	if not menu_text.is_empty():
		dialog.add_action(menu_text, &"menu")
	if not _practice_code:
		dialog.add_action("Save Replay", &"bookmark")
	dialog.present()
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		if _practice_code:
			_restart_practice()
		elif on_play_again.is_valid():
			on_play_again.call()
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		if action == "menu":
			dialog.queue_free()
			navigate_to_menu(menu_scene)
		elif action == "bookmark" and not _practice_code:
			var ok: bool = _storage.bookmark_latest_replay()
			dialog.set_result(body_text + "\n\n" + ("✓ Replay bookmarked!" if ok else "✗ No replay to bookmark"))
	)
	return dialog


func _update_pause_code(paused: Label) -> void:
	if not paused.is_visible_in_tree() or not _is_initialized():
		return
	var code := puzzle_code()
	if code:
		PuzzleCodeDialog.show_paused_code(paused, code, _restart_practice if _practice_code else Callable(),
				not _practice_position.is_empty())


# --- Timed puzzle helpers ---

## Toggle pause state and synchronize pause button text, board visibility, and
## optional crash action metadata. Returns the updated pause state.
func toggle_pause_ui(
	currently_paused: bool,
	pause_button: Button,
	board_control: Control,
	crash_action: String = ""
) -> bool:
	var next_paused := not currently_paused
	if not _interrupting:
		_sound.play_select()
	if pause_button != null:
		pause_button.text = "Resume" if next_paused else "Pause"
	if board_control != null:
		board_control.visible = not next_paused
	if not crash_action.is_empty():
		_crash.register_user_action(crash_action, {"is_paused": next_paused})
	return next_paused


## Record completion stats, best time, streaks, win counters, optional extra
## game-specific counters, and evaluate achievements for a timed puzzle win.
## Returns true when elapsed_time sets or beats best_counter.
func record_timed_win(
	best_counter: String,
	completed_counter: String,
	history_entry: Dictionary,
	extra_counters: Array[String] = []
) -> bool:
	if _practice_code:
		return false
	var game_id := _get_game_id()
	var prev_best_ms: int = _stats.get_counter(game_id, best_counter)
	var is_new_best: bool = prev_best_ms == 0 or elapsed_time < (float(prev_best_ms) / 1000.0)
	_stats.record(game_id, history_entry)
	_stats.increment_counter(game_id, completed_counter)
	var time_ms := int(elapsed_time * 1000)
	if prev_best_ms == 0 or time_ms < prev_best_ms:
		_stats.set_counter(game_id, best_counter, time_ms)
	var streak: int = _stats.get_counter(game_id, "current_streak") + 1
	_stats.set_counter(game_id, "current_streak", streak)
	var best_streak: int = _stats.get_counter(game_id, "best_streak")
	if streak > best_streak:
		_stats.set_counter(game_id, "best_streak", streak)
	_stats.increment_counter("general", "games_won")
	_stats.increment_counter("general", "current_win_streak")
	_stats.increment_counter(game_id, "games_won")
	for counter in extra_counters:
		_stats.increment_counter(game_id, counter)
	_achievements.check_stats()
	return is_new_best


## Play the shared board-win celebration: win sound, success haptic, optional
## "NEW BEST!" floating label, neon shockwave/screen-shake, and board flash.
func play_board_win_celebration(
	board_control: Control,
	center: Vector2,
	is_new_best: bool,
	ring_color: Color,
	ring_radius: float,
	vibrate_new_best: bool = true
) -> void:
	if _sound.has_method("play_win"):
		_sound.play_win()
	_haptic.vibrate_success()
	if is_new_best:
		if board_control != null:
			ComboLabel.new_best(board_control, center)
		if vibrate_new_best:
			_haptic.vibrate_medium()
	if board_control != null:
		if board_control.has_method("play_solution"):
			board_control.play_solution()
		elif AppTheme.is_neon:
			EffectFactory.neon_ring(board_control, center, ring_color, ring_radius, 0.5, 1.2)
			AppTheme.screen_shake(6.0, 0.2)
		if board_control.has_method("flash_all"):
			board_control.flash_all(Color(1.2, 1.1, 0.8), 0.4)


# --- Save / Resume ---

func save_progress(mark_played := false) -> void:
	if _practice_code or _is_completed():
		return
	var data := _serialize_state()
	if not replay_id.is_empty():
		data["replay_frame_count"] = _recorder.active_frame_count()
	if _save_adapter:
		_save_adapter.save(data, mark_played)
	else:
		_saves.save_game(_get_game_id(), data, mark_played)


func clear_save() -> void:
	if _practice_code:
		return
	if _save_adapter:
		_save_adapter.clear()
	else:
		_saves.clear_save(_get_game_id())


func _try_auto_resume() -> void:
	if _suppress_auto_resume:
		return
	if _is_initialized():
		return
	if _save_adapter:
		var data := _save_adapter.restore_if_resumable()
		if not data.is_empty():
			_deserialize_state(data)
	elif _saves.has_saved_game(_get_game_id()):
		var data: Dictionary = _saves.load_game(_get_game_id())
		if not data.is_empty():
			_deserialize_state(data)


## Save current game state to disk and flush the active replay.
## Defined here so subclasses do not need to repeat the two-line body.
func _save_current_state(mark_played := false) -> void:
	if _practice_code or _interrupting:
		return
	# Persist the frames before a save that references them.
	_recorder.flush_active_replay()
	save_progress(mark_played)


# --- Navigation ---

func _on_settings_pressed() -> void:
	_finish_interaction()
	var SettingsScreen := load("res://scripts/settings_screen.gd")
	SettingsScreen.return_scene = _get_scene_path()
	SceneTransition.push(Scenes.SETTINGS)


func navigate_to_menu(menu_scene: String) -> void:
	if not _practice_code:
		SceneTransition.navigate(menu_scene)
	elif _timer_started and not _is_completed():
		PuzzleCodeDialog.confirm_leave(self, _practice_code, _leave_practice)
	else:
		_leave_practice()


# --- Help Button ---

func _show_help() -> void:
	HowToPlay.show_for(self, _get_help_topic(), _get_game_id())


func _setup_help_button() -> void:
	var settings_btn := _find_settings_button()
	if not settings_btn:
		return
	if _get_help_topic().is_empty():
		return
	var btn := Button.new()
	btn.text = "?"
	btn.custom_minimum_size = Vector2(36, 0)
	btn.pressed.connect(_show_help)
	var parent := settings_btn.get_parent()
	if parent:
		parent.add_child(btn)
		parent.move_child(btn, settings_btn.get_index())


# --- Internals ---

func _find_settings_button() -> Button:
	return get_node_or_null("%SettingsButton") as Button


func _create_session_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return int(Time.get_ticks_usec() ^ rng.randi())
