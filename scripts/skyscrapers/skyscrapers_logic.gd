class_name SkyscrapersLogic
extends DeductionPuzzle

const SIZES := [4, 5, 6]

enum Sight { OPEN, MET, CONFLICT }
enum Visibility { UNKNOWN, VISIBLE, BLOCKED }

var n: int
# Top, right, bottom, left. Each side is indexed left-to-right or top-to-bottom.
var clues: Array[int] = []
var lines: Array[Array] = []
# Per-cell candidate height bitmask (bit h - 1 set for candidate height h in 1..n).
var notes: Array[int] = []


func _init(width: int) -> void:
	n = width
	clues.resize(4 * n)
	notes.resize(n * n)
	notes.fill(0)
	for i in n:
		lines.append(range(i, n * n, n))
	for i in n:
		lines.append(range((i + 1) * n - 1, i * n - 1, -1))
	for i in 2 * n:
		var opposite := lines[i].duplicate()
		opposite.reverse()
		lines.append(opposite)


func configure(level: int, start: Array[int], answer: Array[int]) -> void:
	super.configure(level, start, answer)
	notes.resize(n * n)
	notes.fill(0)


func puzzle_data() -> Dictionary:
	return {"clues": clues.duplicate(), "givens": initial.duplicate()}


static func from_puzzle(data: Dictionary, level: int) -> SkyscrapersLogic:
	if level < 0 or level >= SIZES.size() or data.size() != 2 or not data.get("clues") is Array or not data.get("givens") is Array:
		return null
	var width: int = SIZES[level]
	if data.clues.size() != 4 * width or data.givens.size() != width * width:
		return null
	var game := SkyscrapersLogic.new(width)
	for i in game.clues.size():
		if not in_range(data.clues[i], 0, width):
			return null
		game.clues[i] = int(data.clues[i])
	var start: Array[int] = []
	for height in data.givens:
		if not in_range(height, 0, width):
			return null
		start.append(int(height))
	if start.size() - start.count(0) != (2 if level == 0 else 0):
		return null
	var answer := Solver.new(game).solve(start, true)
	if answer.is_empty():
		return null
	game.configure(level, start, answer)
	return game


func min_value() -> int:
	return 0


func max_value() -> int:
	return n


func can_set(index: int, value: int) -> bool:
	return value >= 0 and value <= n and super.can_set(index, value) and initial[index] == 0


func has_note(index: int, height: int) -> bool:
	return index >= 0 and index < notes.size() and height >= 1 and height <= n \
			and (notes[index] & (1 << (height - 1))) != 0


func note_heights(index: int) -> Array[int]:
	var result: Array[int] = []
	if index < 0 or index >= notes.size():
		return result
	var mask := notes[index]
	for h in range(1, n + 1):
		if (mask & (1 << (h - 1))) != 0:
			result.append(h)
	return result


func can_toggle_note(index: int, height: int) -> bool:
	return not is_completed and index >= 0 and index < values.size() \
			and initial[index] == 0 and values[index] == 0 and height >= 1 and height <= n


func can_clear_notes(index: int) -> bool:
	return not is_completed and index >= 0 and index < values.size() \
			and initial[index] == 0 and values[index] == 0 and notes[index] != 0


func _has_any_notes() -> bool:
	for mask in notes:
		if mask != 0:
			return true
	return false


func can_reset() -> bool:
	return values != initial or _has_any_notes()


func set_note_mask(index: int, mask: int) -> bool:
	var full := (1 << n) - 1
	if is_completed or index < 0 or index >= values.size() or initial[index] != 0 \
			or values[index] != 0 or mask < 0 or mask > full or notes[index] == mask:
		return false
	history.push({"kind": "note", "index": index, "before": notes[index], "value": mask})
	notes[index] = mask
	return true


func toggle_note(index: int, height: int) -> bool:
	if not can_toggle_note(index, height):
		return false
	return set_note_mask(index, notes[index] ^ (1 << (height - 1)))


func clear_notes(index: int) -> bool:
	if not can_clear_notes(index):
		return false
	return set_note_mask(index, 0)


