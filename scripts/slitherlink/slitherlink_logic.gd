class_name SlitherlinkLogic
extends DeductionPuzzle

const SIZES := [4, 5]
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


func _add_edge(a: int, b: int, first: int, second: int) -> void:
	var index := edges.size()
	edges.append(Vector2i(a, b))
	dots[a].append(index)
	dots[b].append(index)
	if first >= 0:
		sides[first].append(index)
	if second >= 0:
		sides[second].append(index)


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
	var changed := true
	var choice := _COMPLETE
	while changed:
		changed = false
		choice = _COMPLETE
		var fewest := 5
		for i in sides.size() + dots.size():
			var is_dot := i >= sides.size()
			if not is_dot and clues[i] == BLANK:
				continue
			var group := dots[i - sides.size()] if is_dot else sides[i]
			var lines := 0
			var open := 0
			var candidate := -1
			for edge in group:
				if state[edge] == LINE:
					lines += 1
				elif state[edge] == EMPTY:
					open += 1
					candidate = edge
			# An unused dot can stay unused. With just one edge left it must.
			var needed := (2 if is_dot else clues[i]) - lines
			if is_dot and lines == 0 and open < 2:
				needed = 0
			if needed < 0 or needed > open:
				return _CONTRADICTION
			if open == 0:
				continue
			if needed == 0 or (needed == open and not (is_dot and lines == 0)):
				for edge in group:
					if state[edge] == EMPTY:
						state[edge] = LINE if needed > 0 else CROSS
				changed = true
			elif open < fewest:
				fewest = open
				choice = candidate
	return choice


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
