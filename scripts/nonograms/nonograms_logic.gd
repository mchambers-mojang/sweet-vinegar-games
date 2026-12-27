class_name NonogramsLogic
extends RefCounted

## Pure, scene-tree-independent Nonograms puzzle model.
## Owns clue computation, exact line-constraint consistency checking,
## bitmask line propagation + bounded MRV uniqueness solving, single-stroke
## undo/redo via UndoStack, explainable hints, win detection, and serialization.

const SIZES: Array[int] = [5, 7, 10]
const SIZE_NAMES := {
	5: "5×5 Quick",
	7: "7×7 Classic",
	10: "10×10 Challenge",
}

const EMPTY := 0
const FILLED := 1
const MARKED_X := 2

var size: int = 0
var row_clues: Array = []
var col_clues: Array = []
var cells: PackedByteArray = PackedByteArray()
var solution: PackedByteArray = PackedByteArray()
var picture: NonogramsPicture
var history: UndoStack = UndoStack.new()
var hints_used: int = 0
var is_completed: bool = false

# Live status caches refreshed after every mutation
var filled_count: int = 0
var target_filled_count: int = 0
var row_satisfied: PackedByteArray = PackedByteArray()
var col_satisfied: PackedByteArray = PackedByteArray()
var row_conflict: PackedByteArray = PackedByteArray()
var col_conflict: PackedByteArray = PackedByteArray()
var satisfied_lines_count: int = 0
var has_conflict: bool = false

# Pending live drag-stroke buffer: index -> {"index": int, "prev": int, "next": int}
var _stroke_open: bool = false
var _stroke_edits: Dictionary = {}
var _stroke_order: Array[int] = []


func _init(
	p_size: int = 0,
	p_row_clues: Array = [],
	p_col_clues: Array = [],
	p_solution: PackedByteArray = PackedByteArray(),
	p_cells: PackedByteArray = PackedByteArray()
) -> void:
	if p_size > 0:
		setup(p_size, p_row_clues, p_col_clues, p_solution, p_cells)


static func from_puzzle(puzzle: Dictionary) -> NonogramsLogic:
	var model := NonogramsLogic.new(puzzle.size, puzzle.row_clues, puzzle.col_clues, puzzle.solution)
	model.picture = puzzle.get("picture")
	return model


func setup(
	p_size: int,
	p_row_clues: Array,
	p_col_clues: Array,
	p_solution: PackedByteArray = PackedByteArray(),
	p_cells: PackedByteArray = PackedByteArray()
) -> void:
	size = p_size
	picture = null
	row_clues = _copy_clues(p_row_clues)
	col_clues = _copy_clues(p_col_clues)
	solution = p_solution.duplicate()
	if solution.size() != size * size:
		solution = PackedByteArray()
	cells = p_cells.duplicate()
	cells.resize(size * size)
	history.clear()
	hints_used = 0
	_stroke_open = false
	_stroke_edits.clear()
	_stroke_order.clear()

	target_filled_count = 0
	for clues in row_clues:
		for run in clues:
			target_filled_count += int(run)

	row_satisfied.resize(size)
	col_satisfied.resize(size)
	row_conflict.resize(size)
	col_conflict.resize(size)
	_recompute_status()


func can_edit(index: int) -> bool:
	return size > 0 and index >= 0 and index < size * size


func reveal_message() -> String:
	if not is_completed:
		return ""
	return "You revealed %s!" % picture.subject if picture else "Picture complete!"


func is_cell_in_conflict(index: int) -> bool:
	if not can_edit(index):
		return false
	var r := index / size
	var c := index % size
	return row_conflict[r] != 0 or col_conflict[c] != 0


func max_row_clue_length() -> int:
	var best := 1
	for clues in row_clues:
		best = maxi(best, clues.size())
	return best


func max_col_clue_length() -> int:
	var best := 1
	for clues in col_clues:
		best = maxi(best, clues.size())
	return best


