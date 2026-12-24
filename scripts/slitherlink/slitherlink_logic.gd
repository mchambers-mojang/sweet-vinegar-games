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


func solved() -> bool:
	for i in values.size():
		if (values[i] == LINE) != (solution[i] == LINE):
			return false
	return not values.is_empty()


func hint() -> Vector2i:
	var missing := -1
	for i in values.size():
		if values[i] == LINE and solution[i] == EMPTY:
			return Vector2i(i, EMPTY)
		if solution[i] == LINE:
			if values[i] == CROSS:
				return Vector2i(i, LINE)
			if values[i] == EMPTY and missing == -1:
				missing = i
	return Vector2i(missing, LINE if missing >= 0 else EMPTY)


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
	return "Tap an edge: line, X, clear. X marks are optional."


## Only install a solution after proving it is the sole nonempty loop.
## Generation allows no splits: every edge must follow by deduction.
func prove(max_splits := 0) -> bool:
	var start: Array[int] = []
	start.resize(edges.size())
	var state := start.duplicate()
	# The two outside edges at a corner are either both in or both out.
	var corners := [0, size, dots.size() - size - 1, dots.size() - 1]
	var cells := [0, size - 1, clues.size() - size, clues.size() - 1]
	for i in 4:
		var clue := clues[cells[i]]
		if clue == 1 or clue == 3:
			for edge in dots[corners[i]]:
				state[edge] = LINE if clue == 3 else CROSS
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


func _deduce(state: Array[int]) -> int:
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
		var corner_result := _deduce_corners(state, resolved)
		if corner_result < 0:
			return _CONTRADICTION
		if corner_result > 0:
			changed = true
			continue
		var loop_result := _deduce_loops(state)
		if loop_result < 0:
			return _CONTRADICTION
		if loop_result > 0:
			changed = true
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
