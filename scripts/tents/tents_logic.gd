class_name TentsLogic
extends RefCounted

const EMPTY := 0
const GRASS := 1
const TENT := 2

var puzzle: TentsPuzzle
var cells: PackedByteArray = PackedByteArray()
var history: UndoStack = UndoStack.new()
var hints_used: int = 0
var is_completed: bool = false
var auto_grass: bool = false

# Live derived metrics & conflicts (recomputed on every edit).
var tent_count: int = 0
var tree_count: int = 0
var row_counts: PackedInt32Array = PackedInt32Array()
var col_counts: PackedInt32Array = PackedInt32Array()
var row_met: PackedByteArray = PackedByteArray()
var col_met: PackedByteArray = PackedByteArray()
var row_over: PackedByteArray = PackedByteArray()
var col_over: PackedByteArray = PackedByteArray()
var touching_conflicts: PackedByteArray = PackedByteArray()
var orphan_conflicts: PackedByteArray = PackedByteArray()
var has_touching_conflict: bool = false
var has_over_count_conflict: bool = false
var has_pairing_conflict: bool = false
var has_unmatched_complete_conflict: bool = false
var has_any_conflict: bool = false
var last_hint_message: String = ""


func _init(p_puzzle: TentsPuzzle) -> void:
	puzzle = p_puzzle
	var n := puzzle.size
	var count := n * n
	cells.resize(count)
	cells.fill(EMPTY)
	row_counts.resize(n)
	col_counts.resize(n)
	row_met.resize(n)
	col_met.resize(n)
	row_over.resize(n)
	col_over.resize(n)
	touching_conflicts.resize(count)
	orphan_conflicts.resize(count)
	tree_count = puzzle.tree_indices.size()
	_recompute()


func can_edit(index: int) -> bool:
	return index >= 0 and index < cells.size() and puzzle.trees[index] == 0


static func swipe_grass_target(start_state: int) -> int:
	return EMPTY if start_state == GRASS else GRASS


func cycle_cell(index: int) -> Array[Dictionary]:
	if not can_edit(index) or is_completed:
		return []
	var next_val := (cells[index] + 1) % 3  # EMPTY -> GRASS -> TENT -> EMPTY
	return apply_stroke([{"index": index, "to": next_val}])


func toggle_tent(index: int) -> Array[Dictionary]:
	if not can_edit(index) or is_completed:
		return []
	var next_val := EMPTY if cells[index] == TENT else TENT
	return apply_stroke([{"index": index, "to": next_val}])


func toggle_grass(index: int) -> Array[Dictionary]:
	if not can_edit(index) or is_completed:
		return []
	var next_val := EMPTY if cells[index] == GRASS else GRASS
	return apply_stroke([{"index": index, "to": next_val}])


## Apply a Grass swipe across cell indices (skips trees and placed tents).
func apply_grass_swipe(indices: PackedInt32Array, target_state: int) -> Array[Dictionary]:
	if is_completed or not (target_state in [EMPTY, GRASS]):
		return []
	var edits: Array[Dictionary] = []
	for idx in indices:
		if not can_edit(idx) or cells[idx] == TENT:
			continue
		if cells[idx] != target_state:
			edits.append({"index": idx, "to": target_state})
	return apply_stroke(edits)


func apply_stroke(edits: Array) -> Array[Dictionary]:
	if is_completed or edits.is_empty():
		return []
	var applied: Array[Dictionary] = []
	var seen: Dictionary = {}
	var placed_tent := false
	for edit_var in edits:
		if not edit_var is Dictionary:
			continue
		var edit: Dictionary = edit_var
		var idx := int(edit.get("index", -1))
		var to_val := int(edit.get("to", -1))
		if not can_edit(idx) or not (to_val in [EMPTY, GRASS, TENT]):
			continue
		if seen.has(idx):
			continue
		var from_val := cells[idx]
		if from_val == to_val:
			continue
		seen[idx] = true
		cells[idx] = to_val
		if to_val == TENT:
			placed_tent = true
		applied.append({"index": idx, "from": from_val, "to": to_val})
	if applied.is_empty():
		return []
	if auto_grass and placed_tent:
		for g_idx in _collect_auto_grass_cells():
			cells[g_idx] = GRASS
			applied.append({"index": g_idx, "from": EMPTY, "to": GRASS})
	history.push({"changes": applied})
	_recompute()
	return applied


