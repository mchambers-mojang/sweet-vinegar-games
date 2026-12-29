extends GameScreen

## Blockudoku game screen — board, score, block tray, drag-to-place


const BLOCKS_PER_SET := 3
const DEAL_TIME := 0.18
const DEAL_STAGGER := 0.045
const ROTATE_TAP_DISTANCE_THRESHOLD := 12.0
const COMBO_PULSE_BASE_SCALE := 1.02
const COMBO_PULSE_SCALE_PER_COMBO := 0.002
const COMBO_PULSE_MAX_SCALE := 1.04
const COMBO_PULSE_HALF_DURATION := 0.15

# Pure game logic — all rule decisions delegated here
var logic: BlockudokuLogic

var is_paused := false
var _new_best_shown: bool = false

# Drag state
var _dragging: bool = false
var _drag_block_index: int = -1
var _drag_shape: Array = []
var _drag_start_screen_pos: Vector2 = Vector2.ZERO
var _drag_moved: bool = false
var _drag_last_grid_pos := Vector2i(-999, -999)
var _board_pulse_tween: Tween = null

# Node references
@onready var board: BlockudokuBoard = %BlockudokuBoard
@onready var score_label: Label = %Progress
@onready var back_button: Button = %BackButton
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var block_tray: HBoxContainer = %BlockTray
@onready var settings_button: Button = %SettingsButton

var _rng := RandomNumberGenerator.new()

# Block tray piece display nodes
var _tray_panels: Array[Control] = []
var _deals: Array[BoardMotion] = []


# --- GameScreen overrides ---

func _get_game_id() -> String:
	return "blockudoku"


func _get_scene_path() -> String:
	return Scenes.BLOCKUDOKU_GAME


func _is_initialized() -> bool:
	return logic != null and not logic.available_blocks.is_empty()


func _is_completed() -> bool:
	return logic != null and logic.is_game_over


func _serialize_state() -> Dictionary:
	return {
		"score": logic.score,
		"turns": logic.turns,
		"combo_count": logic.combo_count,
		"new_best_shown": _new_best_shown,
		"elapsed_time": elapsed_time,
		"board_state": board.get_state(),
		"available_blocks": _serialize_blocks(logic.available_blocks),
		"blocks_placed_this_set": logic.blocks_placed_this_set,
		"random_seed": random_seed,
		"rng_state": _rng.state,
		"replay_id": replay_id,
	}


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	return {
		"game": "blockudoku",
		"score": logic.score,
		"turns": logic.turns,
		"combo_count": logic.combo_count,
		"elapsed_time": elapsed_time,
		"is_game_over": logic.is_game_over,
		"blocks_placed_this_set": logic.blocks_placed_this_set,
		"available_block_count": logic.available_blocks.size(),
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	# Match the board's glass even when the deck dims its text and buttons.
	block_tray.modulate = Color.WHITE / MenuStyle.content_tint()
	%Trophy.modulate = AppTheme.custom_color("text_secondary", Color(1, 0.87, 0.55))
	%Best.add_theme_color_override("font_color",
			AppTheme.get_color("timer_text") if AppTheme.is_neon else Color(1, 0.87, 0.55))


func _on_game_screen_ready() -> void:
	back_button.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	undo_button.pressed.connect(_on_undo_pressed)
	redo_button.pressed.connect(_on_redo_pressed)
	board.clear_sweep_started.connect(_play_shatter_sound)
	for i in BLOCKS_PER_SET:
		var panel := Control.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var glass := ShaderMaterial.new()
		glass.shader = BlockudokuBoard.GLASS
		glass.set_shader_parameter("tray", true)
		panel.material = glass
		panel.draw.connect(_draw_slot.bind(panel, i))
		panel.gui_input.connect(_on_slot_input.bind(panel, i))
		block_tray.add_child(panel)
		_tray_panels.append(panel)
		_deals.append(BoardMotion.new(panel))


func start_new_game() -> void:
	_new_best_shown = false
	begin_session()


func launch(_params: LaunchParams) -> void:
	start_new_game()


func resume_game(data: Dictionary) -> void:
	_new_best_shown = data.get("new_best_shown", false)
	begin_session(data)


# --- Session ceremony hooks ---

func _should_tick_timer() -> bool:
	return logic != null and not logic.is_game_over and not is_paused


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, "blockudoku_pause_toggled")
	%Paused.visible = is_paused
	%PauseButton.visible = is_paused
	block_tray.visible = not is_paused
	_update_status()
	_update_undo_redo_buttons()


