class_name CalcudokuLogic
extends RefCounted

## Pure, scene-tree-independent logic model for Calcudoku.
##
## Rules:
##   - Fill digits 1..N so each digit appears once in every row and every column.
##   - Every bold-outlined cage must produce its target value using the shown
##     arithmetic operation (+, -, *, /, or single-cell =).

const SIZES: Array[int] = [4, 5, 6, 7]

const OP_NONE := "="
const OP_ADD := "+"
const OP_SUB := "-"
const OP_MUL := "*"
const OP_DIV := "/"
const VALID_OPS: Array[String] = [OP_NONE, OP_ADD, OP_SUB, OP_MUL, OP_DIV]

const CAGE_INCOMPLETE := 0
const CAGE_SATISFIED := 1
const CAGE_ERROR := 2

var grid_size: int = 4
var cages: Array[Dictionary] = []
var cell_to_cage: PackedInt32Array = PackedInt32Array()
var cage_color_indices: PackedInt32Array = PackedInt32Array()
var solution: PackedInt32Array = PackedInt32Array()

var values: PackedInt32Array = PackedInt32Array()
var notes: PackedInt32Array = PackedInt32Array()

var cell_duplicate: Array[bool] = []
var cage_state: PackedInt32Array = PackedInt32Array()
var has_duplicate_conflict: bool = false
var has_cage_conflict: bool = false
var filled_count: int = 0
var satisfied_cages: int = 0
var hints_used: int = 0
var is_completed: bool = false

var history: UndoStack = UndoStack.new()


static func format_clue(target: int, op: String) -> String:
	match op:
		OP_ADD:
			return "%d+" % target
		OP_SUB:
			return "%d−" % target
		OP_MUL:
			return "%d×" % target
		OP_DIV:
			return "%d÷" % target
		_:
			return str(target)


static func evaluate_values(op: String, vals: PackedInt32Array) -> int:
	if vals.is_empty():
		return -1
	match op:
		OP_NONE:
			return vals[0] if vals.size() == 1 and vals[0] > 0 else -1
		OP_ADD:
			if vals.size() < 2:
				return -1
			var total := 0
			for v in vals:
				if v <= 0:
					return -1
				total += v
			return total
		OP_MUL:
			if vals.size() < 2:
				return -1
			var prod := 1
			for v in vals:
				if v <= 0:
					return -1
				prod *= v
			return prod
		OP_SUB:
			if vals.size() != 2 or vals[0] <= 0 or vals[1] <= 0:
				return -1
			return absi(vals[0] - vals[1])
		OP_DIV:
			if vals.size() != 2 or vals[0] <= 0 or vals[1] <= 0:
				return -1
			var hi := maxi(vals[0], vals[1])
			var lo := mini(vals[0], vals[1])
			if hi % lo != 0:
				return -1
			return hi / lo
		_:
			return -1


static func cage_matches(cage: Dictionary, board_values: PackedInt32Array) -> bool:
	var cells: Array = cage.get("cells", [])
	var vals := PackedInt32Array()
	vals.resize(cells.size())
	for i in cells.size():
		var idx: int = int(cells[i])
		if idx < 0 or idx >= board_values.size():
			return false
		var v: int = board_values[idx]
		if v <= 0:
			return false
		vals[i] = v
	return evaluate_values(str(cage.get("op", "")), vals) == int(cage.get("target", -1))


static func validate_cages(n: int, raw_cages: Array) -> Array[Dictionary]:
	if not (n in SIZES) or raw_cages.is_empty():
		return []
	var total := n * n
	var seen := PackedByteArray()
	seen.resize(total)
	seen.fill(0)
	var normalized: Array[Dictionary] = []

	for item in raw_cages:
		if not (item is Dictionary):
			return []
		var raw_cells: Variant = item.get("cells")
		if not (raw_cells is Array or raw_cells is PackedInt32Array):
			return []
		var cell_count: int = raw_cells.size()
		if cell_count < 1 or cell_count > 3:
			return []

		var op := str(item.get("op", ""))
		if not (op in VALID_OPS):
			return []
		if op == OP_NONE and cell_count != 1:
			return []
		if (op == OP_SUB or op == OP_DIV) and cell_count != 2:
			return []
		if (op == OP_ADD or op == OP_MUL) and cell_count < 2:
			return []

		var target_var: Variant = item.get("target")
		if not (target_var is int or target_var is float):
			return []
		var target := int(target_var)
		if target < 1 or float(target) != float(target_var):
			return []
		if op == OP_NONE and target > n:
			return []
		if op == OP_DIV and (target < 2 or target > n):
			return []
		if op == OP_SUB and target >= n:
			return []

		var cells: Array[int] = []
		var cell_set := {}
		for c_val in raw_cells:
			if not (c_val is int or c_val is float):
				return []
			var idx := int(c_val)
			if float(idx) != float(c_val) or idx < 0 or idx >= total:
				return []
			if seen[idx] != 0 or cell_set.has(idx):
				return []
			seen[idx] = 1
			cell_set[idx] = true
			cells.append(idx)

		if not _is_connected(n, cells):
			return []
		cells.sort()
		normalized.append({
			"cells": cells,
			"target": target,
			"op": op,
		})

	for idx in total:
		if seen[idx] == 0:
			return []
	return normalized


