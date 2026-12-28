extends GutTest

## Unit tests for CrownGridGenerator.

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _verify_connectivity(size: int, regions: PackedInt32Array) -> bool:
	for reg in range(size):
		var cells: Array[Vector2i] = []
		for r in range(size):
			for c in range(size):
				if regions[r * size + c] == reg:
					cells.append(Vector2i(c, r))
		if cells.is_empty():
			return false
		var visited: Dictionary = {}
		var queue: Array[Vector2i] = [cells[0]]
		visited[cells[0]] = true
		while not queue.is_empty():
			var cur: Vector2i = queue.pop_front()
			for delta in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var n: Vector2i = cur + delta
				if n.x >= 0 and n.x < size and n.y >= 0 and n.y < size:
					if regions[n.y * size + n.x] == reg and not visited.has(n):
						visited[n] = true
						queue.append(n)
		if visited.size() != cells.size():
			return false
	return true


func _count_crowns_per_region(size: int, regions: PackedInt32Array, crown_cols: Array[int]) -> bool:
	var region_count: Dictionary = {}
	for r in range(size):
		var c := crown_cols[r]
		var reg: int = regions[r * size + c]
		if region_count.has(reg):
			return false  # Two crowns in same region
		region_count[reg] = true
	return region_count.size() == size


# ---------------------------------------------------------------------------
# Crown solution generation
# ---------------------------------------------------------------------------

func test_crown_solution_valid_permutation() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var crown_cols := CrownGridGenerator._gen_crown_solution(6, rng)
	assert_eq(crown_cols.size(), 6)
	# Check all columns unique
	var seen: Dictionary = {}
	for c in crown_cols:
		assert_false(seen.has(c), "Duplicate column %d" % c)
		seen[c] = true


func test_crown_solution_no_diagonal_adjacency() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for _attempt in range(5):
		var crown_cols := CrownGridGenerator._gen_crown_solution(8, rng)
		for r in range(crown_cols.size() - 1):
			assert_ne(absi(crown_cols[r] - crown_cols[r + 1]), 1,
					"Diagonal adjacency at rows %d,%d cols %d,%d" % [r, r+1, crown_cols[r], crown_cols[r+1]])


# ---------------------------------------------------------------------------
# Region generation
# ---------------------------------------------------------------------------

func test_regions_all_cells_assigned() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var size := 6
	var crown_cols := CrownGridGenerator._gen_crown_solution(size, rng)
	if crown_cols.is_empty():
		return
	var regions := CrownGridGenerator._gen_regions(size, crown_cols, rng)
	assert_eq(regions.size(), size * size)
	for i in range(regions.size()):
		assert_true(regions[i] >= 0 and regions[i] < size,
				"Cell %d has invalid region %d" % [i, regions[i]])


func test_regions_connected() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var size := 6
	var crown_cols := CrownGridGenerator._gen_crown_solution(size, rng)
	if crown_cols.is_empty():
		return
	var regions := CrownGridGenerator._gen_regions(size, crown_cols, rng)
	if regions.is_empty():
		return
	assert_true(_verify_connectivity(size, regions))


func test_regions_one_crown_per_region() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var size := 6
	var crown_cols: Array[int] = CrownGridGenerator._gen_crown_solution(size, rng)
	if crown_cols.is_empty():
		return
	var regions := CrownGridGenerator._gen_regions(size, crown_cols, rng)
	if regions.is_empty():
		return
	assert_true(_count_crowns_per_region(size, regions, crown_cols))


# ---------------------------------------------------------------------------
# Full generation
# ---------------------------------------------------------------------------

func test_generate_easy_deterministic() -> void:
	var result1 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 42)
	var result2 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 42)
	assert_false(result1.is_empty())
	assert_false(result2.is_empty())
	if result1.is_empty() or result2.is_empty():
		return
	assert_eq(result1["size"], result2["size"])
	assert_eq(Array(result1["regions"]), Array(result2["regions"]))
	assert_eq(result1["solution"], result2["solution"])


func test_generate_easy_correct_size() -> void:
	var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 1)
	if result.is_empty():
		return
	assert_eq(result["size"], 6)


func test_generate_medium_correct_size() -> void:
	var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_MEDIUM, 2)
	assert_false(result.is_empty(), "Generation must succeed for TIER_MEDIUM seed 2")
	if result.is_empty():
		return
	assert_eq(result["size"], 7)
	assert_between(result["rank"], CrownGridSolver.RANK_COMBINED, CrownGridSolver.RANK_LOCKED)