## Auto-mark Grass on 0-clue rows/columns, cells adjacent to placed tents,
## and remaining empty cells of satisfied rows/columns when auto_grass is enabled.
func apply_auto_grass(record_undo: bool = true) -> Array[Dictionary]:
	if is_completed or not auto_grass:
		return []
	var targets := _collect_auto_grass_cells()
	if targets.is_empty():
		return []
	var applied: Array[Dictionary] = []
	for idx in targets:
		cells[idx] = GRASS
		applied.append({"index": idx, "from": EMPTY, "to": GRASS})
	if record_undo:
		history.push({"changes": applied})
	_recompute()
	return applied


func _collect_auto_grass_cells() -> PackedInt32Array:
	var n := puzzle.size
	var count := n * n
	var cur_rows := PackedInt32Array()
	var cur_cols := PackedInt32Array()
	cur_rows.resize(n)
	cur_cols.resize(n)
	for i in count:
		if cells[i] == TENT:
			cur_rows[i / n] += 1
			cur_cols[i % n] += 1

	var targets := PackedInt32Array()
	for i in count:
		if not can_edit(i) or cells[i] != EMPTY:
			continue
		var r := i / n
		var c := i % n
		var zero_line := puzzle.row_clues[r] == 0 or puzzle.col_clues[c] == 0
		var satisfied_line := cur_rows[r] == puzzle.row_clues[r] or cur_cols[c] == puzzle.col_clues[c]
		if zero_line or satisfied_line or _touches_placed_tent(i):
			targets.append(i)
	return targets


func apply_replay_changes(changes: Array) -> Array[int]:
	var touched: Array[int] = []
	for item in changes:
		if not item is Dictionary:
			continue
		var idx := int(item.get("index", -1))
		var val := int(item.get("to", -1))
		if can_edit(idx) and val in [EMPTY, GRASS, TENT]:
			cells[idx] = val
			touched.append(idx)
	if not touched.is_empty():
		_recompute()
	return touched


func undo() -> Array[Dictionary]:
	if is_completed or not history.can_undo():
		return []
	var entry := history.undo()
	var changes: Array = entry.get("changes", [])
	var reversed: Array[Dictionary] = []
	for i in range(changes.size() - 1, -1, -1):
		var c: Dictionary = changes[i]
		var idx := int(c["index"])
		var from_val := int(c["from"])
		var to_val := int(c["to"])
		cells[idx] = from_val
		reversed.append({"index": idx, "from": to_val, "to": from_val})
	_recompute()
	return reversed


func redo() -> Array[Dictionary]:
	if is_completed or not history.can_redo():
		return []
	var entry := history.redo()
	var changes: Array = entry.get("changes", [])
	var reapplied: Array[Dictionary] = []
	for c_var in changes:
		var c: Dictionary = c_var
		var idx := int(c["index"])
		var from_val := int(c["from"])
		var to_val := int(c["to"])
		cells[idx] = to_val
		reapplied.append({"index": idx, "from": from_val, "to": to_val})
	_recompute()
	return reapplied


