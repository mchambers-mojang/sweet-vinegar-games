class_name SlitherlinkLogic
extends DeductionPuzzle

const SIZES := [4, 5, 7, 9]
const BLANK := -1
const CROSS := -1
const EMPTY := 0
const LINE := 1
const _CONTRADICTION := -2
const _COMPLETE := -1

enum Check { PENDING, MET, CONFLICT }

var size: int
var clues: Array[int] = []
## Row-major dots, with the right edge before the down edge at each dot.
## Each pair holds the two dot indices; sides and dots list incident edges.
var edges: Array[Vector2i] = []
var sides: Array[PackedInt32Array] = []
var dots: Array[PackedInt32Array] = []
var _cell_corners: Array[Array] = []
var _edge_cells: Array[Vector2i] = []


func _init(level: int) -> void:
	tier = level
	size = SIZES[level]
	for i in size * size:
		sides.append(PackedInt32Array())
	for i in (size + 1) * (size + 1):
		dots.append(PackedInt32Array())
	for y in size + 1:
		for x in size + 1:
			var dot := y * (size + 1) + x
			var cell := y * size + x
			if x < size:
				_add_edge(dot, dot + 1, cell - size, cell if y < size else -1)
			if y < size:
				_add_edge(dot, dot + size + 1, cell - 1 if x > 0 else -1, cell if x < size else -1)
	_build_cell_corners()


func _add_edge(a: int, b: int, first: int, second: int) -> void:
	var index := edges.size()
	edges.append(Vector2i(a, b))
	_edge_cells.append(Vector2i(first, second))
	dots[a].append(index)
	dots[b].append(index)
	if first >= 0:
		sides[first].append(index)
	if second >= 0:
		sides[second].append(index)


func _build_cell_corners() -> void:
	var width := size + 1
	for cell in size * size:
		var x := cell % size
		var y := cell / size
		var tl := y * width + x
		var corners: Array = []
		var cell_edges := sides[cell]
		for dot: int in [tl, tl + 1, tl + width, tl + width + 1]:
			var in_edges := PackedInt32Array()
			var far_edges := PackedInt32Array()
			for e in cell_edges:
				if edges[e].x == dot or edges[e].y == dot:
					in_edges.append(e)
				else:
					far_edges.append(e)
			var out_edges := PackedInt32Array()
			for e in dots[dot]:
				if e != in_edges[0] and e != in_edges[1]:
					out_edges.append(e)
			corners.append([in_edges[0], in_edges[1], far_edges[0], far_edges[1], out_edges])
		_cell_corners.append(corners)


func puzzle_data() -> Dictionary:
	return {"clues": clues.duplicate()}


static func from_puzzle(data: Dictionary, level: int) -> SlitherlinkLogic:
	if level < 0 or level >= SIZES.size() or data.size() != 1 or not data.get("clues") is Array:
		return null
	if data.clues.size() != SIZES[level] * SIZES[level]:
		return null
	var model := SlitherlinkLogic.new(level)
	for clue in data.clues:
		if not in_range(clue, BLANK, 3):
			return null
		model.clues.append(int(clue))
	# Imports can include layouts that need more than the generator's basic
	# deductions. A search cutoff is never accepted as proof of uniqueness.
	return model if model.prove(512) else null


func min_value() -> int:
	return CROSS


func max_value() -> int:
	return LINE


func can_set(index: int, value: int) -> bool:
	return value >= CROSS and value <= LINE and super(index, value)


func edge_between(a: int, b: int) -> int:
	return edges.find(Vector2i(mini(a, b), maxi(a, b)))


static func valid_stroke_dots(path: Variant, board_size: int) -> bool:
	var width := board_size + 1
	if not path is Array or path.size() < 2 or path.size() > 2 * board_size * width + 1:
		return false
	for dot in path:
		if not in_range(dot, 0, width * width - 1):
			return false
	return true


func _stroke(path: Variant) -> bool:
	if is_completed or not valid_stroke_dots(path, size):
		return false
	var after := values.duplicate()
	var traversed := {}
	for i in range(1, path.size()):
		var edge := edge_between(int(path[i - 1]), int(path[i]))
		if edge < 0 or traversed.has(edge):
			return false
		traversed[edge] = true
		after[edge] = LINE
	if after == values:
		return false
	history.push({"index": -1, "before": values, "after": after.duplicate(), "dots": path.duplicate()})
	values = after
	return true