# ---------------------------------------------------------------------------
# Live drag-stroke & single-move editing
# ---------------------------------------------------------------------------

func begin_stroke() -> void:
	_stroke_open = true
	_stroke_edits.clear()
	_stroke_order.clear()


func paint_cell_in_stroke(index: int, target_value: int) -> bool:
	if is_completed or not can_edit(index):
		return false
	if target_value < EMPTY or target_value > MARKED_X:
		return false
	var cur := cells[index]
	if cur == target_value:
		return false
	if not _stroke_open:
		begin_stroke()
	if not _stroke_edits.has(index):
		_stroke_edits[index] = {"index": index, "prev": cur, "next": target_value}
		_stroke_order.append(index)
	else:
		_stroke_edits[index]["next"] = target_value
	cells[index] = target_value
	_recompute_status()
	return true


func retract_stroke_cell(index: int) -> bool:
	if not _stroke_edits.has(index):
		return false
	return paint_cell_in_stroke(index, _stroke_edits[index]["prev"])


func end_stroke() -> Array:
	if not _stroke_open:
		return []
	_stroke_open = false
	var committed: Array = []
	for idx in _stroke_order:
		var edit: Dictionary = _stroke_edits[idx]
		if int(edit["prev"]) != int(edit["next"]):
			committed.append(edit)
	_stroke_edits.clear()
	_stroke_order.clear()
	if not committed.is_empty():
		history.push({"edits": committed})
	return committed


func apply_stroke(indices: Array, target_value: int) -> Array:
	if is_completed:
		return []
	begin_stroke()
	for raw_idx in indices:
		paint_cell_in_stroke(int(raw_idx), target_value)
	return end_stroke()


func toggle_cell(index: int, mark_mode: bool = false) -> Array:
	if is_completed or not can_edit(index):
		return []
	var desired := MARKED_X if mark_mode else FILLED
	var target := EMPTY if cells[index] == desired else desired
	return apply_stroke([index], target)


func undo() -> Array:
	if is_completed or not history.can_undo():
		return []
	_stroke_open = false
	_stroke_edits.clear()
	_stroke_order.clear()
	var entry := history.undo()
	var edits: Array = entry.get("edits", [])
	var applied: Array = []
	for i in range(edits.size() - 1, -1, -1):
		var e: Dictionary = edits[i]
		var idx := int(e["index"])
		var val := int(e["prev"])
		if can_edit(idx):
			cells[idx] = val
			applied.append({"index": idx, "value": val})
	_recompute_status()
	return applied


func redo() -> Array:
	if is_completed or not history.can_redo():
		return []
	_stroke_open = false
	_stroke_edits.clear()
	_stroke_order.clear()
	var entry := history.redo()
	var edits: Array = entry.get("edits", [])
	var applied: Array = []
	for e in edits:
		var idx := int(e["index"])
		var val := int(e["next"])
		if can_edit(idx):
			cells[idx] = val
			applied.append({"index": idx, "value": val})
	_recompute_status()
	return applied


## Replay applies recorded target values directly without adding undo history.
func apply_replay_edits(edits: Array) -> Array[int]:
	var touched: Array[int] = []
	for raw_edit in edits:
		if not raw_edit is Dictionary:
			continue
		var idx_v: Variant = raw_edit.get("index", -1)
		var val_v: Variant = raw_edit.get("value", -1)
		if not _is_integer(idx_v) or not _is_integer(val_v):
			continue
		var idx := int(idx_v)
		var val := int(val_v)
		if can_edit(idx) and val >= EMPTY and val <= MARKED_X:
			cells[idx] = val
			touched.append(idx)
	if not touched.is_empty():
		_recompute_status()
	return touched


# ---------------------------------------------------------------------------
# Explainable hints
# ---------------------------------------------------------------------------