func _update_status() -> void:
	if is_paused:
		%Status.text = "Tap Resume to continue."
	else:
		%Status.text = "Drag to place  ·  Tap to rotate" if logic.rotation_mode else "Drag a piece onto the board"


func _handle_shortcut_undo() -> bool:
	if _dragging or (board != null and board.is_clear_animating):
		return false
	return super._handle_shortcut_undo()


func _handle_shortcut_redo() -> bool:
	if _dragging or (board != null and board.is_clear_animating):
		return false
	return super._handle_shortcut_redo()


func _get_resume_crash_params(saved_data: Dictionary) -> Dictionary:
	return {"score": saved_data.get("score", 0)}


func _get_initial_state() -> Dictionary:
	return {
		"board_state": board.get_state(),
		"available_blocks": _serialize_blocks(logic.available_blocks),
	}


func _get_settings_snapshot() -> Dictionary:
	return {
		"drag_offset": GameRulesRegistry.get_rule("blockudoku", "drag_offset"),
		"show_timer": PlatformSettings.show_timer,
	}


func _setup_game(saved_data: Dictionary) -> void:
	_stop_deal()
	var rotation_mode: bool = GameRulesRegistry.get_rule("blockudoku", "rotation_mode")
	logic = BlockudokuLogic.new(rotation_mode)
	_update_status()
	logic.clear_undo_history()
	if saved_data.is_empty():
		_rng.seed = random_seed
		board.reset()
		_deal_new_blocks()
		_update_score_display()
		_update_undo_redo_buttons()
	else:
		# Restore seed first, then override the full internal state if available.
		_rng.seed = random_seed
		if saved_data.has("rng_state"):
			_rng.state = int(saved_data.get("rng_state", 0))
		var board_state: Dictionary = saved_data.get("board_state", {})
		board.set_state(board_state)
		# Build logic state from saved data — board_grid comes from board_state
		var logic_state := {
			"board_grid": board_state.get("grid", []),
			"score": saved_data.get("score", 0),
			"turns": saved_data.get("turns", 0),
			"combo_count": saved_data.get("combo_count", 0),
			"is_game_over": false,
			"available_blocks": saved_data.get("available_blocks", []),
			"blocks_placed_this_set": saved_data.get("blocks_placed_this_set", 0),
		}
		logic.set_state(logic_state)
		_refresh_tray()
		_update_score_display()
		_update_undo_redo_buttons()


func _increment_stats() -> void:
	_stats.increment_counter("blockudoku", "games_played")


func _get_analytics_params() -> Dictionary:
	return {"game": "blockudoku"}


func _deal_new_blocks() -> void:
	var new_shapes: Array[Array] = BlockudokuShapes.pick_random(BLOCKS_PER_SET, _rng)
	for i in new_shapes.size():
		new_shapes[i] = BlockudokuShapes.normalize(new_shapes[i])
	logic.deal_blocks(new_shapes)
	_refresh_tray(true)


func _stop_deal() -> void:
	for motion in _deals:
		motion.clear()


func _refresh_tray(deal := false) -> void:
	for i in _tray_panels.size():
		var panel := _tray_panels[i]
		var used := i >= logic.available_blocks.size() or logic.available_blocks[i].is_empty()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if used else Control.MOUSE_FILTER_STOP
		if deal and not used:
			_deals[i].play(DEAL_TIME + i * DEAL_STAGGER)
		elif used:
			_deals[i].clear()
		panel.queue_redraw()