func move(index: int, value: int) -> bool:
	if is_completed or not can_set(index, value):
		return false
	var before_note := notes[index]
	var peer_notes := {}
	if value > 0:
		var bit := 1 << (value - 1)
		var row := index / n
		var col := index % n
		for k in n:
			for peer: int in [row * n + k, k * n + col]:
				if peer != index and (notes[peer] & bit) != 0:
					peer_notes[peer] = bit
	history.push({
		"index": index,
		"before": values[index],
		"value": value,
		"before_note": before_note,
		"peer_notes": peer_notes,
	})
	values[index] = value
	if value > 0:
		notes[index] = 0
		for peer in peer_notes:
			notes[int(peer)] &= ~int(peer_notes[peer])
	return true


func reset() -> bool:
	if is_completed or not can_reset():
		return false
	history.push({"index": -1, "before": values.duplicate(), "before_notes": notes.duplicate()})
	values = initial.duplicate()
	notes.fill(0)
	return true


func undo() -> bool:
	if is_completed or not history.can_undo():
		return false
	var entry := history.undo()
	if entry.get("kind") == "note":
		notes[entry.index] = int(entry.before)
		return true
	if entry.index == -1:
		values = entry.before.duplicate()
		if entry.has("before_notes"):
			notes = entry.before_notes.duplicate()
		return true
	values[entry.index] = entry.before
	if entry.has("before_note"):
		notes[entry.index] = int(entry.before_note)
	if entry.has("peer_notes"):
		for peer in entry.peer_notes:
			notes[int(peer)] |= int(entry.peer_notes[peer])
	return true


func redo() -> bool:
	if is_completed or not history.can_redo():
		return false
	var entry := history.redo()
	if entry.get("kind") == "note":
		notes[entry.index] = int(entry.value)
		return true
	if entry.index == -1:
		values = initial.duplicate()
		notes.fill(0)
		return true
	values[entry.index] = entry.value
	if entry.value > 0:
		notes[entry.index] = 0
		if entry.has("peer_notes"):
			for peer in entry.peer_notes:
				notes[int(peer)] &= ~int(entry.peer_notes[peer])
	return true


func apply_action(event: String, payload: Dictionary) -> bool:
	if event == "note_edit":
		var full := (1 << n) - 1
		if not in_range(payload.get("index"), 0, values.size() - 1) \
				or not in_range(payload.get("mask"), 0, full):
			return false
		return set_note_mask(int(payload.index), int(payload.mask))
	return super.apply_action(event, payload)


func _encode_history_entry(entry: Dictionary) -> Array:
	if entry.get("kind") == "note":
		return ["n", entry.index, entry.value]
	return super._encode_history_entry(entry)


func _replay_history_action(action: Array) -> bool:
	if action.size() == 3 and action[0] is String and action[0] == "n":
		var full := (1 << n) - 1
		if not in_range(action[1], 0, values.size() - 1) or not in_range(action[2], 0, full):
			return false
		return set_note_mask(int(action[1]), int(action[2]))
	return super._replay_history_action(action)


func serialize() -> Dictionary:
	var data := super.serialize()
	if _has_any_notes():
		data["notes"] = notes.duplicate()
	return data


func restore_history(data: Dictionary) -> bool:
	var has_notes_field := data.has("notes")
	if has_notes_field:
		var raw_notes: Variant = data.get("notes")
		var full := (1 << n) - 1
		if not raw_notes is Array or raw_notes.size() != n * n:
			return false
		for m in raw_notes:
			if not in_range(m, 0, full):
				return false
	if not super.restore_history(data):
		return false
	if has_notes_field:
		var has_note_actions := false
		for action in data.actions:
			if action is Array and action.size() == 3 and action[0] is String and action[0] == "n":
				has_note_actions = true
				break
		if not has_note_actions:
			var raw_notes: Array = data.notes
			for i in notes.size():
				notes[i] = int(raw_notes[i]) if (initial[i] == 0 and values[i] == 0) else 0
	return true


func is_repeated(index: int) -> bool:
	var height := values[index]
	if height == 0:
		return false
	for line: int in [index % n, n + index / n]:
		for cell: int in lines[line]:
			if cell != index and values[cell] == height:
				return true
	return false