## Removes wrong fills first before revealing a forced or missing filled cell.
## Returns {"index", "value", "reason", "edits"} or {} when already solved.
func use_hint() -> Dictionary:
	if is_completed or size <= 0:
		return {}
	if not _ensure_solution():
		return {}

	# 1. Remove wrong fills first (preferring cells inside conflicted lines).
	var wrong_conflict := -1
	var wrong_any := -1
	for i in cells.size():
		if cells[i] == FILLED and solution[i] == 0:
			if wrong_any < 0:
				wrong_any = i
			if is_cell_in_conflict(i):
				wrong_conflict = i
				break
	var wrong_idx := wrong_conflict if wrong_conflict >= 0 else wrong_any
	if wrong_idx >= 0:
		var r := wrong_idx / size
		var c := wrong_idx % size
		var edits := apply_stroke([wrong_idx], EMPTY)
		hints_used += 1
		var reason: String
		if row_conflict[r] != 0 or col_conflict[c] != 0:
			var axis := "row" if row_conflict[r] != 0 else "column"
			reason = "Hint: removed a wrong fill at row %d, col %d — check the %s clue." % [r + 1, c + 1, axis]
		else:
			reason = "Hint: removed a wrong fill at row %d, col %d." % [r + 1, c + 1]
		return {"index": wrong_idx, "value": EMPTY, "reason": reason, "edits": edits}

	# 2. Look for a missing fill logically forced by a single row or column clue
	#    given the player's currently consistent marks.
	for r in size:
		var masks := _known_consistent_row_masks(r)
		var forced := deduce_line_forced(size, row_clues[r], masks.x, masks.y)
		if forced.x >= 0:
			for c in size:
				var idx := r * size + c
				if solution[idx] == 1 and cells[idx] != FILLED and (forced.x & (1 << c)) != 0:
					var was_x := cells[idx] == MARKED_X
					var edits := apply_stroke([idx], FILLED)
					hints_used += 1
					var clue_str := _format_clues(row_clues[r])
					var suffix := " (replaced X)" if was_x else ""
					var reason := "Hint: row %d's clue (%s) forces this square to be filled%s." % [r + 1, clue_str, suffix]
					return {"index": idx, "value": FILLED, "reason": reason, "edits": edits}

	for c in size:
		var masks := _known_consistent_col_masks(c)
		var forced := deduce_line_forced(size, col_clues[c], masks.x, masks.y)
		if forced.x >= 0:
			for r in size:
				var idx := r * size + c
				if solution[idx] == 1 and cells[idx] != FILLED and (forced.x & (1 << r)) != 0:
					var was_x := cells[idx] == MARKED_X
					var edits := apply_stroke([idx], FILLED)
					hints_used += 1
					var clue_str := _format_clues(col_clues[c])
					var suffix := " (replaced X)" if was_x else ""
					var reason := "Hint: column %d's clue (%s) forces this square to be filled%s." % [c + 1, clue_str, suffix]
					return {"index": idx, "value": FILLED, "reason": reason, "edits": edits}

	# 3. Fallback: reveal a missing filled cell in the tightest incomplete line.
	var best_idx := -1
	var best_score := -1
	for i in cells.size():
		if solution[i] == 1 and cells[i] != FILLED:
			var r := i / size
			var c := i % size
			var score := _clue_sum(row_clues[r]) + _clue_sum(col_clues[c])
			if cells[i] == MARKED_X:
				score += size * 2
			if score > best_score:
				best_score = score
				best_idx = i
	if best_idx >= 0:
		var r := best_idx / size
		var c := best_idx % size
		var was_x := cells[best_idx] == MARKED_X
		var edits := apply_stroke([best_idx], FILLED)
		hints_used += 1
		var reason: String
		if was_x:
			reason = "Hint: row %d, col %d must be filled (replaced an X)." % [r + 1, c + 1]
		else:
			reason = "Hint: filled row %d, col %d from the combined clues." % [r + 1, c + 1]
		return {"index": best_idx, "value": FILLED, "reason": reason, "edits": edits}
	return {}


