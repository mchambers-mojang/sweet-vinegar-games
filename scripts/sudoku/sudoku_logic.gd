class_name SudokuLogic
extends RefCounted

## Pure game logic for Sudoku — no autoloads, no nodes, no signals, no side effects.
## Takes state + player action and returns a result object.
## The Game Screen is the orchestrator: it feeds actions here, then dispatches
## side effects (sound, haptics, replay, effects, saves) based on the result.

## Grid specification — drives all size-dependent behaviour.
## Set this before calling init_new_game() to use a non-9×9 grid.
## Defaults to standard_9×9 for backward compatibility.
var spec: SudokuGridSpec = SudokuGridSpec.STANDARD_9X9

## Convenience accessor: total cells in the grid (derived from spec).
var grid_cells: int:
	get:
		return spec.cell_count

## Strikes required to fail the game (strict mode: 4th wrong answer loses)
const FAIL_AT_STRIKES := 4

# Config (set at construction, not read from autoloads)
var strict_mode: bool = false
var auto_remove_pencil_marks: bool = false

## Active variant constraints evaluated during placement validation.
## Set before calling init_new_game() to enable variant rules;
## passed automatically to the generator and solver during game setup.
## An empty array (default) reproduces standard Sudoku behaviour exactly.
var constraints: Array[SudokuConstraint] = []
var variant_rules := 0
var variant_clues: Dictionary = {}

# Killer Sudoku state
## True when this game uses killer cage constraints.
var is_killer: bool = false
## Cage definitions: Array of { "cells": Array[int], "sum": int }
var killer_cages: Array = []

# Game state
var puzzle: Array[int] = []
var solution: Array[int] = []
var current_grid: Array[int] = []
var pencil_marks: Array = []   # Array of Array[int], one per cell
var colors: Array = []         # Array of Color, one per cell
var difficulty: int = 0
var strikes: int = 0
var is_failed: bool = false
var is_completed: bool = false
var hints_used: int = 0

var _undo_stack: UndoStack = UndoStack.new()

var undo_stack: Array[Dictionary]:
	get:
		return _undo_stack.get_undo_entries()

var redo_stack: Array[Dictionary]:
	get:
		return _undo_stack.get_redo_entries()


## Returned by place_number().  Carries everything the orchestrator needs to
## dispatch side effects and update UI — no rule logic belongs there.
class PlaceResult:
	var valid: bool = false         # True if the action was a valid attempt
	var placed: bool = false        # True if the number was stored in the grid
	var cell_index: int = -1
	var number: int = 0
	var strikes_added: int = 0      # 0 or 1
	var game_failed: bool = false
	var game_won: bool = false
	var pencil_marks_removed: Array = []  # Array of {index, number}
	var units_completed: Array = []       # Array of {type, unit_index, cells}
	var constraint_conflicts: Array[int] = []  # Indices of cells that conflict via active constraint


## Returned by toggle_pencil_mark().
class PencilResult:
	var valid: bool = false
	var cell_index: int = -1
	var number: int = 0
	var added: bool = false


## Returned by erase_cell().
class EraseResult:
	var success: bool = false
	var cell_index: int = -1
	var old_number: int = 0
	var old_pencil_marks: Array = []


## Returned by use_hint().
class HintResult:
	var success: bool = false
	var cell_index: int = -1
	var number: int = 0
	var reason: String = ""
	var pencil_marks_removed: Array = []  # Array of {index, number}
	var units_completed: Array = []       # Array of {type, unit_index, cells}
	var game_won: bool = false


## Returned by fill_notes().
class FillNotesResult:
	var success: bool = false
	var updated_cells: Array[int] = []


## Returned by undo() and redo().
class UndoRedoResult:
	var success: bool = false
	var cell_index: int = -1
	var restored_value: int = 0
	var restored_pencil_marks: Array = []
	var updated_peers: Array[int] = []
	var restored_color: Color = Color.TRANSPARENT


func _init(p_strict_mode: bool = false, p_auto_remove: bool = false) -> void:
	strict_mode = p_strict_mode
	auto_remove_pencil_marks = p_auto_remove


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Generate a fresh puzzle and initialise all state.
## Returns true on success. Returns false when the generator cannot produce a
## valid puzzle (e.g. unsatisfiable constraints); in that case no game state
## is set up and the caller must handle the failure explicitly.
func init_new_game(diff: int, seed_value: int) -> bool:
	var generator := SudokuGenerator.new()
	var result: Dictionary = generator.generate(diff, seed_value, constraints, spec)
	if result.is_empty():
		return false
	_setup_from_arrays(diff, result["puzzle"], result["solution"])
	return true