func apply_action(event: String, payload: Dictionary) -> bool:
	if event == "loop_stroke":
		return _stroke(payload.get("dots"))
	return super.apply_action(event, payload)


func _encode_history_entry(entry: Dictionary) -> Array:
	if entry.has("dots"):
		return ["s", entry.dots.duplicate()]
	return super._encode_history_entry(entry)


func _replay_history_action(action: Array) -> bool:
	if action.size() == 2 and action[0] is String and action[0] == "s":
		return _stroke(action[1]) and not is_completed
	return super._replay_history_action(action)


func solved() -> bool:
	for i in values.size():
		if (values[i] == LINE) != (solution[i] == LINE):
			return false
	return not values.is_empty()


func hint_with_reason() -> Dictionary:
	if solved():
		return _make_hint(-1, 0, "")
	# 1. Clear conflicting or incorrect lines first.
	for i in values.size():
		if values[i] == LINE and solution[i] == EMPTY:
			var adj := _edge_cells[i]
			for c: int in [adj.x, adj.y]:
				if c >= 0 and clue_check(c) == Check.CONFLICT:
					return _make_hint(i, EMPTY, "Too many lines around clue %d. Clear this edge." % clues[c])
			var pair := edges[i]
			if dot_conflict(pair.x) or dot_conflict(pair.y):
				return _make_hint(i, EMPTY, "A dot can have at most two lines. Clear this edge.")
			return _make_hint(i, EMPTY, "This line isn't part of the loop. Clear it.")

	# 2. Repair misplaced X marks blocking the loop.
	for i in values.size():
		if values[i] == CROSS and solution[i] == LINE:
			var adj := _edge_cells[i]
			for c: int in [adj.x, adj.y]:
				if c >= 0 and clue_check(c) == Check.CONFLICT:
					return _make_hint(i, LINE,
							"Clue %d doesn't have enough open edges left. Replace this X with a line." % clues[c])
			var pair := edges[i]
			if dot_conflict(pair.x) or dot_conflict(pair.y):
				return _make_hint(i, LINE, "This dead-end line must continue. Replace the X with a line.")
			return _make_hint(i, LINE, "This X blocks the loop. Replace it with a line.")

	# 3. Clue where remaining open edges equal remaining needed lines.
	for cell in clues.size():
		var clue := clues[cell]
		if clue <= 0:
			continue
		var lines := 0
		var open := 0
		var target := -1
		for e in sides[cell]:
			if values[e] == LINE:
				lines += 1
			elif values[e] == EMPTY:
				open += 1
				if target < 0 and solution[e] == LINE:
					target = e
		var needed := clue - lines
		if needed > 0 and needed == open and target >= 0:
			if clue == 3 and lines == 0:
				return _make_hint(target, LINE,
						"Clue 3 has only 3 open edges left, so all of them must be lines.")
			return _make_hint(target, LINE,
					"Clue %d needs %d more line%s and has only %d open edge%s left." % [
							clue, needed, "" if needed == 1 else "s", open, "" if open == 1 else "s"])

	# 4. Dot with 1 line and 1 open edge must continue the loop.
	for dot in dots.size():
		var lines := 0
		var open := 0
		var target := -1
		for e in dots[dot]:
			if values[e] == LINE:
				lines += 1
			elif values[e] == EMPTY:
				open += 1
				target = e
		if lines == 1 and open == 1 and target >= 0 and solution[target] == LINE:
			return _make_hint(target, LINE,
					"A line enters this dot with only one open exit, so the loop must continue here.")

	# 5. Corner deductions for clue 3.
	for cell in clues.size():
		if clues[cell] != 3:
			continue
		for corner: Array in _cell_corners[cell]:
			var out_lines := 0
			var out_open := 0
			for e: int in corner[4]:
				if values[e] == LINE:
					out_lines += 1
				elif values[e] == EMPTY:
					out_open += 1
			if out_lines == 0 and out_open == 0:
				for e: int in [corner[0], corner[1]]:
					if values[e] == EMPTY and solution[e] == LINE:
						return _make_hint(e, LINE,
								"Clue 3 in a closed corner forces lines along its two corner edges.")
			elif out_lines == 1:
				for e: int in [corner[2], corner[3]]:
					if values[e] == EMPTY and solution[e] == LINE:
						return _make_hint(e, LINE,
								"A line entering a corner of clue 3 forces lines on its two opposite edges.")

	# 6. Clue 0 bans all surrounding edges.
	for cell in clues.size():
		if clues[cell] == 0:
			for e in sides[cell]:
				if values[e] == EMPTY and solution[e] == EMPTY:
					return _make_hint(e, CROSS, "Clue 0 allows no lines around it, so mark this edge X.")

	# 7. Satisfied clue bans its remaining open edges.
	for cell in clues.size():
		var clue := clues[cell]
		if clue <= 0:
			continue
		var lines := 0
		var target := -1
		for e in sides[cell]:
			if values[e] == LINE:
				lines += 1
			elif values[e] == EMPTY and target < 0 and solution[e] == EMPTY:
				target = e
		if lines == clue and target >= 0:
			return _make_hint(target, CROSS,
					"Clue %d already has all %d line%s, so mark this remaining edge X." % [
							clue, lines, "" if lines == 1 else "s"])

	# 8. Dot with 2 lines bans remaining edges; dead-end dot with 0 lines and 1 open edge bans it.
	for dot in dots.size():
		var lines := 0
		var target := -1
		for e in dots[dot]:
			if values[e] == LINE:
				lines += 1
			elif values[e] == EMPTY and target < 0 and solution[e] == EMPTY:
				target = e
		if lines == 2 and target >= 0:
			return _make_hint(target, CROSS, "This dot already has 2 lines, so mark its remaining edge X.")

	for dot in dots.size():
		var lines := 0
		var open := 0
		var target := -1
		for e in dots[dot]:
			if values[e] == LINE:
				lines += 1
			elif values[e] == EMPTY:
				open += 1
				if target < 0 and solution[e] == EMPTY:
					target = e
		if lines == 0 and open == 1 and target >= 0:
			return _make_hint(target, CROSS,
					"This dot has only one open edge left and can't form a loop — mark X.")

	# 9. Corner deduction for clue 1.
	for cell in clues.size():
		if clues[cell] != 1:
			continue
		for corner: Array in _cell_corners[cell]:
			var out_lines := 0
			var out_open := 0
			for e: int in corner[4]:
				if values[e] == LINE:
					out_lines += 1
				elif values[e] == EMPTY:
					out_open += 1
			if out_lines == 0 and out_open == 0:
				for e: int in [corner[0], corner[1]]:
					if values[e] == EMPTY and solution[e] == EMPTY:
						return _make_hint(e, CROSS,
								"Clue 1 at a closed corner can't turn there, so mark this edge X.")

	# 10. Fallback to a forced loop line.
	for i in values.size():
		if values[i] == EMPTY and solution[i] == LINE:
			return _make_hint(i, LINE, "This edge is forced to satisfy the clues in one single loop.")
	return _make_hint(-1, 0, "")