func _known_consistent_row_masks(r: int) -> Vector2i:
	var on_mask := 0
	var off_mask := 0
	var base := r * size
	for c in size:
		var v := cells[base + c]
		if v == FILLED and solution[base + c] == 1:
			on_mask |= (1 << c)
		elif v == MARKED_X and solution[base + c] == 0:
			off_mask |= (1 << c)
	return Vector2i(on_mask, off_mask)


func _known_consistent_col_masks(c: int) -> Vector2i:
	var on_mask := 0
	var off_mask := 0
	for r in size:
		var idx := r * size + c
		var v := cells[idx]
		if v == FILLED and solution[idx] == 1:
			on_mask |= (1 << r)
		elif v == MARKED_X and solution[idx] == 0:
			off_mask |= (1 << r)
	return Vector2i(on_mask, off_mask)


func _ensure_solution() -> bool:
	if solution.size() == size * size:
		return true
	var solved := solve_solutions(size, row_clues, col_clues, 2)
	var sols: Array = solved.get("solutions", [])
	if sols.size() >= 1:
		solution = sols[0]
		return true
	return false


# ---------------------------------------------------------------------------
# Status recomputation
# ---------------------------------------------------------------------------

func _recompute_status() -> void:
	filled_count = 0
	satisfied_lines_count = 0
	has_conflict = false

	var line := PackedByteArray()
	line.resize(size)

	for r in size:
		var base := r * size
		for c in size:
			var v := cells[base + c]
			line[c] = v
			if v == FILLED:
				filled_count += 1
		var sat := _clues_equal(clues_of(line), row_clues[r])
		row_satisfied[r] = 1 if sat else 0
		if sat:
			satisfied_lines_count += 1
		var conflict := not can_line_match_clues(line, row_clues[r])
		row_conflict[r] = 1 if conflict else 0
		if conflict:
			has_conflict = true

	for c in size:
		for r in size:
			line[r] = cells[r * size + c]
		var sat := _clues_equal(clues_of(line), col_clues[c])
		col_satisfied[c] = 1 if sat else 0
		if sat:
			satisfied_lines_count += 1
		var conflict := not can_line_match_clues(line, col_clues[c])
		col_conflict[c] = 1 if conflict else 0
		if conflict:
			has_conflict = true

	is_completed = size > 0 and satisfied_lines_count == size * 2


# ---------------------------------------------------------------------------
# Serialization / Deserialization
# ---------------------------------------------------------------------------

func board_state(empty_cells: bool = false) -> Dictionary:
	var cell_arr := PackedByteArray()
	if empty_cells:
		cell_arr.resize(size * size)
		cell_arr.fill(EMPTY)
	else:
		cell_arr = cells
	var data := {
		"size": size,
		"row_clues": _copy_clues(row_clues),
		"col_clues": _copy_clues(col_clues),
		"cells": Array(cell_arr),
	}
	if picture:
		data["picture_id"] = picture.id
	return data


func serialize() -> Dictionary:
	var data := board_state(false)
	data["hints_used"] = hints_used
	data["is_completed"] = is_completed
	data["undo"] = history.get_undo_entries().duplicate(true)
	data["redo"] = history.get_redo_entries().duplicate(true)
	return data


static func from_board_state(data: Dictionary) -> NonogramsLogic:
	var raw_size: Variant = data.get("size")
	if not _is_integer(raw_size) or not int(raw_size) in SIZES:
		return null
	var n := int(raw_size)
	var r_clues: Variant = data.get("row_clues")
	var c_clues: Variant = data.get("col_clues")
	var raw_cells: Variant = data.get("cells")
	if not _is_valid_clues_list(r_clues, n) or not _is_valid_clues_list(c_clues, n):
		return null
	if not raw_cells is Array or raw_cells.size() != n * n:
		return null
	var parsed_cells := PackedByteArray()
	parsed_cells.resize(n * n)
	for i in n * n:
		if not _is_integer(raw_cells[i]):
			return null
		var v := int(raw_cells[i])
		if v < EMPTY or v > MARKED_X:
			return null
		parsed_cells[i] = v
	var logic := NonogramsLogic.new(n, _normalize_clues_list(r_clues), _normalize_clues_list(c_clues), PackedByteArray(), parsed_cells)
	if data.has("picture_id"):
		var id: Variant = data["picture_id"]
		if not _is_integer(id) or id < 0 or id >= NonogramsPicture.count(n):
			return null
		logic.picture = NonogramsPicture.new(n, int(id))
		logic.solution = logic.picture.mask()
		if compute_row_clues(logic.solution, n) != logic.row_clues \
				or compute_col_clues(logic.solution, n) != logic.col_clues:
			return null
	return logic