func test_grading_groups_eliminations_and_counts_the_final_run() -> void:
	# Two original Hard boards with no one- or two-cell regions. The first
	# has several opening eliminations but no further decision after that.
	var opening := CrownGridGenerator.generate(2, 3, Callable(), 2)
	var spread := CrownGridGenerator.generate(2, 5, Callable(), 2)
	var a := CrownGridSolver.analyze_difficulty_detailed(8, opening.regions)
	var b := CrownGridSolver.analyze_difficulty_detailed(8, spread.regions)
	assert_eq(a.rank, b.rank)
	assert_eq(Array(a.phases), [0])
	assert_eq(a.final_run, 8)
	assert_eq(Array(b.phases), [0, 1, 4])
	assert_eq(b.final_run, 4)


func test_whole_solve_selection_improves_front_loaded_boards() -> void:
	for sample in [[0, 1, 2], [2, 3, 2], [3, 8, 3], [4, 5, 4]]:
		var tier: int = sample[0]
		var puzzle_seed: int = sample[1]
		var old := CrownGridGenerator.generate(tier, puzzle_seed, Callable(), 2)
		var current := CrownGridGenerator.generate(tier, puzzle_seed)
		assert_false(current.is_empty())
		if current.is_empty():
			continue
		var before := CrownGridSolver.analyze_difficulty_detailed(old.size, old.regions)
		var after := CrownGridSolver.analyze_difficulty_detailed(current.size, current.regions)
		var label := "Tier %d, seed %d" % [tier, puzzle_seed]
		assert_gte(after.phases.size(), sample[2], label)
		assert_lte(after.final_run, 4, label)
		assert_lt(after.final_run, before.final_run, label)


func test_generate_returns_empty_on_cancellation() -> void:
	var cancel_ref := [true]  # Cancel immediately
	var result := CrownGridGenerator.generate(
		CrownGridGenerator.TIER_EASY, 5, func() -> bool: return cancel_ref[0])
	assert_true(result.is_empty())


func test_generate_solution_valid() -> void:
	var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 10)
	if result.is_empty():
		return
	var size: int = result["size"]
	var regions: PackedInt32Array = result["regions"]
	var solution: Array[int] = result["solution"]
	assert_true(CrownGridSolver.validate_solution(size, regions, solution))


func test_generate_unique_solution() -> void:
	var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 10)
	if result.is_empty():
		return
	var size: int = result["size"]
	var regions: PackedInt32Array = result["regions"]
	var count := CrownGridSolver.count_solutions(size, regions)
	assert_eq(count, 1)


func test_generate_different_seeds_may_differ() -> void:
	var r1 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 100)
	var r2 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 200)
	if r1.is_empty() or r2.is_empty():
		return
	# Different seeds should generally produce different boards
	# (not guaranteed but highly likely)
	var same := Array(r1["regions"]) == Array(r2["regions"])
	# Just check both are valid
	assert_true(CrownGridSolver.validate_solution(r1["size"], r1["regions"], r1["solution"]))
	assert_true(CrownGridSolver.validate_solution(r2["size"], r2["regions"], r2["solution"]))


# ---------------------------------------------------------------------------
# Connectivity verification helper
# ---------------------------------------------------------------------------

func test_verify_connectivity_connected_regions() -> void:
	# 4x4 with 4 column-based regions (each is 1 column = connected)
	var regions := PackedInt32Array()
	regions.resize(16)
	for r in range(4):
		for c in range(4):
			regions[r * 4 + c] = c
	assert_true(CrownGridGenerator._verify_connectivity(4, regions))


func test_verify_connectivity_disconnected_region() -> void:
	# 4x4 where region 0 has two disconnected cells
	var regions := PackedInt32Array()
	regions.resize(16)
	for i in range(16):
		regions[i] = 1  # fill all with region 1
	regions[0] = 0   # cell (0,0) = region 0
	regions[15] = 0  # cell (3,3) = region 0 — not connected to (0,0)
	assert_false(CrownGridGenerator._verify_connectivity(4, regions))


# ---------------------------------------------------------------------------
# Expert rank floor (fix 5)
# ---------------------------------------------------------------------------

func test_expert_min_rank_is_chain() -> void:
	assert_eq(
		CrownGridGenerator.TIER_MIN_RANK[CrownGridGenerator.TIER_EXPERT],
		CrownGridSolver.RANK_CHAIN,
		"Expert tier must require at least one Rank-4 (forcing chain) step"
	)


