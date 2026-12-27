class_name PipesLogic
extends RefCounted

var puzzle: PipesPuzzle
var masks := PackedByteArray()
var locked := PackedByteArray()
var powered := PackedByteArray()
var leaks := PackedByteArray()
var in_cycle := PackedByteArray()
var cycle_edges: Dictionary = {}

var powered_count := 0
var powered_a_count := 0
var powered_b_count := 0
var has_short := false
var locked_count := 0
var leak_count := 0
var cycle_count := 0
var has_cycle := false
var is_completed := false

var history := UndoStack.new()
var hints_used := 0


func _init(
	p_puzzle: PipesPuzzle,
	current_masks := PackedByteArray(),
	current_locked := PackedByteArray()
) -> void:
	puzzle = p_puzzle
	var total := puzzle.cell_count()
	masks = current_masks.duplicate() if current_masks.size() == total else puzzle.initial_masks.duplicate()
	locked = current_locked.duplicate() if current_locked.size() == total else PackedByteArray()
	if locked.size() != total:
		locked.resize(total)
		locked.fill(0)
	leaks.resize(total)
	in_cycle.resize(total)
	_refresh()


func _refresh() -> void:
	var n := puzzle.size
	var total := puzzle.cell_count()
	var wrap := puzzle.is_torus()
	leaks.fill(0)
	in_cycle.fill(0)
	cycle_edges.clear()
	locked_count = 0
	leak_count = 0
	cycle_count = 0
	has_cycle = false

	# Count locks, leaks, and collect mutual edges.
	var adj: Array[PackedInt32Array] = []
	adj.resize(total)
	var edges: Array[Vector2i] = []
	for i in total:
		if locked[i] != 0:
			locked_count += 1
		var nbs := PackedInt32Array()
		var m := masks[i]
		for d in PipesPuzzle.DIRS:
			if (m & d) == 0:
				continue
			var nb := PipesPuzzle.neighbor_index(i, d, n, wrap)
			if nb < 0 or (masks[nb] & PipesPuzzle.opposite(d)) == 0:
				leaks[i] |= d
				leak_count += 1
			elif not puzzle.is_split():
				nbs.append(nb)
				if nb > i:
					edges.append(Vector2i(i, nb))
		adj[i] = nbs

	powered = PipesPuzzle.trace_power(n, masks, puzzle.source_index, wrap, puzzle.source_b_index)
	powered_a_count = powered.count(PipesPuzzle.POWER_A)
	powered_b_count = powered.count(PipesPuzzle.POWER_B)
	powered_count = powered_a_count + powered_b_count
	has_short = powered.has(PipesPuzzle.SHORT)

	# Exact cycle detection: edge (u, v) belongs to a cycle iff v remains reachable from u without using (u, v).
	for e in edges:
		if _path_exists_without(e.x, e.y, adj, total):
			has_cycle = true
			in_cycle[e.x] = 1
			in_cycle[e.y] = 1
			cycle_edges[edge_key(e.x, e.y)] = true

	for i in total:
		if in_cycle[i] != 0:
			cycle_count += 1

	is_completed = powered_count == total and not has_cycle and not has_short and leak_count == 0


static func edge_key(u: int, v: int) -> int:
	return mini(u, v) * 1024 + maxi(u, v)


static func _path_exists_without(u: int, v: int, adj: Array[PackedInt32Array], total: int) -> bool:
	var seen := PackedByteArray()
	seen.resize(total)
	seen.fill(0)
	var queue: Array[int] = [u]
	seen[u] = 1
	var head := 0
	while head < queue.size():
		var curr := queue[head]
		head += 1
		for nb in adj[curr]:
			if (curr == u and nb == v) or (curr == v and nb == u):
				continue
			if nb == v:
				return true
			if seen[nb] == 0:
				seen[nb] = 1
				queue.append(nb)
	return false