static func from_save(data: Dictionary) -> NonogramsLogic:
	var logic := from_board_state(data)
	if logic == null or logic.is_completed:
		return null
	var hints_v: Variant = data.get("hints_used")
	if not _is_integer(hints_v) or int(hints_v) < 0:
		return null
	var parsed_stacks := {"undo": [], "redo": []}
	for key in ["undo", "redo"]:
		var raw_stack: Variant = data.get(key)
		if not raw_stack is Array:
			return null
		var normalized_stack: Array[Dictionary] = []
		for entry in raw_stack:
			if not entry is Dictionary or not entry.get("edits") is Array:
				return null
			var raw_edits: Array = entry["edits"]
			if raw_edits.is_empty():
				return null
			var normalized_edits: Array = []
			for edit in raw_edits:
				if not edit is Dictionary:
					return null
				var idx_v: Variant = edit.get("index")
				var prev_v: Variant = edit.get("prev")
				var next_v: Variant = edit.get("next")
				if not _is_integer(idx_v) or not _is_integer(prev_v) or not _is_integer(next_v):
					return null
				var idx := int(idx_v)
				var prev := int(prev_v)
				var next := int(next_v)
				if not logic.can_edit(idx) or prev < EMPTY or prev > MARKED_X or next < EMPTY or next > MARKED_X:
					return null
				normalized_edits.append({"index": idx, "prev": prev, "next": next})
			normalized_stack.append({"edits": normalized_edits})
		parsed_stacks[key] = normalized_stack
	logic.hints_used = int(hints_v)
	var u: Array[Dictionary] = []
	u.assign(parsed_stacks["undo"])
	var rd: Array[Dictionary] = []
	rd.assign(parsed_stacks["redo"])
	logic.history.load_entries(u, rd)
	return logic


# ---------------------------------------------------------------------------
# Static clue computation & exact line / puzzle solver
# ---------------------------------------------------------------------------

static func clues_of(line: PackedByteArray) -> Array[int]:
	var runs: Array[int] = []
	var current := 0
	for v in line:
		if v == FILLED:
			current += 1
		elif current > 0:
			runs.append(current)
			current = 0
	if current > 0:
		runs.append(current)
	if runs.is_empty():
		runs.append(0)
	return runs


static func compute_row_clues(grid: PackedByteArray, n: int) -> Array:
	var result: Array = []
	var line := PackedByteArray()
	line.resize(n)
	for r in n:
		var base := r * n
		for c in n:
			line[c] = FILLED if grid[base + c] != 0 else EMPTY
		result.append(clues_of(line))
	return result


static func compute_col_clues(grid: PackedByteArray, n: int) -> Array:
	var result: Array = []
	var line := PackedByteArray()
	line.resize(n)
	for c in n:
		for r in n:
			line[r] = FILLED if grid[r * n + c] != 0 else EMPTY
		result.append(clues_of(line))
	return result