## In viewing order. Only use this line's entries, never notes, clues or the solution.
func sightline(index: int) -> Array[Visibility]:
	var missing := range(1, n + 1)
	var blanks := 0
	for cell: int in lines[index]:
		if values[cell] == 0:
			blanks += 1
		else:
			missing.erase(values[cell])
	var distinct := blanks == missing.size()
	var result: Array[Visibility] = []
	var tallest := 0
	var gaps := 0
	for cell: int in lines[index]:
		var height := values[cell]
		var state := Visibility.UNKNOWN
		if height == 0:
			gaps += 1
		elif height <= tallest:
			state = Visibility.BLOCKED
		elif gaps == 0 or (distinct and missing.back() < height):
			state = Visibility.VISIBLE
		elif distinct and missing[gaps - 1] > height:
			# Not enough shorter heights to fill all the gaps before this tower.
			state = Visibility.BLOCKED
		result.append(state)
		tallest = maxi(tallest, height)
	return result


func sight(index: int) -> Sight:
	var clue := clues[index]
	if clue == 0:
		return Sight.OPEN
	var tallest := 0
	var seen := 0
	for cell: int in lines[index]:
		var height := values[cell]
		if height == 0:
			return Sight.OPEN
		if height > tallest:
			tallest = height
			seen += 1
			if seen > clue:
				return Sight.CONFLICT
			if height == n:
				break
	return Sight.MET if seen == clue else Sight.CONFLICT


func status_role() -> String:
	if solved():
		return ""
	for i in values.size():
		if is_repeated(i):
			return "text_error"
	for i in clues.size():
		if sight(i) == Sight.CONFLICT:
			return "text_error"
	return ""


func status_text() -> String:
	if solved():
		return "All towers in place!"
	if values == initial:
		return "Use 1–%d once per row and column. Arrows count visible towers." % n
	for i in values.size():
		if is_repeated(i):
			return "Marked towers repeat a height in a row or column."
	for i in clues.size():
		if sight(i) == Sight.CONFLICT:
			return "A circled clue sees the wrong number of towers."
	return "Tap or type 1 to %d. Hold a clue to see its view." % n


