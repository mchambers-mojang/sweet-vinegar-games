@abstract
class_name DeductionGameScreen
extends GameScreen

const ICON_BOOKMARK := preload("res://assets/icons/replays/bookmark.svg")
const ICON_BOOKMARKED := preload("res://assets/icons/replays/bookmarked.svg")
const ICON_REVERT := preload("res://assets/icons/undo.svg")

var config: MenuConfig
var progress_unit: String
var logic: DeductionPuzzle
var is_paused := false
var _generation_seed: int
var _rule_set := 0
var _generator := AsyncPuzzleGenerator.new()

@onready var board: DeductionBoard = %PuzzleBoard
@onready var status: Label = %Status


@abstract func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle


func _get_prefetch_generator() -> Callable:
	return Callable()


func _get_game_id() -> String:
	return config.game_id


func _get_scene_path() -> String:
	return config.game_scene_path


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _get_difficulty() -> int:
	return logic.tier if logic else -1


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _on_game_screen_ready() -> void:
	board.move_requested.connect(_on_move)
	board.notice_changed.connect(_on_notice_changed)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	%UndoButton.pressed.connect(_act.bind("undo_applied"))
	%RedoButton.pressed.connect(_act.bind("redo_applied"))
	%FirstTool.pressed.connect(_act.bind("board_reset"))
	%SecondTool.pressed.connect(_on_checkpoint)
	%HintButton.pressed.connect(_on_hint)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed, params.rule_set)


func start_new_game(tier: int, preset_seed := -1, rules := 0) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	if tier < 0 or tier >= config.tier_modes.size():
		logic = null
		board.setup(null)
		push_warning("%s: unknown difficulty %d" % [config.display_name, tier])
		%Layout.set_status("Unknown difficulty. Choose a puzzle from the menu.", "text_error")
		_refresh()
		return
	logic = null
	is_paused = false
	%PauseButton.text = "Pause"
	%Paused.hide()
	board.setup(null)
	_refresh()

	%Layout.set_status("Generating puzzle", "")
	_rule_set = rules
	_generator_version = _launch_version(tier, rules)
	_generator.animate_label(self, status, "Generating puzzle")
	_generator.start_puzzle(PuzzlePrefetchCache.make_key(_get_game_id(), tier, rules), preset_seed,
		func(cancel_check: Callable, puzzle_seed: int) -> DeductionPuzzle:
			return _generate(tier, puzzle_seed, cancel_check),
		_on_generated,
		func(puzzle: Variant) -> bool: return puzzle is DeductionPuzzle and puzzle.tier == tier
	)


func _on_generated(puzzle: DeductionPuzzle, puzzle_seed: int) -> void:
	if not puzzle:
		push_error("%s: could not generate puzzle" % config.display_name)
		%Layout.set_status("Could not generate a puzzle. Return to the menu to try again.", "text_error")
		_refresh()
		return
	logic = puzzle
	_generation_seed = puzzle_seed
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	logic = (_save_adapter as DeductionSaveAdapter).decode(data)
	if not logic:
		%Layout.set_status("Could not load this board. Start a new puzzle.", "text_error")
		_refresh()
		return
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	if _generator_version > 1:
		data["generator_version"] = _generator_version
	data.merge({"random_seed": random_seed, "elapsed_time": elapsed_time, "replay_id": replay_id})
	return data


func _get_initial_state() -> Dictionary:
	return logic.serialize()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed
	is_paused = false
	%PauseButton.text = "Pause"
	%Paused.hide()
	board.show()
	board.setup(logic)


func _increment_stats() -> void:
	_stats.increment_counter(config.game_id, "games_started")
	_stats.increment_counter(config.game_id, "started_" + config.tier_stat_key(logic.tier, _rule_set))


func _get_analytics_params() -> Dictionary:
	return {"game": config.game_id, "tier": _get_difficulty()}