static func _is_connected(n: int, cells: Array[int]) -> bool:
	if cells.size() <= 1:
		return true
	var lookup := {}
	for c in cells:
		lookup[c] = true
	var visited := {cells[0]: true}
	var queue: Array[int] = [cells[0]]
	while not queue.is_empty():
		var curr: int = queue.pop_front()
		var r := curr / n
		var c := curr % n
		for delta in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
			var nr: int = r + delta.y
			var nc: int = c + delta.x
			if nr < 0 or nr >= n or nc < 0 or nc >= n:
				continue
			var nidx := nr * n + nc
			if lookup.has(nidx) and not visited.has(nidx):
				visited[nidx] = true
				queue.append(nidx)
	return visited.size() == cells.size()


static func _compute_cage_colors(
	n: int,
	p_cages: Array[Dictionary],
	p_cell_to_cage: PackedInt32Array
) -> PackedInt32Array:
	var count := p_cages.size()
	var adj: Array[Dictionary] = []
	adj.resize(count)
	for i in count:
		adj[i] = {}
	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := p_cell_to_cage[idx]
			if c + 1 < n:
				var cj := p_cell_to_cage[idx + 1]
				if ci != cj:
					adj[ci][cj] = true
					adj[cj][ci] = true
			if r + 1 < n:
				var ck := p_cell_to_cage[idx + n]
				if ci != ck:
					adj[ci][ck] = true
					adj[ck][ci] = true

	var colors := PackedInt32Array()
	colors.resize(count)
	colors.fill(-1)
	var usage := [0, 0, 0, 0]
	for ci in count:
		var used := {}
		for nb in adj[ci].keys():
			if colors[nb] >= 0:
				used[colors[nb]] = true
		var chosen := -1
		var best_usage := 999999
		for col in 4:
			if not used.has(col) and usage[col] < best_usage:
				best_usage = usage[col]
				chosen = col
		if chosen < 0:
			chosen = ci % 4
		colors[ci] = chosen
		usage[chosen] += 1
	return colors


func setup(p_size: int, raw_cages: Array, p_solution: PackedInt32Array = PackedInt32Array()) -> bool:
	var valid_cages := validate_cages(p_size, raw_cages)
	if valid_cages.is_empty():
		return false

	grid_size = p_size
	cages = valid_cages
	var total := grid_size * grid_size

	cell_to_cage = PackedInt32Array()
	cell_to_cage.resize(total)
	cell_to_cage.fill(-1)
	for ci in cages.size():
		for idx: int in cages[ci]["cells"]:
			cell_to_cage[idx] = ci

	cage_color_indices = _compute_cage_colors(grid_size, cages, cell_to_cage)

	values = PackedInt32Array()
	values.resize(total)
	values.fill(0)

	notes = PackedInt32Array()
	notes.resize(total)
	notes.fill(0)

	if p_solution.size() == total:
		solution = p_solution.duplicate()
	else:
		solution = PackedInt32Array()

	cell_duplicate = []
	cell_duplicate.resize(total)
	cell_duplicate.fill(false)

	cage_state = PackedInt32Array()
	cage_state.resize(cages.size())
	cage_state.fill(CAGE_INCOMPLETE)

	hints_used = 0
	is_completed = false
	history.clear()
	_recompute_state()
	return true


func total_cells() -> int:
	return grid_size * grid_size


func max_note_mask() -> int:
	return (1 << grid_size) - 1


func has_note(index: int, digit: int) -> bool:
	if index < 0 or index >= notes.size() or digit < 1 or digit > grid_size:
		return false
	return (notes[index] & (1 << (digit - 1))) != 0