## Initialise a standard/chess/mini Sudoku game from pre-generated data.
func init_from_generated_data(data: Dictionary) -> void:
	var diff := int(data.get("difficulty", 0))
	_setup_from_arrays(diff, data.get("puzzle", []), data.get("solution", []))


## Initialise a Killer Sudoku game from pre-generated data produced by
## KillerSudokuGenerator (run off the main thread).
## data keys: "puzzle", "solution", "cages", "difficulty"
func init_from_killer_data(data: Dictionary) -> void:
	var diff := int(data.get("difficulty", 0))
	_setup_from_arrays(diff, data.get("puzzle", []), data.get("solution", []))
	killer_cages = (data.get("cages", []) as Array).duplicate(true)
	is_killer = true


func init_from_variant_data(data: Dictionary) -> void:
	_setup_from_arrays(data["difficulty"], data["puzzle"], data["solution"])
	_load_variant_rules(data)


func _load_variant_rules(data: Dictionary) -> void:
	variant_rules = int(data.get("rule_set", 0))
	variant_clues = data.get("variant_clues", {}).duplicate(true)
	constraints = SudokuVariants.constraints(variant_rules, variant_clues)


## Restore state from a save dictionary (same format as serialize()).
## The spec is read from the save's grid_spec_id (defaults to standard_9×9 for legacy saves).
func init_from_save(data: Dictionary) -> void:
	# Restore grid spec — legacy saves without this field default to standard_9×9
	var spec_id: String = str(data.get("grid_spec_id", "standard_9x9"))
	var saved_spec := SudokuGridSpec.from_id(spec_id)
	if saved_spec == null:
		push_warning("SudokuLogic: unknown grid_spec_id '%s' — not resumable" % spec_id)
		return
	spec = saved_spec
	if int(data.get("rule_set", 0)) >= SudokuVariants.X:
		_load_variant_rules(data)

	difficulty = data.get("difficulty", 0)
	strikes = data.get("strikes", 0)
	is_failed = data.get("is_failed", false)
	hints_used = data.get("hints_used", 0)
	is_completed = false

	puzzle.clear()
	for v in data.get("puzzle", []):
		puzzle.append(int(v))

	solution.clear()
	for v in data.get("solution", []):
		solution.append(int(v))

	current_grid.clear()
	for v in data.get("current_grid", []):
		current_grid.append(int(v))

	_init_pencil_marks()
	var pm_dict: Dictionary = data.get("pencil_marks", {})
	for key in pm_dict:
		var idx := int(key)
		if idx >= 0 and idx < spec.cell_count:
			var raw = pm_dict[key]
			if raw is Array:
				var cell_marks: Array[int] = []
				for m in raw:
					cell_marks.append(int(m))
				pencil_marks[idx] = cell_marks

	_init_colors()
	var colors_dict: Dictionary = data.get("cell_colors", {})
	for key in colors_dict:
		var idx := int(key)
		if idx >= 0 and idx < spec.cell_count:
			colors[idx] = Color.from_string(str(colors_dict[key]), Color.TRANSPARENT)

	_undo_stack.clear()

	# Killer cage data (optional — absent for standard games)
	is_killer = data.get("is_killer", false)
	killer_cages.clear()
	if is_killer:
		var raw_cages = data.get("killer_cages", [])
		if raw_cages is Array:
			for cage_raw in raw_cages:
				if cage_raw is Dictionary:
					var cage: Dictionary = {}
					var raw_cells = cage_raw.get("cells", [])
					var cells: Array[int] = []
					for c in raw_cells:
						cells.append(int(c))
					cage["cells"] = cells
					cage["sum"] = int(cage_raw.get("sum", 0))
					killer_cages.append(cage)


## Serialise all game-rule state. Caller adds UI fields (elapsed_time, random_seed …).
func serialize() -> Dictionary:
	var pm_dict: Dictionary = {}
	for i in spec.cell_count:
		var marks: Array = pencil_marks[i]
		if marks.size() > 0:
			pm_dict[str(i)] = marks.duplicate()

	var colors_dict: Dictionary = {}
	for i in spec.cell_count:
		var c: Color = colors[i]
		if c != Color.TRANSPARENT:
			colors_dict[str(i)] = c.to_html()

	var result := {
		"grid_spec_id": spec.id,
		"puzzle": puzzle.duplicate(),
		"solution": solution.duplicate(),
		"current_grid": current_grid.duplicate(),
		"pencil_marks": pm_dict,
		"cell_colors": colors_dict,
		"difficulty": difficulty,
		"strikes": strikes,
		"is_failed": is_failed,
		"hints_used": hints_used,
	}

	if variant_rules != 0:
		result["rule_set"] = variant_rules
		result["variant_clues"] = variant_clues.duplicate(true)
	if is_killer:
		result["is_killer"] = true
		result["killer_cages"] = serialize_killer_cages()

	return result


