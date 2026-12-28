class_name CrosslightsGenerator
extends RefCounted

# First light, Double duty and After hours from the Night Shift playtest.
const EXAMPLES := [
	{"ports": [1, 6], "ends": [15, 2]},
	{"ports": [1, 6, 13], "ends": [18, 3, 14]},
	{"ports": [3, 6, 11, 18], "ends": [16, 9, 15, 0]},
]
const DETOURS_EXAMPLES: Array[Dictionary] = [
	{"side": 5, "walls": [1, 2, 4, 14, 23], "ports": [3, 17, 15], "ends": [8, 0, 13]},
	{"side": 5, "walls": [8, 9, 14, 20, 21], "ports": [3, 14, 10], "ends": [7, 6, 13]},
	{"side": 5, "walls": [0, 2, 3, 15, 21], "ports": [1, 6, 17], "ends": [19, 12, 11]},
	{"side": 6, "walls": [7, 8, 14, 15, 17, 30], "ports": [10, 4, 11], "ends": [21, 20, 17]},
]
const DETOURS_FALLBACK := {
	"side": 6, "walls": [2, 7, 8, 11, 13, 14, 17, 26, 27], "ports": [10, 12, 3], "ends": [6, 23, 22],
}

# Optical skeletons, not boards: signed row/column ranks, positive / and
# negative \. Only relative order matters; insert empty lanes before tracing.
# In chains one beam shares turns with both others. In triangles every pair
# shares a turn. Sample families first so rare triangles aren't crowded out.
const DETOURS_FAMILIES := [
	[ # 3/3/2 chain
		[11, 13, 21, -24, 32, 33], [11, 13, -22, 31, -32, -33],
		[11, 12, 21, -24, -32, -33], [11, -14, -22, 31, -32, -33],
		[11, 14, 21, -23, 32, 34], [11, -22, -23, 31, -33, 41],
		[-11, -12, 21, 23, 31, -32], [11, 13, 21, -22, -23, -24],
	],
	[ # 4/2/2 chain
		[-11, -12, 21, 23, -32, -34], [11, -13, 22, 31, 42, -43],
		[-11, 13, -21, -22, 33, -42], [-11, -13, 21, 24, 32, 33],
		[-11, -12, 21, -24, -32, -33], [-11, -12, 21, 23, -32, -33],
		[11, -13, -22, 31, 42, -43], [11, -22, -31, -33, 42, -43],
	],
	[ # 4/3/2 triangle
		[11, 12, 21, -22, 31, -32], [-11, -21, 22, 31, 32, 41],
		[11, 12, 21, -22, -32, 41], [-11, -21, -22, 31, -32, -42],
		[11, 12, 21, -22, 31, -42], [11, 13, 21, -22, -32, -33],
		[-11, -12, 21, -22, -23, 31], [11, 12, 21, -22, -32, -33],
	],
	[ # 3/3/3 chain
		[11, 13, 24, 31, 34, 42, 43], [11, 12, 21, -24, 31, -32, -33],
		[11, 13, -22, 31, -32, -33, -34], [-11, -12, 21, 23, 31, -32, -42],
		[11, 13, -22, -23, 31, -33, 41], [11, 13, 21, -24, -34, 42, 43],
		[11, 13, 21, -24, 32, 33, 41], [11, 14, 23, 24, 32, 41, 42],
	],
	[ # 4/3/2 chain
		[-11, -12, 13, 21, 23, -32, -34], [-11, -13, 22, 24, 31, 32, -43],
		[11, 23, -31, -32, 41, 43, -52], [-11, 22, 24, -31, -33, 42, -43],
		[-11, -12, 13, 21, 23, 31, -32], [-12, 21, 23, 24, 31, 42, 43],
		[-11, -12, 21, 23, 31, -32, -34], [11, 12, 21, -23, -33, 41, -42],
	],
	[ # 4/3/3 triangle
		[11, 12, 13, 21, -22, 31, -32], [11, 12, 21, -22, -23, 31, -33],
		[-11, -21, 22, 23, -31, -32, -42], [11, 13, 21, -22, -32, -33, -34],
		[11, 13, 14, 21, -22, -32, -33], [11, 12, 14, 21, -22, -23, 31],
		[11, 13, 22, 23, 31, -32, 41], [11, 12, 21, -22, -23, 31, -43],
	],
	[ # 4/4/2 triangle
		[-11, -21, -22, 31, -32, -42, 51], [-11, -21, -22, 31, -32, 41, -52],
		[-11, -21, -22, 23, 32, 33, 42], [-11, -12, 21, -22, -24, -32, -33],
		[-11, -21, -22, 31, -32, -42, -43], [-11, -21, -22, 23, 24, 32, 33],
		[11, -21, -23, 32, -33, 41, 42], [-11, -21, -23, 31, -32, -42, -43],
	],
	[ # 5/3/2 triangle
		[-11, -12, 21, -22, -23, 31, -43], [-11, -21, 23, 32, 33, 41, 42],
		[11, 13, 21, -22, 31, -42, -43], [11, 14, 22, 24, 31, -32, -33],
		[11, 13, 21, -22, -32, -33, -43], [11, 13, 21, -22, -32, -33, 41],
		[-11, -21, -22, 23, 24, -32, -33], [11, 13, 22, -23, 31, 32, -33],
	],
]


