class_name MinesweeperLogic
extends RefCounted

enum { HIDDEN, REVEALED, FLAGGED }

var puzzle: MinesweeperPuzzle
var cells := PackedByteArray()
var history := UndoStack.new()
var hints_used := 0
var auto_flag_numbers := false
var no_flag_mode := false

var revealed_count := 0
var flag_count := 0
var safe_total := 0
var conflicts := PackedByteArray()
var has_conflict := false
var conflict_index := -1
var is_completed := false
var is_failed := false
var exploded_index := -1


func _init(p_puzzle: MinesweeperPuzzle, initial_cells := PackedByteArray()) -> void:
	puzzle = p_puzzle
	safe_total = puzzle.safe_count()
	cells = initial_cells.duplicate()
	cells.resize(puzzle.cell_count())
	conflicts.resize(puzzle.cell_count())
	_refresh()


func _refresh() -> void:
	revealed_count = 0
	flag_count = 0
	has_conflict = false
	conflict_index = -1
	conflicts.fill(0)
	is_failed = false
	exploded_index = -1

	var total := puzzle.cell_count()
	for i in total:
		var st := cells[i]
		if st == REVEALED:
			if puzzle.mines[i] != 0:
				is_failed = true
				exploded_index = i
			else:
				revealed_count += 1
		elif st == FLAGGED:
			flag_count += 1

	for i in total:
		if cells[i] != REVEALED or puzzle.mines[i] != 0 or puzzle.counts[i] == 0:
			continue
		var f_cnt := 0
		for nb in puzzle.neighbors[i]:
			if cells[nb] == FLAGGED:
				f_cnt += 1
		if f_cnt > puzzle.counts[i]:
			conflicts[i] = 1
			has_conflict = true
			if conflict_index < 0:
				conflict_index = i

	is_completed = not is_failed and revealed_count == safe_total


func is_game_over() -> bool:
	return is_completed or is_failed


func remaining_mines() -> int:
	return puzzle.mine_count - flag_count


func is_clue_satisfied(index: int) -> bool:
	if index < 0 or index >= cells.size():
		return false
	if cells[index] != REVEALED or puzzle.mines[index] != 0 or puzzle.counts[index] == 0:
		return false
	var f_cnt := 0
	for nb in puzzle.neighbors[index]:
		if cells[nb] == FLAGGED:
			f_cnt += 1
	return f_cnt == puzzle.counts[index]


func reveal(index: int) -> Dictionary:
	if is_game_over() or index < 0 or index >= cells.size():
		return {"changed": false}
	var st := cells[index]
	if st == FLAGGED:
		return {"changed": false}
	if st == REVEALED:
		return _chord(index)
	return _reveal_targets(PackedInt32Array([index]), "reveal", index)


func _chord(index: int) -> Dictionary:
	if puzzle.mines[index] != 0 or puzzle.counts[index] == 0:
		return {"changed": false}
	var f_cnt := 0
	var hidden_nbs := PackedInt32Array()
	for nb in puzzle.neighbors[index]:
		if cells[nb] == FLAGGED:
			f_cnt += 1
		elif cells[nb] == HIDDEN:
			hidden_nbs.append(nb)
	if hidden_nbs.is_empty():
		return {"changed": false}
	var remaining := puzzle.counts[index] - f_cnt
	if remaining == 0:
		return _reveal_targets(hidden_nbs, "chord", index)
	if auto_flag_numbers and not no_flag_mode and remaining > 0 and hidden_nbs.size() == remaining:
		return _flag_targets(hidden_nbs, "auto_flag", index)
	return {
		"changed": false,
		"action": "chord_incomplete",
		"index": index,
		"needed": remaining,
	}


func _flag_targets(targets: PackedInt32Array, action: String, origin_index: int) -> Dictionary:
	var changes: Array = []
	var changed_indices := PackedInt32Array()
	for idx in targets:
		if cells[idx] == HIDDEN:
			changes.append([idx, HIDDEN, FLAGGED])
			cells[idx] = FLAGGED
			changed_indices.append(idx)
	if changes.is_empty():
		return {"changed": false}
	history.push({"changes": changes, "origin": origin_index})
	_refresh()
	return {
		"changed": true,
		"action": action,
		"index": origin_index,
		"changed_indices": changed_indices,
		"changes": changes,
	}