# ---------------------------------------------------------------------------
# Generator cancel_check passes through to solver (fix 4)
# ---------------------------------------------------------------------------

func test_generate_cancels_during_solution_count() -> void:
	# Cancel only after outer loop starts (allow crown+region gen to proceed)
	var call_count := [0]
	var result := CrownGridGenerator.generate(
		CrownGridGenerator.TIER_EASY, 42,
		func() -> bool:
			call_count[0] += 1
			return call_count[0] > 3  # Cancel after a few checks
	)
	# May succeed or fail depending on timing, but must not hang
	assert_true(result is Dictionary, "generate must return a Dictionary")


# ---------------------------------------------------------------------------
# Regression: 9x9 Expert and all-tier reliable completable generation
# ---------------------------------------------------------------------------

func test_generate_expert_9x9_succeeds_and_is_completable() -> void:
	var seeds := [1, 2, 3, 7, 42]
	for s in seeds:
		var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_EXPERT, s)
		assert_false(result.is_empty(),
				"TIER_EXPERT (9x9) generation must succeed for seed %d" % s)
		if result.is_empty():
			continue
		var size: int = result["size"]
		var regions: PackedInt32Array = result["regions"]
		var solution: Array[int] = result["solution"]
		assert_eq(size, 9, "Expert tier must generate a 9x9 board")
		assert_eq(result["rank"], CrownGridSolver.RANK_CHAIN,
				"Expert tier must require at least one Rank-4 step (seed %d)" % s)
		assert_true(_verify_connectivity(size, regions),
				"All 9 regions must be orthogonally connected (seed %d)" % s)
		assert_true(_count_crowns_per_region(size, regions, solution),
				"Solution must place exactly one crown per region (seed %d)" % s)
		assert_true(CrownGridSolver.validate_solution(size, regions, solution),
				"Solution must satisfy all Crown Grid rules (seed %d)" % s)
		assert_eq(CrownGridSolver.count_solutions(size, regions), 1,
				"Generated 9x9 puzzle must have a unique solution (seed %d)" % s)
		assert_eq(CrownGridSolver.analyze_difficulty(size, regions), CrownGridSolver.RANK_CHAIN,
				"Solver must solve generated 9x9 puzzle at Rank 4 without guessing (seed %d)" % s)

		# Verify completable end-to-end via CrownGridLogic (direct solution placement)
		var logic := CrownGridLogic.new()
		logic.init_new_game(size, regions, solution)
		for r in range(size):
			var c := solution[r]
			logic.tap_cell(c, r)  # Empty -> Excluded
			logic.tap_cell(c, r)  # Excluded -> Crown
		assert_true(logic.is_completed,
				"Placing solution crowns must complete the 9x9 puzzle (seed %d)" % s)

	# Verify end-to-end completability purely through hints on seed 1
	var hint_puzzle := CrownGridGenerator.generate(CrownGridGenerator.TIER_EXPERT, 1)
	assert_false(hint_puzzle.is_empty(), "Seed 1 Expert puzzle must generate for hint test")
	if not hint_puzzle.is_empty():
		var hint_logic := CrownGridLogic.new()
		hint_logic.init_new_game(
				hint_puzzle["size"], hint_puzzle["regions"], hint_puzzle["solution"], true)
		var adapter := CrownGridSaveAdapter.new()
		var steps := 0
		while not hint_logic.is_completed and steps < 200:
			var h := hint_logic.use_hint()
			assert_true(h.applied, "Hint must not stall on generated 9x9 puzzle (step %d)" % steps)
			if not h.applied:
				break
			if steps == 2 and not hint_logic.is_completed:
				var save_data := hint_logic.serialize()
				save_data["tier"] = CrownGridGenerator.TIER_EXPERT
				assert_true(adapter._can_resume_from(save_data),
						"Mid-game save of generated 9x9 puzzle must pass CrownGridSaveAdapter validation")
			steps += 1
		assert_true(hint_logic.is_completed,
				"Repeated use_hint() must complete a generated 9x9 Expert puzzle")


func test_generate_expert_9x9_deterministic() -> void:
	var r1 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EXPERT, 42)
	var r2 := CrownGridGenerator.generate(CrownGridGenerator.TIER_EXPERT, 42)
	assert_false(r1.is_empty(), "First Expert seed 42 generation must succeed")
	assert_false(r2.is_empty(), "Second Expert seed 42 generation must succeed")
	if r1.is_empty() or r2.is_empty():
		return
	assert_eq(r1["size"], r2["size"])
	assert_eq(Array(r1["regions"]), Array(r2["regions"]))
	assert_eq(r1["solution"], r2["solution"])
	assert_eq(r1["rank"], r2["rank"])