func is_digit_complete(digit: int) -> bool:
	if digit < 1 or digit > grid_size:
		return false
	var count := 0
	for i in values.size():
		if values[i] == digit:
			if cell_duplicate[i]:
				return false
			count += 1
	return count == grid_size


func set_value(index: int, digit: int, auto_clear_peer_notes: bool = true) -> Dictionary:
	if is_completed or index < 0 or index >= values.size():
		return {"changed": false}
	if digit < 0 or digit > grid_size:
		return {"changed": false}

	var before: Array[Dictionary] = []
	var after: Array[Dictionary] = []

	if digit == 0:
		if values[index] == 0 and notes[index] == 0:
			return {"changed": false}
		before.append({"i": index, "v": values[index], "n": notes[index]})
		if values[index] != 0:
			values[index] = 0
		else:
			notes[index] = 0
		after.append({"i": index, "v": values[index], "n": notes[index]})
	else:
		if values[index] == digit:
			return {"changed": false}
		before.append({"i": index, "v": values[index], "n": notes[index]})
		values[index] = digit
		notes[index] = 0
		after.append({"i": index, "v": digit, "n": 0})
		if auto_clear_peer_notes:
			var bit := 1 << (digit - 1)
			var row := index / grid_size
			var col := index % grid_size
			for c in grid_size:
				var peer := row * grid_size + c
				if peer != index and values[peer] == 0 and (notes[peer] & bit) != 0:
					before.append({"i": peer, "v": 0, "n": notes[peer]})
					notes[peer] &= ~bit
					after.append({"i": peer, "v": 0, "n": notes[peer]})
			for r in grid_size:
				var peer := r * grid_size + col
				if peer != index and values[peer] == 0 and (notes[peer] & bit) != 0:
					before.append({"i": peer, "v": 0, "n": notes[peer]})
					notes[peer] &= ~bit
					after.append({"i": peer, "v": 0, "n": notes[peer]})

	history.push({"before": before, "after": after, "focus": index})
	_recompute_state()
	return {
		"changed": true,
		"changes": after,
		"focus": index,
		"value": values[index],
	}


func toggle_note(index: int, digit: int) -> Dictionary:
	if is_completed or index < 0 or index >= values.size():
		return {"changed": false}
	if digit < 1 or digit > grid_size or values[index] != 0:
		return {"changed": false}

	var bit := 1 << (digit - 1)
	var old_mask := notes[index]
	var new_mask := old_mask ^ bit
	notes[index] = new_mask

	var before: Array[Dictionary] = [{"i": index, "v": 0, "n": old_mask}]
	var after: Array[Dictionary] = [{"i": index, "v": 0, "n": new_mask}]
	history.push({"before": before, "after": after, "focus": index})
	return {
		"changed": true,
		"changes": after,
		"focus": index,
		"note_added": (new_mask & bit) != 0,
	}


func undo() -> Dictionary:
	if is_completed or not history.can_undo():
		return {"changed": false}
	var entry := history.undo()
	var changes: Array = entry.get("before", [])
	_apply_change_list(changes)
	_recompute_state()
	return {
		"changed": true,
		"changes": changes,
		"focus": int(entry.get("focus", -1)),
	}


func redo() -> Dictionary:
	if is_completed or not history.can_redo():
		return {"changed": false}
	var entry := history.redo()
	var changes: Array = entry.get("after", [])
	_apply_change_list(changes)
	_recompute_state()
	return {
		"changed": true,
		"changes": changes,
		"focus": int(entry.get("focus", -1)),
	}


func apply_changes(changes: Array) -> int:
	if changes.is_empty():
		return -1
	var last_idx := _apply_change_list(changes)
	_recompute_state()
	return last_idx


func _apply_change_list(changes: Array) -> int:
	var last_idx := -1
	var max_mask := max_note_mask()
	for entry in changes:
		if not (entry is Dictionary):
			continue
		var idx := int(entry.get("i", -1))
		if idx < 0 or idx >= values.size():
			continue
		var v := int(entry.get("v", 0))
		var n_mask := int(entry.get("n", 0))
		if v >= 0 and v <= grid_size:
			values[idx] = v
		if n_mask >= 0 and n_mask <= max_mask:
			notes[idx] = n_mask
		last_idx = idx
	return last_idx


func ensure_solution() -> bool:
	if solution.size() == total_cells():
		return true
	var solved := CalcudokuGenerator.solve_puzzle(grid_size, cages)
	if solved.size() == total_cells():
		solution = solved
		return true
	return false


