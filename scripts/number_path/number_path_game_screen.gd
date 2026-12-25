extends GameScreen

## Number Path game screen — board, timer, controls, generation background thread.

const TIER_NAMES := {
	NumberPathLogic.TIER_EASY: "Easy (5×5)",
	NumberPathLogic.TIER_MEDIUM: "Medium (6×6)",
	NumberPathLogic.TIER_HARD: "Hard (7×7)",
	NumberPathLogic.TIER_EXPERT: "Expert (8×8)",
}

const TIER_KEYS := {
	NumberPathLogic.TIER_EASY: "easy",
	NumberPathLogic.TIER_MEDIUM: "medium",
	NumberPathLogic.TIER_HARD: "hard",
	NumberPathLogic.TIER_EXPERT: "expert",
}

const GENERATION_BUDGET_MSEC := 5000
const FALLBACK_GENERATION_SEED := 100

# Game state
var _tier: int = NumberPathLogic.TIER_EASY
var is_paused: bool = false
var logic: NumberPathLogic = NumberPathLogic.new()

# Background puzzle generator (new games only)
var _async_gen: AsyncPuzzleGenerator = AsyncPuzzleGenerator.new()
var _pending_gen_data: Dictionary = {}
var _pending_seed: int = -1
# Optional fixed generation seed (>= 0). Used by tests to launch a deterministic,
# fast-to-generate puzzle; production always uses a random seed (-1).
var _forced_gen_seed: int = -1
var _forced_gen_budget_msec: int = -1

# Node refs
@onready var board: NumberPathBoard = %NumberPathBoard
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var pause_button: Button = %PauseButton
@onready var back_button: Button = %BackButton
@onready var spinner: Control = %Spinner


# --- GameScreen overrides ---

func _get_game_id() -> String:
	return "number_path"


func _get_scene_path() -> String:
	return Scenes.NUMBER_PATH_GAME


func _is_initialized() -> bool:
	return not logic.checkpoints.is_empty()


func _is_completed() -> bool:
	return logic.is_completed


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	return data


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	return {
		"game": "number_path",
		"tier": _tier,
		"elapsed_time": elapsed_time,
		"is_completed": logic.is_completed,
		"is_paused": is_paused,
		"hints_used": logic.hints_used,
		"path_length": logic.current_path.size(),
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	spinner.add_theme_color_override("font_color", MenuStyle.ink())


func _on_game_screen_ready() -> void:
	board.path_drag_started.connect(_on_drag_started)
	board.path_cell_entered.connect(_on_cell_entered)
	board.path_drag_released.connect(_on_drag_released)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	pause_button.pressed.connect(_on_pause)
	back_button.pressed.connect(_on_back)
	_update_button_states()
	_set_spinner_visible(false)


# --- Launch / Resume ---

func start_new_game(
		tier: int,
		forced_seed: int = -1,
		forced_budget_msec: int = -1) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	_tier = tier
	_forced_gen_seed = forced_seed
	_forced_gen_budget_msec = forced_budget_msec
	_pending_gen_data = {}
	logic = NumberPathLogic.new()
	_update_button_states()

	if forced_seed < 0 and forced_budget_msec < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), tier))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			if data.has("width"):
				_set_spinner_visible(false)
				var used_seed := int(data.get("_used_seed", cached["seed"]))
				_pending_gen_data = data
				_pending_seed = used_seed
				begin_session({}, used_seed)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	# Generation runs in a background thread.
	# Show spinner and start worker; begin_session() is called from _on_generation_done().
	_set_spinner_visible(true)

	var tier_val := _tier
	var seed_val := _forced_gen_seed if _forced_gen_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var primary_budget := GENERATION_BUDGET_MSEC \
			if _forced_gen_budget_msec < 0 else _forced_gen_budget_msec
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return generate_puzzle_for_tier(tier_val, seed_val, primary_budget, is_cancelled),
		_on_generation_done
	)


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func resume_game(data: Dictionary) -> void:
	_tier = int(data.get("tier", NumberPathLogic.TIER_EASY))
	begin_session(data)


# --- Generation thread ---

static func generate_puzzle_for_tier(
		tier_val: int,
		seed_val: int,
		primary_budget: int,
		is_cancelled: Callable) -> Dictionary:
	var used_seed := seed_val
	var result := _generate_with_budget(tier_val, used_seed, primary_budget, is_cancelled)
	if result.is_empty() and not is_cancelled.call() \
			and used_seed != FALLBACK_GENERATION_SEED:
		used_seed = FALLBACK_GENERATION_SEED
		result = _generate_with_budget(tier_val, used_seed, GENERATION_BUDGET_MSEC, is_cancelled)
	if not result.is_empty():
		result["_used_seed"] = used_seed
	return result


static func _generate_with_budget(
		tier_val: int,
		seed_val: int,
		budget_msec: int,
		is_cancelled: Callable) -> Dictionary:
	var deadline := Time.get_ticks_msec() + budget_msec
	return NumberPathGenerator.generate(tier_val, seed_val, func() -> bool:
		return is_cancelled.call() or Time.get_ticks_msec() >= deadline
	)