func rotate(index: int, steps: int = 1) -> Dictionary:
	if is_completed or index < 0 or index >= masks.size():
		return {"changed": false}
	if locked[index] != 0:
		return {"changed": false, "blocked": "locked", "index": index}
	var before_mask := int(masks[index])
	var after_mask := PipesPuzzle.rotate_mask(before_mask, steps)
	if before_mask == after_mask:
		return {"changed": false, "blocked": "fixed", "index": index}
	var lock_val := int(locked[index])
	history.push({
		"index": index,
		"before_mask": before_mask,
		"after_mask": after_mask,
		"before_lock": lock_val,
		"after_lock": lock_val,
		"steps": steps,
	})
	masks[index] = after_mask
	_refresh()
	return {
		"changed": true,
		"action": "rotate",
		"index": index,
		"mask": after_mask,
		"locked": lock_val,
		"steps": steps,
	}


func toggle_lock(index: int) -> Dictionary:
	if is_completed or index < 0 or index >= masks.size():
		return {"changed": false}
	var before_lock := int(locked[index])
	var after_lock := 0 if before_lock != 0 else 1
	var m := int(masks[index])
	history.push({
		"index": index,
		"before_mask": m,
		"after_mask": m,
		"before_lock": before_lock,
		"after_lock": after_lock,
		"steps": 0,
	})
	locked[index] = after_lock
	_refresh()
	return {
		"changed": true,
		"action": "lock" if after_lock != 0 else "unlock",
		"index": index,
		"mask": m,
		"locked": after_lock,
		"steps": 0,
	}


func use_hint() -> Dictionary:
	if is_completed:
		return {"changed": false}
	var target := _pick_hint_target()
	if target < 0:
		return {"changed": false}

	var before_mask := int(masks[target])
	var after_mask := int(puzzle.solution_masks[target])
	var before_lock := int(locked[target])
	var steps := PipesPuzzle.steps_between(before_mask, after_mask)
	var reason := _explain_hint(target, before_mask, after_mask, before_lock)

	hints_used += 1
	history.push({
		"index": target,
		"before_mask": before_mask,
		"after_mask": after_mask,
		"before_lock": before_lock,
		"after_lock": 1,
		"steps": steps,
	})
	masks[target] = after_mask
	locked[target] = 1
	_refresh()
	return {
		"changed": true,
		"action": "hint",
		"index": target,
		"mask": after_mask,
		"locked": 1,
		"steps": steps,
		"message": reason,
	}


func _pick_hint_target() -> int:
	var n := puzzle.size
	var total := puzzle.cell_count()
	var wrap := puzzle.is_torus()

	# 1. Fix any wrongly locked tile first.
	for i in total:
		if locked[i] != 0 and masks[i] != puzzle.solution_masks[i]:
			return i

	# 2. Prefer a misaligned tile in a short or a closed loop.
	if has_cycle or has_short:
		for i in total:
			if (in_cycle[i] != 0 or powered[i] == PipesPuzzle.SHORT) and masks[i] != puzzle.solution_masks[i]:
				return i

	# 3. Bounded modes: prefer a misaligned tile leaking off the outer border.
	if not wrap:
		for i in total:
			if masks[i] == puzzle.solution_masks[i]:
				continue
			var m := masks[i]
			for d in PipesPuzzle.DIRS:
				if (m & d) != 0 and PipesPuzzle.neighbor_index(i, d, n) < 0:
					return i

	# 4. Prefer the source tile if misaligned.
	if masks[puzzle.source_index] != puzzle.solution_masks[puzzle.source_index]:
		return puzzle.source_index
	if puzzle.is_split() and masks[puzzle.source_b_index] != puzzle.solution_masks[puzzle.source_b_index]:
		return puzzle.source_b_index

	# 5. Prefer a misaligned tile adjacent to a powered or locked tile.
	for i in total:
		if masks[i] == puzzle.solution_masks[i]:
			continue
		for d in PipesPuzzle.DIRS:
			var nb := PipesPuzzle.neighbor_index(i, d, n, wrap)
			if nb >= 0 and (powered[nb] != 0 or locked[nb] != 0):
				return i

	# 6. Any remaining misaligned tile.
	for i in total:
		if masks[i] != puzzle.solution_masks[i]:
			return i

	return -1