func use_hint() -> Dictionary:
	if is_completed:
		return {"changed": false}
	if not ensure_solution():
		return {"changed": false}

	var pick := _pick_explainable_hint()
	var idx: int = int(pick.get("index", -1))
	if idx < 0:
		return {"changed": false}
	var digit: int = solution[idx]
	var reason: String = str(pick.get("reason", ""))

	var result := set_value(idx, digit, true)
	if not bool(result.get("changed", false)):
		return {"changed": false}
	hints_used += 1
	result["reason"] = reason
	result["value"] = digit
	return result


func _pick_explainable_hint() -> Dictionary:
	var n := grid_size

	# 1. Correct an incorrect player entry first (prioritising visible conflicts).
	var wrong_conflict := -1
	var wrong_any := -1
	for i in values.size():
		if values[i] != 0 and values[i] != solution[i]:
			if wrong_any < 0:
				wrong_any = i
			var ci := cell_to_cage[i]
			if cell_duplicate[i] or cage_state[ci] == CAGE_ERROR:
				wrong_conflict = i
				break
	var wrong_idx := wrong_conflict if wrong_conflict >= 0 else wrong_any
	if wrong_idx >= 0:
		var old_val := values[wrong_idx]
		var correct := solution[wrong_idx]
		var r := wrong_idx / n
		var c := wrong_idx % n
		var cage: Dictionary = cages[cell_to_cage[wrong_idx]]
		var clue_str := format_clue(int(cage["target"]), str(cage["op"]))
		if cell_duplicate[wrong_idx]:
			var in_row := false
			for cc in n:
				if cc != c and values[r * n + cc] == old_val:
					in_row = true
					break
			var axis := "row %d" % (r + 1) if in_row else "column %d" % (c + 1)
			return {
				"index": wrong_idx,
				"reason": "Hint: replaced duplicate %d in %s with %d." % [old_val, axis, correct],
			}
		if cage_state[cell_to_cage[wrong_idx]] == CAGE_ERROR:
			return {
				"index": wrong_idx,
				"reason": "Hint: %d broke cage %s — placed %d instead." % [old_val, clue_str, correct],
			}
		return {
			"index": wrong_idx,
			"reason": "Hint: corrected %d to %d so cage %s stays solvable." % [old_val, correct, clue_str],
		}

	# 2. Empty singleton cage (=).
	for cage in cages:
		if cage["cells"].size() == 1:
			var idx: int = int(cage["cells"][0])
			if values[idx] == 0:
				var d := solution[idx]
				return {
					"index": idx,
					"reason": "Hint: single-cell cage %d must be %d." % [d, d],
				}

	# 3. Last empty cell in a cage whose other cells are filled correctly.
	for cage in cages:
		var empty_idx := -1
		var empty_count := 0
		var others_ok := true
		for c_idx in cage["cells"]:
			var idx := int(c_idx)
			if values[idx] == 0:
				empty_count += 1
				empty_idx = idx
			elif values[idx] != solution[idx]:
				others_ok = false
		if empty_count == 1 and others_ok and empty_idx >= 0:
			var clue_str := format_clue(int(cage["target"]), str(cage["op"]))
			return {
				"index": empty_idx,
				"reason": "Hint: %d completes the %s cage." % [solution[empty_idx], clue_str],
			}

	# 4. Naked single (sole candidate not already in the cell's row or column).
	var full_mask := max_note_mask()
	for i in values.size():
		if values[i] != 0:
			continue
		var used_mask := _peer_used_mask(i)
		var avail := full_mask & ~used_mask
		if avail > 0 and (avail & (avail - 1)) == 0:
			var d := solution[i]
			return {
				"index": i,
				"reason": "Hint: %d is the only digit left for row %d, column %d." % [d, i / n + 1, i % n + 1],
			}

	# 5. Hidden single in a row or column.
	for r in n:
		for d in range(1, n + 1):
			var bit := 1 << (d - 1)
			var spot := -1
			var count := 0
			var already := false
			for c in n:
				var idx := r * n + c
				if values[idx] == d:
					already = true
					break
				if values[idx] == 0 and (_peer_used_mask(idx) & bit) == 0:
					count += 1
					spot = idx
			if not already and count == 1 and spot >= 0 and solution[spot] == d:
				return {
					"index": spot,
					"reason": "Hint: %d can only go here in row %d." % [d, r + 1],
				}

	for c in n:
		for d in range(1, n + 1):
			var bit := 1 << (d - 1)
			var spot := -1
			var count := 0
			var already := false
			for r in n:
				var idx := r * n + c
				if values[idx] == d:
					already = true
					break
				if values[idx] == 0 and (_peer_used_mask(idx) & bit) == 0:
					count += 1
					spot = idx
			if not already and count == 1 and spot >= 0 and solution[spot] == d:
				return {
					"index": spot,
					"reason": "Hint: %d can only go here in column %d." % [d, c + 1],
				}

	# 6. Most constrained empty cell by cage size & peer availability.
	var best_idx := -1
	var best_score := 999999
	for i in values.size():
		if values[i] != 0:
			continue
		var cage: Dictionary = cages[cell_to_cage[i]]
		var avail_count := _popcount(full_mask & ~_peer_used_mask(i))
		var score: int = cage["cells"].size() * 10 + avail_count
		if score < best_score:
			best_score = score
			best_idx = i
	if best_idx >= 0:
		var cage: Dictionary = cages[cell_to_cage[best_idx]]
		var clue_str := format_clue(int(cage["target"]), str(cage["op"]))
		return {
			"index": best_idx,
			"reason": "Hint: cage %s and row/column rules place %d here." % [clue_str, solution[best_idx]],
		}
	return {"index": -1}