func _reveal_targets(targets: PackedInt32Array, action: String, origin_index: int) -> Dictionary:
	var changes: Array = []
	var visited: Dictionary = {}
	var queue: Array[int] = []
	for t in targets:
		if cells[t] == HIDDEN and not visited.has(t):
			visited[t] = true
			queue.append(t)

	var hit_mine := -1
	var head := 0
	while head < queue.size():
		var curr := queue[head]
		head += 1
		changes.append([curr, int(cells[curr]), REVEALED])
		cells[curr] = REVEALED
		if puzzle.mines[curr] != 0:
			if hit_mine < 0:
				hit_mine = curr
			continue
		if puzzle.counts[curr] == 0:
			for nb in puzzle.neighbors[curr]:
				if cells[nb] == HIDDEN and not visited.has(nb):
					visited[nb] = true
					queue.append(nb)

	if changes.is_empty():
		return {"changed": false}

	_refresh()
	if is_failed:
		history.clear_redo()
	else:
		history.push({"changes": changes, "origin": origin_index})

	var changed_indices := PackedInt32Array()
	for ch in changes:
		changed_indices.append(int(ch[0]))

	return {
		"changed": true,
		"action": "mine" if is_failed else action,
		"index": hit_mine if hit_mine >= 0 else origin_index,
		"changed_indices": changed_indices,
		"changes": changes,
		"exploded": exploded_index,
	}


func toggle_flag(index: int) -> Dictionary:
	if no_flag_mode or is_game_over() or index < 0 or index >= cells.size():
		return {"changed": false}
	var before := cells[index]
	if before == REVEALED:
		return {"changed": false}
	var after := HIDDEN if before == FLAGGED else FLAGGED
	var changes: Array = [[index, before, after]]
	cells[index] = after
	history.push({"changes": changes, "origin": index})
	_refresh()
	return {
		"changed": true,
		"action": "flag" if after == FLAGGED else "unflag",
		"index": index,
		"changed_indices": PackedInt32Array([index]),
		"changes": changes,
	}


func use_hint() -> Dictionary:
	if is_game_over():
		return {"changed": false}
	var hint := MinesweeperSolver.find_hint(puzzle, cells, not no_flag_mode)
	if not hint.get("found", false):
		return {"changed": false}
	hints_used += 1
	var idx: int = int(hint["index"])
	var act: String = str(hint["action"])
	var res: Dictionary
	if act == "reveal":
		res = _reveal_targets(PackedInt32Array([idx]), "hint_reveal", idx)
	elif act == "flag":
		if cells[idx] == HIDDEN:
			res = toggle_flag(idx)
		else:
			res = {"changed": false}
	elif act == "unflag":
		if cells[idx] == FLAGGED:
			res = toggle_flag(idx)
		else:
			res = {"changed": false}
	else:
		res = {"changed": false}
	res["hint"] = hint
	return res


func undo() -> Dictionary:
	if is_game_over() or not history.can_undo():
		return {"changed": false}
	var move := history.undo()
	var changes: Array = move.get("changes", [])
	var reversed_changes: Array = []
	var changed_indices := PackedInt32Array()
	for ch in changes:
		var idx := int(ch[0])
		var before := int(ch[1])
		var after := int(ch[2])
		cells[idx] = before
		changed_indices.append(idx)
		reversed_changes.append([idx, after, before])
	_refresh()
	return {
		"changed": true,
		"action": "undo",
		"index": int(move.get("origin", changed_indices[0] if not changed_indices.is_empty() else -1)),
		"changed_indices": changed_indices,
		"changes": reversed_changes,
	}


