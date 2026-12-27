class_name SudokuInteraction
extends RefCounted

## Pure, scene-tree-free interaction coordinator for Sudoku.
## Owns cell selection, cell-first / number-first routing, notes mode,
## color painting, double-tap detection, multi-selection batch edits,
## and board highlight/filter state without touching Nodes or autoloads.

const DOUBLE_CLICK_TIME := 0.4

const INPUT_MODE_CELL_FIRST := "cell_first"
const INPUT_MODE_NUMBER_FIRST := "number_first"

# Keep these stored colors stable. SudokuCell supplies the visible swatches.
const CELL_COLORS: Array[Color] = [
	Color.TRANSPARENT,          # Clear
	Color(1.0, 0.85, 0.85),    # Light red
	Color(1.0, 0.93, 0.8),     # Light orange
	Color(1.0, 1.0, 0.8),      # Light yellow
	Color(0.85, 1.0, 0.85),    # Light green
	Color(0.85, 0.93, 1.0),    # Light blue
	Color(0.93, 0.85, 1.0),    # Light purple
]

# The original Neon equivalents are also persisted in saves.
const NEON_CELL_COLORS: Array[Color] = [
	Color.TRANSPARENT,          # Clear
	Color(0.4, 0.1, 0.1),      # Dark red
	Color(0.4, 0.25, 0.08),    # Dark orange
	Color(0.35, 0.35, 0.08),   # Dark yellow
	Color(0.1, 0.35, 0.1),     # Dark green
	Color(0.1, 0.2, 0.4),      # Dark blue
	Color(0.25, 0.1, 0.4),     # Dark purple
]

# Active interaction state
var selected_index: int = -1
var selected_number: int = 0
var notes_mode: bool = false
var multi_selected_color: Color = Color.TRANSPARENT
var multi_selected_cells: Array[int] = []
var last_cell_pressed: int = -1
var last_cell_press_time: float = 0.0
var last_color_pressed: Color = Color.TRANSPARENT
var last_color_press_time: float = 0.0
var show_row_col_box: bool = false
var filter_number: int = 0
var filter_color: Color = Color.TRANSPARENT


## Structured instruction bundle returned by interaction methods so
## SudokuGameScreen can dispatch visual updates, sounds, haptics,
## replay/move events, win/fail transitions, and saves without duplicating
## routing logic.
class ActionResult:
	var handled: bool = false
	var action: String = "none"

	# Replay / GameEvents payloads
	var replay_inputs: Array[Dictionary] = []  # Array of {type: String, payload: Dictionary}
	var move_events: Array[Dictionary] = []    # Array of GameEvents.move_made dicts (minus elapsed_time)

	# Cell visual mutations
	var placed_cells: Array[Dictionary] = []         # {index, number, play_neon_burst}
	var strike_cells: Array[Dictionary] = []         # {index, number, play_neon_shatter}
	var pencil_updated_cells: Array[int] = []        # Cell indices whose pencil marks changed
	var pencil_marks_removed: Array[Dictionary] = [] # {index, number}
	var color_updated_cells: Array[Dictionary] = []  # {index, color}
	var erased_cells: Array[int] = []                # Cell indices cleared by erase

	# Constraint & completion effects
	var constraint_conflicts: Array[int] = []
	var units_completed: Array[Dictionary] = []

	# Board & HUD sync flags
	var sync_board_state: bool = false
	var update_number_buttons: bool = false
	var update_number_completion: bool = false
	var refresh_constraint_errors: bool = false
	var update_button_states: bool = false
	var update_strikes_display: bool = false

	# Sound & haptic triggers
	var play_place_sound: bool = false
	var play_pencil_sound: bool = false
	var play_erase_sound: bool = false
	var play_error_feedback: bool = false
	var vibrate_light: bool = false

	# Outcome / persistence
	var strikes_added: int = 0
	var game_won: bool = false
	var game_failed: bool = false
	var should_save: bool = false


static func get_color_palette(is_neon: bool) -> Array[Color]:
	return NEON_CELL_COLORS if is_neon else CELL_COLORS