func _generate_puzzle(
		tier_val: int,
		seed_val: int,
		primary_budget: int,
		is_cancelled: Callable) -> Dictionary:
	return generate_puzzle_for_tier(tier_val, seed_val, primary_budget, is_cancelled)


func _on_generation_done(result: Variant) -> void:
	if _async_gen.is_cancelled():
		return
	_set_spinner_visible(false)
	var data: Dictionary = result if result is Dictionary else {}
	if data.is_empty() or not data.has("width"):
		push_error("NumberPathGameScreen: generation failed")
		_suppress_auto_resume = true
		_pending_gen_data = {}
		_show_generation_failed_dialog()
		return
	var used_seed := int(data.get("_used_seed", 0))
	_pending_gen_data = data
	_pending_seed = used_seed
	begin_session({}, used_seed)


func _show_generation_failed_dialog() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Generation Failed"
	dialog.dialog_text = "Number Path could not build this puzzle. Please try again."
	dialog.ok_button_text = "Retry"
	dialog.add_button("Menu", true, "menu")
	add_child(dialog)
	dialog.popup_centered()
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		start_new_game(_tier)
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		if action == "menu":
			dialog.queue_free()
			SceneTransition.navigate(Scenes.NUMBER_PATH_MENU)
	)


# --- Session ceremony hooks ---

func _setup_game(saved_data: Dictionary) -> void:
	if not saved_data.is_empty():
		# Resuming from save
		logic.init_from_save(saved_data)
		_tier = logic.tier
		if random_seed == 0:
			random_seed = logic.random_seed
	else:
		# New game from generation thread data
		if _pending_seed >= 0:
			random_seed = _pending_seed
			_pending_seed = -1
		var data := _pending_gen_data
		_pending_gen_data = {}
		if data.is_empty() or not data.has("width"):
			push_error("NumberPathGameScreen: _setup_game called without generation data")
			return
		var size: int = data.get("width", 5)
		logic.init_new_game(size, size, _tier, random_seed, data)

	board.setup(logic.grid_width, logic.grid_height, logic.checkpoints, logic.barriers)
	board.set_path(logic.current_path)
	_update_button_states()


func _should_tick_timer() -> bool:
	return not logic.is_completed and not is_paused and not logic.checkpoints.is_empty()


func _get_start_crash_params() -> Dictionary:
	return {"tier": _tier}


func _get_resume_crash_params(saved_data: Dictionary) -> Dictionary:
	return {"tier": saved_data.get("tier", _tier)}


func _get_initial_state() -> Dictionary:
	var s := logic.serialize()
	return {
		"width": logic.grid_width,
		"height": logic.grid_height,
		"tier": logic.tier,
		"checkpoints": s.get("checkpoints", []),
		"barriers": s.get("barriers", []),
		"initial_path": s.get("current_path", []),
	}


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _increment_stats() -> void:
	_stats.increment_counter("number_path", "games_started")
	_stats.increment_counter("number_path", "started_%s" % TIER_KEYS.get(_tier, "easy"))


func _get_analytics_params() -> Dictionary:
	return {"game": "number_path", "tier": _tier}


func _get_difficulty() -> int:
	return _tier


# --- Input handlers ---

func _on_drag_started(_cell: Vector2i) -> void:
	if _should_tick_timer():
		_sound.play_select()


func _on_cell_entered(cell: Vector2i) -> void:
	if logic.is_completed or is_paused or logic.checkpoints.is_empty():
		return

	var head := logic.get_head()

	# Backward truncation: cell already in path (not head)
	var path_idx := logic.get_path_index(cell)
	if path_idx >= 0 and cell != head:
		var trunc := logic.try_truncate(cell)
		if trunc.truncated:
			start_timer()
			_sound.play_erase()
			board.set_path(logic.current_path)
			_recorder.record_input(elapsed_time, "path_truncated", {"length": trunc.new_length})
			_update_button_states()
			_save_current_state()
		return

	# Forward extension
	var extend := logic.try_extend(cell)
	if extend.accepted:
		start_timer()
		_sound.play_pencil()
		board.set_path(logic.current_path)
		_recorder.record_input(elapsed_time, "path_extended", {"x": cell.x, "y": cell.y})
		_haptic.vibrate_light()
		_update_button_states()
		if extend.game_won:
			_handle_win()
		else:
			_save_current_state()
	elif extend.contradiction:
		_sound.play_error()
		board.flash_contradiction([cell])


func _on_drag_released() -> void:
	pass


# --- Controls ---

func _on_undo() -> void:
	if logic.is_completed:
		return
	var result := logic.undo()
	if not result.performed:
		return
	_sound.play_erase()
	board.set_path(logic.current_path)
	var path_arr: Array[Dictionary] = []
	for cell in logic.current_path:
		path_arr.append({"x": cell.x, "y": cell.y})
	_recorder.record_input(elapsed_time, "undo_applied", {
		"length": logic.current_path.size(),
		"path": path_arr,
	})
	_update_button_states()
	_save_current_state()


