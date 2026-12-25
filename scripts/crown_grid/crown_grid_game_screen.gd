extends GameScreen
class_name CrownGridGameScreen

## Crown Grid game screen — board, timer, controls, tier-based difficulty.

const TIER_NAMES := {
	CrownGridGenerator.TIER_EASY: "Easy",
	CrownGridGenerator.TIER_MEDIUM: "Medium",
	CrownGridGenerator.TIER_HARD: "Hard",
	CrownGridGenerator.TIER_EXPERT: "Expert",
}

## Maps a tier constant to its leaderboard mode key (matches server BOARD_CONFIG).
const TIER_KEYS := {
	CrownGridGenerator.TIER_EASY: "easy",
	CrownGridGenerator.TIER_MEDIUM: "medium",
	CrownGridGenerator.TIER_HARD: "hard",
	CrownGridGenerator.TIER_EXPERT: "expert",
}

# Launch params
var _tier: int = CrownGridGenerator.TIER_EASY
var _tier_size: int = 6
var _is_paused: bool = false

# Logic
var logic: CrownGridLogic = CrownGridLogic.new()

# Background puzzle generator
var _async_gen: AsyncPuzzleGenerator = AsyncPuzzleGenerator.new()
var _pending_seed: int = -1

# Node refs
@onready var board: CrownGridBoard = %CrownGridBoard
@onready var inspect_button: Button = %SecondTool
@onready var regions: Control = %Regions
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var pause_button: Button = %PauseButton
@onready var back_button: Button = %BackButton
@onready var settings_button: Button = %SettingsButton
@onready var spinner: Control = %Spinner


# ---------------------------------------------------------------------------
# GameScreen overrides
# ---------------------------------------------------------------------------

func _get_game_id() -> String:
	return "crown_grid"


func _get_scene_path() -> String:
	return Scenes.CROWN_GRID_GAME


func _get_help_topic() -> String:
	return "crown_grid_double" if logic.rule_set == CrownGridLogic.RULE_DOUBLE else "crown_grid"


func _puzzle_name() -> String:
	return "Double Crown" if logic.rule_set == CrownGridLogic.RULE_DOUBLE else "Crown Grid"


func _is_initialized() -> bool:
	return logic.size > 0 and not logic.regions.is_empty()