func serialize_killer_cages() -> Array:
	var cages_serialized: Array = []
	for cage in killer_cages:
		var d: Dictionary = cage as Dictionary
		cages_serialized.append({
			"cells": (d["cells"] as Array).duplicate(),
			"sum": int(d["sum"]),
		})
	return cages_serialized


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

## Attempt to place number in the given cell.
## Returns PlaceResult describing the outcome — never mutates UI.
func place_number(cell_index: int, number: int) -> PlaceResult:
	var result := PlaceResult.new()
	result.cell_index = cell_index
	result.number = number

	if cell_index < 0 or cell_index >= spec.cell_count:
		return result
	if puzzle[cell_index] != 0:
		return result  # Given cell — not editable
	if current_grid[cell_index] == number:
		return result  # No-op: same number already there
	# Strict mode: do not allow overwriting a correctly placed cell
	if strict_mode and current_grid[cell_index] != 0 and current_grid[cell_index] == solution[cell_index]:
		return result

	result.valid = true

	# Strict mode: wrong answer or constraint violation adds a strike but does not change the grid
	if strict_mode and (solution[cell_index] != number or not _is_constraint_valid(cell_index, number)):
		strikes += 1
		result.strikes_added = 1
		if strikes >= FAIL_AT_STRIKES and not is_failed:
			is_failed = true
			result.game_failed = true
		return result

	# Valid placement — update state
	var move := _push_undo(cell_index)
	current_grid[cell_index] = number
	pencil_marks[cell_index] = []
	colors[cell_index] = Color.TRANSPARENT
	_undo_stack.clear_redo()
	result.placed = true

	if auto_remove_pencil_marks:
		result.pencil_marks_removed = _remove_pencil_marks_for_number(cell_index, number)
		move["removed_marks"] = result.pencil_marks_removed

	# Detect constraint conflicts for error highlighting (free mode only).
	# In strict mode this path is only reached for correct placements, so
	# constraint conflicts would imply a broken puzzle — skip the check.
	if not strict_mode and not constraints.is_empty():
		for c: SudokuConstraint in constraints:
			if c.is_valid(current_grid, cell_index, number):
				continue
			for idx in c.get_affected_indices(cell_index):
				if current_grid[idx] == 0 or idx in result.constraint_conflicts:
					continue
				if c.conflicts_with(cell_index, number, idx, current_grid[idx]):
					result.constraint_conflicts.append(idx)

	result.units_completed = _get_completed_units(cell_index)

	if _check_win():
		is_completed = true
		result.game_won = true

	return result


## Toggle a pencil mark for the given cell and number.
func toggle_pencil_mark(cell_index: int, number: int) -> PencilResult:
	var result := PencilResult.new()
	result.cell_index = cell_index
	result.number = number

	if cell_index < 0 or cell_index >= spec.cell_count:
		return result
	if puzzle[cell_index] != 0:
		return result  # Given cell

	_push_undo(cell_index)
	_undo_stack.clear_redo()
	result.valid = true

	var marks: Array = pencil_marks[cell_index]
	if number in marks:
		marks.erase(number)
		result.added = false
	else:
		marks.append(number)
		marks.sort()
		result.added = true

	return result


## Erase the value (or pencil marks) from the given cell.
func erase_cell(cell_index: int) -> EraseResult:
	var result := EraseResult.new()
	result.cell_index = cell_index

	if cell_index < 0 or cell_index >= spec.cell_count:
		return result
	if puzzle[cell_index] != 0:
		return result  # Given cell
	# Strict mode: cannot erase correctly placed cells
	if strict_mode and current_grid[cell_index] != 0 and current_grid[cell_index] == solution[cell_index]:
		return result

	result.old_number = current_grid[cell_index]
	var marks: Array = pencil_marks[cell_index]
	result.old_pencil_marks = marks.duplicate()

	_push_undo(cell_index)
	current_grid[cell_index] = 0
	pencil_marks[cell_index] = []
	_undo_stack.clear_redo()
	result.success = true

	return result