func _draw_slot(panel: Control, index: int) -> void:
	if not logic or index >= logic.available_blocks.size() or logic.available_blocks[index].is_empty():
		return
	var shape := logic.available_blocks[index]
	var bounds := Vector2(BlockudokuShapes.get_bounds(shape))
	var color := BlockudokuBoard.tile_color(BlockudokuShapes.get_shape_color(shape))
	var available := (panel.size - Vector2.ONE * 10.0) / bounds
	var side := minf(32.0, minf(available.x, available.y))
	# Only move the drawing. The whole slot accepts a grab from frame one.
	var progress := _deals[index].progress()
	var delay := index * DEAL_STAGGER
	var t := clampf((progress * (DEAL_TIME + delay) - delay) / DEAL_TIME, 0.0, 1.0)
	var lift := 1.0 - BoardMotion.settle(t)
	side *= 1.0 - 0.52 * lift
	var offset := (panel.size - bounds * side) * 0.5 + Vector2.DOWN * panel.size.y * 0.20 * lift
	var tiles := PackedColorArray()
	tiles.resize(BlockudokuBoard.GRID_SIZE * BlockudokuBoard.GRID_SIZE)
	tiles.fill(Color.TRANSPARENT)
	for cell: Vector2i in shape:
		if not Rect2i(0, 0, BlockudokuBoard.GRID_SIZE, BlockudokuBoard.GRID_SIZE).has_point(cell):
			push_error("Blockudoku: tray cell outside the grid: %s" % cell)
			return
		tiles[cell.y * BlockudokuBoard.GRID_SIZE + cell.x] = color
	var glass := panel.material as ShaderMaterial
	glass.set_shader_parameter("dimensions", bounds)
	glass.set_shader_parameter("tiles", tiles)
	panel.draw_rect(Rect2(offset, bounds * side), Color.WHITE)


func _on_slot_input(event: InputEvent, panel: Control, index: int) -> void:
	if not _should_tick_timer() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and event.index != 0:
		return
	# GUI events are slot-local, including the scaled deck on wide screens.
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		var screen_pos: Vector2 = panel.get_global_transform() * event.position
		if event.canceled:
			_finish_interaction()
		elif event.pressed and not _dragging:
			_start_drag(index, screen_pos)
		elif not event.pressed and _drag_block_index == index:
			_end_drag(screen_pos)
	elif _dragging and _drag_block_index == index and (event is InputEventMouseMotion or event is InputEventScreenDrag):
		_update_drag(panel.get_global_transform() * event.position)


func _start_drag(index: int, screen_pos: Vector2) -> void:
	if board.is_clear_animating:
		# A newly dealt set is playable even if the previous set's clear is fading.
		if logic.blocks_placed_this_set != 0:
			return
		board.finish_clear_animation()
	_deals[index].clear()
	_dragging = true
	_drag_block_index = index
	_drag_shape = logic.available_blocks[index].duplicate(true)
	_drag_start_screen_pos = screen_pos
	_drag_moved = false
	_drag_last_grid_pos = Vector2i(-999, -999)
	_recorder.record_input(elapsed_time, "piece_selected", {
		"tray_index": index,
	})
	DragEffect.suppress()

	# Visual + haptic feedback on grab
	_sound.play_select()
	_haptic.vibrate_light()
	if index < _tray_panels.size():
		var panel := _tray_panels[index]
		panel.queue_redraw()
		panel.pivot_offset = panel.size / 2.0
		var tw := create_tween().set_parallel()
		tw.tween_property(panel, "scale", Vector2.ONE * 1.07, 0.1).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tw.tween_property(panel, "modulate", Color(1.3, 1.3, 1.3, 1.0), 0.1)

	_update_board_preview(screen_pos)


func _update_drag(screen_pos: Vector2) -> void:
	if not _drag_moved and screen_pos.distance_to(_drag_start_screen_pos) >= ROTATE_TAP_DISTANCE_THRESHOLD:
		_drag_moved = true
	_update_board_preview(screen_pos)


func _drag_grid_position(screen_pos: Vector2) -> Vector2i:
	var local_pos := board.get_global_transform().affine_inverse() * screen_pos
	var side := board._get_cell_size()
	var offset: float = side * GameRulesRegistry.get_rule("blockudoku", "drag_offset")
	# Keep the last row reachable before the tray (portrait) or screen edge
	# (landscape), even with a three-cell finger offset.
	var bottom := board.grid_rect().end.y
	var limit := get_viewport_rect().size.y - board.global_position.y
	var tray_top := block_tray.global_position.y - board.global_position.y
	if tray_top >= bottom:
		limit = minf(limit, tray_top)
	if bottom + offset > limit:
		offset = lerpf(offset, limit - bottom, smoothstep(bottom - 2.0 * side, limit, local_pos.y))
	local_pos.y -= offset
	return board.screen_to_grid(local_pos)