func _is_completed() -> bool:
	return logic.is_completed


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data["elapsed_time"] = elapsed_time
	data["tier"] = _tier
	data["replay_id"] = replay_id
	data["random_seed"] = random_seed
	return data


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	return {
		"game": "crown_grid",
		"rule_set": logic.rule_set,
		"tier": _tier,
		"size": _tier_size,
		"elapsed_time": elapsed_time,
		"is_completed": logic.is_completed,
		"is_paused": _is_paused,
		"hints_used": logic.hints_used,
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	spinner.add_theme_color_override("font_color", MenuStyle.ink())


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	board.crown_requested.connect(_on_cell_tapped.bind(true))
	board.cells_dragged.connect(_on_cells_dragged)
	GameRulesRegistry.rule_changed.connect(_on_rule_changed)
	inspect_button.toggled.connect(_on_inspect_toggled)
	regions.draw.connect(_draw_regions)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	pause_button.pressed.connect(_on_pause)
	back_button.pressed.connect(_on_back)
	_update_button_states()


func start_new_game(tier: int, rule_set := CrownGridLogic.RULE_CLASSIC, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true  # prevent deferred auto-resume while generating
	logic.rule_set = rule_set
	_tier = tier
	var sizes := DoubleCrownGenerator.TIER_SIZES if rule_set == CrownGridLogic.RULE_DOUBLE else CrownGridGenerator.TIER_SIZES
	if not sizes.has(tier) or rule_set not in [CrownGridLogic.RULE_CLASSIC, CrownGridLogic.RULE_DOUBLE]:
		push_warning("Crown Grid: invalid rule set %d or tier %d" % [rule_set, tier])
		_show_generation_failed_dialog()
		return
	_tier_size = sizes[tier]
	_start_generation(forced_seed)  # begin_session() is deferred to _on_generation_done()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, params.rule_set)


func resume_game(data: Dictionary) -> void:
	logic.rule_set = int(data.get("rule_set", CrownGridLogic.RULE_CLASSIC))
	_tier = int(data.get("tier", CrownGridGenerator.TIER_EASY))
	_tier_size = int(data.get("size", 6))
	begin_session(data)


# ---------------------------------------------------------------------------
# Session ceremony hooks
# ---------------------------------------------------------------------------

func _should_tick_timer() -> bool:
	return not logic.is_completed and not _is_paused and _is_initialized()


func _get_start_crash_params() -> Dictionary:
	return {"tier": _tier, "size": _tier_size, "rule_set": logic.rule_set}


func _get_resume_crash_params(_saved_data: Dictionary) -> Dictionary:
	return _get_start_crash_params()


func _get_initial_state() -> Dictionary:
	return {
		"tier": _tier,
		"rule_set": logic.rule_set,
		"size": logic.size,
		"regions": Array(logic.regions),
		"solution": logic.solution.duplicate(),
		"cells": Array(logic.cells),
		"auto_mark": logic.auto_mark,
	}


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		if _pending_seed >= 0:
			random_seed = _pending_seed
			_pending_seed = -1
		_apply_board_from_logic()
	else:
		_load_from_save(saved_data)


func _increment_stats() -> void:
	_stats.increment_counter("crown_grid", "games_started")
	_stats.increment_counter("crown_grid", "started_" + CrownGridStatsScreen.tier_key(_tier, logic.rule_set))


func _get_analytics_params() -> Dictionary:
	return {"game": "crown_grid", "tier": _tier, "size": _tier_size, "rule_set": logic.rule_set}


# ---------------------------------------------------------------------------
# Generation
# ---------------------------------------------------------------------------

func _start_generation(forced_seed: int = -1) -> void:
	_async_gen.cancel()
	var tier := _tier
	var rule_set := logic.rule_set
	var is_double := rule_set == CrownGridLogic.RULE_DOUBLE

	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), tier, rule_set))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			_apply_generated_puzzle(cached["result"] as Dictionary, int(cached["seed"]))
			return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	if spinner:
		spinner.visible = true
	if settings_button:
		settings_button.disabled = true
	if board:
		board.visible = false
	_update_button_states()

	var gen_seed := forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			if is_double:
				return DoubleCrownGenerator.generate(tier, gen_seed, is_cancelled)
			return CrownGridGenerator.generate(tier, gen_seed, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_done(result if result is Dictionary else {}, gen_seed)
	)


func _on_generation_done(result: Dictionary, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	_apply_generated_puzzle(result, gen_seed)


func _apply_generated_puzzle(result: Dictionary, gen_seed: int) -> void:
	if spinner:
		spinner.visible = false
	if settings_button:
		settings_button.disabled = false

	if result.is_empty():
		_suppress_auto_resume = true
		push_warning("CrownGridGameScreen: generation failed for tier %d seed %d" % [_tier, gen_seed])
		_show_generation_failed_dialog()
		return

	var p_size: int = result["size"]
	var p_regions: PackedInt32Array = result["regions"]
	var p_solution: Array[int] = result["solution"]
	var p_auto_mark: bool = GameRulesRegistry.get_rule("crown_grid", "auto_mark", false)
	var p_assistance: int = CrownGridLogic.ASSISTANCE_FREE
	if GameRulesRegistry.get_rule("crown_grid", "strict_assistance", false):
		p_assistance = CrownGridLogic.ASSISTANCE_STRICT

	logic.init_new_game(p_size, p_regions, p_solution, p_auto_mark, p_assistance, logic.rule_set)
	_tier_size = p_size
	_pending_seed = gen_seed

	# Now run the full session ceremony: replay setup, stats, achievements, initial save.
	begin_session({}, gen_seed)


func _load_from_save(data: Dictionary) -> void:
	if spinner:
		spinner.visible = false
	logic.init_from_save(data)
	_tier = int(data.get("tier", _tier))
	_tier_size = logic.size
	_apply_board_from_logic()


func _apply_board_from_logic() -> void:
	board.setup(logic.size, logic.regions, logic.rule_set, logic.auto_mark)
	board.visible = true
	%Title.text = _puzzle_name() + "  ·  " + TIER_NAMES.get(_tier, "")
	_refresh_board()
	# _save_current_state() is not called here — begin_session() / callers handle it.


func _refresh_board() -> void:
	board.set_cells(logic.cells)
	if logic.rule_set == CrownGridLogic.RULE_CLASSIC:
		board.set_violations(logic.get_violations())
	%Progress.text = "%d / %d crowns" % [logic.cells.count(CrownGridLogic.CELL_CROWN), logic.size * logic.quota]
	_update_button_states()


func _on_rule_changed(game_id: String, key: String) -> void:
	if game_id != _get_game_id() or not _is_initialized() or logic.is_completed:
		return
	if key == "auto_mark":
		logic.auto_mark = GameRulesRegistry.get_rule(game_id, key, false)
		board.auto_mark = logic.auto_mark
		if logic.rule_set == CrownGridLogic.RULE_DOUBLE:
			_recorder.record_input(elapsed_time, "board_state_snapshot", {
				"cells": Array(logic.cells), "auto_mark": logic.auto_mark,
			})
	elif key == "strict_assistance":
		logic.assistance_mode = CrownGridLogic.ASSISTANCE_STRICT if GameRulesRegistry.get_rule(game_id, key, false) \
				else CrownGridLogic.ASSISTANCE_FREE
	else:
		return
	_refresh_board()
	_save_current_state()


func _show_generation_failed_dialog() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Generation Failed"
	dialog.dialog_text = "Could not generate a puzzle.\nPlease try again."
	dialog.ok_button_text = "Back to Menu"
	dialog.min_size = Vector2i(280, 0)
	add_child(dialog)
	dialog.popup_centered()
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		SceneTransition.navigate(Scenes.CROWN_GRID_MENU)
	)


