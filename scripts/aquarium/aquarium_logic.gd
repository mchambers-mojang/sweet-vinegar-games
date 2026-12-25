class_name AquariumLogic
extends RefCounted

const SIZE_NAMES := {5: "Quick 5×5", 7: "Classic 7×7", 9: "Hard 9×9", 11: "Expert 11×11"}
const TANK_COUNTS := {5: 6, 7: 9, 9: 15, 11: 20}

var size := 0
var tanks: Array[int] = []
var row_targets: Array[int] = []
var column_targets: Array[int] = []
# First wet row in each tank. One row below its bottom means empty.
var levels: Array[int] = []
var row_counts: Array[int] = []
var column_counts: Array[int] = []
var history := UndoStack.new()
var hints_used := 0
var last_hint_reason := ""
var is_completed := false


func setup(data: Dictionary) -> void:
	size = int(data["size"])
	tanks.assign(data["tanks"])
	row_targets.assign(data["row_targets"])
	column_targets.assign(data["column_targets"])
	levels.assign(data["levels"])
	var undo: Array[Dictionary] = []
	var redo: Array[Dictionary] = []
	undo.assign(data.get("undo_stack", []))
	redo.assign(data.get("redo_stack", []))
	history.load_entries(undo, redo)
	var saved_hints: Variant = data.get("hints_used", 0)
	hints_used = maxi(0, int(saved_hints)) if is_integer(saved_hints) else 0
	last_hint_reason = ""
	recount()


func board_state() -> Dictionary:
	return {
		"size": size,
		"tanks": tanks.duplicate(),
		"row_targets": row_targets.duplicate(),
		"column_targets": column_targets.duplicate(),
		"levels": levels.duplicate(),
	}


func serialize() -> Dictionary:
	var state := board_state()
	state["hints_used"] = hints_used
	state["undo_stack"] = history.get_undo_entries().duplicate(true)
	state["redo_stack"] = history.get_redo_entries().duplicate(true)
	return state


## Replays go through JSON, which reads integers back as floats.
static func is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func has_valid_board(data: Dictionary) -> bool:
	if not is_integer(data.get("size")) or not TANK_COUNTS.has(int(data["size"])):
		return false
	var n := int(data["size"])
	var count: int = TANK_COUNTS[n]
	var lengths := {"tanks": n * n, "row_targets": n, "column_targets": n, "levels": count}
	for key in lengths:
		if not data.get(key) is Array or data[key].size() != lengths[key]:
			return false
		var maximum := count - 1 if key == "tanks" else n
		for value in data[key]:
			if not is_integer(value) or value < 0 or value > maximum:
				return false
	var regions: Array[int] = []
	regions.assign(data["tanks"])
	for tank in count:
		var first := regions.find(tank)
		var level := int(data["levels"][tank])
		if first < 0 or level < first / n or level > regions.rfind(tank) / n + 1:
			return false
		var pending := [first]
		var visited := {first: true}
		while not pending.is_empty():
			for neighbor in neighbors(pending.pop_back(), n):
				if regions[neighbor] == tank and not visited.has(neighbor):
					visited[neighbor] = true
					pending.append(neighbor)
		if visited.size() != regions.count(tank):
			return false
	return true


func is_valid_level(tank: int, level: int) -> bool:
	return tank >= 0 and tank < levels.size() \
		and level >= tanks.find(tank) / size and level <= tanks.rfind(tank) / size + 1


func is_wet(index: int) -> bool:
	return index / size >= levels[tanks[index]]


func tap(index: int) -> int:
	if is_completed or index < 0 or index >= tanks.size():
		return -1
	var tank := tanks[index]
	var level := index / size + (1 if is_wet(index) else 0)
	history.push({"tank": tank, "before": levels[tank], "after": level})
	set_level(tank, level)
	return tank


func undo() -> int:
	if is_completed or not history.can_undo():
		return -1
	var move := history.undo()
	set_level(move["tank"], move["before"])
	return move["tank"]


func redo() -> int:
	if is_completed or not history.can_redo():
		return -1
	var move := history.redo()
	set_level(move["tank"], move["after"])
	return move["tank"]