## Fill the given cell from the solution (hint). Caller must pick the cell index.
func use_hint(cell_index: int) -> HintResult:
	var result := HintResult.new()
	result.cell_index = cell_index

	if cell_index < 0 or cell_index >= spec.cell_count:
		return result

	result.number = solution[cell_index]
	result.reason = _explain_hint(cell_index, result.number)

	var move := _push_undo(cell_index)
	current_grid[cell_index] = solution[cell_index]
	pencil_marks[cell_index] = []
	colors[cell_index] = Color.TRANSPARENT
	hints_used += 1
	_undo_stack.clear_redo()
	result.success = true

	if auto_remove_pencil_marks:
		result.pencil_marks_removed = _remove_pencil_marks_for_number(cell_index, solution[cell_index])
		move["removed_marks"] = result.pencil_marks_removed

	result.units_completed = _get_completed_units(cell_index)

	if _check_win():
		is_completed = true
		result.game_won = true

	return result


## Select and fill a hint cell automatically.
## Prefers preferred_index if it is unsolved and editable; otherwise picks a logically
## deducible naked/hidden single (or wrong-digit repair) before falling back to a random cell.
## Returns a result with success=false when no unsolved cell exists.
func use_hint_auto(preferred_index: int) -> HintResult:
	var index := -1
	if preferred_index >= 0 and preferred_index < spec.cell_count:
		if _is_unsolved_editable(preferred_index):
			index = preferred_index
	if index < 0:
		index = _pick_hint_cell()
		if index < 0:
			return HintResult.new()
	return use_hint(index)


## Fill legal candidate pencil marks into every empty cell in one atomic undoable action.
func fill_notes() -> FillNotesResult:
	var result := FillNotesResult.new()
	if is_board_locked() or current_grid.size() != spec.cell_count:
		return result

	var active := _get_hint_constraints()
	var changes: Array[Dictionary] = []
	for i in spec.cell_count:
		if current_grid[i] != 0:
			continue
		var candidates := _legal_candidates(i, active)
		var current_marks: Array = pencil_marks[i]
		if current_marks == candidates:
			continue
		changes.append({
			"index": i,
			"before": current_marks.duplicate(),
			"after": candidates.duplicate(),
		})
		pencil_marks[i] = candidates
		result.updated_cells.append(i)

	if changes.is_empty():
		return result

	_undo_stack.push({
		"type": "fill_notes",
		"changes": changes,
	})
	result.success = true
	return result


## Revert the most recent undoable action. Returns the restored cell state.
func undo() -> UndoRedoResult:
	if not _undo_stack.can_undo():
		return UndoRedoResult.new()
	return _restore_move(_undo_stack.undo(), true)


## Re-apply a previously undone action. Returns the restored cell state.
func redo() -> UndoRedoResult:
	if not _undo_stack.can_redo():
		return UndoRedoResult.new()
	return _restore_move(_undo_stack.redo(), false)


func _restore_move(state: Dictionary, undoing: bool) -> UndoRedoResult:
	var result := UndoRedoResult.new()
	if state.get("type", "") == "fill_notes":
		result.success = true
		result.cell_index = -1
		for item: Dictionary in state.get("changes", []):
			var idx: int = int(item["index"])
			var target_marks: Array = (item["before"] if undoing else item["after"]).duplicate()
			pencil_marks[idx] = target_marks
			result.updated_peers.append(idx)
		return result
	var index: int = state["index"]
	var inverse := _capture_cell_state(index)
	if state.has("removed_marks"):
		inverse["removed_marks"] = state["removed_marks"]
		for mark: Dictionary in state["removed_marks"]:
			var peer: int = mark["index"]
			var marks: Array = pencil_marks[peer]
			if undoing:
				marks.append(mark["number"])
				marks.sort()
			else:
				marks.erase(mark["number"])
			if peer not in result.updated_peers:
				result.updated_peers.append(peer)

	if undoing:
		_undo_stack.replace_redo_top(inverse)
	else:
		_undo_stack.replace_undo_top(inverse)

	current_grid[index] = state["value"]
	pencil_marks[index] = (state["pencil_marks"] as Array).duplicate()
	colors[index] = state["color"]

	result.success = true
	result.cell_index = index
	result.restored_value = state["value"]
	result.restored_pencil_marks = (state["pencil_marks"] as Array).duplicate()
	result.restored_color = state["color"]

	return result


## Apply a user colour to a cell (captured in undo history).
func set_cell_color(cell_index: int, color: Color) -> void:
	if cell_index < 0 or cell_index >= spec.cell_count:
		return
	_push_undo(cell_index)
	colors[cell_index] = color
	_undo_stack.clear_redo()