func _update_board_preview(screen_pos: Vector2) -> void:
	var grid_pos := _drag_grid_position(screen_pos)
	if grid_pos == _drag_last_grid_pos:
		return
	# Only haptic if we've moved before (skip initial grab) and piece is on the board
	if _drag_last_grid_pos != Vector2i(-999, -999) and grid_pos.x >= 0 and grid_pos.x < 9 and grid_pos.y >= 0 and grid_pos.y < 9:
		_sound.play_pencil()
		_haptic.vibrate_light()
	_drag_last_grid_pos = grid_pos
	board.show_preview(_drag_shape, grid_pos.x, grid_pos.y)


func _finish_interaction() -> void:
	if not _dragging:
		return
	_release_drag()
	_drag_block_index = -1
	_drag_shape = []


func _release_drag() -> void:
	_dragging = false
	_haptic.stop()
	DragEffect.unsuppress()
	board.clear_preview()

	# Reset tray panel visual
	if _drag_block_index >= 0 and _drag_block_index < _tray_panels.size():
		var panel := _tray_panels[_drag_block_index]
		panel.queue_redraw()
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(panel, "scale", Vector2(1.0, 1.0), 0.12).set_ease(Tween.EASE_OUT)
		tw.tween_property(panel, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.12)


func _end_drag(screen_pos: Vector2) -> void:
	if not _dragging:
		return
	_release_drag()
	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()
	var grid_pos := _drag_grid_position(screen_pos)

	# Tap = rotate (when rotation mode enabled)
	if logic.rotation_mode and not _drag_moved and _drag_block_index >= 0 and _drag_block_index < logic.available_blocks.size():
		var shape: Array = logic.available_blocks[_drag_block_index]
		if shape.size() > 0:
			logic.apply_rotation(_drag_block_index)
			_sound.play_select()
			var rotated_shape: Array = logic.available_blocks[_drag_block_index]
			_recorder.record_input(elapsed_time, "piece_rotated", {
				"tray_index": _drag_block_index,
				"shape": _serialize_shape(rotated_shape),
			})
			if _drag_block_index < _tray_panels.size():
				_tray_panels[_drag_block_index].queue_redraw()
			_save_current_state()
		_drag_block_index = -1
		_drag_shape = []
		return

	# Attempt placement via the logic module (validates + mutates logic board_grid).
	# Pass the current board visual so the undo entry captures the "before" colour state.
	var old_score := logic.score
	var place_result := logic.try_place(
		_drag_block_index,
		grid_pos,
		board.get_state(),
		{"rng_state": _rng.state},
	)

	if place_result.valid:
		GameEvents.move_made.emit("blockudoku", {
			"elapsed_time": elapsed_time,
			"event_type": "piece_placed",
			"tray_index": _drag_block_index,
			"grid_x": grid_pos.x,
			"grid_y": grid_pos.y,
			"shape": _serialize_shape(_drag_shape),
		})
		var block_color := BlockudokuShapes.get_shape_color(_drag_shape)
		board.place_block(_drag_shape, grid_pos.x, grid_pos.y, block_color)
		var clears_tiles := place_result.total_cells_cleared > 0
		if not clears_tiles:
			_sound.play_cue(&"stone")
		_haptic.vibrate_light()

		# Neon placement effects
		if AppTheme.is_neon:

			# Per-cell burst — small burst on each cell of the shape
			for cell_offset in _drag_shape:
				var co: Vector2i = cell_offset
				var cell_center := origin + Vector2(
					(grid_pos.x + co.x + 0.5) * cell_size,
					(grid_pos.y + co.y + 0.5) * cell_size
				)
				EffectFactory.neon_burst(board, cell_center, block_color, 6, 0.5)

			# Expanding ring from shape center
			var bounds := BlockudokuShapes.get_bounds(_drag_shape)
			var shape_center := origin + Vector2(
				(grid_pos.x + bounds.x / 2.0) * cell_size,
				(grid_pos.y + bounds.y / 2.0) * cell_size
			)
			EffectFactory.neon_ring(board, shape_center, block_color, cell_size * 2.0, 0.25, 0.3)

			if not clears_tiles:
				board.flash_placed_cells(_drag_shape, grid_pos.x, grid_pos.y, block_color)

			# Light screen shake
			AppTheme.screen_shake(3.0, 0.1)

		_analytics.log_event("piece_placed", {
			"game": "blockudoku",
			"turn": logic.turns,
			"cells": place_result.cells_placed,
			"x": grid_pos.x,
			"y": grid_pos.y,
		})
		if logic.score != old_score:
			GameEvents.score_changed.emit("blockudoku", old_score, logic.score)

		# Visual clear animation (board.check_and_clear handles its own neon fx)
		board.check_and_clear()

		if clears_tiles:
			if place_result.combo > 1:
				if place_result.lines_cleared + place_result.boxes_cleared >= 2:
					_pulse_board_for_combo(place_result.combo)
				# Scale shockwave with combo
				if AppTheme.is_neon:
					var combo_center := origin + Vector2(cell_size * 4.5, cell_size * 4.5)
					var combo_amp := minf(0.5 + place_result.combo * 0.3, 2.0)
					EffectFactory.neon_ring(board, combo_center, Color(2.0, 0.3, 1.8), cell_size * (4.0 + place_result.combo), 0.4, combo_amp)
			_stats.increment_counter("blockudoku", "total_clears", place_result.lines_cleared + place_result.boxes_cleared)
			_achievements.track("blockudoku.clear_count", place_result.lines_cleared + place_result.boxes_cleared)
			_achievements.track("blockudoku.combo_count", place_result.combo)
			_analytics.log_event("line_cleared", {
				"game": "blockudoku",
				"cleared": place_result.total_cells_cleared,
				"lines": place_result.lines_cleared,
				"boxes": place_result.boxes_cleared,
			})
			if place_result.combo > 1:
				_analytics.log_event("combo", {
					"game": "blockudoku",
					"combo": place_result.combo,
					"bonus": place_result.combo_bonus,
				})
			_haptic.vibrate_medium()

			# Show combo/multi-clear celebration text
			_show_combo_text(place_result.lines_cleared + place_result.boxes_cleared, place_result.combo)

		_check_for_new_best()
		_update_score_display()

		# Deal new blocks if needed; deal_blocks() now handles game-over detection.
		if place_result.new_blocks_dealt:
			_deal_new_blocks()
		else:
			_refresh_tray()

		# Game-over is fully determined by logic (set by try_place or deal_blocks).
		if logic.is_game_over:
			if board.is_clear_animating:
				# Wait for clear animation to finish before showing game over
				await board.clear_animation_finished
			_update_undo_redo_buttons()
			_handle_game_over()
		else:
			# Finalise the undo entry now that board visual reflects the completed move.
			logic.commit_move(board.get_state(), {"rng_state": _rng.state})
			_update_undo_redo_buttons()
			_save_current_state()
	else:
		_sound.play_error()
		_recorder.record_input(elapsed_time, "placement_rejected", {
			"tray_index": _drag_block_index,
			"grid_x": grid_pos.x,
			"grid_y": grid_pos.y,
		})

	_drag_block_index = -1
	_drag_shape = []