func use_hint() -> int:
	if is_completed:
		return -1
	var solutions := AquariumSolver.solve(self)
	if solutions.is_empty():
		return -1
	var solved: Array = solutions[0]
	var choice := _choose_hint_tank(solved)
	if choice.is_empty():
		return -1
	var tank: int = choice["tank"]
	var before := levels[tank]
	var after := int(solved[tank])
	last_hint_reason = str(choice["reason"])
	hints_used += 1
	history.push({"tank": tank, "before": before, "after": after})
	set_level(tank, after)
	return tank


func _choose_hint_tank(solved: Array) -> Dictionary:
	var overfilled_overflow: Array[Dictionary] = []
	var overfilled_other: Array[Dictionary] = []
	var underfilled: Array[int] = []
	for tank in levels.size():
		var target := int(solved[tank])
		if levels[tank] < target:
			var overflow_reason := _explain_overfilled_tank(tank, levels[tank], target, true)
			if not overflow_reason.is_empty():
				overfilled_overflow.append({"tank": tank, "reason": overflow_reason})
			else:
				overfilled_other.append({
					"tank": tank,
					"reason": _explain_overfilled_tank(tank, levels[tank], target, false),
				})
		elif levels[tank] > target:
			underfilled.append(tank)
	if not overfilled_overflow.is_empty():
		return overfilled_overflow[0]
	if not overfilled_other.is_empty():
		return overfilled_other[0]
	if underfilled.is_empty():
		return {}

	var forced_full: Array[Dictionary] = []
	var forced_line: Array[Dictionary] = []
	for tank in underfilled:
		var target := int(solved[tank])
		var explained := _explain_underfilled_tank(tank, target)
		if explained["priority"] == 2:
			forced_full.append({"tank": tank, "reason": explained["reason"]})
		elif explained["priority"] == 1:
			forced_line.append({"tank": tank, "reason": explained["reason"]})
	if not forced_full.is_empty():
		return forced_full[0]
	if not forced_line.is_empty():
		return forced_line[0]
	var fallback_tank := underfilled[0]
	var fallback_level := int(solved[fallback_tank])
	return {
		"tank": fallback_tank,
		"reason": "Filled Tank %d to row %d to match the unique solution." % [
			fallback_tank + 1, fallback_level + 1,
		],
	}


func _explain_overfilled_tank(tank: int, before: int, after: int, overflow_only: bool) -> String:
	var empty_level := tanks.rfind(tank) / size + 1
	var action := "drained Tank %d" % (tank + 1) if after == empty_level \
		else "lowered Tank %d to row %d" % [tank + 1, after + 1]
	var excess_rows: Array[int] = []
	var excess_cols: Array[int] = []
	for i in tanks.size():
		if tanks[i] != tank:
			continue
		var r := i / size
		if r < before or r >= after:
			continue
		var c := i % size
		if r not in excess_rows:
			excess_rows.append(r)
		if c not in excess_cols:
			excess_cols.append(c)

	for r in excess_rows:
		if row_targets[r] == 0:
			return "Row %d must stay dry (target 0) — %s." % [r + 1, action]
	for c in excess_cols:
		if column_targets[c] == 0:
			return "Column %d must stay dry (target 0) — %s." % [c + 1, action]
	for r in excess_rows:
		if row_counts[r] > row_targets[r]:
			return "Row %d is over its target of %d — %s." % [r + 1, row_targets[r], action]
	for c in excess_cols:
		if column_counts[c] > column_targets[c]:
			return "Column %d is over its target of %d — %s." % [c + 1, column_targets[c], action]
	if overflow_only:
		return ""
	if after == empty_level:
		return "Drained Tank %d so the row and column targets can be met." % (tank + 1)
	return "Lowered Tank %d to row %d so the row and column targets can be met." % [tank + 1, after + 1]