func clue_check(cell: int) -> Check:
	if clues[cell] == BLANK:
		return Check.PENDING
	var lines := 0
	var possible := 4
	for edge in sides[cell]:
		if values[edge] == LINE:
			lines += 1
		elif values[edge] == CROSS:
			possible -= 1
	if lines > clues[cell] or possible < clues[cell]:
		return Check.CONFLICT
	return Check.MET if lines == clues[cell] else Check.PENDING


func dot_conflict(dot: int) -> bool:
	var lines := 0
	var open := 0
	for edge in dots[dot]:
		if values[edge] == LINE:
			lines += 1
		elif values[edge] == EMPTY:
			open += 1
	return lines > 2 or (lines == 1 and open == 0)


func progress() -> Vector2i:
	var result := Vector2i.ZERO
	for cell in clues.size():
		if clues[cell] != BLANK:
			result.y += 1
			if clue_check(cell) == Check.MET:
				result.x += 1
	return result


func status_role() -> String:
	if solved():
		return ""
	for dot in dots.size():
		if dot_conflict(dot):
			return "text_error"
	for cell in clues.size():
		if clue_check(cell) == Check.CONFLICT:
			return "text_error"
	return ""


func status_text() -> String:
	if solved():
		return "One loop complete!"
	for dot in dots.size():
		if dot_conflict(dot):
			return "Each circled dot needs exactly two lines."
	for cell in clues.size():
		if clue_check(cell) == Check.CONFLICT:
			return "Check the clue marked ! and its surrounding edges."
	var count := progress()
	if count.x == count.y:
		return "Clues met. Join all lines into one loop."
	return "Drag dot to dot. Tap an edge: line, X, clear."