var _shatter_tween: Tween = null


func _pulse_board_for_combo(combo: int) -> void:
	if not PlatformSettings.screen_shake_enabled:
		return

	if _board_pulse_tween and _board_pulse_tween.is_valid():
		_board_pulse_tween.kill()

	board.scale = Vector2.ONE
	board.pivot_offset = board.size * 0.5
	var peak_scale_factor := minf(
		COMBO_PULSE_BASE_SCALE + COMBO_PULSE_SCALE_PER_COMBO * float(combo - 1),
		COMBO_PULSE_MAX_SCALE
	)
	_board_pulse_tween = create_tween()
	var pulse_up := _board_pulse_tween.tween_property(board, "scale", Vector2(peak_scale_factor, peak_scale_factor), COMBO_PULSE_HALF_DURATION)
	pulse_up.set_trans(Tween.TRANS_BACK)
	pulse_up.set_ease(Tween.EASE_OUT)
	var pulse_down := _board_pulse_tween.tween_property(board, "scale", Vector2.ONE, COMBO_PULSE_HALF_DURATION)
	pulse_down.set_trans(Tween.TRANS_BACK)
	pulse_down.set_ease(Tween.EASE_IN)

func _handle_game_over() -> void:
	logic.is_game_over = true
	_sound.play_cue(&"loss")
	# Leaderboard: submit final score (blockudoku has one board: standard, higher = better).
	complete_session("game_over", logic.score, {
		"turns": logic.turns,
		"board_state": board.get_state(),
	}, "standard", float(logic.score))
	_update_undo_redo_buttons()
	_record_blockudoku_game_over(logic.score, logic.turns)
	_stats.increment_counter("blockudoku", "games_completed")
	_stats.set_counter("general", "current_win_streak", 0)
	_achievements.check_stats()
	_analytics.log_event("game_over", {
		"game": "blockudoku",
		"won": false,
		"ended_reason": "no_valid_moves",
		"score": logic.score,
		"turns": logic.turns,
		"elapsed_time": elapsed_time,
		"combo_count": logic.combo_count,
	})
	_haptic.vibrate_success()

	# Shatter animation runs in background
	_play_board_shatter()

	# Show dialog immediately
	_show_game_over_dialog()


