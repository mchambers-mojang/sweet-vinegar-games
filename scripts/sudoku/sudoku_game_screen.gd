extends GameScreen

## Main game screen — orchestrates board UI, feeds input to SudokuLogic, dispatches side effects

# Pure game-rule logic — no UI, no autoloads
var logic: SudokuLogic = null

# Pure interaction state machine — no UI, no autoloads
var interaction: SudokuInteraction = SudokuInteraction.new()

## Variant-rule constraints forwarded to SudokuLogic on each new game.
## Set before launch() / start_new_game() to enable variant rules.
## An empty array (default) produces standard Sudoku behaviour.
var constraints: Array[SudokuConstraint] = []

# UI-only state
var difficulty: int = 0
# A generator can rate the result differently from the tier used to build it.
var _generation_difficulty := 0
var rule_set: int = SudokuVariants.STANDARD
var _can_continue_after_failure: bool = false
var is_paused: bool = false
var _active_hint_reason: String = ""

var notes_mode: bool:
	get:
		return interaction.notes_mode
	set(value):
		interaction.notes_mode = value

# Rule set constants (must match LaunchParams.rule_set and SudokuMenu values)
const RULE_SET_STANDARD := SudokuVariants.STANDARD
const RULE_SET_ANTI_KNIGHT := SudokuVariants.ANTI_KNIGHT
const RULE_SET_ANTI_KING := SudokuVariants.ANTI_KING
const RULE_SET_KILLER := SudokuVariants.KILLER
const RULE_SET_MINI := SudokuVariants.MINI

# Killer Sudoku state
## True when the current game is a Killer Sudoku.
var is_killer: bool = false
## Pre-generated Killer or mixed-rule puzzle consumed by _setup_game().
var _pending_puzzle: Dictionary = {}
var _pending_seed: int = -1
var _async_gen: AsyncPuzzleGenerator = AsyncPuzzleGenerator.new()
## Cage constraint checker (nil for standard/AK/AKing Sudoku).
var _killer_constraint: KillerConstraint = null

# Cheat auto-solve
var _cheat_active: bool = false
var _cheat_timer: float = 0.0
const CHEAT_INTERVAL := 0.5

# Node references
@onready var board: SudokuBoard = %Board
@onready var notes_button: Button = %NotesButton
@onready var fill_notes_button: Button = %FillNotesButton
@onready var hint_button: Button = %HintButton
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var erase_button: Button = %EraseButton
@onready var number_container: HBoxContainer = %NumberContainer
@onready var color_container: HBoxContainer = %ColorContainer
@onready var pause_button: Button = %PauseButton
@onready var back_button: Button = %BackButton
@onready var settings_button: Button = %SettingsButton

# Color palettes for cell coloring (canonical definitions live in SudokuInteraction)
const CELL_COLORS: Array[Color] = SudokuInteraction.CELL_COLORS
const NEON_CELL_COLORS: Array[Color] = SudokuInteraction.NEON_CELL_COLORS
const COLOR_NAMES := ["Clear color", "Red", "Orange", "Yellow", "Green", "Blue", "Purple"]

const DIFFICULTY_NAMES := ["Easy", "Medium", "Hard", "Expert", "Evil"]
const LEGACY_SEED_HASH_INITIAL := 17
const LEGACY_SEED_HASH_MULTIPLIER := 31
const CONSTRAINT_CONFLICT_FLASH_DURATION := 0.6

var _number_buttons: Array[Button] = []


# --- GameScreen overrides ---

func _get_game_id() -> String:
	return "sudoku"


func _get_scene_path() -> String:
	return Scenes.SUDOKU_GAME


func _get_help_topic() -> String:
	return SudokuVariants.help_topic(rule_set)


func _show_help() -> void:
	SudokuHelp.show_for(self, rule_set, false)


