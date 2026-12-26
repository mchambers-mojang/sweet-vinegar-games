class_name MinesweeperGenerator
extends RefCounted

## Seeded generator for 100% pure-deduction (no-guess) Minesweeper boards.
## Guarantees a safe 3x3 opening cascade around start_index and verifies every
## generated board with MinesweeperSolver.is_purely_solvable().

const TIME_BUDGET_MS := {6: 800, 9: 1500, 12: 2600}
const MAX_ATTEMPTS := {6: 600, 9: 1200, 12: 2000}


static func generate(size: int, seed_value: int, cancel_check := Callable()) -> MinesweeperPuzzle:
	var n := size if size in MinesweeperPuzzle.SIZES else 6
	var mine_count: int = MinesweeperPuzzle.MINE_COUNTS[n]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var deadline := Time.get_ticks_msec() + int(TIME_BUDGET_MS.get(n, 2000))
	var max_tries: int = int(MAX_ATTEMPTS.get(n, 1000))

	for attempt in max_tries:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if attempt > 0 and attempt % 16 == 0 and Time.get_ticks_msec() >= deadline:
			break
		var candidate := _build_candidate(n, mine_count, rng)
		if MinesweeperSolver.is_purely_solvable(candidate):
			return candidate

	if cancel_check.is_valid() and cancel_check.call():
		return null

	# Deterministic fallback: sweep known seed offsets so generation always succeeds
	# with a verified 100% pure-deduction board (never returning an unverified layout).
	for fallback_seed in range(1, 2000):
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var fb_rng := RandomNumberGenerator.new()
		fb_rng.seed = (seed_value & 0xFFFF) * 31 + fallback_seed * 9973
		var candidate := _build_candidate(n, mine_count, fb_rng)
		if MinesweeperSolver.is_purely_solvable(candidate):
			# The first candidate from this seed recreates the exact fallback.
			candidate.fallback_seed = fb_rng.seed
			return candidate

	return null


static func _build_candidate(n: int, mine_count: int, rng: RandomNumberGenerator) -> MinesweeperPuzzle:
	var total := n * n
	# Pick start_index inside the interior [1..n-2] so the guaranteed 3x3 safe opening
	# exposes a full ring of informative perimeter clues.
	var margin := 1 if n <= 6 else 2
	var sx := rng.randi_range(margin, n - 1 - margin)
	var sy := rng.randi_range(margin, n - 1 - margin)
	var start_index := sy * n + sx

	var excluded: Dictionary = {start_index: true}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := sx + dx
			var ny := sy + dy
			if nx >= 0 and nx < n and ny >= 0 and ny < n:
				excluded[ny * n + nx] = true

	var pool: Array[int] = []
	for i in total:
		if not excluded.has(i):
			pool.append(i)

	# Partial Fisher-Yates shuffle for mine_count positions.
	var mines := PackedByteArray()
	mines.resize(total)
	mines.fill(0)
	var to_place := mini(mine_count, pool.size())
	for i in to_place:
		var j := rng.randi_range(i, pool.size() - 1)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
		mines[pool[i]] = 1

	return MinesweeperPuzzle.new(n, mines, start_index)
