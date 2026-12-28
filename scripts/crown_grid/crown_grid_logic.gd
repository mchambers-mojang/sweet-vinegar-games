class_name CrownGridLogic
extends RefCounted

## Core game state for Crown Grid. No Node or autoload dependencies.
##
## Cell state:
##   CELL_EMPTY    = 0  — untouched
##   CELL_EXCLUDED = 1  — player note (X mark)
##   CELL_CROWN    = 2  — player-placed crown
##
## Classic auto-marks are stored in the undo entry and reverted atomically.
## Double Crown shows temporary exclusions separately from player notes.
##
## Assistance modes:
##   ASSISTANCE_FREE   = 0  — highlights contradictions (free mode)
##   ASSISTANCE_STRICT = 1  — rejects incorrect Crown placements

const CELL_EMPTY := 0
const CELL_EXCLUDED := 1
const CELL_CROWN := 2

const ASSISTANCE_FREE := 0
const ASSISTANCE_STRICT := 1

const RULE_CLASSIC := 0
const RULE_DOUBLE := 1

var rule_set := RULE_CLASSIC
var quota: int:
	get:
		return 2 if rule_set == RULE_DOUBLE else 1
var size: int = 0
var regions: PackedInt32Array = PackedInt32Array()
var solution: Array[int] = []  # quota columns per row, in row-major order

# Per-cell state: flat PackedByteArray, index = row*size+col
var cells: PackedByteArray = PackedByteArray()

var is_completed: bool = false
var hints_used: int = 0
var auto_mark: bool = false
var assistance_mode: int = ASSISTANCE_FREE

var _undo_stack: UndoStack = UndoStack.new()


# ---------------------------------------------------------------------------
# Result types
# ---------------------------------------------------------------------------

class TapResult:
	var changed: bool = false
	var cell: Vector2i = Vector2i(-1, -1)
	var new_state: int = CELL_EMPTY
	var game_won: bool = false
	var rejected: bool = false  # strict-mode crown rejection
	var auto_marked: Array[Vector2i] = []


class PaintResult:
	var changed_cells: Array[Vector2i] = []
	var new_state: int = CELL_EXCLUDED
	var game_won: bool = false


class HintResult:
	var applied: bool = false
	var reason := ""
	var cell: Vector2i = Vector2i(-1, -1)
	var new_state: int = CELL_EMPTY
	var auto_marked: Array[Vector2i] = []
	var changed_cells: Array[Vector2i] = []
	var game_won: bool = false


class UndoRedoResult:
	var action_type: String = ""
	var changed: bool = false


# ---------------------------------------------------------------------------
# Initialisation
# ---------------------------------------------------------------------------

static func generator_version_for(rules: int) -> int:
	return DoubleCrownGenerator.GENERATOR_VERSION if rules == RULE_DOUBLE else CrownGridGenerator.GENERATOR_VERSION


func init_new_game(p_size: int, p_regions: PackedInt32Array, p_solution: Array[int],
		p_auto_mark: bool = false, p_assistance: int = ASSISTANCE_FREE, p_rule_set := RULE_CLASSIC) -> void:
	rule_set = p_rule_set
	size = p_size
	regions = p_regions.duplicate()
	solution = p_solution.duplicate()
	cells = PackedByteArray()
	cells.resize(size * size)
	cells.fill(CELL_EMPTY)
	is_completed = false
	hints_used = 0
	auto_mark = p_auto_mark
	assistance_mode = p_assistance
	_undo_stack.clear()


func init_from_save(data: Dictionary) -> void:
	rule_set = int(data.get("rule_set", RULE_CLASSIC))
	size = int(data.get("size", 6))
	var reg_arr = data.get("regions", PackedInt32Array())
	if reg_arr is Array:
		regions = PackedInt32Array()
		for v in reg_arr:
			regions.append(int(v))
	else:
		regions = reg_arr as PackedInt32Array
	var sol_arr = data.get("solution", [])
	solution = []
	for v in sol_arr:
		solution.append(int(v))
	var cells_arr = data.get("cells", PackedByteArray())
	if cells_arr is Array:
		cells = PackedByteArray()
		for v in cells_arr:
			cells.append(int(v))
	else:
		cells = cells_arr as PackedByteArray
	if cells.size() != size * size:
		cells = PackedByteArray()
		cells.resize(size * size)
		cells.fill(CELL_EMPTY)
	is_completed = bool(data.get("is_completed", false))
	hints_used = int(data.get("hints_used", 0))
	auto_mark = bool(data.get("auto_mark", false))
	assistance_mode = int(data.get("assistance_mode", ASSISTANCE_FREE))
	var undo_entries := _deserialize_stack(data.get("undo_stack", []))
	var redo_entries := _deserialize_stack(data.get("redo_stack", []))
	_undo_stack.load_entries(undo_entries, redo_entries)
	_recompute_completion()