func _get_crash_state() -> Dictionary:
	var data := _get_analytics_params()
	if logic:
		data.merge({"elapsed_time": elapsed_time, "hints_used": logic.hints_used, "is_paused": is_paused})
	return data


func _on_move(index: int, value: int) -> void:
	_act("puzzle_edit", {"index": index, "value": value})


# Handled in _shortcut_input (after board _gui_input, before GameScreen._unhandled_key_input)
# so unhandled desktop shortcuts like Pause/Hint pass straight through to GameScreen.
func _shortcut_input(event: InputEvent) -> void:
	if not _should_tick_timer() or not _can_handle_shortcuts():
		return
	if event.is_action_pressed("ui_undo", false, true):
		_act("undo_applied")
	elif event.is_action_pressed("ui_redo", false, true):
		_act("redo_applied")
	elif not _handle_shortcut_key(event):
		return
	get_viewport().set_input_as_handled()


func _handle_shortcut_key(_event: InputEvent) -> bool:
	return false


func _get_place_cue(_index: int) -> StringName:
	return &"place"


func _on_notice_changed() -> void:
	_refresh()
	if _should_tick_timer() and board.notice_role == "text_error":
		_sound.play_error()
		_haptic.vibrate_error()


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	var info := logic.hint_with_reason()
	var index := int(info.get("index", -1))
	var value := int(info.get("value", 0))
	if index < 0:
		push_error("%s: no hint available for unfinished puzzle" % config.display_name)
		%Layout.set_status("No hint available. Undo your last move and try again.", "text_error")
		_sound.play_error()
		_haptic.vibrate_error()
		return
	var reason := str(info.get("reason", ""))
	_act("hint_applied", {"index": index, "value": value}, reason)


func _on_checkpoint() -> void:
	if not _should_tick_timer():
		return
	var history := logic.history
	if history.can_revert_to_checkpoint():
		_revert_to_checkpoint()
		return
	if history.has_checkpoint() and history.undo_size() == history.checkpoint_depth():
		history.clear_checkpoint()
		board.set_notice("Checkpoint cleared.")
	else:
		var moved := history.has_checkpoint()
		history.set_checkpoint()
		board.set_notice(
				"Checkpoint moved here. Make moves, then tap Revert to return." if moved
				else "Checkpoint saved. Make moves, then tap Revert to return.",
				"text_secondary")
	_sound.play_select()
	_haptic.vibrate_light()
	_save_current_state()


func _revert_to_checkpoint() -> void:
	if not _should_tick_timer() or not logic.history.can_revert_to_checkpoint():
		return
	var target := logic.history.checkpoint_depth()
	var steps := 0
	while logic.history.undo_size() > target:
		if not logic.apply_action("undo_applied", {}):
			break
		_emit_move({
			"event_type": "undo_applied",
			"elapsed_time": elapsed_time,
		})
		steps += 1
	if steps == 0:
		return
	board.refresh()
	board.set_notice("Reverted %d move%s to checkpoint. Redo to revisit." % [
			steps, "" if steps == 1 else "s"], "text_secondary")
	_sound.play_erase()
	_haptic.vibrate_medium()
	_save_current_state()


func _act(event: String, payload: Dictionary = {}, hint_reason := "") -> void:
	if not _should_tick_timer():
		return
	var place_cue := _get_place_cue(payload.get("index", -1))
	if not logic.apply_action(event, payload):
		return
	payload.merge({"event_type": event, "elapsed_time": elapsed_time})
	_emit_move(payload)
	board.refresh(payload.index if event == "hint_applied" else -1,
			hint_reason if event == "hint_applied" else "")
	if logic.is_completed:
		_handle_win()
		return
	if event == "hint_applied":
		_sound.play_cue(&"hint")
		_haptic.vibrate_medium()
	elif event == "note_edit":
		_sound.play_pencil()
		_haptic.vibrate_light()
	elif event in ["undo_applied", "board_reset"] or payload.get("value", 1) == 0:
		_sound.play_erase()
		_haptic.vibrate_light()
	elif logic.status_role() == "text_error":
		_sound.play_error()
		_haptic.vibrate_error()
	elif int(payload.get("value", 1)) < 0:
		_sound.play_pencil()
		_haptic.vibrate_light()
	else:
		_sound.play_cue(place_cue)
		_haptic.vibrate_light()
	_save_current_state()