func _initial_deductions() -> Array[int]:
	var state: Array[int] = []
	state.resize(edges.size())
	# The two outside edges at a corner are either both in or both out.
	var corners := [0, size, dots.size() - size - 1, dots.size() - 1]
	var cells := [0, size - 1, clues.size() - size, clues.size() - 1]
	for i in 4:
		var clue := clues[cells[i]]
		if clue == 1 or clue == 3:
			for edge in dots[corners[i]]:
				state[edge] = LINE if clue == 3 else CROSS
	return state


## Only install a solution after proving it is the sole nonempty loop.
## Generation allows no splits: every edge must follow by deduction.
func prove(max_splits := 0) -> bool:
	var start: Array[int] = []
	start.resize(edges.size())
	var state := _initial_deductions()
	var pending := [state]
	var answer: Array[int] = []
	while not pending.is_empty():
		state = pending.pop_back()
		var choice := _deduce(state)
		if choice == _CONTRADICTION:
			continue
		if choice == _COMPLETE:
			if not _single_loop(state):
				continue
			if not answer.is_empty():
				return false
			answer = state
			continue
		if max_splits == 0:
			return false
		max_splits -= 1
		var other := state.duplicate()
		state[choice] = LINE
		other[choice] = CROSS
		pending.append(state)
		pending.append(other)
	if answer.is_empty():
		return false
	for i in answer.size():
		if answer[i] == CROSS:
			answer[i] = EMPTY
	configure(tier, start, answer)
	return true


## Count a corner or loop breakthrough only when basic clue and dot rules
## have stalled, and only once until another line has been drawn.
func reasoning_breaks() -> PackedInt32Array:
	var positions := PackedInt32Array()
	_deduce(_initial_deductions(), positions)
	# Crosses applied after the loop is complete are not gameplay.
	if not positions.is_empty() and positions[-1] == solution.count(LINE):
		positions.remove_at(positions.size() - 1)
	return positions


func _deduce(state: Array[int], positions: Variant = null) -> int:
	var cell_count := sides.size()
	var total := cell_count + dots.size()
	var resolved := PackedByteArray()
	resolved.resize(total)
	for cell in cell_count:
		if clues[cell] == BLANK:
			resolved[cell] = 1
	var changed := true
	var choice := _COMPLETE
	while changed:
		changed = false
		choice = _COMPLETE
		var fewest := 5
		for i in total:
			if resolved[i]:
				continue
			var is_dot := i >= cell_count
			var group := dots[i - cell_count] if is_dot else sides[i]
			var lines := 0
			var open := 0
			var candidate := -1
			for edge in group:
				var v := state[edge]
				if v == LINE:
					lines += 1
				elif v == EMPTY:
					open += 1
					candidate = edge
			# An unused dot can stay unused. With just one edge left it must.
			var needed := (2 if is_dot else clues[i]) - lines
			if is_dot and lines == 0 and open < 2:
				needed = 0
			if needed < 0 or needed > open:
				return _CONTRADICTION
			if open == 0:
				resolved[i] = 1
				continue
			if needed == 0 or (needed == open and not (is_dot and lines == 0)):
				var fill_val := LINE if needed > 0 else CROSS
				for edge in group:
					if state[edge] == EMPTY:
						state[edge] = fill_val
				resolved[i] = 1
				changed = true
			elif open < fewest:
				fewest = open
				choice = candidate
		if changed:
			continue
		var lines_before := state.count(LINE) if positions != null else 0
		var corner_result := _deduce_corners(state, resolved)
		if corner_result < 0:
			return _CONTRADICTION
		changed = corner_result > 0
		if not changed:
			var loop_result := _deduce_loops(state)
			if loop_result < 0:
				return _CONTRADICTION
			changed = loop_result > 0
		if changed and positions != null and (positions.is_empty() or positions[-1] != lines_before):
			positions.append(lines_before)
	return choice


# Sound corner-of-cell deductions for clues 1 and 3:
# - No outside lines possible at a corner => both inner edges must be LINE (for 3) or CROSS (for 1).
# - One outside line entering a corner => both opposite edges must be LINE (for 3), or CROSS (for 1 when no other outside edge is open).
func _deduce_corners(state: Array[int], resolved: PackedByteArray) -> int:
	var changed := false
	for cell in clues.size():
		if resolved[cell]:
			continue
		var clue := clues[cell]
		if clue != 1 and clue != 3:
			continue
		for corner: Array in _cell_corners[cell]:
			var out_edges: PackedInt32Array = corner[4]
			var out_lines := 0
			var out_open := 0
			for e in out_edges:
				var v := state[e]
				if v == LINE:
					out_lines += 1
				elif v == EMPTY:
					out_open += 1
			var target_a := -1
			var target_b := -1
			var forced := EMPTY
			if out_lines == 0 and out_open == 0:
				target_a = corner[0]
				target_b = corner[1]
				forced = LINE if clue == 3 else CROSS
			elif out_lines == 1 and clue == 3:
				target_a = corner[2]
				target_b = corner[3]
				forced = LINE
			elif out_lines == 1 and out_open == 0 and clue == 1:
				target_a = corner[2]
				target_b = corner[3]
				forced = CROSS
			if forced == EMPTY:
				continue
			if state[target_a] == -forced or state[target_b] == -forced:
				return -1
			if state[target_a] == EMPTY:
				state[target_a] = forced
				changed = true
			if state[target_b] == EMPTY:
				state[target_b] = forced
				changed = true
	return 1 if changed else 0