func _explain_underfilled_tank(tank: int, target_level: int) -> Dictionary:
	# Only called when no tank is over-filled, so all currently wet cells are fixed.
	var r := target_level
	var row_needed := row_targets[r] - row_counts[r]
	var tank_cells_in_row := 0
	var legal_dry_in_row := 0
	var tank_cols_at_level: Array[int] = []
	for c in size:
		var idx := r * size + c
		if is_wet(idx):
			continue
		var cell_tank := tanks[idx]
		if _can_fill_tank_to(cell_tank, r):
			legal_dry_in_row += 1
			if cell_tank == tank:
				tank_cells_in_row += 1
				tank_cols_at_level.append(c)

	if row_needed > 0 and tank_cells_in_row > 0:
		if row_targets[r] == size:
			return {
				"priority": 2,
				"reason": "Row %d needs all %d cells filled — filled Tank %d to row %d." % [
					r + 1, size, tank + 1, target_level + 1,
				],
			}
		if legal_dry_in_row == row_needed:
			return {
				"priority": 1,
				"reason": "Row %d needs all remaining open cells filled to reach %d — filled Tank %d." % [
					r + 1, row_targets[r], tank + 1,
				],
			}
		if legal_dry_in_row - tank_cells_in_row < row_needed:
			return {
				"priority": 1,
				"reason": "Water in Tank %d must stay level across row %d so Row %d can reach %d." % [
					tank + 1, target_level + 1, r + 1, row_targets[r],
				],
			}

	for c in tank_cols_at_level:
		var col_needed := column_targets[c] - column_counts[c]
		if col_needed <= 0:
			continue
		var legal_dry_in_col := 0
		var tank_cells_at_or_above := 0
		for r2 in size:
			var idx := r2 * size + c
			if is_wet(idx):
				continue
			var cell_tank := tanks[idx]
			if _can_fill_tank_to(cell_tank, r2):
				legal_dry_in_col += 1
				if cell_tank == tank and r2 <= target_level:
					tank_cells_at_or_above += 1
		if column_targets[c] == size:
			return {
				"priority": 2,
				"reason": "Column %d needs all %d cells filled — filled Tank %d to row %d." % [
					c + 1, size, tank + 1, target_level + 1,
				],
			}
		if legal_dry_in_col == col_needed:
			return {
				"priority": 1,
				"reason": "Column %d needs all remaining open cells filled to reach %d — filled Tank %d." % [
					c + 1, column_targets[c], tank + 1,
				],
			}
		if legal_dry_in_col - tank_cells_at_or_above < col_needed:
			return {
				"priority": 1,
				"reason": "Column %d needs Tank %d filled to row %d to reach %d." % [
					c + 1, tank + 1, target_level + 1, column_targets[c],
				],
			}

	return {"priority": 0, "reason": ""}


func _can_fill_tank_to(tank: int, target_level: int) -> bool:
	if target_level >= levels[tank]:
		return false
	var added_rows := {}
	var added_cols := {}
	for i in tanks.size():
		if tanks[i] != tank:
			continue
		var r := i / size
		if r < target_level or r >= levels[tank]:
			continue
		var c := i % size
		added_rows[r] = int(added_rows.get(r, 0)) + 1
		added_cols[c] = int(added_cols.get(c, 0)) + 1
	for r: int in added_rows:
		if row_counts[r] + int(added_rows[r]) > row_targets[r]:
			return false
	for c: int in added_cols:
		if column_counts[c] + int(added_cols[c]) > column_targets[c]:
			return false
	return true


func set_level(tank: int, level: int) -> void:
	levels[tank] = level
	recount()


func recount() -> int:
	var wet := 0
	row_counts.resize(size)
	column_counts.resize(size)
	row_counts.fill(0)
	column_counts.fill(0)
	for index in tanks.size():
		if is_wet(index):
			wet += 1
			row_counts[index / size] += 1
			column_counts[index % size] += 1
	is_completed = row_counts == row_targets and column_counts == column_targets
	return wet


static func neighbors(index: int, n: int) -> Array[int]:
	var result: Array[int] = []
	if index % n > 0:
		result.append(index - 1)
	if index % n < n - 1:
		result.append(index + 1)
	if index >= n:
		result.append(index - n)
	if index + n < n * n:
		result.append(index + n)
	return result