func _explain_hint(index: int, before_mask: int, after_mask: int, before_lock: int) -> String:
	var n := puzzle.size
	var wrap := puzzle.is_torus()
	var x := index % n
	var y := index / n
	var is_corner := (x == 0 or x == n - 1) and (y == 0 or y == n - 1)
	var is_edge := x == 0 or x == n - 1 or y == 0 or y == n - 1

	if before_lock != 0:
		return "Hint: Re-aligned a locked conduit so its connections match the circuit."
	if in_cycle[index] != 0:
		return "Hint: Rotated and locked this conduit to break the closed loop."
	if powered[index] == PipesPuzzle.SHORT:
		return "Hint: Aligned a conduit in the short. A and B must stay separate."
	if puzzle.is_split() and index in [puzzle.source_index, puzzle.source_b_index]:
		return "Hint: Aligned and locked source %s." % ("A" if index == puzzle.source_index else "B")
	if index == puzzle.source_index:
		return "Hint: Aligned and locked the central power source."

	if wrap:
		for d in PipesPuzzle.DIRS:
			if (after_mask & d) != 0 and PipesPuzzle.is_border_edge(index, d, n):
				return "Hint: Aligned and locked wrap-around conduit — it connects across the opposite board edge."
	else:
		var leaked_wall := false
		for d in PipesPuzzle.DIRS:
			if (before_mask & d) != 0 and PipesPuzzle.neighbor_index(index, d, n) < 0:
				leaked_wall = true
				break
		if leaked_wall:
			if is_corner:
				return "Hint: Locked corner conduit — open ends cannot face the outer walls."
			return "Hint: Locked edge conduit — pipes cannot point off the board."

	var deg := PipesPuzzle.bit_count(after_mask)
	if not wrap:
		if is_corner and deg == 2:
			return "Hint: Locked corner bend to turn cleanly along the board edges."
		if is_edge and deg == 3:
			return "Hint: Locked edge T-junction — its flat side must sit along the wall."
	if PipesPuzzle.is_straight(after_mask):
		return "Hint: Aligned and locked straight conduit to carry power cleanly."
	if deg == 3:
		return "Hint: Aligned and locked T-junction to branch power without leaks."
	if deg == 1:
		return "Hint: Aligned and locked terminal node to receive power."
	return "Hint: Aligned and locked elbow conduit to route power onward."


func undo() -> Dictionary:
	if is_completed or not history.can_undo():
		return {"changed": false}
	var move := history.undo()
	var idx := int(move["index"])
	var before_mask := int(move["before_mask"])
	var before_lock := int(move["before_lock"])
	masks[idx] = before_mask
	locked[idx] = before_lock
	_refresh()
	return {
		"changed": true,
		"action": "undo",
		"index": idx,
		"mask": before_mask,
		"locked": before_lock,
		"steps": -int(move.get("steps", 0)),
	}


func redo() -> Dictionary:
	if is_completed or not history.can_redo():
		return {"changed": false}
	var move := history.redo()
	var idx := int(move["index"])
	var after_mask := int(move["after_mask"])
	var after_lock := int(move["after_lock"])
	masks[idx] = after_mask
	locked[idx] = after_lock
	_refresh()
	return {
		"changed": true,
		"action": "redo",
		"index": idx,
		"mask": after_mask,
		"locked": after_lock,
		"steps": int(move.get("steps", 0)),
	}


func apply_replay_move(index: int, mask: int, lock_val: int) -> int:
	if index < 0 or index >= masks.size():
		return -1
	if not PipesPuzzle.is_valid_mask(mask, puzzle.rule_set) or not PipesPuzzle.is_same_shape(puzzle.solution_masks[index], mask):
		return -1
	if lock_val != 0 and lock_val != 1:
		return -1
	masks[index] = mask
	locked[index] = lock_val
	_refresh()
	return index


func board_state() -> Dictionary:
	var data := {
		"size": puzzle.size,
		"source_index": puzzle.source_index,
		"rule_set": puzzle.rule_set,
		"solution_masks": Array(puzzle.solution_masks),
		"initial_masks": Array(puzzle.initial_masks),
		"masks": Array(masks),
		"locked": Array(locked),
	}
	if puzzle.is_split():
		data["source_b_index"] = puzzle.source_b_index
	return data