## Place the correct answer without pushing an undo entry (cheat / auto-solve).
func apply_cheat_place(cell_index: int) -> PlaceResult:
	var result := PlaceResult.new()
	result.cell_index = cell_index

	if cell_index < 0 or cell_index >= spec.cell_count:
		return result
	if current_grid[cell_index] == solution[cell_index]:
		return result  # Already correct

	result.valid = true
	result.placed = true
	result.number = solution[cell_index]

	current_grid[cell_index] = solution[cell_index]
	pencil_marks[cell_index] = []
	colors[cell_index] = Color.TRANSPARENT
	_undo_stack.clear_redo()

	if auto_remove_pencil_marks:
		result.pencil_marks_removed = _remove_pencil_marks_for_number(cell_index, solution[cell_index])

	result.units_completed = _get_completed_units(cell_index)

	if _check_win():
		is_completed = true
		result.game_won = true

	return result


# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func is_cell_editable(index: int) -> bool:
	return index >= 0 and index < spec.cell_count and puzzle[index] == 0


func is_cell_correctly_placed(index: int) -> bool:
	if index < 0 or index >= spec.cell_count:
		return false
	return current_grid[index] != 0 and current_grid[index] == solution[index]


func count_filled_cells() -> int:
	var count := 0
	for v in current_grid:
		if int(v) != 0:
			count += 1
	return count


func is_board_locked() -> bool:
	return is_completed or is_failed


## Returns true when all cells in the current grid match the solution.
## Convenience wrapper so callers don't need to access private state directly.
func is_solved() -> bool:
	return _check_win()


## Returns true when there is at least one action to undo.
func can_undo() -> bool:
	return _undo_stack.can_undo()


## Returns true when there is at least one action to redo.
func can_redo() -> bool:
	return _undo_stack.can_redo()


## Count how many cells in the current grid contain the given number.
func count_number_placements(number: int) -> int:
	var count := 0
	for v in current_grid:
		if int(v) == number:
			count += 1
	return count


## Pick a random unsolved cell (current_grid != solution). Returns -1 when fully solved.
## Used by the cheat auto-solve so the screen never needs to scan the grid directly.
func pick_unsolved_cell() -> int:
	var candidates: Array[int] = []
	for i in spec.cell_count:
		if current_grid[i] != solution[i]:
			candidates.append(i)
	if candidates.is_empty():
		return -1
	candidates.shuffle()
	return candidates[0]


## Free-mode highlighting also catches impossible values on partially empty clues.
func get_constraint_errors() -> Array[int]:
	var result: Array[int] = []
	if constraints.is_empty():
		return result
	for i in spec.cell_count:
		if current_grid[i] != 0 and not _is_constraint_valid(i, current_grid[i]):
			result.append(i)
	return result


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

func _setup_from_arrays(diff: int, p_puzzle: Array, p_solution: Array) -> void:
	difficulty = diff
	puzzle.clear()
	puzzle.assign(p_puzzle)
	solution.clear()
	solution.assign(p_solution)
	current_grid.clear()
	current_grid.assign(p_puzzle.duplicate())
	_init_pencil_marks()
	_init_colors()
	strikes = 0
	is_failed = false
	is_completed = false
	is_killer = false
	killer_cages.clear()
	hints_used = 0
	_undo_stack.clear()


func _init_pencil_marks() -> void:
	pencil_marks.clear()
	pencil_marks.resize(spec.cell_count)
	for i in spec.cell_count:
		pencil_marks[i] = []


func _init_colors() -> void:
	colors.clear()
	colors.resize(spec.cell_count)
	for i in spec.cell_count:
		colors[i] = Color.TRANSPARENT


func _push_undo(cell_index: int) -> Dictionary:
	var move := _capture_cell_state(cell_index)
	_undo_stack.push(move)
	return move


func _capture_cell_state(cell_index: int) -> Dictionary:
	var marks: Array = pencil_marks[cell_index]
	return {
		"index": cell_index,
		"value": current_grid[cell_index],
		"pencil_marks": marks.duplicate(),
		"color": colors[cell_index],
	}


func _check_win() -> bool:
	for i in spec.cell_count:
		if current_grid[i] != solution[i]:
			return false
	return true