func hint_with_reason() -> Dictionary:
	if solved():
		return _make_hint(-1, 0, "")
	# 1. Fix mistaken heights first (preferring visible duplicates or sightline conflicts).
	for i in values.size():
		if values[i] != 0 and values[i] != solution[i] and is_repeated(i) and can_set(i, solution[i]):
			return _make_hint(i, solution[i],
					"Height %d repeats in row %d or column %d. Height %d belongs here." % [
							values[i], i / n + 1, i % n + 1, solution[i]])
	for i in values.size():
		if values[i] != 0 and values[i] != solution[i] and can_set(i, solution[i]):
			var col := i % n
			var row := i / n
			var sight_bad := sight(col) == Sight.CONFLICT or sight(col + 2 * n) == Sight.CONFLICT \
					or sight(n + row) == Sight.CONFLICT or sight(3 * n + row) == Sight.CONFLICT
			if sight_bad:
				return _make_hint(i, solution[i],
						"Height %d breaks a sightline clue. Height %d belongs here." % [values[i], solution[i]])
			return _make_hint(i, solution[i],
					"Height %d doesn't fit the clues here. Replace it with %d." % [values[i], solution[i]])

	# 2. Direct clue of 1 -> tallest tower N stands first.
	for i in clues.size():
		var first: int = lines[i][0]
		if clues[i] == 1 and values[first] == 0 and solution[first] == n and can_set(first, n):
			return _make_hint(first, n,
					"A clue of 1 means the tallest tower (%d) must stand first." % n)

	# 3. Direct clue of N -> ascending 1..N along the line.
	for i in clues.size():
		if clues[i] == n:
			for step in n:
				var cell: int = lines[i][step]
				if values[cell] == 0 and solution[cell] == step + 1 and can_set(cell, step + 1):
					return _make_hint(cell, step + 1,
							"A clue of %d forces towers to rise 1–%d in order, so %d goes here." % [
									n, n, step + 1])

	# 4. Row/column uniqueness deductions (last empty cell, naked single, hidden single).
	var full_mask := (1 << n) - 1
	var row_used: Array[int] = []
	var col_used: Array[int] = []
	row_used.resize(n)
	col_used.resize(n)
	for i in values.size():
		if values[i] > 0:
			var bit := 1 << (values[i] - 1)
			row_used[i / n] |= bit
			col_used[i % n] |= bit

	for r in n:
		var empty_cell := -1
		var empty_count := 0
		for c in n:
			var idx := r * n + c
			if values[idx] == 0:
				empty_cell = idx
				empty_count += 1
		if empty_count == 1 and can_set(empty_cell, solution[empty_cell]):
			return _make_hint(empty_cell, solution[empty_cell],
					"Height %d is the only tower left to place in row %d." % [solution[empty_cell], r + 1])

	for c in n:
		var empty_cell := -1
		var empty_count := 0
		for r in n:
			var idx := r * n + c
			if values[idx] == 0:
				empty_cell = idx
				empty_count += 1
		if empty_count == 1 and can_set(empty_cell, solution[empty_cell]):
			return _make_hint(empty_cell, solution[empty_cell],
					"Height %d is the only tower left to place in column %d." % [solution[empty_cell], c + 1])

	var cand: Array[int] = []
	cand.resize(values.size())
	for i in values.size():
		if values[i] > 0:
			cand[i] = 1 << (values[i] - 1)
		else:
			cand[i] = full_mask & ~(row_used[i / n] | col_used[i % n])

	for i in values.size():
		if values[i] == 0 and cand[i] == (1 << (solution[i] - 1)) and can_set(i, solution[i]):
			return _make_hint(i, solution[i],
					"Only height %d is left for row %d, column %d after checking its row and column." % [
							solution[i], i / n + 1, i % n + 1])

	for r in n:
		for h in range(1, n + 1):
			var bit := 1 << (h - 1)
			if (row_used[r] & bit) != 0:
				continue
			var spot := -1
			var count := 0
			for c in n:
				var idx := r * n + c
				if values[idx] == 0 and (cand[idx] & bit) != 0:
					spot = idx
					count += 1
			if count == 1 and solution[spot] == h and can_set(spot, h):
				return _make_hint(spot, h,
						"This is the only spot in row %d where height %d can go." % [r + 1, h])

	for c in n:
		for h in range(1, n + 1):
			var bit := 1 << (h - 1)
			if (col_used[c] & bit) != 0:
				continue
			var spot := -1
			var count := 0
			for r in n:
				var idx := r * n + c
				if values[idx] == 0 and (cand[idx] & bit) != 0:
					spot = idx
					count += 1
			if count == 1 and solution[spot] == h and can_set(spot, h):
				return _make_hint(spot, h,
						"This is the only spot in column %d where height %d can go." % [c + 1, h])

	# 5. Single-line sightline elimination.
	var solver := Solver.new(self)
	for line_idx in 2 * n:
		var front_clue := clues[line_idx]
		var back_clue := clues[line_idx + 2 * n]
		if front_clue == 0 and back_clue == 0:
			continue
		var line: Array = lines[line_idx]
		var allowed := 0
		for j in n:
			allowed |= cand[line[j]] << (j * n)
		var matching := 0
		for pattern: int in solver.line_patterns(front_clue, back_clue):
			if (pattern & allowed) == pattern:
				matching |= pattern
		if matching == 0:
			continue
		for j in n:
			var cell: int = line[j]
			if values[cell] != 0:
				continue
			var reduced := (matching >> (j * n)) & full_mask
			if reduced == (1 << (solution[cell] - 1)) and can_set(cell, solution[cell]):
				var axis := "column %d" % [line_idx + 1] if line_idx < n else "row %d" % [line_idx - n + 1]
				return _make_hint(cell, solution[cell],
						"Sightline elimination along %s leaves only height %d for this square." % [
								axis, solution[cell]])

	# 6. Multi-line sightline and uniqueness fallback.
	for i in values.size():
		if values[i] != solution[i] and can_set(i, solution[i]):
			return _make_hint(i, solution[i],
					"Combining row, column, and sightline clues forces height %d here." % solution[i])
	return _make_hint(-1, 0, "")