func serialize() -> Dictionary:
	var data := board_state()
	data["hints_used"] = hints_used
	data["undo"] = history.get_undo_entries().duplicate(true)
	data["redo"] = history.get_redo_entries().duplicate(true)
	return data


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func from_board_state(data: Dictionary) -> PipesLogic:
	var sz: Variant = data.get("size")
	if not _is_integer(sz) or not (int(sz) in PipesPuzzle.SIZES):
		return null
	var n := int(sz)
	var total := n * n
	var src: Variant = data.get("source_index")
	if not _is_integer(src) or int(src) < 0 or int(src) >= total:
		return null
	var rs_raw: Variant = data.get("rule_set", PipesPuzzle.RULE_CLASSIC)
	if not _is_integer(rs_raw):
		return null
	var rs := int(rs_raw)
	if rs not in PipesPuzzle.RULES:
		return null
	var src_b: Variant = data.get("source_b_index", -1)
	if not _is_integer(src_b):
		return null
	var sol_raw: Variant = data.get("solution_masks")
	var init_raw: Variant = data.get("initial_masks")
	var cur_raw: Variant = data.get("masks")
	var lock_raw: Variant = data.get("locked")
	if not (sol_raw is Array) or not (init_raw is Array) or not (cur_raw is Array) or not (lock_raw is Array):
		return null
	if sol_raw.size() != total or init_raw.size() != total or cur_raw.size() != total or lock_raw.size() != total:
		return null

	var sol_arr := PackedByteArray()
	sol_arr.resize(total)
	var init_arr := PackedByteArray()
	init_arr.resize(total)
	var cur_arr := PackedByteArray()
	cur_arr.resize(total)
	var lock_arr := PackedByteArray()
	lock_arr.resize(total)
	for i in total:
		for raw in [sol_raw[i], init_raw[i], cur_raw[i], lock_raw[i]]:
			if not _is_integer(raw):
				return null
		var s := int(sol_raw[i])
		var ini := int(init_raw[i])
		var c := int(cur_raw[i])
		var l := int(lock_raw[i])
		if not PipesPuzzle.is_valid_mask(s, rs) or not PipesPuzzle.is_valid_mask(ini, rs) or not PipesPuzzle.is_valid_mask(c, rs):
			return null
		if not PipesPuzzle.is_same_shape(s, ini) or not PipesPuzzle.is_same_shape(s, c):
			return null
		if l != 0 and l != 1:
			return null
		sol_arr[i] = s
		init_arr[i] = ini
		cur_arr[i] = c
		lock_arr[i] = l

	var p := PipesPuzzle.new(n, int(src), sol_arr, init_arr, rs, int(src_b))
	if not p.is_valid():
		return null
	return PipesLogic.new(p, cur_arr, lock_arr)


static func from_save(data: Dictionary) -> PipesLogic:
	var logic := from_board_state(data)
	if logic == null or logic.is_completed:
		return null
	var hints: Variant = data.get("hints_used")
	if not (hints is int) or hints < 0:
		return null
	var total := logic.puzzle.cell_count()
	for key in ["undo", "redo"]:
		if not (data.get(key) is Array):
			return null
		for entry in data[key]:
			if not (entry is Dictionary):
				return null
			var idx: Variant = entry.get("index")
			var bm: Variant = entry.get("before_mask")
			var am: Variant = entry.get("after_mask")
			var bl: Variant = entry.get("before_lock")
			var al: Variant = entry.get("after_lock")
			if not (idx is int) or idx < 0 or idx >= total:
				return null
			if not (bm is int) or not (am is int) or not (bl is int) or not (al is int):
				return null
			if not PipesPuzzle.is_valid_mask(bm, logic.puzzle.rule_set) or not PipesPuzzle.is_valid_mask(am, logic.puzzle.rule_set):
				return null
			if not PipesPuzzle.is_same_shape(logic.puzzle.solution_masks[idx], bm):
				return null
			if not PipesPuzzle.is_same_shape(logic.puzzle.solution_masks[idx], am):
				return null
			if (bl != 0 and bl != 1) or (al != 0 and al != 1):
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