## Saves store 8-bit HTML colors. Both historical palettes represent the same six marks.
static func paint_slot(color: Color) -> int:
	if color == Color.TRANSPARENT:
		return 0
	var rgba := color.to_rgba32()
	for i in range(1, CELL_COLORS.size()):
		if rgba == CELL_COLORS[i].to_rgba32() or rgba == NEON_CELL_COLORS[i].to_rgba32():
			return i
	return -1


static func same_paint(a: Color, b: Color) -> bool:
	if a == b:
		return true
	if a == Color.TRANSPARENT or b == Color.TRANSPARENT:
		return false
	var slot := paint_slot(a)
	return slot > 0 and slot == paint_slot(b)


## Reset all transient selection, filter, notes, and double-tap state.
func reset() -> void:
	selected_index = -1
	selected_number = 0
	notes_mode = false
	multi_selected_color = Color.TRANSPARENT
	multi_selected_cells.clear()
	last_cell_pressed = -1
	last_cell_press_time = 0.0
	last_color_pressed = Color.TRANSPARENT
	last_color_press_time = 0.0
	show_row_col_box = false
	filter_number = 0
	filter_color = Color.TRANSPARENT


func clear_multi_selection() -> void:
	multi_selected_color = Color.TRANSPARENT
	multi_selected_cells.clear()


func has_multi_selection() -> bool:
	return not multi_selected_cells.is_empty()


func has_color_multi_selection() -> bool:
	return multi_selected_color != Color.TRANSPARENT and not multi_selected_cells.is_empty()


func toggle_notes_mode() -> bool:
	notes_mode = not notes_mode
	return notes_mode


func set_selected_index(index: int) -> void:
	selected_index = index


## Handle a cell tap/click at `index` at timestamp `now_sec`.
func on_cell_selected(
		logic: SudokuLogic,
		index: int,
		now_sec: float,
		input_mode: String = INPUT_MODE_CELL_FIRST,
		highlight_row_col_box: bool = true,
		board_locked: bool = false,
) -> ActionResult:
	var result := ActionResult.new()
	if logic == null or board_locked or index < 0 or index >= logic.grid_cells:
		return result

	result.handled = true
	result.replay_inputs.append({"type": "cell_selected", "payload": {"index": index}})
	selected_index = index

	# Double-tap detection on the same cell
	var dt := now_sec - last_cell_press_time
	if index == last_cell_pressed and dt >= 0.0 and dt < DOUBLE_CLICK_TIME:
		last_cell_pressed = -1
		var cell_color: Color = logic.colors[index]
		if cell_color != Color.TRANSPARENT:
			# Double-tap on colored cell: multi-select all non-given cells sharing that color
			_select_cells_by_color(logic, cell_color)
			filter_number = 0
			filter_color = Color.TRANSPARENT
			result.action = "multi_select_color"
		else:
			# Double-tap on non-colored cell: toggle row/col/box highlighting
			# and, when filled, select all cells matching that number.
			show_row_col_box = highlight_row_col_box
			var cell_value: int = logic.current_grid[index]
			if cell_value != 0:
				multi_selected_color = Color.TRANSPARENT
				multi_selected_cells = _find_cells_with_number(logic, cell_value)
				filter_number = cell_value
				filter_color = Color.TRANSPARENT
				result.action = "multi_select_number"
			else:
				clear_multi_selection()
				result.action = "toggle_highlight"
		result.sync_board_state = true
		return result

	last_cell_press_time = now_sec
	last_cell_pressed = index

	# Single tap: reset row/col/box highlight, filters, and any active multi-selection
	show_row_col_box = false
	filter_number = 0
	filter_color = Color.TRANSPARENT
	if has_multi_selection() or multi_selected_color != Color.TRANSPARENT:
		clear_multi_selection()

	result.action = "select_cell"
	result.sync_board_state = true
	result.update_number_completion = true

	if input_mode == INPUT_MODE_NUMBER_FIRST:
		if logic.puzzle[index] != 0:
			# Tapping a given cell in number-first mode selects its number
			var given_val: int = logic.puzzle[index]
			if given_val >= 1 and given_val <= logic.spec.sym_max:
				selected_number = given_val
				result.action = "select_number"
				result.update_number_buttons = true
			return result
		if selected_number >= 1 and selected_number <= logic.spec.sym_max:
			_apply_single_number_action(logic, index, selected_number, false, result)

	return result