func _refresh_extra_controls(_active: bool) -> void:
	pass


func _refresh_checkpoint_button() -> void:
	var btn: Button = %SecondTool
	if not logic or not logic.history.has_checkpoint():
		btn.text = "Checkpoint"
		btn.icon = ICON_BOOKMARK
		btn.tooltip_text = "Bookmark this board state to revert back later"
	elif logic.history.can_revert_to_checkpoint():
		btn.text = "Revert"
		btn.icon = ICON_REVERT
		btn.tooltip_text = "Undo back to your saved branch checkpoint"
	elif logic.history.undo_size() == logic.history.checkpoint_depth():
		btn.text = "Unmark"
		btn.icon = ICON_BOOKMARKED
		btn.tooltip_text = "Clear the current branch checkpoint"
	else:
		btn.text = "Checkpoint"
		btn.icon = ICON_BOOKMARK
		btn.tooltip_text = "Move branch checkpoint to the current board state"


func _refresh() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = not logic or logic.is_completed
	%PauseButton.disabled = not logic or logic.is_completed
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	%FirstTool.disabled = not active or not logic.can_reset()
	%SecondTool.disabled = not active
	%HintButton.disabled = not active
	_refresh_checkpoint_button()
	_refresh_extra_controls(active)
	if not logic:
		return
	var counts := logic.progress()
	%Layout.set_progress("%d / %d %s" % [counts.x, counts.y, progress_unit], counts.x, counts.y,
			config.tier_label(logic.tier, _rule_set))
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Puzzle solved!")
	elif not board.notice.is_empty():
		%Layout.set_status(board.notice, board.notice_role)
	else:
		%Layout.set_status(logic.status_text(), logic.status_role())


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, config.game_id + "_pause_toggled")
	%Paused.visible = is_paused
	board.refresh()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(config.menu_scene_path)


func _handle_win() -> void:
	var tier := logic.tier
	var result := {"tier": tier, "hints_used": logic.hints_used}
	if config.game_id == "crosslights":
		result.rule_set = _rule_set
	complete_session("win", logic.history.undo_size(), result, config.tier_board(tier, _rule_set), elapsed_time)
	var key := config.tier_stat_key(tier, _rule_set)
	var best := record_timed_win("best_" + key, "completed_" + key,
			result.merged({"type": "completion", "time": elapsed_time}))
	_log_game_over({"game": config.game_id, "won": true, "tier": tier,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	play_board_win_celebration(board.play_solution, best)
	_warm_next_puzzle(config.next_playable_tier(tier))
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(tier: int) -> void:
	var gen := _get_prefetch_generator()
	if not gen.is_valid():
		return
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), tier, _rule_set),
		next_seed,
		_make_prefetch_work(gen, tier, next_seed)
	)


static func _make_prefetch_work(gen: Callable, tier: int, puzzle_seed: int) -> Callable:
	return func(cancel_check: Callable) -> DeductionPuzzle:
		return gen.call(tier, puzzle_seed, cancel_check)


func _show_win_dialog() -> void:
	var tier := logic.tier
	var body := "%s solved in %s\nHints used: %d" % [
			config.tier_label(tier, _rule_set), TimeFormat.format_time(elapsed_time, true), logic.hints_used]
	show_completion_dialog("Puzzle solved!", body, config.menu_scene_path, func() -> void:
		SceneTransition.navigate(config.game_scene_path, func(scene: Node) -> void:
			scene.start_new_game(config.next_playable_tier(tier), -1, _rule_set)
		)
	)