func serialize() -> Dictionary:
	return {
		"rule_set": rule_set,
		"size": size,
		"regions": Array(regions),
		"solution": solution.duplicate(),
		"cells": Array(cells),
		"is_completed": is_completed,
		"hints_used": hints_used,
		"auto_mark": auto_mark,
		"assistance_mode": assistance_mode,
		"undo_stack": _serialize_stack(_undo_stack.get_undo_entries()),
		"redo_stack": _serialize_stack(_undo_stack.get_redo_entries()),
	}


# ---------------------------------------------------------------------------
# Gameplay actions
# ---------------------------------------------------------------------------

## Cycle the cell at (col, row): Empty → Excluded → Crown → Empty.
## In strict-mode, placing a Crown that is incorrect returns rejected=true.
func tap_cell(col: int, row: int, direct_crown := false) -> TapResult:
	var current := get_cell(col, row)
	var next := _next_state(current)
	if direct_crown:
		next = CELL_EMPTY if current == CELL_CROWN else CELL_CROWN
	return _set_cell(col, row, next)


func _solution_contains(col: int, row: int) -> bool:
	for i in range(row * quota, (row + 1) * quota):
		if solution[i] == col:
			return true
	return false


func _set_cell(col: int, row: int, next: int) -> TapResult:
	var result := TapResult.new()
	if is_completed or col < 0 or col >= size or row < 0 or row >= size:
		return result
	var idx := row * size + col
	var current := int(cells[idx])

	# Strict assistance: reject incorrect crown
	if next == CELL_CROWN and assistance_mode == ASSISTANCE_STRICT:
		if solution.size() == size * quota and not _solution_contains(col, row):
			result.rejected = true
			return result

	result.cell = Vector2i(col, row)
	result.new_state = next
	result.changed = true

	var old_states: Dictionary = {}
	old_states[Vector2i(col, row)] = current

	cells[idx] = next

	var auto_marked: Array[Vector2i] = []
	if next == CELL_CROWN and auto_mark and rule_set == RULE_CLASSIC:
		auto_marked = _apply_auto_marks(col, row)
		for cell in auto_marked:
			old_states[cell] = CELL_EMPTY
	result.auto_marked = auto_marked

	_undo_stack.push({
		"action": "tap",
		"cell": Vector2i(col, row),
		"from": current,
		"to": next,
		"auto_marked": auto_marked,
		"old_states": old_states,
	})

	_recompute_completion()
	result.game_won = is_completed
	return result


## The first square sets the brush for the entire stroke, including the preview.
static func swipe_target(start_state: int) -> int:
	return CELL_EMPTY if start_state == CELL_EXCLUDED else CELL_EXCLUDED


func paint_excluded(paint_cells: Array[Vector2i]) -> PaintResult:
	var result := PaintResult.new()
	if is_completed or paint_cells.is_empty():
		return result

	var start := paint_cells[0]
	result.new_state = swipe_target(get_cell(start.x, start.y))
	var old_states: Dictionary = {}

	for cell in paint_cells:
		if cell.x < 0 or cell.x >= size or cell.y < 0 or cell.y >= size:
			continue
		var idx := cell.y * size + cell.x
		if cells[idx] == CELL_CROWN or cells[idx] == result.new_state:
			continue
		old_states[cell] = cells[idx]
		cells[idx] = result.new_state
		result.changed_cells.append(cell)

	if result.changed_cells.is_empty():
		return result

	_undo_stack.push({
		"action": "paint",
		"to": result.new_state,
		"changed": result.changed_cells,
		"old_states": old_states,
	})

	_recompute_completion()
	result.game_won = is_completed
	return result