## Returns true if some assignment of EMPTY cells in line (respecting FILLED=1
## and MARKED_X=0) matches clues exactly.
static func can_line_match_clues(line: PackedByteArray, clues: Array) -> bool:
	var n := line.size()
	if clues.is_empty() or (clues.size() == 1 and int(clues[0]) == 0):
		for v in line:
			if v == FILLED:
				return false
		return true
	var k := clues.size()
	var stride := k + 1
	var dp := PackedByteArray()
	dp.resize((n + 1) * stride)
	dp[0] = 1
	for pos in n + 1:
		var row_off := pos * stride
		for r in k + 1:
			if dp[row_off + r] == 0:
				continue
			if pos < n and line[pos] != FILLED:
				dp[(pos + 1) * stride + r] = 1
			if r < k:
				var run_len := int(clues[r])
				if run_len <= 0 or pos + run_len > n:
					continue
				var fits := true
				for j in range(pos, pos + run_len):
					if line[j] == MARKED_X:
						fits = false
						break
				if not fits:
					continue
				if r + 1 < k:
					if pos + run_len < n and line[pos + run_len] != FILLED:
						dp[(pos + run_len + 1) * stride + r + 1] = 1
				else:
					dp[(pos + run_len) * stride + k] = 1
	return dp[n * stride + k] != 0


## Generate all n-bit integer masks matching clues (for n <= 20).
static func generate_line_masks(n: int, clues: Array) -> PackedInt32Array:
	var masks := PackedInt32Array()
	if n <= 0:
		return masks
	if clues.is_empty() or (clues.size() == 1 and int(clues[0]) == 0):
		masks.append(0)
		return masks
	var k := clues.size()
	var runs: Array[int] = []
	for raw in clues:
		var v := int(raw)
		if v <= 0 or v > n:
			return masks
		runs.append(v)
	var suffix := PackedInt32Array()
	suffix.resize(k)
	var acc := 0
	for i in range(k - 1, -1, -1):
		acc += runs[i]
		if i < k - 1:
			acc += 1
		suffix[i] = acc
	if suffix[0] > n:
		return masks
	_collect_line_masks(n, runs, suffix, 0, 0, 0, masks)
	return masks


static func _collect_line_masks(
	n: int,
	runs: Array[int],
	suffix: PackedInt32Array,
	run_idx: int,
	min_pos: int,
	cur_mask: int,
	out: PackedInt32Array
) -> void:
	var run_len := runs[run_idx]
	var max_start := n - suffix[run_idx]
	var block := (1 << run_len) - 1
	var is_last := run_idx + 1 == runs.size()
	for start in range(min_pos, max_start + 1):
		var next_mask := cur_mask | (block << start)
		if is_last:
			out.append(next_mask)
		else:
			_collect_line_masks(n, runs, suffix, run_idx + 1, start + run_len + 1, next_mask, out)


## Intersect all valid masks consistent with known_on / known_off.
## Returns Vector2i(forced_on, forced_off), or Vector2i(-1, -1) on contradiction.
static func deduce_line_forced(n: int, clues: Array, known_on: int, known_off: int) -> Vector2i:
	var full_mask := (1 << n) - 1
	var masks := generate_line_masks(n, clues)
	var and_on := full_mask
	var and_off := full_mask
	var count := 0
	for m in masks:
		if (m & known_on) == known_on and (m & known_off) == 0:
			and_on &= m
			and_off &= (~m & full_mask)
			count += 1
	if count == 0:
		return Vector2i(-1, -1)
	return Vector2i(and_on, and_off)


## Exact bitmask line-propagation + bounded MRV backtracking solver.
## Returns {"solutions": Array[PackedByteArray], "capped": bool, "cancelled": bool, "nodes": int}.
static func solve_solutions(
	n: int,
	p_row_clues: Array,
	p_col_clues: Array,
	max_solutions: int = 2,
	cancel_check: Callable = Callable(),
	max_nodes: int = 8000
) -> Dictionary:
	var result := {
		"solutions": [],
		"capped": false,
		"cancelled": false,
		"nodes": 0,
	}
	if n <= 0 or p_row_clues.size() != n or p_col_clues.size() != n:
		return result
	var full_mask := (1 << n) - 1
	var row_masks: Array = []
	var col_masks: Array = []
	for r in n:
		var m := generate_line_masks(n, p_row_clues[r])
		if m.is_empty():
			return result
		row_masks.append(m)
	for c in n:
		var m := generate_line_masks(n, p_col_clues[c])
		if m.is_empty():
			return result
		col_masks.append(m)

	var row_on := PackedInt32Array()
	var row_off := PackedInt32Array()
	var col_on := PackedInt32Array()
	var col_off := PackedInt32Array()
	row_on.resize(n)
	row_off.resize(n)
	col_on.resize(n)
	col_off.resize(n)

	_search_solutions(
		n, full_mask, row_masks, col_masks,
		row_on, row_off, col_on, col_off,
		max_solutions, cancel_check, max_nodes, result
	)
	return result