func _play_shatter_sound() -> void:
	_sound.play_cue(&"shatter")


func _play_board_shatter() -> void:
	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()

	# Sweep bottom to top, batching the occupied squares of each row together.
	_shatter_tween = create_tween()
	var row_idx := 0
	for r in range(board.GRID_SIZE - 1, -1, -1):
		var row_cells: Array[Vector2i] = []
		for c in board.GRID_SIZE:
			if board.grid[r * board.GRID_SIZE + c] == 1:
				row_cells.append(Vector2i(c, r))
		if row_cells.is_empty():
			continue
		if row_idx == 0:
			_shatter_tween.tween_callback(_play_shatter_sound).set_delay(0.3)
		_shatter_tween.tween_callback(func() -> void:
			board.shatter_cells(row_cells)
			for cell_pos in row_cells:
				board.grid[cell_pos.y * board.GRID_SIZE + cell_pos.x] = 0
				board.cell_colors[cell_pos.y * board.GRID_SIZE + cell_pos.x] = Color.TRANSPARENT
			board.queue_redraw()
		).set_delay(row_idx * 0.06)
		row_idx += 1

	if AppTheme.is_neon:
		_shatter_tween.tween_callback(func() -> void:
			var board_center := origin + Vector2(cell_size * 4.5, cell_size * 4.5)
			EffectFactory.neon_ring(board, board_center, Color(2.0, 0.0, 0.3), cell_size * 8.0, 0.5, 1.5)
			AppTheme.screen_shake(8.0, 0.3)
		).set_delay(0.1)


func _stop_shatter() -> void:
	if _shatter_tween and _shatter_tween.is_valid():
		_shatter_tween.kill()
	_shatter_tween = null
	board.reset()


func _show_game_over_dialog() -> void:
	var body_text := "Score: %d\nTurns: %d\nTime: %s" % [logic.score, logic.turns, TimeFormat.format_time(elapsed_time, true)]
	var dialog := show_completion_dialog("Game Over", body_text, Scenes.BLOCKUDOKU_MENU, func() -> void:
		_stop_shatter()
		_restart_game()
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		if action == "menu":
			_stop_shatter()
	)


func _restart_game() -> void:
	SceneTransition.navigate(Scenes.BLOCKUDOKU_GAME, func(game_scene: Node) -> void:
		game_scene.start_new_game()
	)