func redo() -> Dictionary:
	if is_game_over() or not history.can_redo():
		return {"changed": false}
	var move := history.redo()
	var changes: Array = move.get("changes", [])
	var changed_indices := PackedInt32Array()
	for ch in changes:
		var idx := int(ch[0])
		var after := int(ch[2])
		cells[idx] = after
		changed_indices.append(idx)
	_refresh()
	return {
		"changed": true,
		"action": "redo",
		"index": int(move.get("origin", changed_indices[0] if not changed_indices.is_empty() else -1)),
		"changed_indices": changed_indices,
		"changes": changes,
	}


## Apply recorded cell deltas directly during replay playback without altering history.
func apply_replay_changes(changes: Array) -> int:
	var last := -1
	for ch in changes:
		if not (ch is Array) or ch.size() < 3:
			continue
		var idx := int(ch[0])
		var after := int(ch[2])
		if idx >= 0 and idx < cells.size() and after >= HIDDEN and after <= FLAGGED:
			cells[idx] = after
			last = idx
	if last >= 0:
		_refresh()
	return last


func board_state() -> Dictionary:
	return {
		"size": puzzle.size,
		"start_index": puzzle.start_index,
		"mines": Array(puzzle.mines),
		"cells": Array(cells),
	}


func serialize() -> Dictionary:
	var data := board_state()
	data["hints_used"] = hints_used
	data["undo"] = history.get_undo_entries().duplicate(true)
	data["redo"] = history.get_redo_entries().duplicate(true)
	return data


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func from_board_state(data: Dictionary) -> MinesweeperLogic:
	var sz: Variant = data.get("size")
	if not _is_integer(sz) or not (int(sz) in MinesweeperPuzzle.SIZES):
		return null
	var n := int(sz)
	var total := n * n
	var start_idx: Variant = data.get("start_index")
	if not _is_integer(start_idx) or int(start_idx) < 0 or int(start_idx) >= total:
		return null
	var mines_raw: Variant = data.get("mines")
	var cells_raw: Variant = data.get("cells")
	if not (mines_raw is Array) or not (cells_raw is Array):
		return null
	if mines_raw.size() != total or cells_raw.size() != total:
		return null
	var mines_arr := PackedByteArray()
	mines_arr.resize(total)
	var cells_arr := PackedByteArray()
	cells_arr.resize(total)
	for i in total:
		if not _is_integer(mines_raw[i]) or (int(mines_raw[i]) != 0 and int(mines_raw[i]) != 1):
			return null
		if not _is_integer(cells_raw[i]) or int(cells_raw[i]) < HIDDEN or int(cells_raw[i]) > FLAGGED:
			return null
		mines_arr[i] = int(mines_raw[i])
		cells_arr[i] = int(cells_raw[i])
	var p := MinesweeperPuzzle.new(n, mines_arr, int(start_idx))
	if not p.is_valid():
		return null
	return MinesweeperLogic.new(p, cells_arr)


static func from_save(data: Dictionary) -> MinesweeperLogic:
	var logic := from_board_state(data)
	if logic == null or logic.is_game_over():
		return null
	var hints: Variant = data.get("hints_used")
	if not (hints is int) or hints < 0:
		return null
	var total := logic.puzzle.cell_count()
	for key in ["undo", "redo"]:
		if not (data.get(key) is Array):
			return null
		for entry in data[key]:
			if not (entry is Dictionary) or not (entry.get("changes") is Array):
				return null
			for ch in entry["changes"]:
				if not (ch is Array) or ch.size() != 3:
					return null
				for part in ch:
					if not (part is int):
						return null
				if ch[0] < 0 or ch[0] >= total:
					return null
				if ch[1] < HIDDEN or ch[1] > FLAGGED or ch[2] < HIDDEN or ch[2] > FLAGGED:
					return null
	logic.hints_used = hints
	var undo_list: Array[Dictionary] = []
	for e in data["undo"]:
		undo_list.append(e)
	var redo_list: Array[Dictionary] = []
	for e in data["redo"]:
		redo_list.append(e)
	logic.history.load_entries(undo_list, redo_list)
	return logic