## Returns {"index": int, "from": int, "to": int, "message": String} or {} when unavailable.
func use_hint() -> Dictionary:
	if is_completed:
		return {}
	var solution := puzzle.solve()
	if solution.is_empty():
		return {}
	var n := puzzle.size

	# 1. Remove a misplaced tent first (prioritize active conflicts with specific explanations).
	var wrong_idx := -1
	var wrong_priority := -1
	var wrong_reason := ""
	for i in cells.size():
		if cells[i] != TENT or solution[i] == 1:
			continue
		var r := i / n
		var c := i % n
		var priority := 1
		var reason := "Hint: removed a misplaced tent."
		if touching_conflicts[i] != 0:
			priority = 5
			reason = "Hint: removed a tent that touches another tent."
		elif puzzle.has_adjacent_tree[i] == 0:
			priority = 4
			reason = "Hint: removed a tent with no orthogonally adjacent tree."
		elif orphan_conflicts[i] != 0:
			priority = 3
			reason = "Hint: removed a tent that leaves a tree cluster overcrowded."
		elif row_over[r] != 0 or col_over[c] != 0:
			priority = 2
			reason = "Hint: removed an extra tent from an overfilled row or column."
		if priority > wrong_priority:
			wrong_priority = priority
			wrong_idx = i
			wrong_reason = reason

	if wrong_idx >= 0:
		var from_v := cells[wrong_idx]
		var applied := apply_stroke([{"index": wrong_idx, "to": EMPTY}])
		if applied.is_empty():
			return {}
		hints_used += 1
		last_hint_message = wrong_reason
		return {"index": wrong_idx, "from": from_v, "to": EMPTY, "message": wrong_reason, "changes": applied}

	# 2. Place a forced tent with a clear rule explanation.
	var best_idx := -1
	var best_priority := -1
	var best_reason := ""
	for i in cells.size():
		if solution[i] != 1 or cells[i] == TENT or not can_edit(i):
			continue
		var r := i / n
		var c := i % n
		var priority := 1
		var reason := "Hint: placed a forced tent."
		if _is_sole_tree_spot(i):
			priority = 4
			reason = "Hint: placed a tent — it is the only open spot for its tree."
		elif _is_forced_by_line_clue(r, c):
			priority = 3
			reason = "Hint: placed a tent forced by its row or column count."
		elif cells[i] == GRASS:
			priority = 2
			reason = "Hint: replaced misplaced Grass with a required tent."
		if priority > best_priority:
			best_priority = priority
			best_idx = i
			best_reason = reason

	if best_idx < 0:
		return {}
	var prev_v := cells[best_idx]
	var applied_tent := apply_stroke([{"index": best_idx, "to": TENT}])
	if applied_tent.is_empty():
		return {}
	hints_used += 1
	last_hint_message = best_reason
	return {"index": best_idx, "from": prev_v, "to": TENT, "message": best_reason, "changes": applied_tent}


func _is_sole_tree_spot(cell: int) -> bool:
	for nb in puzzle.ortho_neighbors[cell]:
		if puzzle.trees[nb] != 1:
			continue
		var open_spots := 0
		var already_has_tent := false
		for spot in puzzle.ortho_neighbors[nb]:
			if puzzle.trees[spot] == 1:
				continue
			if cells[spot] == TENT:
				already_has_tent = true
				break
			if cells[spot] == EMPTY and not _touches_placed_tent(spot):
				open_spots += 1
		if not already_has_tent and open_spots <= 1:
			return true
	return false


func _is_forced_by_line_clue(row: int, col: int) -> bool:
	var n := puzzle.size
	var r_rem := puzzle.row_clues[row] - row_counts[row]
	var r_open := 0
	for c in n:
		var idx := row * n + c
		if puzzle.trees[idx] == 0 and cells[idx] == EMPTY and puzzle.has_adjacent_tree[idx] == 1 and not _touches_placed_tent(idx):
			r_open += 1
	if r_rem > 0 and r_open <= r_rem:
		return true
	var c_rem := puzzle.col_clues[col] - col_counts[col]
	var c_open := 0
	for r in n:
		var idx := r * n + col
		if puzzle.trees[idx] == 0 and cells[idx] == EMPTY and puzzle.has_adjacent_tree[idx] == 1 and not _touches_placed_tent(idx):
			c_open += 1
	return c_rem > 0 and c_open <= c_rem