func _show_combo_text(total_clears: int, combo: int) -> void:
	var text := ""
	# Multi-clear in a single move
	if total_clears >= 8:
		text = "OCTAKILL!!"
	elif total_clears == 7:
		text = "GODLIKE!"
	elif total_clears == 6:
		text = "LEGENDARY!"
	elif total_clears == 5:
		text = "UNSTOPPABLE!"
	elif total_clears == 4:
		text = "Quad!"
	elif total_clears == 3:
		text = "Triple!"
	elif total_clears == 2:
		text = "Double!"

	# Consecutive combo streak
	if combo > 1:
		if text != "":
			text += " %dx" % combo
		else:
			text = "%dx Combo!" % combo

	if text == "":
		return

	var color: Color
	if AppTheme.is_neon:
		color = AppTheme.get_color("button_text" if combo <= 2 else "text_secondary")
	else:
		color = Color(0.2, 0.6, 1.0) if combo <= 2 else Color(0.8, 0.2, 0.8)

	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()
	var center := origin + Vector2(cell_size * 4.5, cell_size * 4.5)
	ComboLabel.create(board, center, text, color)


func _check_for_new_best() -> void:
	if _new_best_shown:
		return
	var high: int = _stats.get_counter("blockudoku", "high_score")
	if logic.score <= high:
		return
	_new_best_shown = true

	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()
	var center := origin + Vector2(cell_size * 4.5, cell_size * 4.5)
	ComboLabel.new_best(board, center)
	_haptic.vibrate_medium()


func _on_back() -> void:
	_crash.register_user_action("blockudoku_back_to_menu")
	if not logic.is_game_over:
		_stats.set_counter("general", "current_win_streak", 0)
		_achievements.check_stats()
		_save_current_state()
	SceneTransition.navigate(Scenes.BLOCKUDOKU_MENU)


func _update_score_display() -> void:
	score_label.text = "Score  %d" % logic.score
	%Best.text = "Best  %d" % maxi(logic.score, _stats.get_counter("blockudoku", "high_score"))


func _on_undo_pressed() -> void:
	if is_paused or _dragging or (board != null and board.is_clear_animating):
		return
	var result := logic.undo()
	if not result.success:
		return
	_stop_deal()
	_sound.play_erase()
	if not result.board_visual.is_empty():
		board.set_state(result.board_visual)
	if result.orchestrator_state.has("rng_state"):
		_rng.state = int(result.orchestrator_state["rng_state"])
	_refresh_tray()
	_update_score_display()
	_update_undo_redo_buttons()
	_save_current_state()


func _on_redo_pressed() -> void:
	if is_paused or _dragging or (board != null and board.is_clear_animating):
		return
	var result := logic.redo()
	if not result.success:
		return
	_stop_deal()
	_sound.play_cue(&"stone")
	if not result.board_visual.is_empty():
		board.set_state(result.board_visual)
	if result.orchestrator_state.has("rng_state"):
		_rng.state = int(result.orchestrator_state["rng_state"])
	_refresh_tray()
	_update_score_display()
	_update_undo_redo_buttons()
	_save_current_state()


func _update_undo_redo_buttons() -> void:
	undo_button.disabled = not _should_tick_timer() or not logic.can_undo()
	redo_button.disabled = not _should_tick_timer() or not logic.can_redo()


func _serialize_blocks(blocks: Array) -> Array:
	var blocks_data: Array = []
	for shape in blocks:
		blocks_data.append(_serialize_shape(shape))
	return blocks_data


func _serialize_shape(shape: Array) -> Array:
	var shape_data: Array = []
	for cell in shape:
		var c: Vector2i = cell
		shape_data.append({"x": c.x, "y": c.y})
	return shape_data


func _deserialize_blocks(data: Array) -> Array[Array]:
	var blocks: Array[Array] = []
	for block_data in data:
		var shape: Array = []
		for cell_data in block_data:
			if cell_data is Dictionary:
				shape.append(Vector2i(int(cell_data.get("x", 0)), int(cell_data.get("y", 0))))
		blocks.append(shape)
	return blocks


func _record_blockudoku_game_over(final_score: int, final_turns: int) -> void:
	_stats.record("blockudoku", {
		"type": "game_over",
		"score": final_score,
		"turns": final_turns,
	})
	_stats.increment_counter("blockudoku", "total_score", final_score)
	_stats.increment_counter("blockudoku", "total_turns", final_turns)
	var high: int = _stats.get_counter("blockudoku", "high_score")
	if final_score > high:
		_stats.set_counter("blockudoku", "high_score", final_score)
	var best_turns: int = _stats.get_counter("blockudoku", "best_turns")
	if final_turns > best_turns:
		_stats.set_counter("blockudoku", "best_turns", final_turns)