## Each line is a permutation, filtered by its two clues. Pack one bit per
## possible height per position (36 bits at most) so intersecting a line with
## all its crossing constraints takes one mask comparison per permutation.
class Solver:
	static var _cache: Dictionary = {}
	static var _cache_mutex := Mutex.new()

	var rows: Array[Array] = []
	var _game: SkyscrapersLogic
	var _n: int
	var _options: Array[Array] = []

	func _init(game: SkyscrapersLogic) -> void:
		_game = game
		_n = game.n
		_cache_mutex.lock()
		var cached: Variant = _cache.get(_n)
		_cache_mutex.unlock()
		if cached != null:
			rows = cached.rows
			_options = cached.options
			return
		for i in (_n + 1) * (_n + 1):
			_options.append([])
		_index_rows([])
		_cache_mutex.lock()
		if _cache.has(_n):
			var existing: Dictionary = _cache[_n]
			rows = existing.rows
			_options = existing.options
		else:
			_cache[_n] = {"rows": rows, "options": _options}
		_cache_mutex.unlock()

	func line_patterns(front_clue: int, back_clue: int) -> Array:
		return _options[front_clue * (_n + 1) + back_clue]

	func _index_rows(row: Array[int]) -> void:
		if row.size() < _n:
			for height in range(1, _n + 1):
				if height not in row:
					row.append(height)
					_index_rows(row)
					row.pop_back()
			return
		rows.append(row.duplicate())
		var pattern := 0
		var front := 0
		var back := 0
		var high_front := 0
		var high_back := 0
		for i in _n:
			pattern |= 1 << (i * _n + row[i] - 1)
			if row[i] > high_front:
				high_front = row[i]
				front += 1
			if row[-1 - i] > high_back:
				high_back = row[-1 - i]
				back += 1
		for a: int in [0, front]:
			for b: int in [0, back]:
				_options[a * (_n + 1) + b].append(pattern)

	func solve(start: Array[int], allow_search := false) -> Array[int]:
		var cells: Array[int] = []
		var full_mask := (1 << _n) - 1
		for height in start:
			cells.append(full_mask if height == 0 else 1 << (height - 1))
		var choices: Array[Array] = []
		for i in 2 * _n:
			var pair := _game.clues[i] * (_n + 1) + _game.clues[i + 2 * _n]
			choices.append(_options[pair])
		var answers: Array[Array] = []
		_search(cells, choices, allow_search, answers)
		if answers.size() == 1:
			return answers[0]
		return []

	func _search(cells: Array[int], choices: Array[Array], allow_search: bool, answers: Array[Array]) -> void:
		var active: Array[Array] = choices.duplicate()
		var dirty := (1 << active.size()) - 1
		var full_mask := (1 << _n) - 1
		while dirty != 0:
			var next_dirty := 0
			for i in active.size():
				if (dirty & (1 << i)) == 0:
					continue
				var line: Array = _game.lines[i]
				var allowed := 0
				for j in _n:
					allowed |= cells[line[j]] << (j * _n)
				var matching := 0
				var kept: Array[int] = []
				for pattern: int in active[i]:
					if (pattern & allowed) == pattern:
						matching |= pattern
						kept.append(pattern)
				if matching == 0:
					return
				active[i] = kept
				if matching != allowed:
					for j in _n:
						var cell: int = line[j]
						var reduced := (matching >> (j * _n)) & full_mask
						if cells[cell] != reduced:
							cells[cell] = reduced
							# Mark the crossing line dirty (column <-> row).
							var cross := (_n + cell / _n) if i < _n else (cell % _n)
							next_dirty |= 1 << cross
			dirty = next_dirty

		var best := -1
		var best_count := _n + 1
		for i in cells.size():
			var mask := cells[i]
			if mask & (mask - 1):
				if not allow_search:
					return
				var count := 0
				var tmp := mask
				while tmp != 0:
					tmp &= tmp - 1
					count += 1
				if count < best_count:
					best_count = count
					best = i
					if count == 2:
						break
		if best >= 0:
			var mask := cells[best]
			for h in _n:
				if mask & (1 << h):
					var branch := cells.duplicate()
					branch[best] = 1 << h
					_search(branch, active, true, answers)
					if answers.size() > 1:
						return
			return
		var answer: Array[int] = []
		for i in cells.size():
			var mask := cells[i]
			for h in _n:
				if mask == (1 << h):
					answer.append(h + 1)
					break
		answers.append(answer)