static func generate(tier: int, puzzle_seed: int, cancel := Callable()) -> CrosslightsLogic:
	if tier < 0 or tier > CrosslightsLogic.MASTER or puzzle_seed < 0:
		push_error("Crosslights: invalid difficulty or seed")
		return null
	if tier >= CrosslightsLogic.DETOURS:
		if tier == CrosslightsLogic.DETOURS and puzzle_seed < DETOURS_EXAMPLES.size():
			return generate_legacy_detours(puzzle_seed, cancel)
		return generate_network(puzzle_seed, cancel, tier)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for attempt in 256:
		if cancel.is_valid() and cancel.call():
			return null
		if puzzle_seed == 0:
			break
		var model := CrosslightsLogic.new(tier)
		if _route(model, rng) and model.solve_unique():
			return model
	if puzzle_seed != 0:
		push_warning("Crosslights: no unique layout found; using the playtest board")
	return CrosslightsLogic.from_puzzle(EXAMPLES[tier], tier)


static func _scatter(model: CrosslightsLogic, rng: RandomNumberGenerator) -> Array[int]:
	var mirrors := model.initial.duplicate()
	var free := range(mirrors.size())
	for i in model.limit:
		var index: int = free.pop_at(rng.randi_range(0, free.size() - 1))
		mirrors[index] = rng.randi_range(CrosslightsLogic.SLASH, CrosslightsLogic.BACKSLASH)
	return mirrors


static func _routes(model: CrosslightsLogic, mirrors: Array[int]) -> Array[Vector3i]:
	# Sample whole optical paths, not unrelated targets. Each path can be
	# traversed in either direction, but neither end can serve another letter.
	var routes: Array[Vector3i] = []
	for port in model.side * 4:
		var bends: Array[Vector2i] = []
		var end := model.trace(port, mirrors, bends)
		if end > port and not bends.is_empty():
			routes.append(Vector3i(port, end, bends.size()))
	return routes


static func _route(model: CrosslightsLogic, rng: RandomNumberGenerator) -> bool:
	var routes := _routes(model, _scatter(model, rng))
	if routes.size() < model.limit:
		return false
	var reflections := 0
	for i in model.limit:
		var path: Vector3i = routes.pop_at(rng.randi_range(0, routes.size() - 1))
		var flip := rng.randi_range(0, 1)
		model.ports.append(path[flip])
		model.ends.append(path[1 - flip])
		reflections += path.z
	# Starter needs two single turns. Tricky shares a mirror; Challenge
	# requires at least two shared turns and more interdependent routes.
	if reflections < 2 + 2 * model.tier or (model.tier == 0 and reflections != 2):
		return false
	for port in model.ports:
		if model.trace(port, model.initial) in model.ports:
			return false
	return true


static func generate_network(puzzle_seed: int, cancel := Callable(), tier := CrosslightsLogic.DETOURS) -> CrosslightsLogic:
	if cancel.is_valid() and cancel.call():
		return null
	var boards := CrosslightsNetworks.BOARDS
	if tier == CrosslightsLogic.EXPERT:
		boards = CrosslightsLargeNetworks.EXPERT
	elif tier == CrosslightsLogic.MASTER:
		boards = CrosslightsLargeNetworks.MASTER
	return _network(boards, tier, puzzle_seed, cancel)


static func generate_open(tier: int, puzzle_seed: int, cancel: Callable, rules: int) -> CrosslightsLogic:
	if cancel.is_valid() and cancel.call():
		return null
	if tier == CrosslightsLogic.CHALLENGE and rules == CrosslightsLogic.CLASSIC:
		return generate(tier, puzzle_seed, cancel)
	var catalog := CrosslightsOpenNetworks.CLASSIC if rules == CrosslightsLogic.CLASSIC else CrosslightsOpenNetworks.DETOURS
	if not catalog.has(tier) or rules not in [CrosslightsLogic.CLASSIC, CrosslightsLogic.WITH_WALLS] or puzzle_seed < 0:
		push_error("Crosslights: invalid mode, difficulty or seed")
		return null
	return _network(catalog[tier], tier, puzzle_seed, cancel, rules)