## Apply a single hint step.
func use_hint() -> HintResult:
	var result := HintResult.new()
	if is_completed:
		return result

	var step: CrownGridSolver.SolveStep
	if rule_set == RULE_DOUBLE:
		# Remove a mistaken note or crown before reasoning from the player's board.
		for i in cells.size():
			if cells[i] == CELL_EMPTY or (cells[i] == CELL_CROWN) == _solution_contains(i % size, i / size):
				continue
			result.cell = Vector2i(i % size, i / size)
			result.reason = "Cleared a %s that blocked the solution." % ("crown" if cells[i] == CELL_CROWN else "mark")
			result.applied = _set_cell(result.cell.x, result.cell.y, CELL_EMPTY).changed
			hints_used += 1
			return result
		step = DoubleCrownSolver.new(size, regions).find_next_step(cells)
	else:
		step = _classic_hint()
	if step == null:
		return result

	result.reason = step.reason
	result.new_state = step.result
	var old_states: Dictionary = {}
	if step.result == CELL_CROWN:
		var hint_cell := step.affected_cells[0]
		result.cell = hint_cell
		var idx := hint_cell.y * size + hint_cell.x
		old_states[hint_cell] = int(cells[idx])
		cells[idx] = CELL_CROWN
		if auto_mark and rule_set == RULE_CLASSIC:
			result.auto_marked = _apply_auto_marks(hint_cell.x, hint_cell.y)
			for cell in result.auto_marked:
				old_states[cell] = CELL_EMPTY
		_undo_stack.push({
			"action": "hint_crown",
			"cell": hint_cell,
			"auto_marked": result.auto_marked,
			"old_states": old_states,
		})
	else:
		for cell in step.affected_cells:
			if get_cell(cell.x, cell.y) == CELL_EMPTY:
				old_states[cell] = CELL_EMPTY
				cells[cell.y * size + cell.x] = CELL_EXCLUDED
				result.changed_cells.append(cell)
		_undo_stack.push({
			"action": "hint_exclude",
			"changed": result.changed_cells,
			"old_states": old_states,
		})
	hints_used += 1
	result.applied = true
	_recompute_completion()
	result.game_won = is_completed
	return result


func _classic_hint() -> CrownGridSolver.SolveStep:
	# Build current board state for solver.
	# Only solution-confirmed Crown placements are forwarded so that wrong or
	# contradictory free-mode Crowns cannot pollute the solver's deductions.
	# Player Excluded marks are also not passed — hints must be derivable from
	# puzzle logic alone, independent of unproven player notes.
	var crowns_by_row: Array = []
	crowns_by_row.resize(size)
	crowns_by_row.fill(-1)
	for r in range(size):
		for c in range(size):
			if int(cells[r * size + c]) == CELL_CROWN:
				if solution.size() == size and int(solution[r]) == c:
					crowns_by_row[r] = c

	# Carry forward proven exclusions just as the generator does. Only use
	# hints still applied to the board, not undone steps or player guesses.
	var proven := {}
	for entry in _undo_stack.get_undo_entries():
		if entry.action != "hint_exclude" or solution.size() != size:
			continue
		for cell: Vector2i in entry.changed:
			if get_cell(cell.x, cell.y) == CELL_EXCLUDED and solution[cell.y] != cell.x:
				proven[cell] = true
	while true:
		var step := CrownGridSolver.find_next_step(size, regions, crowns_by_row, proven)
		if step == null or step.result == CELL_CROWN:
			return step
		for cell in step.affected_cells:
			if get_cell(cell.x, cell.y) == CELL_EMPTY:
				return step
			proven[cell] = true
	return null


func undo() -> UndoRedoResult:
	var result := UndoRedoResult.new()
	if not can_undo():
		return result
	var entry: Dictionary = _undo_stack.undo()
	_apply_undo_entry(entry)
	result.changed = true
	result.action_type = str(entry.get("action", ""))
	_recompute_completion()
	return result


func redo() -> UndoRedoResult:
	var result := UndoRedoResult.new()
	if not can_redo():
		return result
	var entry: Dictionary = _undo_stack.redo()
	_apply_redo_entry(entry)
	result.changed = true
	result.action_type = str(entry.get("action", ""))
	_recompute_completion()
	return result