func test_generate_all_tiers_succeed_and_match_spec() -> void:
	var tier_specs := [
		[CrownGridGenerator.TIER_EASY, 6, CrownGridSolver.RANK_COMBINED, CrownGridSolver.RANK_COMBINED],
		[CrownGridGenerator.TIER_MEDIUM, 7, CrownGridSolver.RANK_COMBINED, CrownGridSolver.RANK_LOCKED],
		[CrownGridGenerator.TIER_HARD, 8, CrownGridSolver.RANK_LOCKED, CrownGridSolver.RANK_CHAIN],
		[CrownGridGenerator.TIER_EXPERT, 9, CrownGridSolver.RANK_CHAIN, CrownGridSolver.RANK_CHAIN],
		[CrownGridGenerator.TIER_MASTER, 10, CrownGridSolver.RANK_CHAIN, CrownGridSolver.RANK_CHAIN],
	]
	for spec in tier_specs:
		var tier: int = spec[0]
		var expected_size: int = spec[1]
		for s in [1, 2, 3]:
			var res := CrownGridGenerator.generate(tier, s)
			assert_false(res.is_empty(),
					"Generation must succeed for tier %d seed %d" % [tier, s])
			if res.is_empty():
				continue
			assert_eq(res["size"], expected_size,
					"Size mismatch for tier %d seed %d" % [tier, s])
			assert_between(res["rank"], spec[2], spec[3],
					"Rank mismatch for tier %d seed %d" % [tier, s])
			var analysis := CrownGridSolver.analyze_difficulty_detailed(expected_size, res.regions)
			assert_eq(analysis.rank, res.rank)
			assert_gte(analysis.phases.size(), 2, "Opening alone cannot solve tier %d seed %d" % [tier, s])
			for region in expected_size:
				assert_gte(res.regions.count(region), 2, "Free crown on tier %d seed %d" % [tier, s])
			assert_true(_verify_connectivity(expected_size, res["regions"]),
					"Regions must be connected for tier %d seed %d" % [tier, s])
			assert_true(CrownGridSolver.validate_solution(expected_size, res["regions"], res["solution"]),
					"Solution must be valid for tier %d seed %d" % [tier, s])
			assert_eq(CrownGridSolver.count_solutions(expected_size, res["regions"]), 1,
					"Solution must be unique for tier %d seed %d" % [tier, s])
			if tier == CrownGridGenerator.TIER_MASTER:
				assert_gte(analysis.chains, 2)
				assert_lt(analysis.first_chain_at, 5)


func test_master_is_repeatable_and_solvable_by_hints_alone() -> void:
	var puzzle := CrownGridGenerator.generate(CrownGridGenerator.TIER_MASTER, 6)
	assert_false(puzzle.is_empty())
	if puzzle.is_empty():
		return
	assert_eq(CrownGridGenerator.generate(CrownGridGenerator.TIER_MASTER, 6), puzzle)
	var game := CrownGridLogic.new()
	game.init_new_game(puzzle.size, puzzle.regions, puzzle.solution, true)
	for i in game.size * game.size:
		var hint := game.use_hint()
		if not hint.applied or hint.reason.is_empty():
			fail_test("Master hint stalled at step %d" % i)
			break
		if hint.game_won:
			break
	assert_true(game.is_completed)
	assert_eq(game.cells.count(CrownGridLogic.CELL_CROWN), 10)
	assert_true(game.get_violations().is_empty())


func test_master_stops_during_generation() -> void:
	var checks := [0]
	var result := CrownGridGenerator.generate(CrownGridGenerator.TIER_MASTER, 42, func() -> bool:
		checks[0] += 1
		return checks[0] >= 20
	)
	assert_true(result.is_empty())
	assert_gte(checks[0], 20)


func test_generate_expert_respects_cancellation() -> void:
	var result := CrownGridGenerator.generate(
			CrownGridGenerator.TIER_EXPERT, 99, func() -> bool: return true)
	assert_true(result.is_empty(), "Immediate cancellation on Expert tier must return {}")

	var checks := [0]
	var result_mid := CrownGridGenerator.generate(
			CrownGridGenerator.TIER_EXPERT, 99,
			func() -> bool:
				checks[0] += 1
				return checks[0] > 5)
	assert_true(result_mid.is_empty(),
			"Mid-generation cancellation on Expert tier must return {} promptly")