# ---------------------------------------------------------------------------
# Input handlers
# ---------------------------------------------------------------------------

func _can_edit() -> bool:
	return _should_tick_timer() and not (inspect_button and inspect_button.button_pressed)


func _on_cell_tapped(cell: Vector2i, direct_crown := false) -> void:
	if not _should_tick_timer():
		return
	if inspect_button.button_pressed:
		_sound.play_select()
		board.inspected_region = logic.get_region(cell.x, cell.y)
		_update_button_states()
		return

	var result := logic.tap_cell(cell.x, cell.y, direct_crown)
	if not result.changed:
		if result.rejected:
			%Layout.set_status("Strict assistance: a crown cannot go here.", "text_error")
			_sound.play_error()
			_haptic.vibrate_light()
		return

	start_timer()
	_recorder.record_input(elapsed_time, "cell_state_changed", {
		"col": cell.x,
		"row": cell.y,
		"new_state": result.new_state,
	})

	if result.new_state == CrownGridLogic.CELL_CROWN and not result.auto_marked.is_empty():
		var auto_cols: Array = []
		var auto_rows: Array = []
		for ac in result.auto_marked:
			auto_cols.append(ac.x)
			auto_rows.append(ac.y)
		_recorder.record_input(elapsed_time, "exclusions_painted", {"cols": auto_cols, "rows": auto_rows})

	_refresh_board()
	if result.new_state == CrownGridLogic.CELL_CROWN:
		if board.violation_cells.has(cell):
			_sound.play_error()
			_haptic.vibrate_error()
		else:
			_sound.play_place()
			_haptic.vibrate_light()
		if AppTheme.is_neon:
			EffectFactory.neon_ring(board, board.get_cell_center(cell.x, cell.y),
					Color(1.5, 1.2, 0.0), board._get_cell_size() * 2.0, 0.2, 0.3)
	else:
		if result.new_state == CrownGridLogic.CELL_EMPTY:
			_sound.play_erase()
		else:
			_sound.play_pencil()
		_haptic.vibrate_light()

	if result.game_won:
		_handle_win()
	else:
		_save_current_state()


func _on_cells_dragged(paint_cells: Array[Vector2i]) -> void:
	if not _can_edit():
		return

	var result := logic.paint_excluded(paint_cells)
	if result.changed_cells.is_empty():
		return
	start_timer()
	if result.new_state == CrownGridLogic.CELL_EMPTY:
		_sound.play_erase()
	else:
		_sound.play_pencil()

	var cols: Array = []
	var rows: Array = []
	for c in result.changed_cells:
		cols.append(c.x)
		rows.append(c.y)
	_recorder.record_input(elapsed_time, "exclusions_painted", {
		"cols": cols, "rows": rows, "new_state": result.new_state,
	})
	_haptic.vibrate_light()
	_refresh_board()
	_save_current_state()