static func _network(boards: Array, tier: int, puzzle_seed: int, cancel: Callable, rules := -1) -> CrosslightsLogic:
	var count := boards.size()
	var layout: Array = boards[puzzle_seed % count]
	var side: int = layout[0]
	var symmetry := (puzzle_seed / count) % 8
	var data := {"side": side, "limit": layout[1], "ports": [], "ends": [], "walls": []}
	if rules >= 0:
		data.rule_set = rules
	for index: int in layout[4]:
		var wall := _transform(Vector2i(index % side, index / side), side, symmetry)
		data.walls.append(wall.y * side + wall.x)
	for i in layout[2].size():
		data.ports.append(_transform_port(layout[2][i], side, symmetry))
		data.ends.append(_transform_port(layout[3][i], side, symmetry))
	return CrosslightsLogic.from_puzzle(data, tier, cancel)


static func _transform(point: Vector2i, side: int, symmetry: int) -> Vector2i:
	if symmetry & 1:
		point.x = side - 1 - point.x
	if symmetry & 2:
		point.y = side - 1 - point.y
	return Vector2i(point.y, point.x) if symmetry & 4 else point


static func _transform_port(port: int, side: int, symmetry: int) -> int:
	var direction := port / side
	var lane := port % side
	if symmetry & (1 << (direction % 2)):
		direction ^= 2
	if symmetry & (1 << (1 - direction % 2)):
		lane = side - 1 - lane
	if symmetry & 4:
		direction ^= 1
	return direction * side + lane


static func generate_legacy_detours(puzzle_seed: int, cancel := Callable()) -> CrosslightsLogic:
	if cancel.is_valid() and cancel.call():
		return null
	if puzzle_seed < DETOURS_EXAMPLES.size():
		return CrosslightsLogic.from_puzzle(DETOURS_EXAMPLES[puzzle_seed], CrosslightsLogic.DETOURS, cancel)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var family: Array = DETOURS_FAMILIES[rng.randi_range(0, DETOURS_FAMILIES.size() - 1)]
	for attempt in 256:
		if cancel.is_valid() and cancel.call():
			return null
		var pattern: Array = family[rng.randi_range(0, family.size() - 1)]
		var model := CrosslightsLogic.new(CrosslightsLogic.DETOURS, pattern.size() - 1)
		if _detour(model, pattern, rng, cancel):
			return model
	if cancel.is_valid() and cancel.call():
		return null
	push_warning("Crosslights: no unique detour found; using the verified triangle")
	return CrosslightsLogic.from_puzzle(DETOURS_FALLBACK, CrosslightsLogic.DETOURS, cancel)


static func _lanes(side: int, count: int, rng: RandomNumberGenerator) -> Array:
	var lanes := range(side)
	while lanes.size() > count:
		lanes.remove_at(rng.randi_range(0, lanes.size() - 1))
	return lanes


static func _expand(model: CrosslightsLogic, pattern: Array, rng: RandomNumberGenerator) -> Array[int]:
	var width := 0
	var height := 0
	for rank: int in pattern:
		width = maxi(width, absi(rank) % 10)
		height = maxi(height, absi(rank) / 10)
	var cols := _lanes(model.side, width, rng)
	var rows := _lanes(model.side, height, rng)
	var flip := rng.randi_range(0, 3)
	if flip & 1:
		cols.reverse()
	if flip & 2:
		rows.reverse()
	var transpose := rng.randi_range(0, 1) == 1
	var mirrors := model.initial.duplicate()
	for rank: int in pattern:
		var x: int = cols[absi(rank) % 10 - 1]
		var y: int = rows[absi(rank) / 10 - 1]
		var index := x * model.side + y if transpose else y * model.side + x
		var slash := (rank > 0) != (flip == 1 or flip == 2)
		mirrors[index] = CrosslightsLogic.SLASH if slash else CrosslightsLogic.BACKSLASH
	return mirrors


static func _detour(model: CrosslightsLogic, pattern: Array, rng: RandomNumberGenerator, cancel: Callable) -> bool:
	var mirrors := _expand(model, pattern, rng)
	var routes := _routes(model, mirrors)
	# Take the longest three paths, then shuffle their letters and directions.
	routes.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.z > b.z if a.z != b.z else a.x < b.x)
	var free := range(mirrors.size())
	for i in model.beam_count:
		var route: Vector3i = routes.pop_at(rng.randi_range(0, model.beam_count - i - 1))
		var flip := rng.randi_range(0, 1)
		model.ports.append(route[flip])
		model.ends.append(route[1 - flip])
		var path: Array[int] = []
		model.trace(route.x, mirrors, [], path)
		for index in path:
			free.erase(index)
	var wall_count := 5 if model.side == 5 else 9
	if free.size() < wall_count:
		return false
	for i in wall_count:
		model.walls.append(free.pop_at(rng.randi_range(0, free.size() - 1)))
	model.walls.sort()
	var blocked := false
	for i in model.beam_count:
		var straight := model.trace(model.ports[i], model.initial)
		if straight == model.ends[i] or straight in model.ports:
			return false
		if straight == CrosslightsLogic.BLOCKED:
			blocked = true
	var search := CrosslightsLogic.DetourSearch.new()
	return blocked and search.solve(model, cancel) and search.has_decoys()
