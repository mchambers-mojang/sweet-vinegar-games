class_name CrosslightsGenerator
extends RefCounted

# First light, Double duty and After hours from the Night Shift playtest.
const EXAMPLES := [
	{"ports": [1, 6], "ends": [15, 2]},
	{"ports": [1, 6, 13], "ends": [18, 3, 14]},
	{"ports": [3, 6, 11, 18], "ends": [16, 9, 15, 0]},
]


static func generate(tier: int, puzzle_seed: int, cancel := Callable()) -> CrosslightsLogic:
	if tier < 0 or tier >= EXAMPLES.size() or puzzle_seed < 0:
		push_error("Crosslights: invalid difficulty or seed")
		return null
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


static func _route(model: CrosslightsLogic, rng: RandomNumberGenerator) -> bool:
	var mirrors := model.initial.duplicate()
	var free := range(mirrors.size())
	for i in model.limit:
		var index: int = free.pop_at(rng.randi_range(0, free.size() - 1))
		mirrors[index] = rng.randi_range(CrosslightsLogic.SLASH, CrosslightsLogic.BACKSLASH)

	# Sample whole optical paths, not unrelated targets. Each path can be
	# traversed in either direction, but neither end can serve another letter.
	var routes: Array[Vector3i] = []
	for port in model.side * 4:
		var bends: Array[Vector2i] = []
		var end := model.trace(port, mirrors, bends)
		if end > port and not bends.is_empty():
			routes.append(Vector3i(port, end, bends.size()))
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