## Remove notes excluded by the placement, including linked variant clues.
## Returns an Array of {index, number} for each mark removed (no duplicates).
func _remove_pencil_marks_for_number(placed_index: int, number: int) -> Array:
	var removed: Array = []
	var seen: Dictionary = {}
	var n := spec.size
	var row := placed_index / n
	var col := placed_index % n
	var box_row := (row / spec.region_h) * spec.region_h
	var box_col := (col / spec.region_w) * spec.region_w

	var indices: Array[int] = []
	for i in n:
		indices.append(row * n + i)
		indices.append(i * n + col)
	for r in range(box_row, box_row + spec.region_h):
		for c in range(box_col, box_col + spec.region_w):
			indices.append(r * n + c)

	for idx in indices:
		if seen.has(idx):
			continue
		seen[idx] = true
		var marks: Array = pencil_marks[idx]
		if number in marks:
			marks.erase(number)
			removed.append({"index": idx, "number": number})

	if variant_rules != 0:
		for constraint in constraints:
			for idx in constraint.get_affected_indices(placed_index):
				for mark in pencil_marks[idx].duplicate():
					if not constraint.is_valid(current_grid, idx, mark):
						pencil_marks[idx].erase(mark)
						removed.append({"index": idx, "number": mark})
	return removed


## Returns an Array of completed-unit descriptors for the row/col/box containing index.
## Each entry: {type: String, unit_index: int, cells: Array[int]}
func _get_completed_units(index: int) -> Array:
	var n := spec.size
	var row := index / n
	var col := index % n
	var box_row := (row / spec.region_h) * spec.region_h
	var box_col := (col / spec.region_w) * spec.region_w
	var units: Array = []

	# Row
	var row_complete := true
	for c in n:
		var i := row * n + c
		if current_grid[i] == 0 or current_grid[i] != solution[i]:
			row_complete = false
			break
	if row_complete:
		var cells: Array[int] = []
		for c in n:
			cells.append(row * n + c)
		units.append({"type": "row", "unit_index": row, "cells": cells})

	# Column
	var col_complete := true
	for r in n:
		var i := r * n + col
		if current_grid[i] == 0 or current_grid[i] != solution[i]:
			col_complete = false
			break
	if col_complete:
		var cells: Array[int] = []
		for r in n:
			cells.append(r * n + col)
		units.append({"type": "col", "unit_index": col, "cells": cells})

	# Region (box)
	var box_complete := true
	for r in range(box_row, box_row + spec.region_h):
		if not box_complete:
			break
		for c in range(box_col, box_col + spec.region_w):
			var i := r * n + c
			if current_grid[i] == 0 or current_grid[i] != solution[i]:
				box_complete = false
				break
	if box_complete:
		var cells: Array[int] = []
		for r in range(box_row, box_row + spec.region_h):
			for c in range(box_col, box_col + spec.region_w):
				cells.append(r * n + c)
		var box_row_idx := box_row / spec.region_h
		var box_col_idx := box_col / spec.region_w
		var num_col_regions := spec.size / spec.region_w
		units.append({"type": "box", "unit_index": box_row_idx * num_col_regions + box_col_idx, "cells": cells})

	return units


func _is_unsolved_editable(index: int) -> bool:
	return puzzle[index] == 0 and current_grid[index] != solution[index]


## Returns false if any active constraint forbids placing number at cell_index
## in the current grid state.  Always true when constraints is empty.
func _is_constraint_valid(cell_index: int, number: int) -> bool:
	for c in constraints:
		if not c.is_valid(current_grid, cell_index, number):
			return false
	return true


func _pick_hint_cell() -> int:
	var wrong_cells: Array[int] = []
	var empty_cells: Array[int] = []
	for i in spec.cell_count:
		if not _is_unsolved_editable(i):
			continue
		if current_grid[i] != 0:
			wrong_cells.append(i)
		else:
			empty_cells.append(i)
	if not wrong_cells.is_empty():
		return wrong_cells[0]
	if empty_cells.is_empty():
		return -1

	var active := _get_hint_constraints()
	var naked_singles: Array[int] = []
	var hidden_singles: Array[int] = []
	for i in empty_cells:
		var answer := solution[i]
		var legal := _legal_candidates(i, active)
		if not (answer in legal):
			continue
		if legal.size() == 1:
			naked_singles.append(i)
		elif _has_hidden_single(i, answer, active):
			hidden_singles.append(i)
	if not naked_singles.is_empty():
		return naked_singles[0]
	if not hidden_singles.is_empty():
		return hidden_singles[0]
	empty_cells.shuffle()
	return empty_cells[0]