func can_undo() -> bool:
	return not is_completed and _undo_stack.can_undo()


func can_redo() -> bool:
	return not is_completed and _undo_stack.can_redo()


func get_cell(col: int, row: int) -> int:
	if col < 0 or col >= size or row < 0 or row >= size:
		return CELL_EMPTY
	return int(cells[row * size + col])


func get_region(col: int, row: int) -> int:
	if col < 0 or col >= size or row < 0 or row >= size or regions.is_empty():
		return -1
	return regions[row * size + col]


## Returns a list of contradiction cells (Crowns that violate rules) in free mode.
func get_violations() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if assistance_mode != ASSISTANCE_FREE:
		return result

	var counts := CrownGridSolver.group_counts(size, regions, cells)
	var blocked := CrownGridSolver.blocked_cells(size, regions, cells, counts, quota)
	for i in cells.size():
		if cells[i] == CELL_CROWN and blocked[i]:
			result.append(Vector2i(i % size, i / size))
	return result


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

func _next_state(current: int) -> int:
	match current:
		CELL_EMPTY:
			return CELL_EXCLUDED
		CELL_EXCLUDED:
			return CELL_CROWN
		CELL_CROWN:
			return CELL_EMPTY
		_:
			return CELL_EMPTY


func _apply_auto_marks(crown_col: int, crown_row: int) -> Array[Vector2i]:
	var marked: Array[Vector2i] = []
	var crown_reg := regions[crown_row * size + crown_col]
	var target_cells: Array[Vector2i] = []

	# Row
	for c in range(size):
		if c != crown_col:
			target_cells.append(Vector2i(c, crown_row))
	# Column
	for r in range(size):
		if r != crown_row:
			target_cells.append(Vector2i(crown_col, r))
	# Region
	for r in range(size):
		for c in range(size):
			if regions[r * size + c] == crown_reg and not (r == crown_row and c == crown_col):
				target_cells.append(Vector2i(c, r))
	# Diagonal neighbors
	for dr in [-1, 1]:
		for dc in [-1, 1]:
			var nr: int = crown_row + dr
			var nc: int = crown_col + dc
			if nr >= 0 and nr < size and nc >= 0 and nc < size:
				target_cells.append(Vector2i(nc, nr))

	# Deduplicate and apply
	var seen: Dictionary = {}
	for cell in target_cells:
		if seen.has(cell):
			continue
		seen[cell] = true
		var idx := cell.y * size + cell.x
		if int(cells[idx]) == CELL_EMPTY:
			cells[idx] = CELL_EXCLUDED
			marked.append(cell)

	return marked


func _apply_undo_entry(entry: Dictionary) -> void:
	var action := str(entry.get("action", ""))
	match action:
		"tap":
			var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
			var old_from: int = int(entry.get("from", CELL_EMPTY))
			if cell.x >= 0:
				cells[cell.y * size + cell.x] = old_from
			# Restore auto-marked cells to empty
			var auto_marked: Array = entry.get("auto_marked", [])
			for am in auto_marked:
				var amc := am as Vector2i
				cells[amc.y * size + amc.x] = CELL_EMPTY
		"hint_crown":
			# For hint_crown there is no "from" field; restore from old_states
			# so that a replaced player note (CELL_EXCLUDED) is recovered correctly.
			var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
			var old_states_map: Dictionary = entry.get("old_states", {})
			if cell.x >= 0:
				var prev := int(old_states_map.get(cell, CELL_EMPTY))
				cells[cell.y * size + cell.x] = prev
			# Restore auto-marked cells to empty
			var auto_marked: Array = entry.get("auto_marked", [])
			for am in auto_marked:
				var amc := am as Vector2i
				cells[amc.y * size + amc.x] = CELL_EMPTY
		"paint", "hint_exclude":
			var old_states: Dictionary = entry.get("old_states", {})
			for cell in old_states:
				var v := cell as Vector2i
				cells[v.y * size + v.x] = int(old_states[cell])