func _peer_used_mask(index: int) -> int:
	var n := grid_size
	var r := index / n
	var c := index % n
	var mask := 0
	for cc in n:
		var v := values[r * n + cc]
		if v > 0:
			mask |= 1 << (v - 1)
	for rr in n:
		var v := values[rr * n + c]
		if v > 0:
			mask |= 1 << (v - 1)
	return mask


static func _popcount(mask: int) -> int:
	var count := 0
	var x := mask
	while x != 0:
		x &= x - 1
		count += 1
	return count


func _recompute_state() -> void:
	var n := grid_size
	var total := n * n
	filled_count = 0
	has_duplicate_conflict = false
	has_cage_conflict = false
	satisfied_cages = 0

	for i in total:
		cell_duplicate[i] = false
		if values[i] > 0:
			filled_count += 1

	# Row duplicates
	for r in n:
		var counts := PackedInt32Array()
		counts.resize(n + 1)
		for c in n:
			var v := values[r * n + c]
			if v > 0:
				counts[v] += 1
		for c in n:
			var idx := r * n + c
			var v := values[idx]
			if v > 0 and counts[v] > 1:
				cell_duplicate[idx] = true
				has_duplicate_conflict = true

	# Column duplicates
	for c in n:
		var counts := PackedInt32Array()
		counts.resize(n + 1)
		for r in n:
			var v := values[r * n + c]
			if v > 0:
				counts[v] += 1
		for r in n:
			var idx := r * n + c
			var v := values[idx]
			if v > 0 and counts[v] > 1:
				cell_duplicate[idx] = true
				has_duplicate_conflict = true

	# Cage evaluation
	for ci in cages.size():
		var cage: Dictionary = cages[ci]
		var cells: Array = cage["cells"]
		var all_filled := true
		for c_idx in cells:
			if values[int(c_idx)] <= 0:
				all_filled = false
				break
		if not all_filled:
			cage_state[ci] = CAGE_INCOMPLETE
		elif cage_matches(cage, values):
			cage_state[ci] = CAGE_SATISFIED
			satisfied_cages += 1
		else:
			cage_state[ci] = CAGE_ERROR
			has_cage_conflict = true

	is_completed = (
		filled_count == total
		and not has_duplicate_conflict
		and not has_cage_conflict
		and satisfied_cages == cages.size()
	)


func _clone_cages() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cage in cages:
		var copy_cells: Array[int] = []
		for c_idx in cage["cells"]:
			copy_cells.append(int(c_idx))
		out.append({
			"cells": copy_cells,
			"target": int(cage["target"]),
			"op": str(cage["op"]),
		})
	return out


func board_state() -> Dictionary:
	return {
		"size": grid_size,
		"cages": _clone_cages(),
		"values": Array(values),
		"notes": Array(notes),
	}


func serialize() -> Dictionary:
	return {
		"size": grid_size,
		"cages": _clone_cages(),
		"values": Array(values),
		"notes": Array(notes),
		"hints_used": hints_used,
		"is_completed": is_completed,
		"undo": _clone_history(history.get_undo_entries()),
		"redo": _clone_history(history.get_redo_entries()),
	}