## Handle pressing number button or digit key `number`.
func on_number_pressed(
		logic: SudokuLogic,
		number: int,
		input_mode: String = INPUT_MODE_CELL_FIRST,
		board_locked: bool = false,
) -> ActionResult:
	var result := ActionResult.new()
	if logic == null or board_locked:
		return result
	if number < 1 or number > logic.spec.sym_max:
		return result

	result.handled = true
	result.replay_inputs.append({
		"type": "number_button",
		"payload": {
			"number": number,
			"notes_mode": notes_mode,
			"input_mode": input_mode,
		},
	})

	# Active color multi-selection takes precedence over input mode
	if has_color_multi_selection():
		_apply_number_to_multi_selection(logic, number, result)
		return result

	if input_mode == INPUT_MODE_CELL_FIRST:
		if selected_index < 0 or selected_index >= logic.grid_cells:
			if notes_mode:
				# No cell selected in notes mode: toggle number filter highlighting
				filter_number = number if filter_number != number else 0
				filter_color = Color.TRANSPARENT
				result.action = "toggle_number_filter"
				result.sync_board_state = true
			return result
		if logic.puzzle[selected_index] != 0:
			return result
		_apply_single_number_action(logic, selected_index, number, true, result)
		return result

	# Number-first mode: toggle active selected number
	if selected_number == number:
		selected_number = 0
	else:
		selected_number = number
	result.action = "select_number"
	result.update_number_buttons = true
	return result


## Handle pressing a color palette button at timestamp `now_sec`.
func on_color_pressed(
		logic: SudokuLogic,
		color: Color,
		now_sec: float,
		board_locked: bool = false,
) -> ActionResult:
	var result := ActionResult.new()
	if logic == null or board_locked:
		return result

	result.handled = true
	result.replay_inputs.append({
		"type": "color_pressed",
		"payload": {
			"color": color.to_html(),
			"selected_index": selected_index,
		},
	})

	# Double-click on a non-transparent color selects all non-given cells of that color
	var dt := now_sec - last_color_press_time
	if same_paint(color, last_color_pressed) and color != Color.TRANSPARENT and dt >= 0.0 and dt < DOUBLE_CLICK_TIME:
		last_color_pressed = Color.TRANSPARENT
		filter_color = Color.TRANSPARENT
		filter_number = 0
		_select_cells_by_color(logic, color)
		result.action = "multi_select_color"
		result.sync_board_state = true
		return result

	last_color_press_time = now_sec
	last_color_pressed = color

	# If a color multi-selection is active, batch-paint or batch-clear those cells
	if has_color_multi_selection():
		if color == Color.TRANSPARENT:
			for idx: int in multi_selected_cells:
				logic.set_cell_color(idx, Color.TRANSPARENT)
				result.color_updated_cells.append({"index": idx, "color": Color.TRANSPARENT})
			clear_multi_selection()
			result.action = "multi_paint_color"
			result.sync_board_state = true
			result.update_button_states = true
			result.should_save = true
		elif not same_paint(color, multi_selected_color):
			for idx: int in multi_selected_cells:
				logic.set_cell_color(idx, color)
				result.color_updated_cells.append({"index": idx, "color": color})
			multi_selected_color = color
			result.action = "multi_paint_color"
			result.sync_board_state = true
			result.update_button_states = true
			result.should_save = true
		return result

	# No cell selected: toggle color filter highlighting
	if selected_index < 0 or selected_index >= logic.grid_cells:
		if color != Color.TRANSPARENT:
			filter_color = Color.TRANSPARENT if same_paint(filter_color, color) else color
			filter_number = 0
			result.action = "toggle_color_filter"
			result.sync_board_state = true
		elif filter_color != Color.TRANSPARENT:
			filter_color = Color.TRANSPARENT
			result.action = "toggle_color_filter"
			result.sync_board_state = true
		return result

	# Single cell selected: paint or clear its color
	logic.set_cell_color(selected_index, color)
	result.action = "paint_color"
	result.color_updated_cells.append({"index": selected_index, "color": color})
	result.sync_board_state = true
	result.update_button_states = true
	result.should_save = true
	return result


