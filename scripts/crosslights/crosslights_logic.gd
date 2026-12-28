class_name CrosslightsLogic
extends DeductionPuzzle

const CLASSIC := 0
const WITH_WALLS := 1
const CHALLENGE := 2
const HARD := 3
const DETOURS := HARD # Original tier 3 codes, including the three-beam puzzles.
const EXPERT := 4
const MASTER := 5
const SIZES := [4, 5, 5, 7, 9, 10]
const WALL_COUNTS := [0, 0, 3, 6, 10, 12]
const DIFFICULTIES := ["Starter", "Tricky", "Challenge", "Hard", "Expert", "Master"]
const MODE_NAMES := ["Classic", "Detours"]
const DETOUR_BUDGETS := [Vector2i(6, 6), Vector2i(8, 8), Vector2i(9, 10), Vector2i(10, 11)]
const BLOCKED := -1
const EMPTY := 0
const SLASH := 1
const BACKSLASH := 2
const LETTERS := "ABCDEFG"
const STEPS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var side: int
var limit: int
var beam_count: int
var ports: Array[int] = []
var ends: Array[int] = []
var walls: Array[int] = []
var open_network := false
var rule_set: int:
	get: return CLASSIC if walls.is_empty() else WITH_WALLS


static func original_rules(level: int) -> int:
	return WITH_WALLS if level >= HARD else CLASSIC


static func mode_title(level: int, rules: int) -> String:
	if level < 0 or level > MASTER or rules not in [CLASSIC, WITH_WALLS]:
		return ""
	if level < CHALLENGE:
		return DIFFICULTIES[level]
	return MODE_NAMES[rules] + " · " + DIFFICULTIES[level]


static func stat_key(level: int, rules: int) -> String:
	if rules not in [CLASSIC, WITH_WALLS] or rules == original_rules(level):
		return "t%d" % level
	return "%s_t%d" % [MODE_NAMES[rules].to_lower(), level]


func _init(level: int, detour_side := 5) -> void:
	if level >= EXPERT:
		side = 9 if level == EXPERT else 10
		limit = 12 if level == EXPERT else 14
		beam_count = 6
	else:
		side = detour_side if level == DETOURS else SIZES[level]
		limit = side + 1 if level == DETOURS else level + 2
		beam_count = 3 if level == DETOURS else limit
	var blank: Array[int] = []
	blank.resize(side * side)
	configure(level, blank, [])


# Edges are numbered by inward direction (left, top, right, bottom), then lane.
func edge_position(edge: int) -> Vector2i:
	var lane := edge % side
	match edge / side:
		0: return Vector2i(-1, lane)
		1: return Vector2i(lane, -1)
		2: return Vector2i(side, lane)
		_: return Vector2i(lane, side)


# Each mirror is reversible, so a ray from the boundary cannot enter a closed loop.
# A blocked path ends with the wall cell instead of an edge port.
func trace(port: int, mirrors: Array[int], bends: Array[Vector2i] = [], path: Array[int] = []) -> int:
	var direction := port / side
	var pos := edge_position(port) + STEPS[direction]
	while pos.x >= 0 and pos.x < side and pos.y >= 0 and pos.y < side:
		var index := pos.y * side + pos.x
		if index in walls:
			bends.append(pos)
			return BLOCKED
		path.append(index)
		var mirror := mirrors[index]
		if mirror != EMPTY:
			bends.append(pos)
			direction ^= 3 if mirror == SLASH else 1
		pos += STEPS[direction]
	return (direction ^ 2) * side + (pos.y if direction % 2 == 0 else pos.x)


func mirrors_left() -> int:
	return limit - (values.size() - values.count(EMPTY))


func min_value() -> int:
	return EMPTY


func max_value() -> int:
	return BACKSLASH


func can_set(index: int, value: int) -> bool:
	return super.can_set(index, value) and index not in walls and value >= EMPTY and value <= BACKSLASH \
			and (values[index] != EMPTY or mirrors_left() > 0)