func _touches_placed_tent(cell: int) -> bool:
	for nb in puzzle.king_neighbors[cell]:
		if cells[nb] == TENT:
			return true
	return false


func _recompute() -> void:
	var n := puzzle.size
	var count := n * n

	row_counts.fill(0)
	col_counts.fill(0)
	row_met.fill(0)
	col_met.fill(0)
	row_over.fill(0)
	col_over.fill(0)
	touching_conflicts.fill(0)
	orphan_conflicts.fill(0)
	tent_count = 0
	has_touching_conflict = false
	has_over_count_conflict = false
	has_pairing_conflict = false
	has_unmatched_complete_conflict = false

	var tent_mask := PackedByteArray()
	tent_mask.resize(count)
	var placed_tents := PackedInt32Array()

	for i in count:
		if cells[i] != TENT:
			continue
		tent_mask[i] = 1
		placed_tents.append(i)
		tent_count += 1
		row_counts[i / n] += 1
		col_counts[i % n] += 1

	# 1. Row & column clue status.
	var all_lines_met := true
	for r in n:
		if row_counts[r] == puzzle.row_clues[r]:
			row_met[r] = 1
		else:
			all_lines_met = false
			if row_counts[r] > puzzle.row_clues[r]:
				row_over[r] = 1
				has_over_count_conflict = true
	for c in n:
		if col_counts[c] == puzzle.col_clues[c]:
			col_met[c] = 1
		else:
			all_lines_met = false
			if col_counts[c] > puzzle.col_clues[c]:
				col_over[c] = 1
				has_over_count_conflict = true

	# 2. Touching tents (orthogonal or diagonal).
	for t in placed_tents:
		for nb in puzzle.king_neighbors[t]:
			if cells[nb] == TENT:
				touching_conflicts[t] = 1
				touching_conflicts[nb] = 1
				has_touching_conflict = true

	# 3. Orphan tents & overcrowded tent-tree connected components.
	var visited := PackedByteArray()
	visited.resize(count)
	for t in placed_tents:
		if visited[t] != 0:
			continue
		var comp_tents := PackedInt32Array([t])
		var comp_trees := PackedInt32Array()
		var queue := PackedInt32Array([t])
		visited[t] = 1
		var head := 0
		while head < queue.size():
			var curr := queue[head]
			head += 1
			var is_tree := puzzle.trees[curr] == 1
			for nb in puzzle.ortho_neighbors[curr]:
				if visited[nb] != 0:
					continue
				if is_tree:
					if cells[nb] == TENT:
						visited[nb] = 1
						comp_tents.append(nb)
						queue.append(nb)
				else:
					if puzzle.trees[nb] == 1:
						visited[nb] = 1
						comp_trees.append(nb)
						queue.append(nb)
		if comp_tents.size() > comp_trees.size():
			has_pairing_conflict = true
			for ct in comp_tents:
				orphan_conflicts[ct] = 1

	# 4. Exact perfect bipartite matching check for completion (and Hall-violating full boards).
	var perfect_match := false
	if not has_touching_conflict and all_lines_met and tent_count == tree_count:
		perfect_match = TentsSolver.has_perfect_matching(puzzle, tent_mask)
		if not perfect_match:
			has_unmatched_complete_conflict = true
			has_pairing_conflict = true

	has_any_conflict = (
		has_touching_conflict
		or has_over_count_conflict
		or has_pairing_conflict
	)
	is_completed = (
		not has_touching_conflict
		and not has_over_count_conflict
		and all_lines_met
		and tent_count == tree_count
		and perfect_match
	)


func board_state() -> Dictionary:
	return {
		"size": puzzle.size,
		"trees": Array(puzzle.trees),
		"row_clues": Array(puzzle.row_clues),
		"col_clues": Array(puzzle.col_clues),
		"cells": Array(cells),
	}