static func _propagate_lines(
	n: int,
	full_mask: int,
	row_masks: Array,
	col_masks: Array,
	row_on: PackedInt32Array,
	row_off: PackedInt32Array,
	col_on: PackedInt32Array,
	col_off: PackedInt32Array
) -> bool:
	var row_dirty := PackedByteArray()
	var col_dirty := PackedByteArray()
	row_dirty.resize(n)
	col_dirty.resize(n)
	row_dirty.fill(1)
	col_dirty.fill(1)
	var changed := true
	while changed:
		changed = false
		for r in n:
			if row_dirty[r] == 0:
				continue
			row_dirty[r] = 0
			var on_req := row_on[r]
			var off_req := row_off[r]
			var and_on := full_mask
			var and_off := full_mask
			var count := 0
			var masks: PackedInt32Array = row_masks[r]
			for m in masks:
				if (m & on_req) == on_req and (m & off_req) == 0:
					and_on &= m
					and_off &= (~m & full_mask)
					count += 1
			if count == 0:
				return false
			var new_on := and_on & ~on_req
			var new_off := and_off & ~off_req
			if new_on != 0 or new_off != 0:
				row_on[r] |= new_on
				row_off[r] |= new_off
				var r_bit := 1 << r
				for c in n:
					var c_bit := 1 << c
					if (new_on & c_bit) != 0:
						if (col_off[c] & r_bit) != 0:
							return false
						col_on[c] |= r_bit
						col_dirty[c] = 1
						changed = true
					elif (new_off & c_bit) != 0:
						if (col_on[c] & r_bit) != 0:
							return false
						col_off[c] |= r_bit
						col_dirty[c] = 1
						changed = true
		for c in n:
			if col_dirty[c] == 0:
				continue
			col_dirty[c] = 0
			var on_req := col_on[c]
			var off_req := col_off[c]
			var and_on := full_mask
			var and_off := full_mask
			var count := 0
			var masks: PackedInt32Array = col_masks[c]
			for m in masks:
				if (m & on_req) == on_req and (m & off_req) == 0:
					and_on &= m
					and_off &= (~m & full_mask)
					count += 1
			if count == 0:
				return false
			var new_on := and_on & ~on_req
			var new_off := and_off & ~off_req
			if new_on != 0 or new_off != 0:
				col_on[c] |= new_on
				col_off[c] |= new_off
				var c_bit := 1 << c
				for r in n:
					var r_bit := 1 << r
					if (new_on & r_bit) != 0:
						if (row_off[r] & c_bit) != 0:
							return false
						row_on[r] |= c_bit
						row_dirty[r] = 1
						changed = true
					elif (new_off & r_bit) != 0:
						if (row_on[r] & c_bit) != 0:
							return false
						row_off[r] |= c_bit
						row_dirty[r] = 1
						changed = true
	return true


