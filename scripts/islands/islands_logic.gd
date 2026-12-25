class_name IslandsLogic
extends RefCounted

const EMPTY := 0
const SEA := 1
const LAND := 2

var puzzle: IslandsPuzzle
var cells: PackedByteArray = PackedByteArray()
var history: UndoStack = UndoStack.new()
var hints_used: int = 0
var is_completed: bool = false

# Live derived metrics & conflict masks (recomputed on every edit).
var sea_count: int = 0
var clue_count: int = 0
var satisfied_count: int = 0
var satisfied_clues: PackedByteArray = PackedByteArray()
var pool_conflicts: PackedByteArray = PackedByteArray()
var clue_conflicts: PackedByteArray = PackedByteArray()
var sea_disconnect_conflicts: PackedByteArray = PackedByteArray()
var has_pool_conflict: bool = false
var has_boxed_clue_conflict: bool = false
var has_land_clue_conflict: bool = false
var has_sea_disconnect_conflict: bool = false
var has_any_conflict: bool = false
var last_hint_message: String = ""


func _init(p_puzzle: IslandsPuzzle) -> void:
	puzzle = p_puzzle
	var count := puzzle.size * puzzle.size
	cells.resize(count)
	cells.fill(EMPTY)
	satisfied_clues.resize(count)
	pool_conflicts.resize(count)
	clue_conflicts.resize(count)
	sea_disconnect_conflicts.resize(count)
	clue_count = puzzle.clue_indices.size()
	_recompute()


func can_edit(index: int) -> bool:
	return index >= 0 and index < cells.size() and puzzle.clues[index] == 0


func toggle_cell(index: int, target_state: int) -> Array[Dictionary]:
	if not can_edit(index) or is_completed:
		return []
	if target_state != SEA and target_state != LAND:
		return []
	var next_val := EMPTY if cells[index] == target_state else target_state
	return apply_stroke([{"index": index, "to": next_val}])


## Apply a batch of cell edits as a single UndoStack stroke.
## Each entry in `edits` has {"index": int, "to": int}.
## Returns the actual applied changes [{"index": int, "from": int, "to": int}].
func apply_stroke(edits: Array) -> Array[Dictionary]:
	if is_completed or edits.is_empty():
		return []
	var applied: Array[Dictionary] = []
	var seen: Dictionary = {}
	for edit_var in edits:
		if not edit_var is Dictionary:
			continue
		var edit: Dictionary = edit_var
		var idx := int(edit.get("index", -1))
		var to_val := int(edit.get("to", -1))
		if not can_edit(idx) or not (to_val in [EMPTY, SEA, LAND]):
			continue
		if seen.has(idx):
			continue
		var from_val := cells[idx]
		if from_val == to_val:
			continue
		seen[idx] = true
		cells[idx] = to_val
		applied.append({"index": idx, "from": from_val, "to": to_val})
	if applied.is_empty():
		return []
	history.push({"changes": applied})
	_recompute()
	return applied


## Commit a stroke whose cells were already live-painted during pointer drag.
## `recorded` must contain [{"index": int, "from": int, "to": int}] with
## `cells[index] == to` already set.
func commit_live_stroke(recorded: Array[Dictionary]) -> Array[Dictionary]:
	var clean: Array[Dictionary] = []
	for entry in recorded:
		var idx := int(entry.get("index", -1))
		var from_val := int(entry.get("from", -1))
		var to_val := int(entry.get("to", -1))
		if not can_edit(idx) or from_val == to_val:
			continue
		if not (from_val in [EMPTY, SEA, LAND]) or not (to_val in [EMPTY, SEA, LAND]):
			continue
		cells[idx] = to_val
		clean.append({"index": idx, "from": from_val, "to": to_val})
	if clean.is_empty():
		return []
	history.push({"changes": clean})
	_recompute()
	return clean


## Directly set one cell without touching history (used during live drag and replay).
func set_cell_direct(index: int, value: int) -> bool:
	if not can_edit(index) or not (value in [EMPTY, SEA, LAND]):
		return false
	if cells[index] == value:
		return false
	cells[index] = value
	_recompute()
	return true