func _is_initialized() -> bool:
	return logic != null and not logic.puzzle.is_empty()


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _serialize_state() -> Dictionary:
	var state := logic.serialize()
	state["elapsed_time"] = elapsed_time
	state["error_mode"] = GameRulesRegistry.get_rule("sudoku", "error_mode")
	state["can_continue_after_failure"] = _can_continue_after_failure
	state["random_seed"] = random_seed
	state["generation_difficulty"] = _generation_difficulty
	state["replay_id"] = replay_id
	state["rule_set"] = rule_set
	# grid_spec_id is already written by logic.serialize(); also write rule_set
	return state


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "sudoku", "rule_set": rule_set, "generating": _async_gen.is_running()}
	return {
		"game": "sudoku",
		"difficulty": logic.difficulty,
		"elapsed_time": elapsed_time,
		"strikes": logic.strikes,
		"is_failed": logic.is_failed,
		"is_completed": logic.is_completed,
		"is_paused": is_paused,
		"hints_used": logic.hints_used,
		"selected_index": board.selected_index,
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	%VariantLabel.add_theme_font_override("font", MenuStyle.bold())
	%VariantLabel.add_theme_color_override("font_color", AppTheme.custom_color("text_primary", Color.WHITE))
	%VariantLabel.add_theme_constant_override("outline_size", 3)
	%VariantLabel.add_theme_color_override("font_outline_color", AppTheme.custom_color("background", Color("160d34aa")))
	_style_toggle(notes_button)
	_style_fill_notes_button()
	for btn in _number_buttons:
		_style_number(btn)
	_setup_color_buttons()
	if logic != null:
		_sync_keypad()
		_style_mistakes()


func _style_fill_notes_button() -> void:
	if fill_notes_button == null:
		return
	var neon := AppTheme.is_neon
	var ink := AppTheme.get_color("button_text") if neon else MenuStyle.ink()
	var fill := AppTheme.get_color("button_bg").lerp(ink.clamp(), 0.1) if neon else Color(ink, 0.07)
	var border := Color(ink.clamp(), 0.73 if neon else 0.29)
	fill_notes_button.expand_icon = true
	fill_notes_button.add_theme_constant_override("icon_max_width", 16)
	fill_notes_button.add_theme_constant_override("h_separation", 6)
	fill_notes_button.add_theme_font_override("font", MenuStyle.bold())
	fill_notes_button.add_theme_font_size_override("font_size", 13)
	MenuStyle.button(fill_notes_button, ink, fill, border, 11)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var box := fill_notes_button.get_theme_stylebox(state) as StyleBoxFlat
		if box != null:
			box.content_margin_left = 10
			box.content_margin_right = 10


func _on_game_screen_ready() -> void:
	board.cell_selected.connect(_on_cell_selected)
	GameRulesRegistry.rule_changed.connect(_on_rule_changed)
	notes_button.pressed.connect(_on_notes_pressed)
	fill_notes_button.pressed.connect(_on_fill_notes_pressed)
	hint_button.pressed.connect(_on_hint_pressed)
	undo_button.pressed.connect(_on_undo_pressed)
	redo_button.pressed.connect(_on_redo_pressed)
	erase_button.pressed.connect(_on_erase_pressed)
	pause_button.pressed.connect(_on_pause_pressed)
	back_button.pressed.connect(_on_back_pressed)
	_setup_number_buttons(board.spec.sym_max)
	_update_button_states()


func start_new_game(diff: int, forced_seed: int = -1) -> void:
	difficulty = 0 if rule_set == RULE_SET_MINI else diff
	_generation_difficulty = difficulty
	is_killer = rule_set == RULE_SET_KILLER
	_can_continue_after_failure = false
	is_paused = false
	_pending_puzzle = {}
	_pending_seed = -1
	interaction.reset()
	_async_gen.cancel()

	var use_cache := forced_seed < 0 and (constraints.is_empty() or rule_set != RULE_SET_STANDARD)
	if use_cache:
		var cached := PuzzlePrefetchCache.take(SudokuVariants.prefetch_key(difficulty, rule_set))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			var expected_cells := SudokuGridSpec.MINI_6X6.cell_count if rule_set == RULE_SET_MINI else SudokuGridSpec.STANDARD_9X9.cell_count
			if (data.get("puzzle", []) as Array).size() == expected_cells:
				_suppress_auto_resume = true
				settings_button.disabled = false
				pause_button.disabled = false
				_pending_puzzle = data
				_pending_seed = int(cached["seed"])
				begin_session({}, _pending_seed)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	if is_killer or rule_set >= SudokuVariants.X:
		_suppress_auto_resume = true
		_start_generation(forced_seed)
	else:
		if forced_seed >= 0:
			_pending_seed = forced_seed
		begin_session({}, forced_seed if forced_seed >= 0 else 0)


func launch(params: LaunchParams) -> void:
	rule_set = params.rule_set
	start_new_game(params.option_value, _launch_seed)

func resume_game(data: Dictionary) -> void:
	difficulty = data.get("difficulty", 0)
	# Legacy replay hashes cannot regenerate a board without its original seed.
	_generation_difficulty = data.get("generation_difficulty", difficulty) if data.has("random_seed") else -1
	rule_set = data.get("rule_set", 0)
	is_killer = data.get("is_killer", false)
	_can_continue_after_failure = data.get("can_continue_after_failure", false)
	is_paused = false
	_pending_puzzle = {}
	_pending_seed = -1
	interaction.reset()
	begin_session(data)

func _exit_tree() -> void:
	_async_gen.cancel()
	if is_instance_valid(GameRulesRegistry) and GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.disconnect(_on_rule_changed)
	super._exit_tree()


# ---------------------------------------------------------------------------
# Killer and mixed-rule generation (background thread)
# ---------------------------------------------------------------------------

func _start_generation(forced_seed: int = -1) -> void:
	_async_gen.show_overlay(self, "Generating Killer puzzle" if is_killer else "Generating puzzle")
	settings_button.disabled = true
	pause_button.disabled = true
	var diff := difficulty
	var rules := rule_set
	var gen_seed := forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return SudokuVariants.generate_for_mode(diff, rules, gen_seed, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_complete(result if result is Dictionary else {}, gen_seed)
	)


func _on_generation_complete(result: Dictionary, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	var puzzle = result.get("puzzle", [])
	if (puzzle as Array).size() != 81:
		# Generator exhausted all attempts and returned {} — .get() above yields an
		# empty array, so the size check catches any invalid or missing puzzle.
		# Treat as a standard generation failure: discard state and navigate back to menu.
		push_warning("Sudoku generation failed for rule set %d" % rule_set)
		_pending_puzzle = {}
		_pending_seed = -1
		_suppress_auto_resume = true
		AsyncPuzzleGenerator.run_after_transition(_abort_generation_failure)
		return
	settings_button.disabled = false
	pause_button.disabled = false
	_pending_puzzle = result
	_pending_seed = gen_seed
	begin_session({}, gen_seed)


# --- Session ceremony hooks ---

func _should_tick_timer() -> bool:
	return logic != null and not logic.is_completed and not is_paused


func _get_difficulty() -> int:
	return difficulty


func _get_start_crash_params() -> Dictionary:
	return {"difficulty": difficulty, "rule_set": rule_set}


func _get_resume_crash_params(saved_data: Dictionary) -> Dictionary:
	return {"difficulty": saved_data.get("difficulty", 0), "rule_set": saved_data.get("rule_set", 0)}


func _get_initial_state() -> Dictionary:
	var state := {
		"difficulty": logic.difficulty,
		"puzzle": logic.puzzle.duplicate(),
		"rule_set": rule_set,
		"grid_spec_id": logic.spec.id,
	}
	if rule_set >= SudokuVariants.X:
		state["variant_clues"] = logic.variant_clues.duplicate(true)
	return state


func _get_settings_snapshot() -> Dictionary:
	return {
		"input_mode": GameRulesRegistry.get_rule("sudoku", "input_mode"),
		"error_mode": GameRulesRegistry.get_rule("sudoku", "error_mode"),
		"show_timer": PlatformSettings.show_timer,
	}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty() and _pending_seed >= 0:
		random_seed = _pending_seed
		_pending_seed = -1
	var strict_mode: bool = GameRulesRegistry.get_rule("sudoku", "error_mode") == "strict"
	var auto_prune: bool = bool(GameRulesRegistry.get_rule("sudoku", "auto_prune_notes", false))
	logic = SudokuLogic.new(strict_mode, auto_prune)
	_killer_constraint = null
	_active_hint_reason = ""
	interaction.reset()

	if is_killer and saved_data.is_empty():
		# New Killer game — initialise from pre-generated thread data
		logic.init_from_killer_data(_pending_puzzle)
		_pending_puzzle = {}
		_killer_constraint = KillerConstraint.new(logic.killer_cages)
		logic.constraints.append(_killer_constraint)
		difficulty = logic.difficulty
		board.configure_for_spec(logic.spec)
		board.load_puzzle(logic.puzzle)
		board.set_cages(logic.killer_cages)
	elif is_killer and not saved_data.is_empty():
		# Resumed Killer game — restore from save
		logic.init_from_save(saved_data)
		_killer_constraint = KillerConstraint.new(logic.killer_cages)
		logic.constraints.append(_killer_constraint)
		difficulty = logic.difficulty
		if random_seed == 0:
			random_seed = _derive_seed_from_puzzle(logic.puzzle)
		board.configure_for_spec(logic.spec)
		_load_board_from_logic()
		board.set_cages(logic.killer_cages)
		if logic.is_failed and _is_board_locked():
			call_deferred("_show_fail_dialog")
	else:
		if rule_set in [RULE_SET_ANTI_KNIGHT, RULE_SET_ANTI_KING]:
			logic.constraints = SudokuVariants.constraints(rule_set, {})
		elif rule_set < SudokuVariants.X:
			logic.constraints.assign(constraints)
		# Apply grid spec for Mini mode
		if rule_set == RULE_SET_MINI:
			logic.spec = SudokuGridSpec.MINI_6X6
		if saved_data.is_empty():
			if rule_set >= SudokuVariants.X:
				logic.init_from_variant_data(_pending_puzzle)
				_pending_puzzle = {}
			elif not _pending_puzzle.is_empty():
				logic.init_from_generated_data(_pending_puzzle)
				_pending_puzzle = {}
			elif not logic.init_new_game(difficulty, random_seed):
				# Generation failed (e.g. unsatisfiable constraints).
				# Suppress deferred auto-resume so saved data isn't loaded over the
				# failed state, then queue a navigate-back once the active fade
				# transition completes (or immediately when no transition is running).
				_suppress_auto_resume = true
				AsyncPuzzleGenerator.run_after_transition(_abort_generation_failure)
				return
			difficulty = logic.difficulty
			board.configure_for_spec(logic.spec)
			board.load_puzzle(logic.puzzle)
		else:
			logic.init_from_save(saved_data)
			difficulty = logic.difficulty
			# Legacy fallback: old saves had no random_seed field.
			if random_seed == 0:
				random_seed = _derive_seed_from_puzzle(logic.puzzle)
			board.configure_for_spec(logic.spec)
			_load_board_from_logic()
			if logic.is_failed and _is_board_locked():
				# Re-show the fail dialog for failed saves so players can choose Continue/Menu.
				call_deferred("_show_fail_dialog")
	%Title.text = "Mini Sudoku  ·  6×6" if rule_set == RULE_SET_MINI else "Sudoku  ·  " + DIFFICULTY_NAMES[difficulty]
	%VariantLabel.visible = rule_set not in [RULE_SET_STANDARD, RULE_SET_MINI]
	%VariantLabel.text = "Killer" if is_killer else SudokuVariants.label(rule_set)
	if rule_set >= SudokuVariants.X:
		board.set_variant_clues(rule_set, logic.variant_clues)
	_setup_number_buttons(logic.spec.sym_max)
	_sync_notes_button_ui()
	_update_button_states()
	_update_number_completion()


func _increment_stats() -> void:
	_stats.increment_counter("sudoku", "games_started")
	_stats.increment_counter("sudoku", "started_d%d" % difficulty)


func _get_analytics_params() -> Dictionary:
	return {"game": "sudoku", "difficulty": difficulty, "rule_set": rule_set}


func _process(delta: float) -> void:
	super._process(delta)

	# Cheat auto-solve
	if _should_tick_timer() and _cheat_active:
		_cheat_timer += delta
		if _cheat_timer >= CHEAT_INTERVAL:
			_cheat_timer = 0.0
			_cheat_place_one()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		var code := _effective_keycode(key)
		if code == KEY_Q and key.ctrl_pressed and key.shift_pressed:
			_cheat_active = not _cheat_active
			_cheat_timer = 0.0
			print("Cheat auto-solve: %s" % ("ON" if _cheat_active else "OFF"))
			_mark_input_handled()
			return
		if _can_handle_shortcuts() and not _is_shortcut_paused():
			var no_cmd_alt := not _has_cmd_or_ctrl(key) and not key.alt_pressed
			if no_cmd_alt and ((code >= KEY_1 and code <= KEY_9) or (code >= KEY_KP_1 and code <= KEY_KP_9)):
				var number := (code - KEY_0) if (code >= KEY_1 and code <= KEY_9) else (code - KEY_KP_0)
				if number <= logic.spec.sym_max:
					_on_number_pressed(number)
					_mark_input_handled()
					return
			elif no_cmd_alt and (code == KEY_BACKSPACE or code == KEY_DELETE):
				_on_erase_pressed()
				_mark_input_handled()
				return
			elif _has_no_modifiers(key) and code == KEY_N:
				if _trigger_shortcut_button("%NotesButton"):
					_mark_input_handled()
					return
	super._unhandled_key_input(event)


func _cheat_place_one() -> void:
	if _is_board_locked():
		_cheat_active = false
		return
	var index := logic.pick_unsolved_cell()
	if index < 0:
		_cheat_active = false
		return

	interaction.clear_multi_selection()
	interaction.set_selected_index(index)
	board.select_cell(index)

	var result := logic.apply_cheat_place(index)
	if not result.placed:
		return
	var cell := board.cells[index]
	cell.set_value(result.number)
	cell.set_error(false)
	cell.set_cell_color(Color.TRANSPARENT)
	for item in result.pencil_marks_removed:
		board.cells[item["index"]].set_pencil_mark(item["number"], false)
	_apply_unit_completion_effects(result.units_completed)
	_update_number_completion()
	_sync_board_interaction_state()
	if result.game_won:
		_cheat_active = false
		_handle_win()
	_save_current_state()


func _on_cell_selected(index: int) -> void:
	var res := interaction.on_cell_selected(
		logic,
		index,
		Time.get_ticks_msec() / 1000.0,
		GameRulesRegistry.get_rule("sudoku", "input_mode"),
		GameRulesRegistry.get_rule("sudoku", "highlight_row_col_box"),
		_is_board_locked()
	)
	_apply_interaction_result(res)


func _on_number_pressed(number: int) -> void:
	var res := interaction.on_number_pressed(
		logic,
		number,
		GameRulesRegistry.get_rule("sudoku", "input_mode"),
		_is_board_locked()
	)
	_apply_interaction_result(res)


func _on_rule_changed(game_id: String, key: String) -> void:
	if game_id != _get_game_id() or logic == null:
		return
	if key == "auto_prune_notes":
		logic.auto_remove_pencil_marks = bool(GameRulesRegistry.get_rule("sudoku", "auto_prune_notes", false))
	elif key == "error_mode":
		logic.strict_mode = GameRulesRegistry.get_rule("sudoku", "error_mode") == "strict"
		_update_button_states()
		_update_number_completion()
		_refresh_constraint_errors()
	elif key == "input_mode" or key == "highlight_row_col_box":
		_sync_keypad()


func _on_notes_pressed() -> void:
	if _is_board_locked():
		return
	_active_hint_reason = ""
	interaction.toggle_notes_mode()
	_sound.play_select()
	_sync_notes_button_ui()
	_update_button_states()


func _on_fill_notes_pressed() -> void:
	if _is_board_locked() or not notes_mode:
		return
	_clear_hint_reason()
	interaction.clear_multi_selection()
	var res := logic.fill_notes()
	if not res.success:
		_sound.play_select()
		return
	start_timer()
	_sound.play_pencil()
	_haptic.vibrate_light()
	_record_input("fill_notes", {"count": res.updated_cells.size()})
	for idx: int in res.updated_cells:
		board.cells[idx].set_pencil_marks(logic.pencil_marks[idx])
	_update_button_states()
	_sync_board_interaction_state()
	_save_current_state()


func _on_hint_pressed() -> void:
	if _is_board_locked() or logic.hints_used >= 1:
		return
	_crash.register_user_action("sudoku_hint_used", {"selected_index": board.selected_index})

	var result := logic.use_hint_auto(board.selected_index)
	if not result.success:
		return

	start_timer()
	_sound.play_cue(&"hint")
	_active_hint_reason = "" if result.game_won else result.reason
	interaction.clear_multi_selection()
	interaction.set_selected_index(result.cell_index)
	_record_input("hint_pressed", {"index": result.cell_index, "value": result.number})

	var cell := board.cells[result.cell_index]
	cell.set_value(result.number)
	cell.set_error(false)
	cell.set_cell_color(Color.TRANSPARENT)
	hint_button.disabled = true

	for item in result.pencil_marks_removed:
		board.cells[item["index"]].set_pencil_mark(item["number"], false)
	_apply_unit_completion_effects(result.units_completed)
	_refresh_constraint_errors()
	_update_number_completion()
	_sync_notes_button_ui()
	_sync_board_interaction_state()

	if result.game_won:
		_handle_win()

	_save_current_state()


func _on_erase_pressed() -> void:
	var res := interaction.on_erase_pressed(logic, _is_board_locked())
	_apply_interaction_result(res)


func _on_pause_pressed() -> void:
	_sound.play_select()
	is_paused = not is_paused
	pause_button.text = "Resume" if is_paused else "Pause"
	board.visible = not is_paused
	%Paused.visible = is_paused
	_sync_notes_button_ui()
	_update_button_states()
	_update_number_completion()
	_crash.register_user_action("sudoku_pause_toggled", {"is_paused": is_paused})


func _on_back_pressed() -> void:
	_async_gen.cancel()
	if _practice_code or not _is_initialized():
		navigate_to_menu(Scenes.SUDOKU_MENU)
		return
	var completed: Dictionary = _recorder.finish_session("abandoned", logic.count_filled_cells(), elapsed_time, {
		"difficulty": difficulty,
		"strikes": logic.strikes,
	})
	_storage.save_replay(completed)
	_crash.register_user_action("sudoku_back_to_menu")
	if not logic.is_completed:
		_stats.set_counter("general", "current_win_streak", 0)
		_achievements.check_stats()
	_save_current_state()
	SceneTransition.navigate(Scenes.SUDOKU_MENU)


## Called when init_new_game() fails (e.g. unsatisfiable constraints).
## Navigates back to the Sudoku menu. Invoked either directly (when no
## transition is active) or via SceneTransition.transition_completed.
func _abort_generation_failure() -> void:
	navigate_to_menu(Scenes.SUDOKU_MENU)


func _on_undo_pressed() -> void:
	if _is_board_locked():
		return
	if not logic.can_undo():
		return
	_clear_hint_reason()
	_crash.register_user_action("sudoku_undo")
	var result := logic.undo()
	if result.success:
		_sound.play_erase()
		_sync_move_display(result)
	interaction.clear_multi_selection()
	_update_button_states()
	_update_number_completion()
	_sync_board_interaction_state()
	_refresh_constraint_errors()
	_save_current_state()


func _on_redo_pressed() -> void:
	if _is_board_locked():
		return
	if not logic.can_redo():
		return
	_clear_hint_reason()
	_crash.register_user_action("sudoku_redo")
	var result := logic.redo()
	if result.success:
		_sound.play_cue(&"stone")
		_sync_move_display(result)
	interaction.clear_multi_selection()
	_update_button_states()
	_update_number_completion()
	_sync_board_interaction_state()
	_refresh_constraint_errors()
	_save_current_state()




func _handle_win() -> void:
	_clear_hint_reason()
	if _practice_code:
		_play_win_celebration()
		return
	var won := not logic.is_failed
	var final_state := {
		"difficulty": difficulty,
		"strikes": logic.strikes,
		"hints_used": logic.hints_used,
	}
	if won:
		complete_session("win", logic.count_filled_cells(), final_state, _get_leaderboard_mode(), elapsed_time)
	else:
		var completed: Dictionary = _recorder.finish_session("completed_after_failure", logic.count_filled_cells(), elapsed_time, final_state)
		_storage.save_replay(completed)
	var previous_best: float = _get_best_time(difficulty)
	_record_sudoku_completion(difficulty, elapsed_time, GameRulesRegistry.get_rule("sudoku", "error_mode") == "strict", won)
	if won:
		_stats.increment_counter("general", "games_won")
		_stats.increment_counter("sudoku", "games_won")
		_stats.increment_counter("general", "current_win_streak")
		if logic.strikes == 0:
			_stats.increment_counter("sudoku", "perfect_wins")
		if elapsed_time < 300.0:
			_stats.increment_counter("sudoku", "wins_under_300s")
		if elapsed_time < 180.0:
			_stats.increment_counter("sudoku", "wins_under_180s")
	else:
		_stats.set_counter("general", "current_win_streak", 0)
	_achievements.check_stats()
	if won:
		_record_game_over_analytics_event(true)
	else:
		_log_game_over_analytics(false)
		clear_save()
	_play_win_celebration()
	_warm_next_puzzle()
	if previous_best < 0.0 or elapsed_time < previous_best:
		_show_new_best_indicator()


func _warm_next_puzzle() -> void:
	if rule_set == RULE_SET_STANDARD and not constraints.is_empty():
		return
	var diff := 0 if rule_set == RULE_SET_MINI else difficulty
	var rules := rule_set
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		SudokuVariants.prefetch_key(diff, rules),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			return SudokuVariants.generate_for_mode(diff, rules, next_seed, is_cancelled)
	)


func _play_win_celebration() -> void:
	_sound.play_win()
	_haptic.vibrate_success()
	# Neon win shockwave from board center
	if AppTheme.is_neon:
		var center_idx := board.cells.size() / 2
		var center_rect := board.get_cell_rect(center_idx)
		var center := center_rect.position + center_rect.size / 2.0
		EffectFactory.neon_ring(board, center, AppTheme.get_color("text_primary"), center_rect.size.x * 8.0, 0.5, 1.2)
		AppTheme.screen_shake(6.0, 0.2)
	# Cascade reveal: flash each cell in sequence from top-left to bottom-right
	var tween := create_tween()
	var flash_color := AppTheme.get_color("text_primary").clamp() if AppTheme.is_neon else Color(1.0, 0.85, 0.4)
	for i in board.cells.size():
		var cell := board.cells[i]
		tween.tween_callback(func() -> void:
			cell.flash(flash_color, 0.25)
		).set_delay(0.018)
	# Show win dialog after cascade completes
	tween.tween_callback(_show_win_dialog).set_delay(0.5)


func _show_new_best_indicator() -> void:
	var center_index := int(board.cells.size() / 2)
	var center_rect := board.get_cell_rect(center_index)
	var center := center_rect.position + center_rect.size / 2.0
	var color := AppTheme.get_color("text_primary") if AppTheme.is_neon else Color(0.2, 0.75, 1.0)
	ComboLabel.create(board, center, "NEW BEST!", color)
	_haptic.vibrate_medium()


func _sync_move_display(result: SudokuLogic.UndoRedoResult) -> void:
	for peer in result.updated_peers:
		board.cells[peer].set_pencil_marks(logic.pencil_marks[peer])
	var cell_index := result.cell_index
	if cell_index < 0 or cell_index >= board.cells.size():
		return
	var cell := board.cells[cell_index]
	cell.value = logic.current_grid[cell_index]
	cell.is_error = false
	cell.set_pencil_marks(logic.pencil_marks[cell_index])
	cell.cell_color = logic.colors[cell_index]
	cell.queue_redraw()


func _load_board_from_logic() -> void:
	for i in logic.grid_cells:
		var cell := board.cells[i]
		cell.is_given = logic.puzzle[i] != 0
		cell.value = logic.current_grid[i]
		cell.set_pencil_marks(logic.pencil_marks[i])
		cell.cell_color = logic.colors[i]
		cell.is_error = false
		cell.queue_redraw()
	interaction.set_selected_index(-1)
	interaction.clear_multi_selection()
	_sync_board_interaction_state()
	_refresh_constraint_errors()


## Dispatches all UI, audio, haptic, replay, and lifecycle side effects described
## by a SudokuInteraction.ActionResult.
func _apply_interaction_result(res: SudokuInteraction.ActionResult) -> void:
	if not res.handled:
		return
	_clear_hint_reason()

	for ev: Dictionary in res.replay_inputs:
		_record_input(str(ev["type"]), ev["payload"])

	for move: Dictionary in res.move_events:
		var move_data := move.duplicate()
		move_data["elapsed_time"] = elapsed_time
		_emit_move(move_data)

	if not res.color_updated_cells.is_empty() or not res.pencil_updated_cells.is_empty() \
			or not res.erased_cells.is_empty() or not res.strike_cells.is_empty():
		start_timer()

	for item: Dictionary in res.color_updated_cells:
		board.cells[int(item["index"])].set_cell_color(item["color"])

	for idx: int in res.pencil_updated_cells:
		board.cells[idx].set_pencil_marks(logic.pencil_marks[idx])

	for idx: int in res.erased_cells:
		var cell := board.cells[idx]
		cell.value = 0
		cell.is_error = false
		cell.set_pencil_marks([])

	for item: Dictionary in res.strike_cells:
		var idx: int = int(item["index"])
		var cell := board.cells[idx]
		cell.set_value(int(item["number"]))
		cell.set_error(true)
		if bool(item.get("play_neon_shatter", false)) and AppTheme.is_neon:
			var error_cell_rect := board.get_cell_rect(idx)
			var error_color := AppTheme.get_color("text_error")
			EffectFactory.glass_shatter(board, error_cell_rect, error_color, 10)
			var err_center := error_cell_rect.position + error_cell_rect.size / 2.0
			EffectFactory.neon_ring(board, err_center, error_color, error_cell_rect.size.x * 2.5, 0.2, 0.4)
			AppTheme.screen_shake(5.0, 0.15)
		var revert_cell := cell
		var revert_tween := create_tween()
		revert_tween.tween_interval(0.4)
		revert_tween.tween_callback(func() -> void:
			revert_cell.value = 0
			revert_cell.is_error = false
			revert_cell.queue_redraw()
		)

	for item: Dictionary in res.placed_cells:
		var idx: int = int(item["index"])
		var cell := board.cells[idx]
		cell.set_value(int(item["number"]))
		cell.set_error(false)
		cell.set_cell_color(Color.TRANSPARENT)
		if bool(item.get("play_neon_burst", false)) and AppTheme.is_neon:
			var placed_cell_rect := board.get_cell_rect(idx)
			var center := placed_cell_rect.position + placed_cell_rect.size / 2.0
			EffectFactory.neon_burst(board, center, AppTheme.get_color("text_primary"), 10, 0.8)

	for item: Dictionary in res.pencil_marks_removed:
		board.cells[int(item["index"])].set_pencil_mark(int(item["number"]), false)

	if not res.units_completed.is_empty():
		_apply_unit_completion_effects(res.units_completed)

	if not res.constraint_conflicts.is_empty():
		_flash_constraint_conflicts(res.constraint_conflicts)

	if res.play_place_sound:
		_sound.play_cue(&"stone")
	if res.play_pencil_sound:
		_sound.play_pencil()
	if res.play_erase_sound:
		_sound.play_erase()
	if not res.play_place_sound and not res.play_pencil_sound \
			and not res.play_erase_sound and not res.play_error_feedback:
		_sound.play_select()
	if res.vibrate_light:
		_haptic.vibrate_light()
	if res.play_error_feedback:
		_play_error_feedback()
	if res.sync_board_state:
		_sync_board_interaction_state()
	elif res.update_number_buttons:
		_sync_keypad()
	if res.refresh_constraint_errors:
		_refresh_constraint_errors()
	if res.update_number_completion or res.update_strikes_display:
		_update_number_completion()
	if res.update_button_states:
		_update_button_states()

	if res.game_failed:
		_sound.play_cue(&"loss")
		_can_continue_after_failure = false
		_update_button_states()
		if not _practice_code:
			_stats.set_counter("general", "current_win_streak", 0)
			_achievements.check_stats()
			_log_game_over_analytics(false)
		_show_fail_dialog()

	if res.game_won:
		_handle_win()

	if res.should_save:
		_save_current_state()


func _sync_board_interaction_state() -> void:
	if board == null:
		return
	board.selected_index = interaction.selected_index
	board.show_row_col_box = interaction.show_row_col_box
	board.filter_number = interaction.filter_number
	board.filter_color = interaction.filter_color
	var multi_set: Dictionary = {}
	for idx: int in interaction.multi_selected_cells:
		multi_set[idx] = true
	for cell in board.cells:
		cell.set_multi_selected(multi_set.has(cell.index))
	board._update_highlighting()
	_sync_keypad()


func _clear_hint_reason() -> void:
	if _active_hint_reason.is_empty():
		return
	_active_hint_reason = ""
	_sync_notes_button_ui()


func _sync_notes_button_ui() -> void:
	notes_button.set_pressed_no_signal(notes_mode)
	var show_notes_bar := notes_mode and not is_paused
	%NotesRow.visible = show_notes_bar
	color_container.visible = show_notes_bar
	fill_notes_button.visible = show_notes_bar
	%Status.visible = not show_notes_bar or not _active_hint_reason.is_empty()
	_sync_keypad()


func _sync_keypad() -> void:
	var number_first: bool = GameRulesRegistry.get_rule("sudoku", "input_mode") == SudokuInteraction.INPUT_MODE_NUMBER_FIRST
	var filtering := notes_mode and interaction.selected_index < 0
	var active := interaction.selected_number if number_first else interaction.filter_number
	for i in _number_buttons.size():
		var btn := _number_buttons[i]
		btn.toggle_mode = number_first or filtering
		if btn.toggle_mode:
			btn.set_pressed_no_signal(active == i + 1)

	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif not _active_hint_reason.is_empty():
		%Layout.set_status(_active_hint_reason, "text_secondary")
	elif interaction.multi_selected_cells.size() > 1:
		%Layout.set_status("%d cells selected" % interaction.multi_selected_cells.size())
	elif number_first:
		%Layout.set_status("Tap a cell to place %d." % active if active else "Choose a number, then tap a cell.")
	elif interaction.selected_index >= 0:
		var cell := board.cells[interaction.selected_index]
		var location := "Row %d  ·  Column %d  ·  Box %d" % [cell.row + 1, cell.col + 1, cell.box + 1]
		%Layout.set_status("Given  ·  " + location if cell.is_given else location)
	else:
		%Layout.set_status("Tap a cell, then choose a number.")


func _apply_unit_completion_effects(units: Array) -> void:
	if units.is_empty():
		return
	var flash_indices: Dictionary = {}
	for unit: Dictionary in units:
		for idx: int in unit["cells"]:
			flash_indices[idx] = true

	_sound.play_unit_complete()
	var primary := AppTheme.get_color("text_primary")
	var flash_color := primary.clamp() if AppTheme.is_neon else Color(1.0, 0.85, 0.4)
	for idx: int in flash_indices.keys():
		board.cells[idx].flash(flash_color, 0.35)

	if not AppTheme.is_neon:
		return

	var avg_x := 0.0
	var avg_y := 0.0
	for idx: int in flash_indices.keys():
		var cell_rect := board.get_cell_rect(idx)
		avg_x += cell_rect.position.x + cell_rect.size.x / 2.0
		avg_y += cell_rect.position.y + cell_rect.size.y / 2.0
	var center := Vector2(avg_x / flash_indices.size(), avg_y / flash_indices.size())
	EffectFactory.neon_ring(board, center, primary, board.get_cell_rect(0).size.x * 4.0, 0.35, 0.6)

	var gs := logic.spec
	var secondary := AppTheme.get_color("text_secondary")
	for unit: Dictionary in units:
		var unit_type: String = unit["type"]
		var unit_index: int = unit["unit_index"]
		if unit_type == "row":
			var row_first := board.get_cell_rect(unit_index * gs.size)
			var row_last := board.get_cell_rect(unit_index * gs.size + gs.size - 1)
			var row_sweep_rect := Rect2(row_first.position, Vector2(row_last.position.x + row_last.size.x - row_first.position.x, row_first.size.y))
			EffectFactory.neon_sweep(board, row_sweep_rect, true, primary)
		elif unit_type == "col":
			var col_first := board.get_cell_rect(unit_index)
			var col_last := board.get_cell_rect((gs.size - 1) * gs.size + unit_index)
			var col_sweep_rect := Rect2(col_first.position, Vector2(col_first.size.x, col_last.position.y + col_last.size.y - col_first.position.y))
			EffectFactory.neon_sweep(board, col_sweep_rect, false, secondary)
		elif unit_type == "box":
			var num_col_regions := gs.size / gs.region_w
			var box_row_idx := unit_index / num_col_regions
			var box_col_idx := unit_index % num_col_regions
			var box_row := box_row_idx * gs.region_h
			var box_col := box_col_idx * gs.region_w
			var box_first := board.get_cell_rect(box_row * gs.size + box_col)
			var box_last := board.get_cell_rect((box_row + gs.region_h - 1) * gs.size + box_col + gs.region_w - 1)
			var box_sweep_rect := Rect2(box_first.position, Vector2(box_last.position.x + box_last.size.x - box_first.position.x, box_last.position.y + box_last.size.y - box_first.position.y))
			EffectFactory.neon_sweep(board, box_sweep_rect, true, secondary)


## Flash conflicting cells (e.g. knight-move conflicts) briefly in error colour.
## Cells are shown as errors for 0.6 s then reverted — the numbers are NOT changed.
func _flash_constraint_conflicts(conflict_indices: Array[int]) -> void:
	for idx in conflict_indices:
		board.cells[idx].set_error(true)
	var tween := create_tween()
	tween.tween_interval(CONSTRAINT_CONFLICT_FLASH_DURATION)
	tween.tween_callback(func() -> void:
		for idx in conflict_indices:
			if idx >= 0 and idx < board.cells.size():
				board.cells[idx].set_error(false)
				board.cells[idx].queue_redraw()
	)


func _update_number_completion() -> void:
	if logic == null:
		return
	var filled := logic.count_filled_cells()
	%Layout.set_progress("Filled  %d / %d" % [filled, logic.grid_cells],
			filled, logic.grid_cells, _strikes_text())
	_style_mistakes()
	var sym_max := logic.spec.sym_max
	var locked := _is_board_locked()
	for i in _number_buttons.size():
		_number_buttons[i].disabled = locked or logic.count_number_placements(i + 1) >= sym_max


func _style_mistakes() -> void:
	if AppTheme.palette.is_custom():
		var key := "strike_active" if logic.strict_mode and logic.strikes > 0 else "text_secondary"
		%ProgressDetail.add_theme_color_override("font_color", AppTheme.get_color(key))


func _strikes_text() -> String:
	if not logic.strict_mode:
		return "Free play"
	if _can_continue_after_failure:
		return "Mistakes  %d" % logic.strikes
	return "Mistakes  %d / %d" % [logic.strikes, SudokuLogic.FAIL_AT_STRIKES]


func _update_button_states() -> void:
	if logic == null:
		return
	var board_locked := _is_board_locked()
	undo_button.disabled = board_locked or not logic.can_undo()
	redo_button.disabled = board_locked or not logic.can_redo()
	erase_button.visible = GameRulesRegistry.get_rule("sudoku", "error_mode") != "strict"
	erase_button.disabled = board_locked
	notes_button.disabled = board_locked
	fill_notes_button.disabled = board_locked or not notes_mode
	hint_button.disabled = board_locked or logic.hints_used >= 1


func _play_error_feedback() -> void:
	_sound.play_error()
	_haptic.vibrate_error()
	# Screen shake
	var original_pos := position
	var tween := create_tween()
	tween.tween_property(self, "position", original_pos + Vector2(4, 0), 0.04)
	tween.tween_property(self, "position", original_pos - Vector2(4, 0), 0.04)
	tween.tween_property(self, "position", original_pos + Vector2(2, 0), 0.04)
	tween.tween_property(self, "position", original_pos, 0.04)


func _show_fail_dialog() -> void:
	var dialog := GameDialog.new()
	dialog.setup(self, _get_game_id(), "Game Over", "Play Again")
	dialog.set_result("You've made %d mistakes." % SudokuLogic.FAIL_AT_STRIKES)
	PuzzleCodeDialog.add_copy_action(dialog, puzzle_code())
	dialog.add_action("Menu", &"menu")
	dialog.add_action("Continue", &"continue")
	dialog.present()
	dialog.confirmed.connect(func() -> void:
		if _practice_code:
			dialog.queue_free()
			_practice_code.play(_practice_origin)
			return
		var completed: Dictionary = _recorder.finish_session("failed", logic.count_filled_cells(), elapsed_time, {
			"difficulty": difficulty,
			"strikes": logic.strikes,
		})
		_storage.save_replay(completed)
		dialog.queue_free()
		_restart_same_game()
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		if action == "continue":
			_can_continue_after_failure = true
			_update_button_states()
			_update_number_completion()
			_save_current_state()
			dialog.queue_free()
		elif action == "menu":
			if _practice_code:
				dialog.queue_free()
				SceneTransition.navigate(_practice_origin)
				return
			var completed: Dictionary = _recorder.finish_session("failed", logic.count_filled_cells(), elapsed_time, {
				"difficulty": difficulty,
				"strikes": logic.strikes,
			})
			_storage.save_replay(completed)
			clear_save()
			dialog.queue_free()
			SceneTransition.navigate(Scenes.SUDOKU_MENU)
	)


func _show_win_dialog() -> void:
	var time_text := TimeFormat.format_time(elapsed_time, true)
	var puzzle_label: String
	if rule_set == RULE_SET_MINI:
		puzzle_label = "Mini 6×6"
	else:
		puzzle_label = DIFFICULTY_NAMES[difficulty]
	var body_text := "You solved the %s puzzle in %s!" % [puzzle_label, time_text]
	if logic.hints_used > 0:
		body_text += "\nHints used: %d" % logic.hints_used
	show_completion_dialog("Congratulations!", body_text, Scenes.SUDOKU_MENU, _restart_same_game)


func _restart_same_game() -> void:
	var params := LaunchParams.new()
	params.rule_set = rule_set
	params.option_value = difficulty
	SceneTransition.navigate(Scenes.SUDOKU_GAME, func(game_scene: Node) -> void:
		game_scene.launch(params)
	)


func _setup_number_buttons(count: int) -> void:
	while _number_buttons.size() > count:
		_number_buttons.pop_back().queue_free()
	for i in range(_number_buttons.size() + 1, count + 1):
		var btn := Button.new()
		btn.text = str(i)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_override("font", MenuStyle.bold())
		btn.add_theme_font_size_override("font_size", 22)
		btn.pressed.connect(_on_number_pressed.bind(i))
		_style_number(btn)
		number_container.add_child(btn)
		_number_buttons.append(btn)


func _style_number(btn: Button) -> void:
	var neon := AppTheme.is_neon
	var ink := AppTheme.get_color("button_text") if neon else MenuStyle.ink()
	var fill := AppTheme.get_color("button_bg").lerp(ink.clamp(), 0.1) if neon else Color(ink, 0.07)
	var border := Color(ink.clamp(), 0.73 if neon else 0.29)
	MenuStyle.button(btn, ink, fill, border, 11)
	_style_toggle(btn)


func _style_toggle(btn: Button) -> void:
	var key := AppTheme.get_color("button_text").clamp().lightened(0.25) if AppTheme.is_neon else MenuStyle.accent()
	for state in ["pressed", "hover_pressed"]:
		btn.add_theme_stylebox_override(state, MenuStyle.panel(key, 11))
		btn.add_theme_color_override("font_%s_color" % state, MenuStyle.on_accent(key))
		btn.add_theme_color_override("icon_%s_color" % state, MenuStyle.on_accent(key))


func _setup_color_buttons() -> void:
	for child in color_container.get_children():
		child.queue_free()
	var palette := SudokuInteraction.get_color_palette(AppTheme.is_neon)
	for i in range(palette.size()):
		var btn := Button.new()
		btn.accessibility_name = COLOR_NAMES[i]
		btn.tooltip_text = COLOR_NAMES[i]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ink := MenuStyle.ink()
		var fill := palette[i]
		if i == 0:
			btn.icon = preload("res://assets/icons/mark.svg")
			btn.expand_icon = true
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			btn.add_theme_constant_override("icon_max_width", 24)
		var swatch := fill / MenuStyle.content_tint()
		MenuStyle.button(btn, ink, swatch, Color(ink, 0.4), 18)
		btn.pressed.connect(_on_color_pressed.bind(fill))
		color_container.add_child(btn)


func _on_color_pressed(color: Color) -> void:
	var res := interaction.on_color_pressed(
		logic,
		color,
		Time.get_ticks_msec() / 1000.0,
		_is_board_locked()
	)
	_apply_interaction_result(res)


func _is_board_locked() -> bool:
	if logic == null or is_paused:
		return true
	return logic.is_completed or (logic.is_failed and not _can_continue_after_failure)


func _get_leaderboard_mode() -> String:
	# Leaderboard: submit for easy/medium/hard/expert (all rule sets), Evil (standard only),
	# and Mini 6×6. Modes that don't match any supported leaderboard category are skipped.
	if rule_set == RULE_SET_MINI:
		return "mini"
	elif difficulty <= SudokuSolver.Difficulty.EXPERT:
		var diff_mode: String = DIFFICULTY_NAMES[difficulty].to_lower()
		if rule_set >= SudokuVariants.X:
			return SudokuVariants.mode_prefix(rule_set) + "_" + diff_mode
		if rule_set == RULE_SET_ANTI_KNIGHT:
			return "antiknight_" + diff_mode
		elif rule_set == RULE_SET_ANTI_KING:
			return "antiking_" + diff_mode
		elif rule_set == RULE_SET_KILLER:
			return "killer_" + diff_mode
		return diff_mode
	elif rule_set == RULE_SET_STANDARD and difficulty == SudokuSolver.Difficulty.EVIL:
		return DIFFICULTY_NAMES[difficulty].to_lower()
	return ""


func _record_game_over_analytics_event(won: bool) -> void:
	_analytics.log_event("game_over", {
		"game": "sudoku",
		"won": won,
		"difficulty": difficulty,
		"rule_set": rule_set,
		"elapsed_time": elapsed_time,
		"strikes": logic.strikes,
		"hints_used": logic.hints_used,
	})


func _log_game_over_analytics(won: bool) -> void:
	GameEvents.game_ended.emit("sudoku", "win" if won else "game_over", elapsed_time)
	if won:
		var mode := _get_leaderboard_mode()
		if mode != "":
			GameEvents.leaderboard_score_ready.emit("sudoku", mode, elapsed_time)
	_record_game_over_analytics_event(won)


## Refreshes the is_error state of cells based on active constraints or Killer cages.
## Called in free mode after any board change when constraints are active.
func _refresh_constraint_errors() -> void:
	if logic == null:
		return
	var error_mode: String = GameRulesRegistry.get_rule("sudoku", "error_mode")
	if error_mode == "strict":
		return
	if not is_killer and logic.constraints.is_empty():
		return
	var error_set: Dictionary = {}
	for idx: int in SudokuInteraction.compute_constraint_error_cells(logic, error_mode, _killer_constraint):
		error_set[idx] = true
	for i in logic.grid_cells:
		var cell := board.cells[i]
		if not is_killer and cell.is_given:
			continue
		cell.set_error(error_set.has(i))


func _count_filled_cells() -> int:
	return logic.count_filled_cells() if logic != null else 0


func _derive_seed_from_puzzle(values: Array[int]) -> int:
	# Legacy fallback for saves created before explicit replay seeds existed.
	# 17/31 are standard hash multipliers chosen for stable deterministic mixing.
	var seed := LEGACY_SEED_HASH_INITIAL
	for value in values:
		seed = int((seed * LEGACY_SEED_HASH_MULTIPLIER + int(value)) & 0x7fffffff)
	return seed


func _record_sudoku_completion(diff: int, time: float, was_strict: bool, won: bool) -> void:
	_stats.record("sudoku", {
		"type": "completion",
		"difficulty": diff,
		"rule_set": rule_set,
		"time": time,
		"was_strict": was_strict,
		"won": won,
	})
	# Mini uses its own completion counter; difficulty counters are 9×9-only.
	if rule_set == RULE_SET_MINI:
		_stats.increment_counter("sudoku", "completed_mini")
	else:
		_stats.increment_counter("sudoku", "completed_d%d" % diff)
	# Track best time — use a separate key per rule_set so variant bests don't
	# compete with standard bests.
	var best_key := _best_time_key(diff)
	var best_ms: int = _stats.get_counter("sudoku", best_key)
	if best_ms == 0 or time * 1000 < best_ms:
		_stats.set_counter("sudoku", best_key, int(time * 1000))
	# Streak tracking
	if was_strict:
		if won:
			var streak: int = _stats.get_counter("sudoku", "current_streak") + 1
			_stats.set_counter("sudoku", "current_streak", streak)
			var best_streak: int = _stats.get_counter("sudoku", "best_streak")
			if streak > best_streak:
				_stats.set_counter("sudoku", "best_streak", streak)
			if rule_set != RULE_SET_MINI:
				_stats.increment_counter("sudoku", "won_d%d" % diff)
		else:
			_stats.set_counter("sudoku", "current_streak", 0)
			if rule_set != RULE_SET_MINI:
				_stats.increment_counter("sudoku", "lost_d%d" % diff)


func _best_time_key(diff: int) -> String:
	if rule_set >= SudokuVariants.X:
		return "best_%s_d%d" % [SudokuVariants.mode_prefix(rule_set), diff]
	if rule_set == RULE_SET_MINI:
		return "best_mini"
	elif rule_set == RULE_SET_ANTI_KNIGHT:
		return "best_ak_d%d" % diff
	elif rule_set == RULE_SET_ANTI_KING:
		return "best_aking_d%d" % diff
	elif rule_set == RULE_SET_KILLER:
		return "best_killer_d%d" % diff
	return "best_d%d" % diff


func _get_best_time(diff: int) -> float:
	var best_ms: int = _stats.get_counter("sudoku", _best_time_key(diff))
	if best_ms == 0:
		return -1.0
	return float(best_ms) / 1000.0