func _on_undo() -> void:
	if not _can_edit() or not logic.can_undo():
		return
	logic.undo()
	_sound.play_erase()
	_recorder.record_input(elapsed_time, "board_state_snapshot", {"cells": Array(logic.cells)})
	_refresh_board()
	_save_current_state()


func _on_redo() -> void:
	if not _can_edit() or not logic.can_redo():
		return
	logic.redo()
	_sound.play_place()
	_recorder.record_input(elapsed_time, "board_state_snapshot", {"cells": Array(logic.cells)})
	_refresh_board()
	_save_current_state()


func _on_hint() -> void:
	if not _can_edit():
		return
	var result := logic.use_hint()
	if not result.applied:
		return
	start_timer()
	_sound.play_cue(&"hint")

	if board:
		_refresh_board()
		if not result.game_won:
			if not result.reason.is_empty():
				%Layout.set_status(result.reason, "text_secondary")
			board.hint_cells.assign([result.cell] if result.cell.x >= 0 else result.changed_cells)
			board.queue_redraw()

	_crash.register_user_action("crown_grid_hint_used")

	if result.cell.x >= 0:
		_recorder.record_input(elapsed_time, "hint_applied", {
			"col": result.cell.x,
			"row": result.cell.y,
			"new_state": result.new_state,
		})
		if not result.auto_marked.is_empty():
			var auto_cols: Array = []
			var auto_rows: Array = []
			for ac in result.auto_marked:
				auto_cols.append(ac.x)
				auto_rows.append(ac.y)
			_recorder.record_input(elapsed_time, "exclusions_painted", {"cols": auto_cols, "rows": auto_rows})
		_haptic.vibrate_medium()
	else:
		var hint_cols: Array = []
		var hint_rows: Array = []
		for hc in result.changed_cells:
			hint_cols.append(hc.x)
			hint_rows.append(hc.y)
		_recorder.record_input(elapsed_time, "hint_applied", {
			"type": "exclusions",
			"cols": hint_cols,
			"rows": hint_rows,
		})

	if result.game_won:
		_handle_win()
	else:
		_save_current_state()


func _on_pause() -> void:
	_is_paused = toggle_pause_ui(_is_paused, pause_button, board, "crown_grid_pause_toggled")
	%Paused.visible = _is_paused
	_update_button_states()


func _on_back() -> void:
	_async_gen.cancel()
	_crash.register_user_action("crown_grid_back_to_menu")
	if _is_initialized() and not logic.is_completed:
		if logic.rule_set == CrownGridLogic.RULE_CLASSIC:
			var completed: Dictionary = _recorder.finish_session("abandoned", 0, elapsed_time, {
				"tier": _tier, "size": _tier_size, "rule_set": logic.rule_set,
			})
			_storage.save_replay(completed)
			_stats.set_counter("general", "current_win_streak", 0)
			_achievements.check_stats()
		_save_current_state()
	navigate_to_menu(Scenes.CROWN_GRID_MENU)


# ---------------------------------------------------------------------------
# Win handling
# ---------------------------------------------------------------------------

func _get_leaderboard_mode() -> String:
	var prefix := "double_" if logic.rule_set == CrownGridLogic.RULE_DOUBLE else ""
	return prefix + TIER_KEYS[_tier]


func _handle_win() -> void:
	_recorder.record_input(elapsed_time, "game_completed", {"tier": _tier, "rule_set": logic.rule_set})
	complete_session("win", logic.hints_used, {
		"tier": _tier,
		"size": _tier_size,
		"rule_set": logic.rule_set,
		"hints_used": logic.hints_used,
	}, _get_leaderboard_mode(), elapsed_time)

	var key := CrownGridStatsScreen.tier_key(_tier, logic.rule_set)
	var is_new_best := record_timed_win(
		"best_" + key,
		"completed_" + key,
		{
			"type": "completion",
			"tier": _tier,
			"rule_set": logic.rule_set,
			"time": elapsed_time,
		}
	)
	_analytics.log_event("game_over", {
		"game": "crown_grid",
		"won": true,
		"tier": _tier,
		"rule_set": logic.rule_set,
		"size": _tier_size,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})

	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), is_new_best, Color(1.5, 1.2, 0.0), board._get_cell_size() * 7.0)
	_warm_next_puzzle()
	var t := get_tree().create_timer(0.5)
	t.timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	var tier := _tier
	var rule_set := logic.rule_set
	var is_double := rule_set == CrownGridLogic.RULE_DOUBLE
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), tier, rule_set),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			if is_double:
				return DoubleCrownGenerator.generate(tier, next_seed, is_cancelled)
			return CrownGridGenerator.generate(tier, next_seed, is_cancelled)
	)