## Apply a list of {"index", "to"} edits directly (used by replay playback).
func apply_replay_changes(changes: Array) -> Array[int]:
	var touched: Array[int] = []
	for item in changes:
		if not item is Dictionary:
			continue
		var idx := int(item.get("index", -1))
		var val := int(item.get("to", -1))
		if can_edit(idx) and val in [EMPTY, SEA, LAND]:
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
	var owners := puzzle.clue_owners(solution)

	# 1. Prefer removing a wrong Sea shading (prioritize 2x2 pools or boxed clues).
	var wrong_sea := -1
	var wrong_reason := ""
	for i in cells.size():
		if cells[i] != SEA or solution[i] != 0:
			continue
		if pool_conflicts[i] != 0:
			wrong_sea = i
			wrong_reason = "Hint: cleared Sea to break a 2×2 Sea pool."
			break
		var adjacent_boxed := -1
		for nb in puzzle.neighbors[i]:
			if puzzle.clues[nb] > 0 and clue_conflicts[nb] != 0:
				adjacent_boxed = nb
				break
		if adjacent_boxed >= 0 and wrong_sea < 0:
			var clue_v := puzzle.clues[adjacent_boxed]
			wrong_sea = i
			wrong_reason = "Hint: cleared Sea so the %d island can reach size %d." % [clue_v, clue_v]
		elif wrong_sea < 0:
			var ow := owners[i]
			wrong_sea = i
			if ow >= 0:
				wrong_reason = "Hint: cleared wrong Sea — this square belongs to the %d island." % puzzle.clues[ow]
			else:
				wrong_reason = "Hint: cleared an incorrect Sea square."

	if wrong_sea >= 0:
		var from_v := cells[wrong_sea]
		var applied := apply_stroke([{"index": wrong_sea, "to": EMPTY}])
		if applied.is_empty():
			return {}
		hints_used += 1
		last_hint_message = wrong_reason
		return {"index": wrong_sea, "from": from_v, "to": EMPTY, "message": wrong_reason}

	# 2. Otherwise shade a forced Sea square with the clearest rule explanation.
	var best_sea := -1
	var best_priority := -1
	var best_reason := ""
	for i in cells.size():
		if solution[i] != 1 or cells[i] == SEA or not can_edit(i):
			continue
		var adj_clues: Array[int] = []
		var adj_complete_clue := -1
		for nb in puzzle.neighbors[i]:
			if puzzle.clues[nb] > 0:
				adj_clues.append(nb)
				if puzzle.clues[nb] == 1 or satisfied_clues[nb] != 0:
					adj_complete_clue = nb
		var priority := 1
		var reason := "Hint: shaded a forced Sea square."
		if adj_clues.size() >= 2:
			priority = 5
			reason = "Hint: shaded Sea to separate neighboring numbered islands."
		elif adj_complete_clue >= 0:
			priority = 4
			var cv := puzzle.clues[adj_complete_clue]
			reason = "Hint: shaded Sea beside a complete %d island." % cv
		elif not _is_manhattan_reachable_by_any_clue(i):
			priority = 3
			reason = "Hint: shaded Sea — no island can reach this square."
		elif cells[i] == LAND:
			priority = 2
			reason = "Hint: replaced a misplaced Land dot with Sea."
		if priority > best_priority:
			best_priority = priority
			best_sea = i
			best_reason = reason

	if best_sea < 0:
		return {}
	var prev_v := cells[best_sea]
	var applied_sea := apply_stroke([{"index": best_sea, "to": SEA}])
	if applied_sea.is_empty():
		return {}
	hints_used += 1
	last_hint_message = best_reason
	return {"index": best_sea, "from": prev_v, "to": SEA, "message": best_reason}


func _is_manhattan_reachable_by_any_clue(index: int) -> bool:
	var n := puzzle.size
	var r := index / n
	var c := index % n
	for c_idx in puzzle.clue_indices:
		var cr := c_idx / n
		var cc := c_idx % n
		if absi(r - cr) + absi(c - cc) < puzzle.clues[c_idx]:
			return true
	return false