func progress() -> Vector2i:
	var linked := 0
	for i in ports.size():
		if trace(ports[i], values) == ends[i]:
			linked += 1
	return Vector2i(linked, beam_count)


func solved() -> bool:
	return _matches(values)


func _matches(mirrors: Array[int]) -> bool:
	for i in ports.size():
		if trace(ports[i], mirrors) != ends[i]:
			return false
	return ports.size() == beam_count


func wrong_receiver() -> String:
	for i in ports.size():
		var hit := ends.find(trace(ports[i], values))
		if hit >= 0 and hit != i:
			return "Beam %s hits ring %s. Turn a mirror along its path." % [LETTERS[i], LETTERS[hit]]
	return ""


func status_role() -> String:
	return "text_error" if can_reset() and not wrong_receiver().is_empty() else ""


func status_text() -> String:
	if not can_reset():
		if not walls.is_empty():
			return "Striped walls stop light. Tap to place or turn a mirror. Try sharing turns."
		return "Tap to place a mirror. Tap again to turn it, then once more to clear."
	var wrong := wrong_receiver()
	if not wrong.is_empty():
		return wrong
	if mirrors_left() == 0:
		return "All mirrors are out. Tap one to turn it or clear it."
	return "Beams cross on empty squares. One mirror can turn two beams."


func hint_with_reason() -> Dictionary:
	for i in values.size():
		if values[i] != EMPTY and values[i] != solution[i]:
			return _mirror_hint(i)
	for i in solution.size():
		if values[i] != solution[i]:
			return _mirror_hint(i)
	return _make_hint(-1, EMPTY, "")


func _mirror_hint(i: int) -> Dictionary:
	var where := "row %d, column %d" % [i / side + 1, i % side + 1]
	if solution[i] == EMPTY:
		return _make_hint(i, EMPTY, "Clear the mirror at %s." % where)
	var action := "Place" if values[i] == EMPTY else "Turn"
	var shape := "slash (/)" if solution[i] == SLASH else "backslash (\\)"
	return _make_hint(i, solution[i], "%s the mirror at %s to make a %s." % [action, where, shape])


func puzzle_data() -> Dictionary:
	var data := {"ports": ports.duplicate(), "ends": ends.duplicate()}
	if open_network:
		data.merge({"side": side, "limit": limit, "walls": walls.duplicate(), "rule_set": rule_set})
	elif tier >= DETOURS:
		data.merge({"side": side, "walls": walls.duplicate()})
		if side >= 7:
			data.limit = limit
	return data


func serialize() -> Dictionary:
	var data := super.serialize()
	if open_network:
		data.rule_set = rule_set
		data.generator_version = 2
	elif side >= 7:
		data.rule_set = 1
	return data