static func _clone_history(entries: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in entries:
		out.append(entry.duplicate(true))
	return out


static func from_board_state(state: Dictionary) -> CalcudokuLogic:
	var size_var: Variant = state.get("size")
	if not (size_var is int or size_var is float):
		return null
	var n := int(size_var)
	if float(n) != float(size_var) or not (n in SIZES):
		return null
	var raw_cages: Variant = state.get("cages")
	if not (raw_cages is Array):
		return null

	var model := CalcudokuLogic.new()
	if not model.setup(n, raw_cages):
		return null

	var total := n * n
	if state.has("values"):
		var raw_vals: Variant = state.get("values")
		if not (raw_vals is Array or raw_vals is PackedInt32Array) or raw_vals.size() != total:
			return null
		for i in total:
			var v_var: Variant = raw_vals[i]
			if not (v_var is int or v_var is float):
				return null
			var v := int(v_var)
			if float(v) != float(v_var) or v < 0 or v > n:
				return null
			model.values[i] = v

	if state.has("notes"):
		var raw_notes: Variant = state.get("notes")
		if not (raw_notes is Array or raw_notes is PackedInt32Array) or raw_notes.size() != total:
			return null
		var max_mask := model.max_note_mask()
		for i in total:
			var m_var: Variant = raw_notes[i]
			if not (m_var is int or m_var is float):
				return null
			var m := int(m_var)
			if float(m) != float(m_var) or m < 0 or m > max_mask:
				return null
			model.notes[i] = m

	model._recompute_state()
	return model


static func from_save(data: Dictionary) -> CalcudokuLogic:
	if not data.has("values"):
		return null
	var model := from_board_state(data)
	if model == null:
		return null

	var hints_var: Variant = data.get("hints_used", 0)
	if not (hints_var is int or hints_var is float):
		return null
	var h := int(hints_var)
	if float(h) != float(hints_var) or h < 0:
		return null
	model.hints_used = h

	var undo_entries: Variant = _validate_history(data.get("undo", []), model.grid_size)
	if undo_entries == null:
		return null
	var redo_entries: Variant = _validate_history(data.get("redo", []), model.grid_size)
	if redo_entries == null:
		return null
	var typed_undo: Array[Dictionary] = []
	typed_undo.assign(undo_entries)
	var typed_redo: Array[Dictionary] = []
	typed_redo.assign(redo_entries)
	model.history.load_entries(typed_undo, typed_redo)
	return model


static func _validate_history(raw: Variant, n: int) -> Variant:
	if not (raw is Array):
		return null
	var total := n * n
	var max_mask := (1 << n) - 1
	var validated: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			return null
		var before_raw: Variant = entry.get("before")
		var after_raw: Variant = entry.get("after")
		if not (before_raw is Array) or not (after_raw is Array):
			return null
		var before_clean: Array[Dictionary] = []
		for ch in before_raw:
			var cleaned := _validate_change_dict(ch, total, n, max_mask)
			if cleaned.is_empty():
				return null
			before_clean.append(cleaned)
		var after_clean: Array[Dictionary] = []
		for ch in after_raw:
			var cleaned := _validate_change_dict(ch, total, n, max_mask)
			if cleaned.is_empty():
				return null
			after_clean.append(cleaned)
		var focus_var: Variant = entry.get("focus", -1)
		if not (focus_var is int or focus_var is float):
			return null
		var focus := int(focus_var)
		if float(focus) != float(focus_var) or focus < -1 or focus >= total:
			return null
		validated.append({"before": before_clean, "after": after_clean, "focus": focus})
	return validated


static func _validate_change_dict(ch: Variant, total: int, n: int, max_mask: int) -> Dictionary:
	if not (ch is Dictionary):
		return {}
	var i_var: Variant = ch.get("i")
	var v_var: Variant = ch.get("v")
	var n_var: Variant = ch.get("n")
	if not (i_var is int or i_var is float) \
			or not (v_var is int or v_var is float) \
			or not (n_var is int or n_var is float):
		return {}
	var idx := int(i_var)
	var v := int(v_var)
	var mask := int(n_var)
	if float(idx) != float(i_var) or float(v) != float(v_var) or float(mask) != float(n_var):
		return {}
	if idx < 0 or idx >= total or v < 0 or v > n or mask < 0 or mask > max_mask:
		return {}
	return {"i": idx, "v": v, "n": mask}