func _recompute() -> void:
	var n := puzzle.size
	var count := n * n
	var neighbors := puzzle.neighbors
	var clues := puzzle.clues

	satisfied_clues.fill(0)
	pool_conflicts.fill(0)
	clue_conflicts.fill(0)
	sea_disconnect_conflicts.fill(0)
	sea_count = 0
	satisfied_count = 0
	has_pool_conflict = false
	has_boxed_clue_conflict = false
	has_land_clue_conflict = false
	has_sea_disconnect_conflict = false

	for i in count:
		if cells[i] == SEA:
			sea_count += 1

	# 1. Detect 2x2 Sea pools.
	for r in n - 1:
		var base := r * n
		for c in n - 1:
			var b := base + c
			if cells[b] == SEA and cells[b + 1] == SEA and cells[b + n] == SEA and cells[b + n + 1] == SEA:
				pool_conflicts[b] = 1
				pool_conflicts[b + 1] = 1
				pool_conflicts[b + n] = 1
				pool_conflicts[b + n + 1] = 1
				has_pool_conflict = true

	# 2. Check explicit LAND-dot + clue components for illegal merges or oversizing.
	var visited := PackedByteArray()
	visited.resize(count)
	for i in count:
		if visited[i] != 0 or (clues[i] == 0 and cells[i] != LAND):
			continue
		var queue := PackedInt32Array([i])
		visited[i] = 1
		var head := 0
		var comp_clues := PackedInt32Array()
		while head < queue.size():
			var curr := queue[head]
			head += 1
			if clues[curr] > 0:
				comp_clues.append(curr)
			for nb in neighbors[curr]:
				if visited[nb] == 0 and (clues[nb] > 0 or cells[nb] == LAND):
					visited[nb] = 1
					queue.append(nb)
		if comp_clues.size() > 1:
			for c_idx in comp_clues:
				clue_conflicts[c_idx] = 1
			has_land_clue_conflict = true
		elif comp_clues.size() == 1 and queue.size() > clues[comp_clues[0]]:
			clue_conflicts[comp_clues[0]] = 1
			has_land_clue_conflict = true

	# 3. Check unshaded (non-SEA) regions for satisfied islands, boxed-in clues, and full completion.
	visited.fill(0)
	var all_islands_valid := true
	var matched_clues := 0
	for i in count:
		if cells[i] == SEA or visited[i] != 0:
			continue
		var queue := PackedInt32Array([i])
		visited[i] = 1
		var head := 0
		var comp_clues := PackedInt32Array()
		while head < queue.size():
			var curr := queue[head]
			head += 1
			if clues[curr] > 0:
				comp_clues.append(curr)
			for nb in neighbors[curr]:
				if cells[nb] != SEA and visited[nb] == 0:
					visited[nb] = 1
					queue.append(nb)
		if comp_clues.size() == 1:
			var c_idx := comp_clues[0]
			var target := clues[c_idx]
			if queue.size() == target:
				satisfied_clues[c_idx] = 1
				satisfied_count += 1
				matched_clues += 1
			elif queue.size() < target:
				clue_conflicts[c_idx] = 1
				has_boxed_clue_conflict = true
				all_islands_valid = false
			else:
				all_islands_valid = false
		else:
			all_islands_valid = false

	# 4. Check Sea connectivity.
	visited.fill(0)
	var sea_components: Array[PackedInt32Array] = []
	var largest_sea := 0
	for i in count:
		if cells[i] != SEA or visited[i] != 0:
			continue
		var comp := PackedInt32Array([i])
		visited[i] = 1
		var head := 0
		while head < comp.size():
			var curr := comp[head]
			head += 1
			for nb in neighbors[curr]:
				if cells[nb] == SEA and visited[nb] == 0:
					visited[nb] = 1
					comp.append(nb)
		if comp.size() > largest_sea:
			largest_sea = comp.size()
		sea_components.append(comp)

	var sea_single_body := sea_components.size() == 1 and sea_count == puzzle.target_sea
	if sea_count >= puzzle.target_sea and sea_components.size() > 1:
		has_sea_disconnect_conflict = true
		var kept_largest := false
		for comp in sea_components:
			if not kept_largest and comp.size() == largest_sea:
				kept_largest = true
				continue
			for cell in comp:
				sea_disconnect_conflicts[cell] = 1

	has_any_conflict = (
		has_pool_conflict
		or has_boxed_clue_conflict
		or has_land_clue_conflict
		or has_sea_disconnect_conflict
	)
	is_completed = (
		not has_pool_conflict
		and sea_single_body
		and all_islands_valid
		and matched_clues == clue_count
	)


func board_state() -> Dictionary:
	return {
		"size": puzzle.size,
		"clues": Array(puzzle.clues),
		"cells": Array(cells),
	}


func serialize() -> Dictionary:
	return {
		"size": puzzle.size,
		"clues": Array(puzzle.clues),
		"cells": Array(cells),
		"hints_used": hints_used,
		"is_completed": is_completed,
		"undo": history.get_undo_entries().duplicate(true),
		"redo": history.get_redo_entries().duplicate(true),
	}


static func from_board_state(data: Dictionary) -> IslandsLogic:
	if not data is Dictionary:
		return null
	var n := int(data.get("size", 0))
	if not (n in IslandsPuzzle.SIZES):
		return null
	var raw_clues: Variant = data.get("clues")
	if not (raw_clues is Array or raw_clues is PackedInt32Array):
		return null
	var count := n * n
	if raw_clues.size() != count:
		return null
	var clues := PackedInt32Array()
	clues.resize(count)
	for i in count:
		var v: Variant = raw_clues[i]
		if not (v is int or v is float) or int(v) < 0 or int(v) > count:
			return null
		clues[i] = int(v)
	var p := IslandsPuzzle.new(n, clues)
	if not p.is_valid():
		return null
	var logic := IslandsLogic.new(p)
	var raw_cells: Variant = data.get("cells")
	if raw_cells != null:
		if not (raw_cells is Array or raw_cells is PackedByteArray or raw_cells is PackedInt32Array):
			return null
		if raw_cells.size() != count:
			return null
		for i in count:
			var cv: Variant = raw_cells[i]
			if not (cv is int or cv is float):
				return null
			var iv := int(cv)
			if not (iv in [EMPTY, SEA, LAND]):
				return null
			if clues[i] > 0 and iv != EMPTY:
				return null
			logic.cells[i] = iv
	logic._recompute()
	return logic


static func from_save(data: Dictionary) -> IslandsLogic:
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


static func _validate_history(raw: Variant, logic: IslandsLogic) -> Variant:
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
			if not (from_v in [EMPTY, SEA, LAND]) or not (to_v in [EMPTY, SEA, LAND]):
				return null
			changes.append({"index": idx, "from": from_v, "to": to_v})
		result.append({"changes": changes})
	return result