func _show_win_dialog() -> void:
	var tier_name: String = TIER_NAMES.get(_tier, "")
	var body_text := "You solved the %s puzzle\nin %s!" % [tier_name, TimeFormat.format_time(elapsed_time, true)]
	if logic.hints_used > 0:
		body_text += "\nHints used: %d" % logic.hints_used
	var heading := "Double Crown complete!" if logic.rule_set == CrownGridLogic.RULE_DOUBLE else "Puzzle solved!"
	show_completion_dialog(heading, body_text, Scenes.CROWN_GRID_MENU, _restart_same_tier)


func _restart_same_tier() -> void:
	var t := _tier
	var rules := logic.rule_set
	SceneTransition.navigate(Scenes.CROWN_GRID_GAME, func(scene: Node) -> void:
		scene.start_new_game(t, rules)
	)


# ---------------------------------------------------------------------------
# UI helpers
# ---------------------------------------------------------------------------

func _update_button_states() -> void:
	var active := _should_tick_timer()
	var editing := _can_edit()
	board.swipe_enabled = editing
	pause_button.disabled = not _is_initialized() or logic.is_completed
	%FirstTool.disabled = not active
	inspect_button.disabled = not active
	undo_button.disabled = not editing or not logic.can_undo()
	redo_button.disabled = not editing or not logic.can_redo()
	hint_button.disabled = not editing
	regions.queue_redraw()
	if _is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif not _is_initialized():
		%Layout.set_status("")
	elif logic.is_completed:
		%Layout.set_status("All crowns placed!")
	elif inspect_button.button_pressed:
		var region := board.inspected_region
		if region < 0:
			%Layout.set_status("Tap a square to trace its region.")
		else:
			var squares := logic.regions.count(region)
			var crowns := board.counts[2 * logic.size + region]
			%Layout.set_status("Region %d  ·  %d %s  ·  %d %s" % [region + 1, squares,
					"square" if squares == 1 else "squares", crowns, "crown" if crowns == 1 else "crowns"])
	elif not board.violation_cells.is_empty():
		%Layout.set_status("Outlined crowns conflict. Tap one to clear it.", "text_error")
	elif logic.rule_set == CrownGridLogic.RULE_DOUBLE:
		%Layout.set_status("Two per row, column and region. No touching.\nTap for X, then crown. Swipe to mark or erase.")
	else:
		%Layout.set_status("Tap for X, twice for a crown.\nSwipe from a blank to mark or an X to erase.")


func _on_inspect_toggled(_enabled: bool) -> void:
	board.inspected_region = -1
	_update_button_states()


func _draw_regions() -> void:
	if not _is_initialized() or _is_paused:
		return
	var step := minf(29, regions.size.x / logic.size)
	var side := minf(21, step - 4)
	for r in logic.size:
		var center := Vector2(regions.size.x - (logic.size - r - 0.5) * step, regions.size.y * 0.5)
		var rect := Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side)
		var gem := MenuStyle.panel(CrownGridBoard.REGION_PALETTE[r], 6, Color("ffffff66"))
		if r == board.inspected_region:
			gem.set_border_width_all(2)
			gem.border_color = Color.WHITE
		regions.draw_style_box(gem, rect)
		var count := board.counts[2 * logic.size + r]
		if count == logic.quota:
			regions.draw_polyline([center + Vector2(-0.24, 0) * side, center + Vector2(-0.06, 0.2) * side,
					center + Vector2(0.24, -0.22) * side], Color("191630"), 1.8, true)
		elif count > 0:
			regions.draw_string(get_theme_default_font(), rect.position + Vector2(0, side * 0.8),
					"!" if count > logic.quota else str(count),
					HORIZONTAL_ALIGNMENT_CENTER, side, int(side * 0.9), Color("191630"))


# ---------------------------------------------------------------------------
# Teardown / cancellation
# ---------------------------------------------------------------------------

func _exit_tree() -> void:
	_async_gen.cancel()
	super._exit_tree()