func _apply_redo_entry(entry: Dictionary) -> void:
	var action := str(entry.get("action", ""))
	match action:
		"tap":
			var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
			var to: int = int(entry.get("to", CELL_EMPTY))
			if cell.x >= 0:
				cells[cell.y * size + cell.x] = to
			if to == CELL_CROWN:
				var auto_marked: Array = entry.get("auto_marked", [])
				for am in auto_marked:
					var amc := am as Vector2i
					cells[amc.y * size + amc.x] = CELL_EXCLUDED
		"hint_crown":
			var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
			if cell.x >= 0:
				cells[cell.y * size + cell.x] = CELL_CROWN
			var auto_marked: Array = entry.get("auto_marked", [])
			for am in auto_marked:
				var amc := am as Vector2i
				cells[amc.y * size + amc.x] = CELL_EXCLUDED
		"paint", "hint_exclude":
			var changed: Array = entry.get("changed", [])
			# Earlier saves only painted Xs and have no target state.
			var target := int(entry.get("to", CELL_EXCLUDED)) if action == "paint" else CELL_EXCLUDED
			for cell in changed:
				var v := cell as Vector2i
				cells[v.y * size + v.x] = target


func _recompute_completion() -> void:
	if regions.is_empty() or solution.is_empty() or cells.count(CELL_CROWN) != size * quota:
		is_completed = false
		return
	var crown_cols: Array[int] = []
	for r in range(size):
		for c in range(size):
			if int(cells[r * size + c]) == CELL_CROWN:
				crown_cols.append(c)
		if crown_cols.size() != quota * (r + 1):
			is_completed = false
			return
	is_completed = CrownGridSolver.validate_solution(size, regions, crown_cols, quota)


# ---------------------------------------------------------------------------
# Serialisation helpers
# ---------------------------------------------------------------------------

func _serialize_stack(stack: Array[Dictionary]) -> Array:
	var result: Array = []
	for entry in stack:
		var e: Dictionary = {}
		e["action"] = str(entry.get("action", ""))
		if entry.has("cell"):
			var c: Vector2i = entry["cell"]
			e["cell"] = [c.x, c.y]
		if entry.has("from"):
			e["from"] = int(entry["from"])
		if entry.has("to"):
			e["to"] = int(entry["to"])
		if entry.has("auto_marked"):
			var am: Array = []
			for v in entry["auto_marked"]:
				var cell := v as Vector2i
				am.append([cell.x, cell.y])
			e["auto_marked"] = am
		if entry.has("old_states"):
			var os_out: Dictionary = {}
			for cell in entry["old_states"]:
				var vc := cell as Vector2i
				os_out["%d,%d" % [vc.x, vc.y]] = int(entry["old_states"][cell])
			e["old_states"] = os_out
		if entry.has("changed"):
			var ch: Array = []
			for v in entry["changed"]:
				var vc := v as Vector2i
				ch.append([vc.x, vc.y])
			e["changed"] = ch
		result.append(e)
	return result


func _deserialize_stack(data: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not (data is Array):
		return result
	for raw in data:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = {}
		entry["action"] = str(raw.get("action", ""))
		if raw.has("cell"):
			var ca = raw["cell"]
			if ca is Array and ca.size() >= 2:
				entry["cell"] = Vector2i(int(ca[0]), int(ca[1]))
		if raw.has("from"):
			entry["from"] = int(raw["from"])
		if raw.has("to"):
			entry["to"] = int(raw["to"])
		if raw.has("auto_marked"):
			var am: Array[Vector2i] = []
			for v in raw["auto_marked"]:
				if v is Array and v.size() >= 2:
					am.append(Vector2i(int(v[0]), int(v[1])))
			entry["auto_marked"] = am
		if raw.has("old_states"):
			var os_in: Dictionary = {}
			for key in raw["old_states"]:
				var parts := str(key).split(",")
				if parts.size() == 2:
					os_in[Vector2i(int(parts[0]), int(parts[1]))] = int(raw["old_states"][key])
			entry["old_states"] = os_in
		if raw.has("changed"):
			var ch: Array[Vector2i] = []
			for v in raw["changed"]:
				if v is Array and v.size() >= 2:
					ch.append(Vector2i(int(v[0]), int(v[1])))
			entry["changed"] = ch
		result.append(entry)
	return result