static func _search_solutions(
	n: int,
	full_mask: int,
	row_masks: Array,
	col_masks: Array,
	row_on: PackedInt32Array,
	row_off: PackedInt32Array,
	col_on: PackedInt32Array,
	col_off: PackedInt32Array,
	max_solutions: int,
	cancel_check: Callable,
	max_nodes: int,
	result: Dictionary
) -> void:
	if cancel_check.is_valid() and cancel_check.call():
		result["cancelled"] = true
		return
	var solutions: Array = result["solutions"]
	if solutions.size() >= max_solutions:
		return
	if int(result["nodes"]) >= max_nodes:
		result["capped"] = true
		return
	result["nodes"] = int(result["nodes"]) + 1

	if not _propagate_lines(n, full_mask, row_masks, col_masks, row_on, row_off, col_on, col_off):
		return

	# Check completion and find MRV undecided cell.
	var best_r := -1
	var best_c := -1
	var best_score := 999999
	var col_counts := PackedInt32Array()
	col_counts.resize(n)
	col_counts.fill(-1)

	for r in n:
		var decided := row_on[r] | row_off[r]
		if decided == full_mask:
			continue
		var r_count := _count_matching_masks(row_masks[r], row_on[r], row_off[r])
		if r_count == 0:
			return
		for c in n:
			if (decided & (1 << c)) != 0:
				continue
			if col_counts[c] < 0:
				col_counts[c] = _count_matching_masks(col_masks[c], col_on[c], col_off[c])
			var c_count := col_counts[c]
			if c_count == 0:
				return
			var score := mini(r_count, c_count) * 100 + maxi(r_count, c_count)
			if score < best_score:
				best_score = score
				best_r = r
				best_c = c

	if best_r < 0:
		var grid := PackedByteArray()
		grid.resize(n * n)
		for r in n:
			var mask := row_on[r]
			var base := r * n
			for c in n:
				grid[base + c] = 1 if (mask & (1 << c)) != 0 else 0
		solutions.append(grid)
		return

	var r_bit := 1 << best_r
	var c_bit := 1 << best_c

	# Branch 1: try FILLED
	var ro1 := row_on.duplicate()
	var rf1 := row_off.duplicate()
	var co1 := col_on.duplicate()
	var cf1 := col_off.duplicate()
	ro1[best_r] |= c_bit
	co1[best_c] |= r_bit
	_search_solutions(n, full_mask, row_masks, col_masks, ro1, rf1, co1, cf1,
			max_solutions, cancel_check, max_nodes, result)

	if result["cancelled"] or result["capped"] or solutions.size() >= max_solutions:
		return

	# Branch 2: try EMPTY
	var ro2 := row_on.duplicate()
	var rf2 := row_off.duplicate()
	var co2 := col_on.duplicate()
	var cf2 := col_off.duplicate()
	rf2[best_r] |= c_bit
	cf2[best_c] |= r_bit
	_search_solutions(n, full_mask, row_masks, col_masks, ro2, rf2, co2, cf2,
			max_solutions, cancel_check, max_nodes, result)


static func _count_matching_masks(masks: PackedInt32Array, on_req: int, off_req: int) -> int:
	var count := 0
	for m in masks:
		if (m & on_req) == on_req and (m & off_req) == 0:
			count += 1
	return count


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

static func _clues_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if int(a[i]) != int(b[i]):
			return false
	return true


static func _clue_sum(clues: Array) -> int:
	var total := 0
	for v in clues:
		total += int(v)
	return total


static func _format_clues(clues: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for v in clues:
		parts.append(str(int(v)))
	return " ".join(parts)


static func _copy_clues(src: Array) -> Array:
	var out: Array = []
	for clues in src:
		var copy: Array[int] = []
		for v in clues:
			copy.append(int(v))
		out.append(copy)
	return out


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func _is_valid_clues_list(raw: Variant, n: int) -> bool:
	if not raw is Array or raw.size() != n:
		return false
	for line_clues in raw:
		if not line_clues is Array or line_clues.is_empty():
			return false
		if line_clues.size() == 1 and _is_integer(line_clues[0]) and int(line_clues[0]) == 0:
			continue
		var total := 0
		for v in line_clues:
			if not _is_integer(v) or int(v) <= 0:
				return false
			total += int(v)
		if total + line_clues.size() - 1 > n:
			return false
	return true


static func _normalize_clues_list(raw: Array) -> Array:
	var out: Array = []
	for line_clues in raw:
		var parsed: Array[int] = []
		for v in line_clues:
			parsed.append(int(v))
		out.append(parsed)
	return out