## Handle pressing Erase (or Backspace/Delete).
## Supports both single selected cell and active color multi-selection.
func on_erase_pressed(logic: SudokuLogic, board_locked: bool = false) -> ActionResult:
	var result := ActionResult.new()
	if logic == null or board_locked:
		return result

	if has_color_multi_selection():
		result.handled = true
		var any_erased := false
		for idx: int in multi_selected_cells:
			if idx < 0 or idx >= logic.grid_cells or logic.puzzle[idx] != 0:
				continue
			var erase_res := logic.erase_cell(idx)
			if erase_res.success:
				any_erased = true
				result.erased_cells.append(idx)
				result.replay_inputs.append({"type": "erase_pressed", "payload": {"index": idx}})
		clear_multi_selection()
		result.sync_board_state = true
		if any_erased:
			result.action = "multi_erase"
			result.play_erase_sound = true
			result.vibrate_light = true
			result.update_number_completion = true
			result.refresh_constraint_errors = true
			result.update_button_states = true
			result.should_save = true
		return result

	if selected_index < 0 or selected_index >= logic.grid_cells:
		return result
	if logic.puzzle[selected_index] != 0:
		return result

	result.handled = true
	result.replay_inputs.append({"type": "erase_pressed", "payload": {"index": selected_index}})

	var single_res := logic.erase_cell(selected_index)
	if not single_res.success:
		return result

	result.action = "erase"
	result.erased_cells.append(selected_index)
	result.play_erase_sound = true
	result.vibrate_light = true
	result.update_number_completion = true
	result.sync_board_state = true
	result.refresh_constraint_errors = true
	result.update_button_states = true
	result.should_save = true
	return result


## Compute cell indices that currently violate active constraints (or Killer cages)
## in free mode. Returns an empty array in strict mode or when no constraints apply.
static func compute_constraint_error_cells(
		logic: SudokuLogic,
		error_mode: String,
		killer_constraint: KillerConstraint = null,
) -> Array[int]:
	var error_indices: Array[int] = []
	if logic == null or error_mode == "strict":
		return error_indices

	if logic.is_killer:
		if killer_constraint == null:
			return error_indices
		var error_cells: Dictionary = {}
		for cage in killer_constraint.get_cages():
			var cells: Array = cage["cells"]
			var target_sum: int = cage["sum"]
			var seen_digits: Dictionary = {}
			var cage_sum := 0
			var empty_count := 0
			var has_duplicate := false
			for idx in cells:
				var digit := int(logic.current_grid[idx])
				if digit == 0:
					empty_count += 1
					continue
				cage_sum += digit
				if seen_digits.has(digit):
					has_duplicate = true
				seen_digits[digit] = true
			var wrong_sum := empty_count == 0 and cage_sum != target_sum
			if has_duplicate or wrong_sum:
				for idx in cells:
					error_cells[int(idx)] = true
		for i in logic.grid_cells:
			if error_cells.has(i):
				error_indices.append(i)
		return error_indices

	if logic.constraints.is_empty():
		return error_indices

	var error_set: Dictionary = {}
	for idx: int in logic.get_constraint_errors():
		if idx >= 0 and idx < logic.grid_cells and logic.puzzle[idx] == 0:
			error_set[idx] = true
	for i in logic.grid_cells:
		if error_set.has(i):
			error_indices.append(i)
	return error_indices


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