func _explain_hint(cell_index: int, answer: int) -> String:
	var n := spec.size
	var row := cell_index / n
	var col := cell_index % n
	var r := row + 1
	var c := col + 1
	var b := _box_index(row, col) + 1

	if current_grid[cell_index] != 0:
		if current_grid[cell_index] != answer:
			return "Replaced incorrect %d at Row %d, Col %d with %d." % [
				current_grid[cell_index], r, c, answer,
			]
		return "%d is already placed at Row %d, Col %d." % [answer, r, c]

	var active := _get_hint_constraints()
	var std_cands := _standard_candidates(cell_index)
	if not (answer in std_cands):
		return "Placed %d at Row %d, Col %d from the unique solution." % [answer, r, c]
	var legal_cands := _legal_candidates(cell_index, active)
	if not (answer in legal_cands):
		return "Placed %d at Row %d, Col %d from the unique solution." % [answer, r, c]

	if legal_cands.size() == 1:
		if std_cands.size() == 1:
			return "%d is the only legal digit for Row %d, Col %d." % [answer, r, c]
		var cage_reason := _killer_last_cell_reason(cell_index, answer, r, c)
		if not cage_reason.is_empty():
			return cage_reason
		var eliminators: Array[String] = []
		for d in std_cands:
			if d == answer:
				continue
			for con in active:
				if not con.is_valid(current_grid, cell_index, d):
					var label := _constraint_label(con)
					if not label.is_empty() and label not in eliminators:
						eliminators.append(label)
		if not eliminators.is_empty():
			return "%d is the only legal digit for Row %d, Col %d under %s rules." % [
				answer, r, c, _join_labels(eliminators),
			]
		return "%d is the only legal digit for Row %d, Col %d." % [answer, r, c]

	var box_check := _check_hidden_single_unit(cell_index, answer, _box_cells(row, col), active)
	if box_check["found"]:
		var elim: Array[String] = box_check["eliminators"]
		if elim.is_empty():
			return "%d can only go in Row %d, Col %d within Box %d." % [answer, r, c, b]
		return "%d can only go in Row %d, Col %d within Box %d under %s rules." % [
			answer, r, c, b, _join_labels(elim),
		]

	var row_check := _check_hidden_single_unit(cell_index, answer, _row_cells(row), active)
	if row_check["found"]:
		var elim: Array[String] = row_check["eliminators"]
		if elim.is_empty():
			return "%d can only go in Row %d, Col %d within Row %d." % [answer, r, c, r]
		return "%d can only go in Row %d, Col %d within Row %d under %s rules." % [
			answer, r, c, r, _join_labels(elim),
		]

	var col_check := _check_hidden_single_unit(cell_index, answer, _col_cells(col), active)
	if col_check["found"]:
		var elim: Array[String] = col_check["eliminators"]
		if elim.is_empty():
			return "%d can only go in Row %d, Col %d within Column %d." % [answer, r, c, c]
		return "%d can only go in Row %d, Col %d within Column %d under %s rules." % [
			answer, r, c, c, _join_labels(elim),
		]

	for con in active:
		if con.get_id() == "x":
			for diag in DiagonalConstraint.UNITS:
				if cell_index in diag:
					var diag_cells: Array[int] = []
					diag_cells.assign(diag)
					var diag_check := _check_hidden_single_unit(cell_index, answer, diag_cells, active)
					if diag_check["found"]:
						return "%d can only go in Row %d, Col %d along the X diagonal." % [answer, r, c]

	return "Placed %d at Row %d, Col %d from the unique solution." % [answer, r, c]


func _has_hidden_single(cell_index: int, answer: int, active: Array[SudokuConstraint]) -> bool:
	var n := spec.size
	var row := cell_index / n
	var col := cell_index % n
	if _check_hidden_single_unit(cell_index, answer, _box_cells(row, col), active)["found"]:
		return true
	if _check_hidden_single_unit(cell_index, answer, _row_cells(row), active)["found"]:
		return true
	if _check_hidden_single_unit(cell_index, answer, _col_cells(col), active)["found"]:
		return true
	for con in active:
		if con.get_id() == "x":
			for diag in DiagonalConstraint.UNITS:
				if cell_index in diag:
					var diag_cells: Array[int] = []
					diag_cells.assign(diag)
					if _check_hidden_single_unit(cell_index, answer, diag_cells, active)["found"]:
						return true
	return false


func _get_hint_constraints() -> Array[SudokuConstraint]:
	var active: Array[SudokuConstraint] = []
	var has_killer := false
	for con in constraints:
		active.append(con)
		if con.get_id() == "killer":
			has_killer = true
	if is_killer and not has_killer and not killer_cages.is_empty():
		active.append(KillerConstraint.new(killer_cages))
	return active