# Detect premature closed cycles and eliminate open edges that would close a
# cycle without forming a complete valid solution.
func _deduce_loops(state: Array[int]) -> int:
	var total_lines := state.count(LINE)
	if total_lines < 3:
		return 0
	var dot_deg := PackedInt32Array()
	dot_deg.resize(dots.size())
	for e in edges.size():
		if state[e] == LINE:
			var pair := edges[e]
			dot_deg[pair.x] += 1
			dot_deg[pair.y] += 1
	var visited_edge := PackedByteArray()
	visited_edge.resize(edges.size())
	var other_end := PackedInt32Array()
	other_end.resize(dots.size())
	other_end.fill(-1)
	var chain_len := PackedInt32Array()
	chain_len.resize(dots.size())
	# Walk open chains starting from degree-1 dots.
	for start in dots.size():
		if dot_deg[start] != 1 or other_end[start] >= 0:
			continue
		var prev_edge := -1
		var cur := start
		var length := 0
		while true:
			var next_edge := -1
			for e in dots[cur]:
				if e != prev_edge and state[e] == LINE:
					next_edge = e
					break
			if next_edge < 0:
				break
			visited_edge[next_edge] = 1
			prev_edge = next_edge
			var pair := edges[next_edge]
			cur = pair.y if pair.x == cur else pair.x
			length += 1
		other_end[start] = cur
		other_end[cur] = start
		chain_len[start] = length
		chain_len[cur] = length
	# Any unvisited LINE edge belongs to a closed cycle.
	for e in edges.size():
		if state[e] != LINE or visited_edge[e]:
			continue
		var pair := edges[e]
		var cur := pair.y
		var prev_edge := e
		var length := 1
		visited_edge[e] = 1
		while cur != pair.x:
			var next_edge := -1
			for ne in dots[cur]:
				if ne != prev_edge and state[ne] == LINE:
					next_edge = ne
					break
			if next_edge < 0:
				break
			visited_edge[next_edge] = 1
			prev_edge = next_edge
			var np := edges[next_edge]
			cur = np.y if np.x == cur else np.x
			length += 1
		if length < total_lines:
			return -1
		var changed := false
		for i in state.size():
			if state[i] == EMPTY:
				state[i] = CROSS
				changed = true
		return 1 if changed else 0
	# Check if any EMPTY edge connects the two endpoints of the same chain.
	var changed := false
	for e in edges.size():
		if state[e] != EMPTY:
			continue
		var pair := edges[e]
		if other_end[pair.x] != pair.y:
			continue
		if chain_len[pair.x] < total_lines or not _closing_edge_satisfies_all_clues(state, e):
			state[e] = CROSS
			changed = true
	return 1 if changed else 0


func _closing_edge_satisfies_all_clues(state: Array[int], closing_edge: int) -> bool:
	var touched := _edge_cells[closing_edge]
	for cell in clues.size():
		if clues[cell] == BLANK:
			continue
		var count := 1 if (cell == touched.x or cell == touched.y) else 0
		for e in sides[cell]:
			if state[e] == LINE:
				count += 1
		if count != clues[cell]:
			return false
	return true


# At a complete fixed point all used dots have degree two. Walk one cycle
# and reject any leftover lines, including a second loop around a hole.
func _single_loop(state: Array[int]) -> bool:
	var edge := state.find(LINE)
	if edge < 0:
		return false
	var start := edges[edge].x
	var dot := edges[edge].y
	var length := 1
	while dot != start:
		for next in dots[dot]:
			if next != edge and state[next] == LINE:
				edge = next
				dot = edges[edge].x + edges[edge].y - dot
				length += 1
				break
	return length == state.count(LINE)