func serialize() -> Dictionary:
	return {
		"size": puzzle.size,
		"trees": Array(puzzle.trees),
		"row_clues": Array(puzzle.row_clues),
		"col_clues": Array(puzzle.col_clues),
		"cells": Array(cells),
		"hints_used": hints_used,
		"is_completed": is_completed,
		"undo": history.get_undo_entries().duplicate(true),
		"redo": history.get_redo_entries().duplicate(true),
	}


static func from_board_state(data: Dictionary) -> TentsLogic:
	if not data is Dictionary:
		return null
	var n := int(data.get("size", 0))
	if not (n in TentsPuzzle.SIZES):
		return null
	var count := n * n
	var raw_trees: Variant = data.get("trees")
	var raw_rows: Variant = data.get("row_clues")
	var raw_cols: Variant = data.get("col_clues")
	if not (raw_trees is Array or raw_trees is PackedByteArray or raw_trees is PackedInt32Array):
		return null
	if not (raw_rows is Array or raw_rows is PackedInt32Array):
		return null
	if not (raw_cols is Array or raw_cols is PackedInt32Array):
		return null
	if raw_trees.size() != count or raw_rows.size() != n or raw_cols.size() != n:
		return null
	var trees := PackedByteArray()
	trees.resize(count)
	for i in count:
		var tv: Variant = raw_trees[i]
		if not (tv is int or tv is float) or (int(tv) != 0 and int(tv) != 1):
			return null
		trees[i] = int(tv)
	var rows := PackedInt32Array()
	var cols := PackedInt32Array()
	rows.resize(n)
	cols.resize(n)
	for k in n:
		var rv: Variant = raw_rows[k]
		var cv: Variant = raw_cols[k]
		if not (rv is int or rv is float) or not (cv is int or cv is float):
			return null
		rows[k] = int(rv)
		cols[k] = int(cv)
	var p := TentsPuzzle.new(n, trees, rows, cols)
	if not p.is_valid():
		return null
	var logic := TentsLogic.new(p)
	var raw_cells: Variant = data.get("cells")
	if raw_cells != null:
		if not (raw_cells is Array or raw_cells is PackedByteArray or raw_cells is PackedInt32Array):
			return null
		if raw_cells.size() != count:
			return null
		for i in count:
			var v: Variant = raw_cells[i]
			if not (v is int or v is float):
				return null
			var iv := int(v)
			if not (iv in [EMPTY, GRASS, TENT]):
				return null
			if trees[i] == 1 and iv != EMPTY:
				return null
			logic.cells[i] = iv
	logic._recompute()
	return logic


static func from_save(data: Dictionary) -> TentsLogic:
	var logic := from_board_state(data)
	if logic == null:
		return null
	var h: Variant = data.get("hints_used", 0)
	if not (h is int or h is float) or int(h) < 0:
		return null
	logic.hints_used = int(h)
	var undo_entries: Variant = _validate_history(data.get("undo", []), logic)
	var redo_entries: Variant = _validate_history(data.get("redo", []), logic)
	if undo_entries == null or redo_entries == null:
		return null
	logic.history.load_entries(undo_entries, redo_entries)
	return logic


static func _validate_history(raw: Variant, logic: TentsLogic) -> Variant:
	if not raw is Array:
		return null
	var result: Array[Dictionary] = []
	for entry in raw:
		if not entry is Dictionary:
			return null
		var raw_changes: Variant = entry.get("changes")
		if not raw_changes is Array or raw_changes.is_empty():
			return null
		var changes: Array[Dictionary] = []
		for item in raw_changes:
			if not item is Dictionary:
				return null
			var idx := int(item.get("index", -1))
			var from_v := int(item.get("from", -1))
			var to_v := int(item.get("to", -1))
			if not logic.can_edit(idx):
				return null
			if not (from_v in [EMPTY, GRASS, TENT]) or not (to_v in [EMPTY, GRASS, TENT]):
				return null
			changes.append({"index": idx, "from": from_v, "to": to_v})
		result.append({"changes": changes})
	return result