func _apply_single_number_action(
		logic: SudokuLogic,
		index: int,
		number: int,
		play_success_sounds: bool,
		result: ActionResult,
) -> void:
	result.move_events.append({
		"event_type": "number_input",
		"index": index,
		"cell_index": index,
		"number": number,
		"notes_mode": notes_mode,
	})

	if notes_mode:
		var pr := logic.toggle_pencil_mark(index, number)
		if pr.valid:
			result.action = "toggle_pencil"
			result.pencil_updated_cells.append(index)
			result.play_pencil_sound = true
			result.vibrate_light = true
			result.sync_board_state = true
			result.update_button_states = true
		result.should_save = true
		return

	var place_res := logic.place_number(index, number)
	if not place_res.valid:
		result.should_save = true
		return

	if place_res.strikes_added > 0:
		result.action = "place_strike"
		result.strikes_added = place_res.strikes_added
		result.update_strikes_display = true
		result.play_error_feedback = true
		result.strike_cells.append({
			"index": index,
			"number": place_res.number,
			"play_neon_shatter": true,
		})
		if place_res.game_failed:
			result.game_failed = true
			result.update_button_states = true
	elif place_res.placed:
		result.action = "place_number"
		result.placed_cells.append({
			"index": index,
			"number": place_res.number,
			"play_neon_burst": true,
		})
		if play_success_sounds:
			result.play_place_sound = true
			result.vibrate_light = true
		for item in place_res.pencil_marks_removed:
			result.pencil_marks_removed.append(item)
		for unit in place_res.units_completed:
			result.units_completed.append(unit)
		_append_unique_ints(result.constraint_conflicts, place_res.constraint_conflicts)
		result.refresh_constraint_errors = true
		result.update_button_states = true
		if place_res.game_won:
			result.game_won = true

	result.update_number_completion = true
	result.sync_board_state = true
	result.should_save = true


func _apply_number_to_multi_selection(
		logic: SudokuLogic,
		number: int,
		result: ActionResult,
) -> void:
	for idx: int in multi_selected_cells:
		if idx < 0 or idx >= logic.grid_cells or logic.puzzle[idx] != 0:
			continue
		if notes_mode:
			var pr := logic.toggle_pencil_mark(idx, number)
			if pr.valid:
				result.pencil_updated_cells.append(idx)
				result.play_pencil_sound = true
				result.vibrate_light = true
				result.move_events.append({
					"event_type": "number_input",
					"index": idx,
					"cell_index": idx,
					"number": number,
					"notes_mode": true,
				})
		else:
			var place_res := logic.place_number(idx, number)
			if not place_res.valid:
				continue
			result.move_events.append({
				"event_type": "number_input",
				"index": idx,
				"cell_index": idx,
				"number": number,
				"notes_mode": false,
			})
			if place_res.strikes_added > 0:
				result.strikes_added += place_res.strikes_added
				result.play_error_feedback = true
				result.update_strikes_display = true
				result.strike_cells.append({
					"index": idx,
					"number": number,
					"play_neon_shatter": false,
				})
				if place_res.game_failed:
					result.game_failed = true
					result.update_button_states = true
					break
			elif place_res.placed:
				result.placed_cells.append({
					"index": idx,
					"number": place_res.number,
					"play_neon_burst": false,
				})
				for item in place_res.pencil_marks_removed:
					result.pencil_marks_removed.append(item)
				for unit in place_res.units_completed:
					result.units_completed.append(unit)
				_append_unique_ints(result.constraint_conflicts, place_res.constraint_conflicts)
				if place_res.game_won:
					result.game_won = true

	clear_multi_selection()
	result.action = "multi_apply_pencil" if notes_mode else "multi_apply_number"
	result.sync_board_state = true
	result.update_number_completion = true
	result.refresh_constraint_errors = true
	result.update_button_states = true
	result.should_save = true


func _select_cells_by_color(logic: SudokuLogic, color: Color) -> void:
	multi_selected_cells.clear()
	if color == Color.TRANSPARENT:
		multi_selected_color = Color.TRANSPARENT
		return
	for i in logic.grid_cells:
		if logic.puzzle[i] == 0 and same_paint(logic.colors[i], color):
			multi_selected_cells.append(i)
	multi_selected_color = color if not multi_selected_cells.is_empty() else Color.TRANSPARENT


func _find_cells_with_number(logic: SudokuLogic, number: int) -> Array[int]:
	var matches: Array[int] = []
	if number <= 0:
		return matches
	for i in logic.grid_cells:
		if logic.current_grid[i] == number:
			matches.append(i)
	return matches


func _append_unique_ints(target: Array[int], source: Array[int]) -> void:
	for value: int in source:
		if not value in target:
			target.append(value)