static func from_puzzle(data: Dictionary, level: int, cancel := Callable()) -> CrosslightsLogic:
	if level < 0 or level > MASTER or not data.get("ports") is Array or not data.get("ends") is Array:
		return null
	var modern := data.has("rule_set")
	var detour_side := 5
	if modern:
		if level < CHALLENGE or not in_range(data.rule_set, CLASSIC, WITH_WALLS) \
				or not in_range(data.get("side"), SIZES[level], SIZES[level]) or not data.get("walls") is Array:
			return null
		var walled := int(data.rule_set) == WITH_WALLS
		var expected: int = WALL_COUNTS[level] if walled else 0
		var limits: Vector2i = DETOUR_BUDGETS[level - CHALLENGE] if walled else Vector2i(level + 3, level + 4)
		if data.walls.size() != expected or (not walled and level == CHALLENGE) \
				or not in_range(data.get("limit"), limits.x, limits.y):
			return null
		detour_side = SIZES[level]
	elif level == DETOURS:
		if not in_range(data.get("side"), 5, 8) or not data.get("walls") is Array:
			return null
		detour_side = int(data.side)
		if detour_side >= 7:
			if not in_range(data.get("limit"), 9, 11) or not in_range(data.ports.size(), 4, 5) \
					or not in_range(data.walls.size(), 13, 24):
				return null
		elif data.has("limit") or (data.walls.size() != detour_side and not (detour_side == 6 and data.walls.size() == 9)):
			return null
	elif level < DETOURS and data.has("walls"):
		return null
	var model := CrosslightsLogic.new(level, detour_side)
	if modern:
		model.open_network = true
		model.limit = int(data.limit)
		model.beam_count = level + 2
	elif level >= EXPERT:
		if not in_range(data.get("side"), model.side, model.side) \
				or not in_range(data.get("limit"), model.limit, model.limit + 1) \
				or not data.get("walls") is Array or not in_range(data.walls.size(), 28, 41):
			return null
		model.limit = int(data.limit)
	elif detour_side >= 7:
		model.limit = int(data.limit)
		model.beam_count = data.ports.size()
	if data.ports.size() != model.beam_count or data.ends.size() != model.beam_count:
		return null
	for wall in data.get("walls", []):
		if not in_range(wall, 0, model.values.size() - 1) or int(wall) in model.walls:
			return null
		model.walls.append(int(wall))
	var seen := {}
	for edge in data.ports + data.ends:
		if not in_range(edge, 0, model.side * 4 - 1) or seen.has(int(edge)):
			return null
		seen[int(edge)] = true
	model.ports.assign(data.ports)
	model.ends.assign(data.ends)
	return model if model.solve_unique(cancel) else null


func solve_unique(cancel := Callable()) -> bool:
	if open_network or tier >= EXPERT:
		return NetworkSearch.new().solve(self, cancel)
	if tier == DETOURS:
		return DetourSearch.new().solve(self, cancel)
	# In the classic tiers each letter pair must join two previously separate
	# groups of lanes. That costs the whole cap, so no other mirrors can fit.
	var groups := range(side * 2)
	for i in ports.size():
		var a: int = groups[ports[i] % (side * 2)]
		var b: int = groups[ends[i] % (side * 2)]
		if a == b:
			return false
		for lane in groups.size():
			if groups[lane] == b:
				groups[lane] = a
	var candidates: Array[int] = []
	for i in values.size():
		if groups[i / side] == groups[side + i % side]:
			candidates.append(i)
	solution.clear()
	return _search(candidates, 0, limit, initial.duplicate()) == 1


func _search(candidates: Array[int], start: int, left: int, mirrors: Array[int]) -> int:
	if left == 0:
		if not _matches(mirrors):
			return 0
		solution = mirrors.duplicate()
		return 1
	var count := 0
	for j in range(start, candidates.size() - left + 1):
		var index := candidates[j]
		for shape in [SLASH, BACKSLASH]:
			mirrors[index] = shape
			count += _search(candidates, j + 1, left - 1, mirrors)
			if count > 1:
				return count
		mirrors[index] = EMPTY
	return count