func _killer_last_cell_reason(cell_index: int, answer: int, r: int, c: int) -> String:
	if not is_killer:
		return ""
	for cage_raw in killer_cages:
		var cage: Dictionary = cage_raw
		var cage_cells: Array = cage.get("cells", [])
		if not (cell_index in cage_cells):
			continue
		var total := 0
		var empty_count := 0
		for other in cage_cells:
			var idx := int(other)
			if current_grid[idx] == 0:
				empty_count += 1
			else:
				total += current_grid[idx]
		var target_sum := int(cage.get("sum", 0))
		if empty_count == 1 and target_sum - total == answer:
			return "Killer cage sum (%d) forces %d at Row %d, Col %d." % [target_sum, answer, r, c]
		return ""
	return ""


func _standard_candidates(index: int) -> Array[int]:
	var n := spec.size
	var row := index / n
	var col := index % n
	var used := 0
	for c in n:
		var idx := row * n + c
		if idx != index and current_grid[idx] != 0:
			used |= 1 << current_grid[idx]
	for r in n:
		var idx := r * n + col
		if idx != index and current_grid[idx] != 0:
			used |= 1 << current_grid[idx]
	var box_row := (row / spec.region_h) * spec.region_h
	var box_col := (col / spec.region_w) * spec.region_w
	for r in range(box_row, box_row + spec.region_h):
		for c in range(box_col, box_col + spec.region_w):
			var idx := r * n + c
			if idx != index and current_grid[idx] != 0:
				used |= 1 << current_grid[idx]
	var result: Array[int] = []
	for d in range(spec.sym_min, spec.sym_max + 1):
		if (used & (1 << d)) == 0:
			result.append(d)
	return result


func _legal_candidates(index: int, active: Array[SudokuConstraint]) -> Array[int]:
	var result: Array[int] = []
	for d in _standard_candidates(index):
		var ok := true
		for con in active:
			if not con.is_valid(current_grid, index, d):
				ok = false
				break
		if ok:
			result.append(d)
	return result


func _check_hidden_single_unit(cell_index: int, answer: int, unit_cells: Array[int],
		active: Array[SudokuConstraint]) -> Dictionary:
	var eliminators: Array[String] = []
	for other in unit_cells:
		if other == cell_index:
			continue
		if current_grid[other] == answer:
			return {"found": false, "eliminators": eliminators}
		if current_grid[other] != 0:
			continue
		if answer in _legal_candidates(other, active):
			return {"found": false, "eliminators": eliminators}
		if answer in _standard_candidates(other):
			for con in active:
				if not con.is_valid(current_grid, other, answer):
					var label := _constraint_label(con)
					if not label.is_empty() and label not in eliminators:
						eliminators.append(label)
	return {"found": true, "eliminators": eliminators}


func _box_index(row: int, col: int) -> int:
	return (row / spec.region_h) * (spec.size / spec.region_w) + (col / spec.region_w)


func _row_cells(row: int) -> Array[int]:
	var cells: Array[int] = []
	var n := spec.size
	for c in n:
		cells.append(row * n + c)
	return cells


func _col_cells(col: int) -> Array[int]:
	var cells: Array[int] = []
	var n := spec.size
	for r in n:
		cells.append(r * n + col)
	return cells


func _box_cells(row: int, col: int) -> Array[int]:
	var cells: Array[int] = []
	var n := spec.size
	var box_row := (row / spec.region_h) * spec.region_h
	var box_col := (col / spec.region_w) * spec.region_w
	for r in range(box_row, box_row + spec.region_h):
		for c in range(box_col, box_col + spec.region_w):
			cells.append(r * n + c)
	return cells


static func _constraint_label(con: SudokuConstraint) -> String:
	match con.get_id():
		"anti_knight": return "Anti-Knight"
		"anti_king": return "Anti-King"
		"x": return "X diagonal"
		"thermo": return "Thermo"
		"kropki": return "Kropki"
		"killer": return "Killer cage"
		_: return ""


static func _join_labels(labels: Array[String]) -> String:
	if labels.size() <= 1:
		return labels[0] if labels.size() == 1 else ""
	if labels.size() == 2:
		return "%s and %s" % [labels[0], labels[1]]
	var head := PackedStringArray(labels.slice(0, labels.size() - 1))
	return "%s, and %s" % [", ".join(head), labels[labels.size() - 1]]