func _on_redo() -> void:
	if logic.is_completed:
		return
	var result := logic.redo()
	if not result.performed:
		return
	_sound.play_place()
	board.set_path(logic.current_path)
	var path_arr: Array[Dictionary] = []
	for cell in logic.current_path:
		path_arr.append({"x": cell.x, "y": cell.y})
	_recorder.record_input(elapsed_time, "redo_applied", {
		"length": logic.current_path.size(),
		"path": path_arr,
	})
	_update_button_states()
	_save_current_state()


func _on_hint() -> void:
	if not logic.can_hint():
		return
	var result := logic.use_hint()
	if result.contradiction_highlighted:
		_sound.play_error()
		board.flash_contradiction(logic.current_path.duplicate())
		_recorder.record_input(elapsed_time, "hint_applied", {"contradiction": true})
		return
	if not result.valid:
		return
	start_timer()
	_sound.play_cue(&"hint")
	board.set_path(logic.current_path)
	board.flash_hint(result.cell)
	_recorder.record_input(elapsed_time, "hint_applied", {
		"x": result.cell.x,
		"y": result.cell.y,
	})
	_crash.register_user_action("number_path_hint_used")
	_haptic.vibrate_medium()
	_update_button_states()
	if result.game_won:
		_handle_win()
	else:
		_save_current_state()


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "number_path_pause_toggled")
	%Paused.visible = is_paused
	_update_button_states()


func _on_back() -> void:
	_async_gen.cancel()
	var completed: Dictionary = _recorder.finish_session("abandoned", logic.current_path.size(), elapsed_time, {
		"tier": _tier,
	})
	_storage.save_replay(completed)
	_crash.register_user_action("number_path_back_to_menu")
	if not logic.is_completed:
		_stats.set_counter("general", "current_win_streak", 0)
		_achievements.check_stats()
	_save_current_state()
	SceneTransition.navigate(Scenes.NUMBER_PATH_MENU)


# --- Win ---

func _handle_win() -> void:
	_recorder.record_input(elapsed_time, "game_completed", {})
	var tier_key: String = TIER_KEYS.get(_tier, "easy")
	complete_session("win", logic.current_path.size(), {
		"tier": _tier,
		"hints_used": logic.hints_used,
	}, tier_key, elapsed_time)
	var is_new_best := record_timed_win(
		"best_%s" % tier_key,
		"completed_%s" % tier_key,
		{
			"type": "completion",
			"tier": _tier,
			"time": elapsed_time,
		}
	)
	_analytics.log_event("game_over", {
		"game": "number_path",
		"won": true,
		"tier": _tier,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()
	var center := origin + Vector2(
		(board.grid_width / 2.0) * cell_size,
		(board.grid_height / 2.0) * cell_size
	)
	play_board_win_celebration(board, center, is_new_best, Color(0.0, 2.0, 1.5), cell_size * 6.0)
	_warm_next_puzzle()
	var t := get_tree().create_timer(0.5)
	t.timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	var tier_val := _tier
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), tier_val),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			return generate_puzzle_for_tier(tier_val, next_seed, GENERATION_BUDGET_MSEC, is_cancelled)
	)


func _show_win_dialog() -> void:
	var tier_name: String = TIER_NAMES.get(_tier, "")
	var body_text := "You solved the %s puzzle\nin %s!" % [tier_name, TimeFormat.format_time(elapsed_time, true)]
	if logic.hints_used > 0:
		body_text += "\nHints used: %d" % logic.hints_used
	show_completion_dialog("Congratulations!", body_text, Scenes.NUMBER_PATH_MENU, _restart_same_game)


func _restart_same_game() -> void:
	var t := _tier
	SceneTransition.navigate(Scenes.NUMBER_PATH_GAME, func(scene: Node) -> void:
		scene.start_new_game(t)
	)


# --- Helpers ---

func _update_button_states() -> void:
	if pause_button == null:
		return
	var active := _should_tick_timer()
	pause_button.disabled = not _is_initialized() or logic.is_completed
	undo_button.disabled = not active or not logic.can_undo()
	redo_button.disabled = not active or not logic.can_redo()
	hint_button.disabled = not active or not logic.can_hint()
	if _is_initialized():
		show_progress(TIER_NAMES[_tier], logic.current_path.size())


func show_progress(tier_name: String, visited: int) -> void:
	var total := board.grid_width * board.grid_height
	%Title.text = "Number Path  ·  %d×%d" % [board.grid_width, board.grid_height]
	%Layout.set_progress("%d / %d visited" % [visited, total], visited, total, tier_name.get_slice(" ", 0))
	%Status.text = "Tap Resume to continue." if is_paused else "Connect the numbers in order. Visit every square."


func _set_spinner_visible(vis: bool) -> void:
	if spinner:
		spinner.visible = vis


func _exit_tree() -> void:
	_async_gen.cancel()
	super._exit_tree()