# Follow each beam to its own ring. Keep every traversed square decided (even
# blanks) while routing the next beam, so later turns cannot break earlier links.
class DetourSearch:
	const UNDECIDED := -1
	const WALL := -2
	var model: CrosslightsLogic
	var cells: Array[int] = []
	var remaining: int
	var cancel: Callable
	var order: Array[int]
	var budgets: Array[int]

	func solve(puzzle: CrosslightsLogic, cancel_check: Callable) -> bool:
		model = puzzle
		cancel = cancel_check
		remaining = 80000 if model.side >= 7 else 30000
		cells.resize(model.values.size())
		model.solution.clear()
		var beams: Array[int] = []
		var limits: Array[int] = []
		for i in model.beam_count:
			beams.append(i)
			limits.append(model.limit)
		if _count(beams, limits) != 1:
			model.solution.clear()
			return false
		return true

	# A player can light any single ring more than one way. At least one
	# shortcut even lights two rings for less than their true combined cost.
	func has_decoys() -> bool:
		var turns: Array[Dictionary] = []
		for i in model.beam_count:
			var bends: Array[Vector2i] = []
			model.trace(model.ports[i], model.solution, bends)
			var mirrors := {}
			for bend in bends:
				mirrors[bend] = true
			turns.append(mirrors)
			if _count([i], [mini(4, mirrors.size())]) < 2:
				return false
		for i in model.beam_count:
			if turns[i].size() < 3:
				continue
			for j in model.beam_count:
				if i == j:
					continue
				var pair_cost := turns[i].merged(turns[j]).size()
				if _count([i, j], [turns[i].size() - 1, pair_cost - 1]) > 0:
					return true
		return false

	# Budgets cap the cumulative number of distinct mirrors after each ray.
	func _count(beams: Array[int], limits: Array[int]) -> int:
		order = beams
		budgets = limits
		cells.fill(UNDECIDED)
		for index in model.walls:
			cells[index] = WALL
		var count := _start(0, 0)
		return count if remaining >= 0 else 0

	func _start(beam: int, used: int) -> int:
		if beam == order.size():
			if beam < model.beam_count:
				return 1
			# A cheaper solution can also waste spare mirrors off the paths.
			if used < model.limit:
				return 2
			model.solution = model.initial.duplicate()
			for i in cells.size():
				if cells[i] > EMPTY:
					model.solution[i] = cells[i]
			return 1
		var port := model.ports[order[beam]]
		var direction := port / model.side
		return _follow(beam, model.edge_position(port) + STEPS[direction], direction, used)

	func _follow(beam: int, pos: Vector2i, direction: int, used: int) -> int:
		remaining -= 1
		if remaining < 0 or (remaining % 128 == 0 and cancel.is_valid() and cancel.call()):
			remaining = -1
			return 2
		var n := model.side
		while pos.x >= 0 and pos.x < n and pos.y >= 0 and pos.y < n:
			var index := pos.y * n + pos.x
			var cell := cells[index]
			if cell == WALL:
				return 0
			# If only this ray ran out of mirrors, keep its remaining blanks
			# locked: the next ray may still have mirrors to place.
			if cell == UNDECIDED and used < budgets[-1]:
				var count := 0
				for shape in (3 if used < budgets[beam] else 1):
					cells[index] = shape
					var turn := direction
					if shape != EMPTY:
						turn ^= 3 if shape == SLASH else 1
					count += _follow(beam, pos + STEPS[turn], turn, used + int(shape != EMPTY))
					if count > 1:
						return count
				cells[index] = UNDECIDED
				return count
			if cell > EMPTY:
				direction ^= 3 if cell == SLASH else 1
			pos += STEPS[direction]
		var exit := (direction ^ 2) * n + (pos.y if direction % 2 == 0 else pos.x)
		return _start(beam + 1, used) if exit == model.ends[order[beam]] else 0


# On six-beam boards a single ray has too many possible paths to enumerate
# first. Grow from both ends of every beam, choosing the most constrained end.
# Each tile has four sockets (tile * 4 + outward direction). A link leads to
# the next undecided socket, a terminal (source/ring), or BLOCKED.
class NetworkSearch:
	var model: CrosslightsLogic
	var cancel: Callable
	var remaining: int
	var links := PackedInt32Array()
	var first_terminal: int
	var mirrors: Array[int]
	var straight := PackedInt32Array()
	var active := PackedInt32Array()

	func solve(puzzle: CrosslightsLogic, cancel_check: Callable) -> bool:
		model = puzzle
		cancel = cancel_check
		remaining = 20000
		model.solution.clear()
		mirrors = model.initial.duplicate()
		first_terminal = mirrors.size() * 4
		if model.open_network:
			straight.resize(2 * model.beam_count)
			active.resize(first_terminal)
		links.resize(first_terminal + 2 * model.beam_count)
		links.fill(BLOCKED)
		var n := model.side
		for index in mirrors.size():
			if index in model.walls:
				continue
			var pos := Vector2i(index % n, index / n)
			for direction in 4:
				var next := pos + STEPS[direction]
				var neighbor := next.y * n + next.x
				if next.x >= 0 and next.x < n and next.y >= 0 and next.y < n and neighbor not in model.walls:
					links[index * 4 + direction] = neighbor * 4 + (direction ^ 2)
		# Consecutive terminal pairs identify the same letter.
		for i in model.beam_count * 2:
			var port := model.ports[i / 2] if i % 2 == 0 else model.ends[i / 2]
			var direction := port / n
			var pos := model.edge_position(port) + STEPS[direction]
			var index := pos.y * n + pos.x
			if index in model.walls:
				return false
			var socket := index * 4 + (direction ^ 2)
			links[first_terminal + i] = socket
			links[socket] = first_terminal + i
		if _count(model.limit) != 1:
			model.solution.clear()
			return false
		return true

	# With undecided cells empty, alternate straight connections and required
	# letter pairs. One mirror can close at most one more alternating cycle.
	# Count both directions of each cycle, including already matched pairs.
	func _minimum_turns() -> int:
		for i in straight.size():
			var end := links[first_terminal + i]
			while end >= 0 and end < first_terminal:
				active[end] = remaining
				active[end ^ 2] = remaining
				end = links[end ^ 2]
			straight[i] = end - first_terminal
		var seen := 0
		var cycles := 0
		for i in straight.size():
			if seen & (1 << i):
				continue
			var end := i
			while end >= 0 and not (seen & (1 << end)):
				seen |= 1 << end
				end = straight[end ^ 1]
			if end == i:
				cycles += 1
		return model.beam_count - cycles / 2

	func _count(left: int) -> int:
		remaining -= 1
		if remaining < 0 or (remaining % 64 == 0 and cancel.is_valid() and cancel.call()):
			return 2
		var minimum := _minimum_turns() if model.open_network else -1
		if left < minimum:
			return 0
		var best := 4
		var socket := -1
		var straight_only := false
		for terminal in range(first_terminal, links.size()):
			var source := links[terminal]
			if source >= first_terminal:
				continue
			# At the minimum cost every turn must join two active tracks.
			if left == minimum and active[source ^ 1] != remaining:
				socket = source
				straight_only = true
				break
			var options := 0
			for turn in range(1, 4):
				var dest := links[source ^ turn]
				if (left > 0 or turn == 2) and (dest == (terminal ^ 1) or (dest >= 0 and dest < first_terminal)):
					options += 1
			if options == 0:
				return 0
			if options < best:
				best = options
				socket = source
				if best == 1:
					break
		if socket == -1:
			if left > 0:
				return 2
			model.solution = mirrors.duplicate()
			return 1
		var count := 0
		# XOR 1, 2 and 3 pair adjacent (/), opposite (empty) and adjacent (\) sockets.
		for turn in range(1, 4):
			if (left == 0 or straight_only) and turn != 2:
				continue
			var other := socket ^ (2 if turn == 1 else 1)
			if not _connect(socket, socket ^ turn):
				continue
			if _connect(other, other ^ turn):
				mirrors[socket / 4] = SLASH if turn == 1 else (EMPTY if turn == 2 else BACKSLASH)
				count += _count(left - int(turn != 2))
				if count > 1:
					return 2
				mirrors[socket / 4] = EMPTY
				_restore(other, other ^ turn)
			_restore(socket, socket ^ turn)
		return count

	# Bypass the chosen tile. Its own links remember the neighbors for undo.
	func _connect(a: int, b: int) -> bool:
		var x := links[a]
		var y := links[b]
		if x >= first_terminal and (y == BLOCKED or (y >= first_terminal and y != (x ^ 1))):
			return false
		if y >= first_terminal and x == BLOCKED:
			return false
		if x >= 0:
			links[x] = y
		if y >= 0:
			links[y] = x
		return true

	func _restore(a: int, b: int) -> void:
		if links[a] >= 0:
			links[links[a]] = a
		if links[b] >= 0:
			links[links[b]] = b
