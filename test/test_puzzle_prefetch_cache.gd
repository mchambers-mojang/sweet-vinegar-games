extends GutTest

## Tests for PuzzlePrefetchCache, async Aquarium & Charge Grid generation,
## menu prefetch hooks, forced-seed bypass, and post-win cache warming.

const ROOT := "user://test_prefetch/"
const ReplayStore := preload("res://scripts/autoload/replay_system.gd")
const SaveStore := preload("res://scripts/autoload/game_save_manager.gd")
const StatsStore := preload("res://scripts/autoload/game_stats_manager.gd")

var _orig_save_path: String
var _orig_stats_path: String
var _orig_settings_path: String
var _orig_leaderboard: bool
var _replay: Node


func before_each() -> void:
	PuzzlePrefetchCache.clear()
	_orig_save_path = GameSaveManager.save_path
	_orig_stats_path = GameStatsManager.save_path
	_orig_settings_path = PlatformSettings.save_path
	_orig_leaderboard = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	PlatformSettings.save_path = ROOT + "settings.cfg"
	GameSaveManager.clear_all()
	GameStatsManager.clear_all()
	_replay = ReplayStore.new()
	_replay.active_replay_path = ROOT + "active.json"
	_replay.replays_dir = ROOT
	_replay.index_path = ROOT + "index.json"
	_replay.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replay)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	SceneTransition.cancel_transition()
	PlayerIdentity.leaderboard_data_enabled = _orig_leaderboard
	GameSaveManager.clear_all()
	GameStatsManager.clear_all()
	GameSaveManager.save_path = _orig_save_path
	GameStatsManager.save_path = _orig_stats_path
	PlatformSettings.save_path = _orig_settings_path
	GameStatsManager._load_all()
	var dir := DirAccess.open(ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(ROOT + filename)
		DirAccess.remove_absolute(ROOT)


func _mount_screen(scene_path: String) -> GameScreen:
	var screen := (load(scene_path) as PackedScene).instantiate() as GameScreen
	screen._recorder = _replay
	screen._storage = _replay
	screen._suppress_auto_resume = true
	add_child_autofree(screen)
	return screen


# ---------------------------------------------------------------------------
# PuzzlePrefetchCache unit tests
# ---------------------------------------------------------------------------

func test_prefetch_hit_and_single_use_consumption() -> void:
	var key := PuzzlePrefetchCache.make_key("demo", 5)
	assert_eq(key, "demo:5:0")

	PuzzlePrefetchCache.prefetch(key, 777, func(_is_cancelled: Callable) -> Dictionary:
		return {"board": [1, 2, 3]}
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)
	assert_true(PuzzlePrefetchCache.has_ready(key))
	assert_eq(PuzzlePrefetchCache.active_key(), key)

	# Mismatched key misses without consuming the cached entry.
	assert_eq(PuzzlePrefetchCache.take("demo:7:0"), {})
	assert_true(PuzzlePrefetchCache.has_ready(key))

	# Matching key pops and returns seed + result.
	var entry := PuzzlePrefetchCache.take(key)
	assert_eq(entry.get("seed", 0), 777)
	assert_eq(entry.get("result", {}), {"board": [1, 2, 3]})

	# Entry is consumed — a second take() returns {}.
	assert_eq(PuzzlePrefetchCache.take(key), {})
	assert_false(PuzzlePrefetchCache.has_ready(key))
	assert_eq(PuzzlePrefetchCache.active_key(), "")


func test_prefetch_ignores_duplicate_for_cached_or_running_key() -> void:
	var key := "demo:5:0"
	var calls := {"first": 0, "second": 0}
	var mutex := Mutex.new()

	PuzzlePrefetchCache.prefetch(key, 101, func(_c: Callable) -> Dictionary:
		mutex.lock()
		calls["first"] += 1
		mutex.unlock()
		return {"v": 1}
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)

	# Already cached for key -> no-op.
	PuzzlePrefetchCache.prefetch(key, 202, func(_c: Callable) -> Dictionary:
		mutex.lock()
		calls["second"] += 1
		mutex.unlock()
		return {"v": 2}
	)
	await wait_process_frames(2)
	var hit := PuzzlePrefetchCache.take(key)
	assert_eq(hit.get("seed", 0), 101)
	assert_eq(hit.get("result", {}), {"v": 1})
	assert_eq(calls["first"], 1)
	assert_eq(calls["second"], 0)

	# Still generating for key -> duplicate prefetch is a no-op and take() returns {} without cancelling.
	var slow_key := "demo:slow:0"
	var gate := {"started": false, "release": false}
	PuzzlePrefetchCache.prefetch(slow_key, 303, func(is_cancelled: Callable) -> Dictionary:
		mutex.lock()
		gate["started"] = true
		mutex.unlock()
		var stop_at := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < stop_at and not is_cancelled.call():
			mutex.lock()
			var done: bool = gate["release"]
			mutex.unlock()
			if done:
				return {"slow": true}
			OS.delay_msec(1)
		return {}
	)
	await wait_until(func() -> bool:
		mutex.lock()
		var started: bool = gate["started"]
		mutex.unlock()
		return started
	, 2.0)
	assert_true(PuzzlePrefetchCache.is_generating(slow_key))
	assert_eq(PuzzlePrefetchCache.take(slow_key), {},
			"take() must return {} while generation is still in progress")
	assert_true(PuzzlePrefetchCache.is_generating(slow_key),
			"take() on an in-flight key must not cancel it")

	PuzzlePrefetchCache.prefetch(slow_key, 404, func(_c: Callable) -> Dictionary:
		mutex.lock()
		calls["second"] += 1
		mutex.unlock()
		return {"v": 99}
	)
	mutex.lock()
	gate["release"] = true
	mutex.unlock()
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(slow_key), 3.0)
	var slow_hit := PuzzlePrefetchCache.take(slow_key)
	assert_eq(slow_hit.get("seed", 0), 303)
	assert_eq(slow_hit.get("result", {}), {"slow": true})
	assert_eq(calls["second"], 0)


func test_switching_keys_cancels_prior_worker_and_invalidates_old_entry() -> void:
	var worker_started := {"value": false}
	var observed_cancel := {"value": false}
	var mutex := Mutex.new()

	PuzzlePrefetchCache.prefetch("mode:a:0", 111, func(is_cancelled: Callable) -> Dictionary:
		mutex.lock()
		worker_started["value"] = true
		mutex.unlock()
		var stop_at := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < stop_at:
			if is_cancelled.call():
				mutex.lock()
				observed_cancel["value"] = true
				mutex.unlock()
				return {}
			OS.delay_msec(1)
		return {"stale": true}
	)
	await wait_until(func() -> bool:
		mutex.lock()
		var started: bool = worker_started["value"]
		mutex.unlock()
		return started
	, 2.0)

	var start_ms := Time.get_ticks_msec()
	PuzzlePrefetchCache.prefetch("mode:b:0", 222, func(_c: Callable) -> Dictionary:
		return {"fresh": "b"}
	)
	var switch_ms := Time.get_ticks_msec() - start_ms
	assert_lt(switch_ms, 500, "switching prefetch key must cancel prior worker promptly")
	mutex.lock()
	var cancelled: bool = observed_cancel["value"]
	mutex.unlock()
	assert_true(cancelled, "prior worker must observe cooperative cancellation")

	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready("mode:b:0"), 3.0)
	assert_eq(PuzzlePrefetchCache.take("mode:a:0"), {})

	# Switching again while mode:b:0 is ready invalidates mode:b:0.
	PuzzlePrefetchCache.prefetch("mode:c:0", 333, func(_c: Callable) -> Dictionary:
		return {"fresh": "c"}
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready("mode:c:0"), 3.0)
	assert_eq(PuzzlePrefetchCache.take("mode:b:0"), {})
	assert_eq(PuzzlePrefetchCache.take("mode:c:0"), {"seed": 333, "result": {"fresh": "c"}})


func test_empty_or_null_results_are_not_cached_and_cancel_clears_slot() -> void:
	PuzzlePrefetchCache.prefetch("fail:dict:0", 10, func(_c: Callable) -> Dictionary:
		return {}
	)
	await wait_until(func() -> bool: return not PuzzlePrefetchCache.is_generating(), 3.0)
	assert_false(PuzzlePrefetchCache.has_ready("fail:dict:0"))
	assert_eq(PuzzlePrefetchCache.take("fail:dict:0"), {})

	PuzzlePrefetchCache.prefetch("fail:null:0", 11, func(_c: Callable) -> Variant:
		return null
	)
	await wait_until(func() -> bool: return not PuzzlePrefetchCache.is_generating(), 3.0)
	assert_false(PuzzlePrefetchCache.has_ready("fail:null:0"))
	assert_eq(PuzzlePrefetchCache.take("fail:null:0"), {})

	PuzzlePrefetchCache.prefetch("ready:clear:0", 12, func(_c: Callable) -> Dictionary:
		return {"ok": true}
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready("ready:clear:0"), 3.0)
	PuzzlePrefetchCache.clear()
	assert_false(PuzzlePrefetchCache.has_ready("ready:clear:0"))
	assert_eq(PuzzlePrefetchCache.take("ready:clear:0"), {})


func test_play_keeps_unfinished_menu_work_and_its_seed_after_menu_exits() -> void:
	var menu := (load(Scenes.AKARI_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var n := menu._get_current_option_value()
	var key := PuzzlePrefetchCache.make_key("akari", n)
	var puzzle := AkariGenerator.generate(n, 717)
	var release := Semaphore.new()
	PuzzlePrefetchCache.clear()
	PuzzlePrefetchCache.prefetch(key, 717, func(cancelled: Callable) -> AkariPuzzle:
		while not cancelled.call():
			if release.try_wait():
				return puzzle
			OS.delay_msec(1)
		return null
	)
	var screen := _mount_screen(Scenes.AKARI_GAME)
	screen.launch(menu._build_launch_params(n))
	menu.queue_free()
	await wait_process_frames(2)
	assert_true(screen._generator.is_running())
	assert_false(screen._is_initialized())
	assert_false(PuzzlePrefetchCache.is_generating(key))
	release.post()
	await wait_until(screen._is_initialized, 3.0)
	assert_true(screen._is_initialized())
	if screen._is_initialized():
		assert_same(screen.logic.puzzle, puzzle)
		assert_eq(screen.random_seed, 717)
		assert_eq(GameStatsManager.get_counter("akari", "games_started"), 1)


func test_superseding_a_claimed_worker_cannot_overwrite_the_new_puzzle() -> void:
	var screen := _mount_screen(Scenes.AKARI_GAME)
	PuzzlePrefetchCache.prefetch("akari:5:0", 700, func(cancelled: Callable) -> AkariPuzzle:
		while not cancelled.call():
			OS.delay_msec(1)
		return null
	)
	screen.start_new_game(5)
	screen.start_new_game(7, 0)
	await wait_until(screen._is_initialized, 3.0)
	assert_true(screen._is_initialized())
	if screen._is_initialized():
		assert_eq(screen.logic.puzzle.size, 7)
		assert_eq(screen.random_seed, 0)
		assert_eq(GameStatsManager.get_counter("akari", "games_started"), 1)


func test_failed_handoff_retries_without_consuming_the_next_menu_job() -> void:
	var release := Semaphore.new()
	PuzzlePrefetchCache.prefetch("akari:5:0", 222, func(cancelled: Callable) -> AkariPuzzle:
		while not cancelled.call() and not release.try_wait():
			OS.delay_msec(1)
		return null
	)
	var screen := _mount_screen(Scenes.AKARI_GAME)
	screen.start_new_game(5)
	PuzzlePrefetchCache.prefetch("other:7:0", 333, func(_cancelled: Callable) -> Dictionary:
		return {"board": 7}
	)
	release.post()
	await wait_until(screen._is_initialized, 3.0)
	assert_true(screen._is_initialized())
	if screen._is_initialized():
		assert_eq(screen.logic.puzzle.size, 5)
		assert_eq(GameStatsManager.get_counter("akari", "games_started"), 1)
	assert_eq(PuzzlePrefetchCache.take("other:7:0"), {"seed": 333, "result": {"board": 7}})


func test_return_to_menu_rewarms_the_selection_after_settings() -> void:
	var menu := (load(Scenes.AKARI_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%SizeButton").get_child(4).pressed.emit()
	remove_child(menu)
	PuzzlePrefetchCache.clear()
	add_child(menu)
	assert_eq(PuzzlePrefetchCache.active_key(), "akari:13:0")


# ---------------------------------------------------------------------------
# Aquarium async generation, cancellation, prefetch, and post-win warming
# ---------------------------------------------------------------------------

func test_aquarium_generator_cancels_cooperatively_and_preserves_two_arg_api() -> void:
	var cancelled := AquariumGenerator.generate(9, 42, func() -> bool: return true)
	assert_true(cancelled.is_empty(), "pre-cancelled AquariumGenerator.generate must return {}")

	var puzzle := AquariumGenerator.generate(5, 42)
	assert_eq(int(puzzle.get("size", 0)), 5)
	assert_eq(puzzle, AquariumGenerator.generate(5, 42))


func test_aquarium_screen_async_miss_prefetch_hit_forced_seed_bypass_and_cancel() -> void:
	var screen := _mount_screen(Scenes.AQUARIUM_GAME)

	# 1. Cache miss runs asynchronously on _async_gen.
	screen.start_new_game(5)
	assert_true(screen._async_gen.is_running() or screen._is_initialized())
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_true(screen._is_initialized())
	assert_false(screen._async_gen.is_running())
	assert_eq(screen.logic.size, 5)

	# 2. Warmed cache entry is bypassed when explicit preset_seed is provided.
	var key := PuzzlePrefetchCache.make_key("aquarium", 5)
	var cached_seed := 88801
	var cached_board := AquariumGenerator.generate(5, cached_seed)
	PuzzlePrefetchCache.prefetch(key, cached_seed, func(_c: Callable) -> Dictionary:
		return cached_board
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)

	screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_eq(screen.random_seed, 42, "explicit preset_seed must bypass prefetch cache")
	assert_eq(screen.logic.board_state(), AquariumGenerator.generate(5, 42))
	assert_true(PuzzlePrefetchCache.has_ready(key), "forced seed must leave cached entry untouched")

	# 3. Normal start_new_game consumes the cached puzzle synchronously without spawning _async_gen.
	screen.start_new_game(5)
	assert_true(screen._is_initialized(), "cache hit must initialize Aquarium immediately")
	assert_false(screen._async_gen.is_running(), "cache hit must skip async worker")
	assert_eq(screen.random_seed, cached_seed)
	assert_eq(screen.logic.board_state(), cached_board)
	assert_false(PuzzlePrefetchCache.has_ready(key), "cache entry must be consumed")

	# 4. Back navigation cancels in-flight async generation cleanly.
	screen.start_new_game(11)
	screen._on_back()
	SceneTransition.cancel_transition()
	assert_false(screen._async_gen.is_running(), "_on_back must cancel and join Aquarium worker")


func test_aquarium_win_warms_prefetch_for_play_again() -> void:
	var screen := _mount_screen(Scenes.AQUARIUM_GAME)
	screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_false(PuzzlePrefetchCache.has_ready())

	var solution := AquariumSolver.solve(screen.logic)[0]
	for tank in solution.size():
		if solution[tank] < screen.logic.levels[tank]:
			screen.board.cell_tapped.emit(screen.logic.tanks.find(tank, solution[tank] * 5))
	assert_true(screen.logic.is_completed)

	var key := PuzzlePrefetchCache.make_key("aquarium", 5)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key),
			"winning Aquarium must warm PuzzlePrefetchCache for the same size")


# ---------------------------------------------------------------------------
# Charge Grid async generation, cancellation, prefetch, and post-win warming
# ---------------------------------------------------------------------------

func test_charge_grid_generator_cancels_cooperatively_and_preserves_two_arg_api() -> void:
	var cancelled := ChargeGridGenerator.generate(2, 42, func() -> bool: return true)
	assert_null(cancelled, "pre-cancelled ChargeGridGenerator.generate must return null")

	var model := ChargeGridGenerator.generate(0, 42)
	assert_not_null(model)
	assert_eq(model.initial, ChargeGridGenerator.generate(0, 42).initial)


func test_charge_grid_screen_async_miss_prefetch_hit_forced_seed_bypass_and_win_warm() -> void:
	var screen := _mount_screen(Scenes.CHARGE_GRID_GAME)

	# 1. Cache miss generates asynchronously.
	screen.start_new_game(0)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_true(screen._is_initialized())
	assert_false(screen._async_gen.is_running())

	# 2. Explicit preset_seed bypasses warmed cache entry (including seed 0).
	var key := PuzzlePrefetchCache.make_key("charge_grid", 0)
	var cached_seed := 88802
	var cached_logic := ChargeGridGenerator.generate(0, cached_seed)
	PuzzlePrefetchCache.prefetch(key, cached_seed, func(_c: Callable) -> ChargeGridLogic:
		return cached_logic
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)

	screen.start_new_game(0, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_eq(screen.random_seed, 0, "explicit preset_seed=0 must bypass prefetch cache")
	assert_eq(screen.logic.initial, ChargeGridGenerator.generate(0, 0).initial)
	assert_true(PuzzlePrefetchCache.has_ready(key), "forced seed must not consume cache")

	# 3. Normal start_new_game consumes warmed entry immediately.
	screen.start_new_game(0)
	assert_true(screen._is_initialized(), "cache hit must initialize Charge Grid immediately")
	assert_false(screen._async_gen.is_running())
	assert_eq(screen.random_seed, cached_seed)
	assert_eq(screen.logic.initial, cached_logic.initial)
	assert_false(PuzzlePrefetchCache.has_ready(key))

	# 4. Winning warms prefetch for the same tier.
	for step in screen.logic.route:
		screen._on_move(step.x, step.y)
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key),
			"winning Charge Grid must warm PuzzlePrefetchCache for the same tier")


# ---------------------------------------------------------------------------
# Flagship async games: Akari, Crown Grid (Classic + Double), Eclipse, Number Path
# ---------------------------------------------------------------------------

func _check_graded_code(screen: GameScreen) -> void:
	var saved := screen._save_adapter.restore_if_resumable()
	var code := PuzzleCode.from_state(screen._get_game_id(), saved)
	assert_not_null(code)
	if not code:
		return
	assert_eq(code.generator_version, 2, code.entry.id)
	var params := code.entry.menu_config.build_launch_params(code.option)
	assert_eq(PuzzleCode.example(code.entry, params).generator_version, code.generator_version)
	var practice := _mount_screen(code.entry.menu_config.game_scene_path)
	practice.launch_practice(PuzzleCode.parse(code.text()), Scenes.GAME_PICKER)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice._get_initial_state(), screen._get_initial_state(), code.text())
	assert_eq(PuzzleCode.from_state(code.entry.id, practice._serialize_state()).text(), code.text())


func test_akari_crown_eclipse_and_number_path_consume_prefetch_and_bypass_forced_seed() -> void:
	# --- Akari ---
	var akari := _mount_screen(Scenes.AKARI_GAME)
	var akari_key := PuzzlePrefetchCache.make_key("akari", 5)
	var akari_seed := 88811
	var akari_puzzle := AkariGenerator.generate(5, akari_seed)
	PuzzlePrefetchCache.prefetch(akari_key, akari_seed, func(_c: Callable) -> AkariPuzzle:
		return akari_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(akari_key), 3.0)
	akari.start_new_game(5, 0)
	await wait_until(func() -> bool: return akari._is_initialized(), 5.0)
	assert_eq(akari.random_seed, 0, "Akari forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(akari_key))
	akari.start_new_game(5)
	assert_true(akari._is_initialized(), "Akari cache hit must initialize immediately")
	assert_eq(akari.random_seed, akari_seed)
	assert_false(PuzzlePrefetchCache.has_ready(akari_key))
	await _check_graded_code(akari)

	# --- Crown Grid (Classic & Double keyed separately) ---
	var crown := _mount_screen(Scenes.CROWN_GRID_GAME)
	var double_key := PuzzlePrefetchCache.make_key("crown_grid", 0, CrownGridLogic.RULE_DOUBLE)
	var double_seed := 88812
	var double_puzzle := DoubleCrownGenerator.generate(0, double_seed)
	PuzzlePrefetchCache.prefetch(double_key, double_seed, func(_c: Callable) -> Dictionary:
		return double_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(double_key), 3.0)
	# Launching Classic Easy with forced_seed bypasses cache; Double cache stays intact.
	crown.start_new_game(0, CrownGridLogic.RULE_CLASSIC, 42)
	await wait_until(func() -> bool: return crown._is_initialized(), 5.0)
	assert_eq(crown.random_seed, 42)
	assert_true(PuzzlePrefetchCache.has_ready(double_key),
			"Classic forced_seed must not consume Double Crown prefetch")
	# Launching Double Easy without forced_seed consumes Double Crown cache immediately.
	crown.start_new_game(0, CrownGridLogic.RULE_DOUBLE)
	assert_true(crown._is_initialized(), "Double Crown cache hit must initialize immediately")
	assert_false(crown._async_gen.is_running())
	assert_eq(crown.random_seed, double_seed)
	assert_eq(crown.logic.regions, double_puzzle["regions"])
	assert_eq(crown.puzzle_code().text(), "CROWNGRID-0D2-88812")
	assert_false(PuzzlePrefetchCache.has_ready(double_key))

	# --- Eclipse Grid ---
	var eclipse := _mount_screen(Scenes.ECLIPSE_GRID_GAME)
	var eclipse_key := PuzzlePrefetchCache.make_key("eclipse_grid", 4)
	var eclipse_seed := 88813
	var eclipse_puzzle := EclipseGridGenerator.generate(4, eclipse_seed)
	PuzzlePrefetchCache.prefetch(eclipse_key, eclipse_seed, func(_c: Callable) -> Dictionary:
		return eclipse_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(eclipse_key), 3.0)
	eclipse.launch_new_game(4, 7)
	await wait_until(func() -> bool: return eclipse._is_initialized(), 5.0)
	assert_eq(eclipse.random_seed, 7, "Eclipse forced_seed must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(eclipse_key))
	var eclipse_params := LaunchParams.new()
	eclipse_params.option_value = 4
	eclipse.launch(eclipse_params)
	assert_true(eclipse._is_initialized(), "Eclipse cache hit must initialize immediately")
	assert_false(eclipse._async_gen.is_running())
	assert_eq(eclipse.random_seed, eclipse_seed)
	assert_false(PuzzlePrefetchCache.has_ready(eclipse_key))
	await _check_graded_code(eclipse)

	# --- Number Path ---
	var np := _mount_screen(Scenes.NUMBER_PATH_GAME)
	var np_key := PuzzlePrefetchCache.make_key("number_path", NumberPathLogic.TIER_EASY)
	var np_seed := 100
	var np_puzzle := NumberPathGenerator.generate(NumberPathLogic.TIER_EASY, np_seed)
	np_puzzle["_used_seed"] = np_seed
	PuzzlePrefetchCache.prefetch(np_key, np_seed, func(_c: Callable) -> Dictionary:
		return np_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(np_key), 3.0)
	np.start_new_game(NumberPathLogic.TIER_EASY, 42)
	await wait_until(func() -> bool: return np._is_initialized(), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(np_key),
			"Number Path forced_seed must leave cached entry untouched")
	np.start_new_game(NumberPathLogic.TIER_EASY)
	assert_true(np._is_initialized(), "Number Path cache hit must initialize immediately")
	assert_false(np._async_gen.is_running())
	assert_eq(np.random_seed, np_seed)
	assert_false(PuzzlePrefetchCache.has_ready(np_key))
	await _check_graded_code(np)


# ---------------------------------------------------------------------------
# Menu opt-in prefetch hook & mode switching
# ---------------------------------------------------------------------------

func test_game_menu_prefetch_is_opt_in_and_tracks_mode_switches() -> void:
	# Base GameMenu / non-opted-in menus must never spawn stray prefetch threads.
	var bare_menu := GameMenu.new()
	add_child_autofree(bare_menu)
	await wait_process_frames(1)
	assert_eq(PuzzlePrefetchCache.active_key(), "")
	assert_false(PuzzlePrefetchCache.is_generating())

	# AquariumMenu warms default size on ready and switches on option change.
	var aq_menu := (load(Scenes.AQUARIUM_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(aq_menu)
	var default_key := PuzzlePrefetchCache.make_key("aquarium", aq_menu._get_current_option_value())
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(default_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(default_key))

	var sizes := aq_menu.get_node("%SizeButton") as MenuChoices
	sizes.get_child(1).pressed.emit()
	var second_key := PuzzlePrefetchCache.make_key("aquarium", 7)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(second_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(second_key))
	assert_false(PuzzlePrefetchCache.has_ready(default_key))

	# CrownGridMenu keys Classic and Double Crown separately.
	var cg_menu := (load(Scenes.CROWN_GRID_MENU) as PackedScene).instantiate() as CrownGridMenu
	add_child_autofree(cg_menu)
	var classic_key := PuzzlePrefetchCache.make_key("crown_grid", 0, CrownGridLogic.RULE_CLASSIC)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(classic_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(classic_key))

	var mode_choices := cg_menu.get_node("%ModeButton") as MenuChoices
	mode_choices.get_child(1).pressed.emit()
	var double_key := PuzzlePrefetchCache.make_key("crown_grid", 0, CrownGridLogic.RULE_DOUBLE)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(double_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(double_key))
	assert_false(PuzzlePrefetchCache.has_ready(classic_key))

	# Verify Charge Grid, Akari, Eclipse Grid, and Number Path menus also opt in with matching keys.
	var expected_menus := {
		Scenes.CHARGE_GRID_MENU: PuzzlePrefetchCache.make_key("charge_grid", 0),
		Scenes.AKARI_MENU: PuzzlePrefetchCache.make_key("akari", 5),
		Scenes.ECLIPSE_GRID_MENU: PuzzlePrefetchCache.make_key("eclipse_grid", 4),
		Scenes.NUMBER_PATH_MENU: PuzzlePrefetchCache.make_key("number_path", NumberPathLogic.TIER_EASY),
	}
	for scene_path: String in expected_menus:
		PuzzlePrefetchCache.clear()
		var menu := (load(scene_path) as PackedScene).instantiate() as GameMenu
		add_child_autofree(menu)
		var expected_key: String = expected_menus[scene_path]
		await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(expected_key), 5.0)
		assert_true(PuzzlePrefetchCache.has_ready(expected_key),
				"Menu %s must warm prefetch key %s" % [scene_path, expected_key])


# ---------------------------------------------------------------------------
# Newly wired async games: Islands, Calcudoku, Bridges, Slitherlink,
# Skyscrapers, Domino Weave, and Shikaku (Standard + Shapes)
# ---------------------------------------------------------------------------

func test_islands_and_calcudoku_prefetch_forced_seed_bypass_and_win_warm() -> void:
	# --- Islands ---
	var islands := _mount_screen(Scenes.ISLANDS_GAME)
	var islands_key := PuzzlePrefetchCache.make_key("islands", 5)
	var islands_seed := 88821
	var islands_puzzle := IslandsGenerator.generate(5, islands_seed)
	PuzzlePrefetchCache.prefetch(islands_key, islands_seed, func(_c: Callable) -> IslandsPuzzle:
		return islands_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(islands_key), 3.0)

	islands.start_new_game(5, 0)
	await wait_until(func() -> bool: return islands._is_initialized(), 5.0)
	assert_eq(islands.random_seed, 0, "Islands forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(islands_key),
			"Islands forced_seed must leave cached entry untouched")

	islands.start_new_game(5)
	assert_true(islands._is_initialized(), "Islands cache hit must initialize immediately")
	assert_false(islands._generator.is_running(), "Islands cache hit must skip async worker")
	assert_eq(islands.random_seed, islands_seed)
	assert_same(islands.logic.puzzle, islands_puzzle)
	assert_false(PuzzlePrefetchCache.has_ready(islands_key))

	var islands_sol: PackedByteArray = islands.logic.puzzle.solve()
	var stroke: Array[Dictionary] = []
	for i in islands_sol.size():
		if islands_sol[i] == 1:
			stroke.append({"index": i, "from": IslandsLogic.EMPTY, "to": IslandsLogic.SEA})
	islands._on_stroke_finished(stroke)
	assert_true(islands.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(islands_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(islands_key),
			"winning Islands must warm PuzzlePrefetchCache for the same size")

	# --- Calcudoku ---
	PuzzlePrefetchCache.clear()
	var calc := _mount_screen(Scenes.CALCUDOKU_GAME)
	var calc_key := PuzzlePrefetchCache.make_key("calcudoku", 4)
	var calc_seed := 88822
	var calc_puzzle := CalcudokuGenerator.generate(4, calc_seed)
	PuzzlePrefetchCache.prefetch(calc_key, calc_seed, func(_c: Callable) -> Dictionary:
		return calc_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(calc_key), 3.0)

	calc.start_new_game(4, 0)
	await wait_until(func() -> bool: return calc._is_initialized(), 5.0)
	assert_eq(calc.random_seed, 0, "Calcudoku forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(calc_key),
			"Calcudoku forced_seed must leave cached entry untouched")

	calc.start_new_game(4)
	assert_true(calc._is_initialized(), "Calcudoku cache hit must initialize immediately")
	assert_false(calc._generator.is_running(), "Calcudoku cache hit must skip async worker")
	assert_eq(calc.random_seed, calc_seed)
	assert_eq(calc.logic.solution, calc_puzzle["solution"])
	assert_false(PuzzlePrefetchCache.has_ready(calc_key))

	for i in calc.logic.solution.size():
		calc._on_digit_entered(i, calc.logic.solution[i])
	assert_true(calc.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(calc_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(calc_key),
			"winning Calcudoku must warm PuzzlePrefetchCache for the same size")


func test_larger_menu_choices_warm_and_share_the_selected_board(sample = use_parameters([
		["harbor", 9, "9", "9C"], ["harbor", 10, "10", "10C"],
		["parcel_post", 3, "hard", "3C2"], ["parcel_post", 4, "expert", "4C2"],
		["crosslights", 4, "expert", "4D2"], ["crosslights", 5, "master", "5D2"],
		["crosslights", 5, "classic_master", "5C2"],
])) -> void:
	var entry := GameRegistry.get_entry(sample[0])
	var config := entry.menu_config
	var menu := (load(config.menu_scene_path) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var index := config.option_values.find(sample[1])
	assert_gte(index, 0)
	if index < 0:
		return
	if entry.id == "crosslights":
		var mode := menu.get_node("%ModeButton") as MenuChoices
		mode.get_child(1 if "D" in sample[3] else 0).pressed.emit()
	menu._choices.get_child(index).pressed.emit()
	var option := menu._get_current_option_value()
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], sample[2])
	var params := menu._build_launch_params(option)
	assert_eq(menu._prefetch_key, PuzzlePrefetchCache.make_key(entry.id, sample[1], params.rule_set))
	var example := PuzzleCode.example(entry, params)
	assert_eq(example.text().get_slice("-", 1), sample[3])

	var screen := _mount_screen(config.game_scene_path)
	screen.launch(params)
	await wait_until(screen._is_initialized, 15.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	var saved := screen._save_adapter.restore_if_resumable()
	var code := PuzzleCode.from_state(entry.id, saved)
	assert_not_null(code)
	if not code:
		return
	assert_eq(code.option, sample[1])
	assert_eq(code.rules, example.rules)
	assert_eq(code.generator_version, example.generator_version)
	assert_eq(screen._get_help_topic(), menu._get_help_topic())
	var replayed := _mount_screen(config.game_scene_path)
	replayed.launch_practice(PuzzleCode.parse(code.text()), Scenes.GAME_PICKER)
	await wait_until(replayed._is_initialized, 15.0)
	assert_true(replayed._is_initialized())
	if replayed._is_initialized():
		assert_eq(replayed._get_initial_state(), screen._get_initial_state(), code.text())


func test_deduction_games_prefetch_forced_seed_bypass_and_win_warm() -> void:
	var cases := [
		{
			"id": "bridges",
			"scene": Scenes.BRIDGES_GAME,
			"seed": 88823,
			"puzzle": BridgesGenerator.generate(0, 88823),
		},
		{
			"id": "slitherlink",
			"scene": Scenes.SLITHERLINK_GAME,
			"seed": 88824,
			"puzzle": SlitherlinkGenerator.generate(0, 88824),
		},
		{
			"id": "skyscrapers",
			"scene": Scenes.SKYSCRAPERS_GAME,
			"seed": 88825,
			"puzzle": SkyscrapersGenerator.generate(0, 88825),
		},
	]

	for item: Dictionary in cases:
		PuzzlePrefetchCache.clear()
		var game_id: String = item["id"]
		var cached_seed: int = item["seed"]
		var cached_puzzle: DeductionPuzzle = item["puzzle"]
		var key := PuzzlePrefetchCache.make_key(game_id, 0)
		var screen := _mount_screen(item["scene"]) as DeductionGameScreen

		PuzzlePrefetchCache.prefetch(key, cached_seed, func(_c: Callable) -> DeductionPuzzle:
			return cached_puzzle
		)
		await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)

		screen.start_new_game(0, 0)
		await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
		assert_eq(screen.random_seed, 0, "%s preset_seed=0 must bypass prefetch" % game_id)
		assert_true(PuzzlePrefetchCache.has_ready(key),
				"%s preset_seed must leave cached entry untouched" % game_id)

		screen.start_new_game(0)
		assert_true(screen._is_initialized(), "%s cache hit must initialize immediately" % game_id)
		assert_false(screen._generator.is_running(), "%s cache hit must skip async worker" % game_id)
		assert_eq(screen.random_seed, cached_seed)
		assert_same(screen.logic, cached_puzzle)
		assert_false(PuzzlePrefetchCache.has_ready(key))
		if game_id == "slitherlink":
			await _check_graded_code(screen)

		for i in screen.logic.values.size():
			if screen.logic.values[i] != screen.logic.solution[i]:
				screen.board.move_requested.emit(i, screen.logic.solution[i])
		assert_true(screen.logic.is_completed, "%s must complete on solution moves" % game_id)
		await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 5.0)
		assert_true(PuzzlePrefetchCache.has_ready(key),
				"winning %s must warm PuzzlePrefetchCache for the same tier" % game_id)


func test_perimeters_launch_resume_and_win_keep_the_mode_in_history_scores_and_replays(n = use_parameters([5, 15])) -> void:
	var screen := _mount_screen(Scenes.SHIKAKU_GAME)
	var config := GameRegistry.get_entry("shikaku").menu_config
	var params := config.build_launch_params(n)
	params.rule_set = ShikakuLogic.RULE_SET_PERIMETERS
	screen.launch(params)
	await wait_until(screen._is_initialized, 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	screen._on_hint()
	screen._on_undo()
	var save := ShikakuSaveAdapter.new()
	var data := save.restore_if_resumable()
	assert_false(data.is_empty())
	assert_string_contains(preload("res://scripts/menu/game_card.gd").save_details(data, config), "Perimeters %d×%d" % [n, n])
	assert_eq(PuzzleCode.from_state("shikaku", data).text(), "SHIKAKU-%dP-%d" % [n, screen.random_seed])
	screen.queue_free()
	await wait_process_frames(1)
	screen = _mount_screen(Scenes.SHIKAKU_GAME)
	screen.resume_game(data)
	screen._on_redo()
	assert_eq(screen.logic.placed_rects.size(), 1)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(screen.mode, 2)
	assert_eq(screen._get_help_topic(), "shikaku_perimeters")
	assert_eq(GameStatsManager.get_counter("shikaku", "started_perimeter_s%d" % n), 1)
	screen.elapsed_time = 32.5
	watch_signals(GameEvents)
	for rect in screen.logic.get_unplaced_solution_rects():
		screen._on_rectangle_placed(rect)
	assert_true(screen.logic.is_completed)
	assert_false(save.has_save())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready",
			["shikaku", "perimeter_%d" % n, 32.5, "SHIKAKU-%dP-%d" % [n, screen.random_seed]])
	assert_eq(GameStatsManager.get_counter("shikaku", "completed_perimeter_s%d" % n), 1)
	assert_eq(GameStatsManager.get_counter("shikaku", "best_perimeter_s%d" % n), 32500)
	assert_eq(GameStatsManager.get_counter("shikaku", "completed_s%d" % n), 0)
	assert_eq(GameStatsManager.get_history("shikaku").back().mode, 2)
	assert_eq(GameStatsManager.get_history("shikaku").back().grid_size, n)
	var key := "shikaku:%d:2" % n
	assert_eq(PuzzlePrefetchCache.active_key(), key)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_eq(ReplayUI.details(replay), "Perimeters · %d×%d" % [n, n])
	var player := ShikakuReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var board := player.setup_playback(initial) as ShikakuBoard
	add_child_autofree(board)
	player.reset_to_state(initial, board)
	assert_eq(board.mode, 2)
	assert_eq(board.anchors, screen.logic.anchors)
	for frame in replay.frames:
		player.apply_frame(frame, board, true)
	assert_eq(board.placed_rects, screen.logic.placed_rects)
	player.reset_to_state(initial, board)
	assert_true(board.placed_rects.is_empty())
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 5.0)
	var next := _mount_screen(Scenes.SHIKAKU_GAME)
	next.launch(params)
	assert_true(next._is_initialized(), "Play Again must be able to consume the warmed puzzle immediately")
	assert_false(PuzzlePrefetchCache.has_ready(key))
	assert_eq(next.board.mode, ShikakuLogic.RULE_SET_PERIMETERS)
	assert_eq(next.board.grid_width, n)


func test_leaving_during_large_perimeters_generation_does_not_start_a_session() -> void:
	var screen := _mount_screen(Scenes.SHIKAKU_GAME)
	screen.start_new_game(15, 15, ShikakuLogic.RULE_SET_PERIMETERS, 3)
	var worker: AsyncPuzzleGenerator = screen._async_gen
	assert_true(worker.is_running())
	screen.free()
	assert_true(worker.is_cancelled())
	assert_false(worker.is_running())
	await wait_process_frames(2)
	assert_false(GameSaveManager.has_saved_game("shikaku"))
	assert_eq(GameStatsManager.get_counter("shikaku", "games_started"), 0)


func test_domino_weave_and_shikaku_prefetch_mode_keys_forced_seed_and_win_warm() -> void:
	# --- Domino Weave ---
	var dw_script := load("res://scripts/domino_weave/domino_weave_game_screen.gd")
	var dw := _mount_screen(Scenes.DOMINO_WEAVE_GAME)
	var dw_key := PuzzlePrefetchCache.make_key("domino_weave", 8)
	var dw_built: Dictionary = dw_script._build(func() -> bool: return false, 8, 88831)
	assert_false(dw_built.is_empty(), "DominoWeave _build fixture must succeed")
	var dw_seed: int = int(dw_built["seed"])
	PuzzlePrefetchCache.prefetch(dw_key, dw_seed, func(_c: Callable) -> Dictionary:
		return dw_built
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(dw_key), 3.0)

	dw.start_new_game(8, 42)
	await wait_until(func() -> bool: return dw._is_initialized(), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(dw_key),
			"Domino Weave preset_seed must leave cached entry untouched")

	dw.start_new_game(8)
	assert_true(dw._is_initialized(), "Domino Weave cache hit must initialize immediately")
	assert_false(dw._generator.is_running(), "Domino Weave cache hit must skip async worker")
	assert_eq(dw.random_seed, dw_seed)
	assert_same(dw.logic, dw_built["model"])
	assert_false(PuzzlePrefetchCache.has_ready(dw_key))
	await _check_graded_code(dw)

	for step: Dictionary in dw.logic.steps:
		dw._on_placement(step["slot"], step["cells"])
	assert_true(dw.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(dw_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(dw_key),
			"winning Domino Weave must warm PuzzlePrefetchCache for the same tray size")

	# --- Shikaku (Standard vs Shapes keyed separately) ---
	PuzzlePrefetchCache.clear()
	var shikaku := _mount_screen(Scenes.SHIKAKU_GAME)
	var std_key := PuzzlePrefetchCache.make_key("shikaku", 5, ShikakuLogic.RULE_SET_STANDARD)
	var shapes_key := PuzzlePrefetchCache.make_key("shikaku", 5, ShikakuLogic.RULE_SET_SHAPES)
	assert_ne(std_key, shapes_key)

	var shapes_seed := 88832
	var shapes_puzzle := ShikakuGenerator.generate(5, 5, shapes_seed, ShikakuLogic.RULE_SET_SHAPES)
	PuzzlePrefetchCache.prefetch(shapes_key, shapes_seed, func(_c: Callable) -> Dictionary:
		return shapes_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(shapes_key), 3.0)

	# Standard 5x5 must never consume Shapes 5x5's slot.
	shikaku.start_new_game(5, 5, ShikakuLogic.RULE_SET_STANDARD)
	await wait_until(func() -> bool: return shikaku._is_initialized(), 5.0)
	assert_eq(shikaku.mode, ShikakuLogic.RULE_SET_STANDARD)
	assert_true(PuzzlePrefetchCache.has_ready(shapes_key),
			"Shikaku Standard must not consume Shapes prefetch slot")

	# Explicit forced_seed=0 on Shapes must bypass Shapes cache and preserve seed 0.
	shikaku.start_new_game(5, 5, ShikakuLogic.RULE_SET_SHAPES, 0)
	await wait_until(func() -> bool: return shikaku._is_initialized(), 5.0)
	assert_eq(shikaku.random_seed, 0, "Shikaku forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(shapes_key),
			"Shikaku forced_seed must leave cached entry untouched")

	# Normal Shapes 5x5 launch consumes Shapes slot synchronously.
	shikaku.start_new_game(5, 5, ShikakuLogic.RULE_SET_SHAPES)
	assert_true(shikaku._is_initialized(), "Shikaku Shapes cache hit must initialize immediately")
	assert_false(shikaku._async_gen.is_running(), "Shikaku cache hit must skip async worker")
	assert_eq(shikaku.mode, ShikakuLogic.RULE_SET_SHAPES)
	assert_eq(shikaku.random_seed, shapes_seed)
	assert_eq(shikaku.logic.anchors, shapes_puzzle["anchors"])
	assert_false(PuzzlePrefetchCache.has_ready(shapes_key))

	# Winning Shapes 5x5 warms Shapes 5x5, not Standard 5x5.
	for rect: Rect2i in shikaku.logic.solution:
		shikaku._on_rectangle_placed(rect)
	assert_true(shikaku.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(shapes_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(shapes_key),
			"winning Shikaku Shapes must warm Shapes prefetch key")
	assert_false(PuzzlePrefetchCache.has_ready(std_key),
			"winning Shikaku Shapes must not warm Standard prefetch key")


func test_newly_wired_menus_warm_matching_keys_and_cancel_inflight_on_mismatch() -> void:
	# Verify ShikakuMenu keys Standard and Shapes separately and re-warms on mode/size switch.
	PlatformSettings.set_section_value("last_mode", "shikaku", 0)  # 5x5
	var shikaku_menu := (load(Scenes.SHIKAKU_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(shikaku_menu)
	var std_key := PuzzlePrefetchCache.make_key("shikaku", 5, ShikakuLogic.RULE_SET_STANDARD)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(std_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(std_key))

	var mode_choices := shikaku_menu.get_node("%ModeButton") as MenuChoices
	mode_choices.get_child(1).pressed.emit()
	var shapes_key := PuzzlePrefetchCache.make_key("shikaku", 5, ShikakuLogic.RULE_SET_SHAPES)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(shapes_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(shapes_key))
	assert_false(PuzzlePrefetchCache.has_ready(std_key))

	var size_choices := shikaku_menu.get_node("%SizeButton") as MenuChoices
	size_choices.get_child(1).pressed.emit()
	var shapes_7_key := PuzzlePrefetchCache.make_key("shikaku", 7, ShikakuLogic.RULE_SET_SHAPES)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(shapes_7_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(shapes_7_key))
	assert_false(PuzzlePrefetchCache.has_ready(shapes_key))

	# Verify all other newly wired menus opt in with exact matching keys.
	var expected_menus := {
		Scenes.ISLANDS_MENU: PuzzlePrefetchCache.make_key("islands", 5),
		Scenes.HARBOR_MENU: PuzzlePrefetchCache.make_key("harbor", 5),
		Scenes.CALCUDOKU_MENU: PuzzlePrefetchCache.make_key("calcudoku", 4),
		Scenes.BRIDGES_MENU: PuzzlePrefetchCache.make_key("bridges", 0),
		Scenes.SLITHERLINK_MENU: PuzzlePrefetchCache.make_key("slitherlink", 0),
		Scenes.SKYSCRAPERS_MENU: PuzzlePrefetchCache.make_key("skyscrapers", 0),
		Scenes.DOMINO_WEAVE_MENU: PuzzlePrefetchCache.make_key("domino_weave", 8),
	}
	for scene_path: String in expected_menus:
		PuzzlePrefetchCache.clear()
		var menu := (load(scene_path) as PackedScene).instantiate() as GameMenu
		add_child_autofree(menu)
		var expected_key: String = expected_menus[scene_path]
		await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(expected_key), 5.0)
		assert_true(PuzzlePrefetchCache.has_ready(expected_key),
				"Menu %s must warm prefetch key %s" % [scene_path, expected_key])

	# Verify launching a game screen cancels an in-flight prefetch for a mismatched key.
	PuzzlePrefetchCache.clear()
	var mutex := Mutex.new()
	var started := {"v": false}
	var cancelled := {"v": false}
	PuzzlePrefetchCache.prefetch("other:99:0", 123, func(is_cancelled: Callable) -> Dictionary:
		mutex.lock()
		started["v"] = true
		mutex.unlock()
		var stop_at := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < stop_at:
			if is_cancelled.call():
				mutex.lock()
				cancelled["v"] = true
				mutex.unlock()
				return {}
			OS.delay_msec(1)
		return {"stale": true}
	)
	await wait_until(func() -> bool:
		mutex.lock()
		var s: bool = started["v"]
		mutex.unlock()
		return s
	, 2.0)

	var bridges := _mount_screen(Scenes.BRIDGES_GAME) as DeductionGameScreen
	bridges.start_new_game(0)
	mutex.lock()
	var was_cancelled: bool = cancelled["v"]
	mutex.unlock()
	assert_true(was_cancelled, "key-mismatch launch must cancel in-flight prefetch promptly")
	await wait_until(func() -> bool: return bridges._is_initialized(), 5.0)
	assert_true(bridges._is_initialized())


# ---------------------------------------------------------------------------
# 2b Prefetch: Tents, Minesweeper, and Sudoku (modes/sizes/variants + win warm)
# ---------------------------------------------------------------------------

func test_tents_prefetch_menu_hit_forced_seed_bypass_and_win_warm() -> void:
	# 1. Menu warms default size and updates key on size switch.
	var menu := (load(Scenes.TENTS_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var default_key := PuzzlePrefetchCache.make_key("tents", menu._get_current_option_value())
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(default_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(default_key))

	var sizes := menu.get_node("%SizeButton") as MenuChoices
	sizes.get_child(1).pressed.emit()
	var key_7 := PuzzlePrefetchCache.make_key("tents", 7)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_7), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key_7))
	assert_false(PuzzlePrefetchCache.has_ready(default_key))
	menu.queue_free()
	await wait_process_frames(1)

	# 2. Forced seed bypasses warmed cache; normal launch consumes synchronously.
	PuzzlePrefetchCache.clear()
	var screen := _mount_screen(Scenes.TENTS_GAME)
	var key_5 := PuzzlePrefetchCache.make_key("tents", 5)
	var cached_seed := 88901
	var cached_puzzle := TentsGenerator.generate(5, cached_seed)
	PuzzlePrefetchCache.prefetch(key_5, cached_seed, func(_c: Callable) -> TentsPuzzle:
		return cached_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_5), 3.0)

	screen.start_new_game(5, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_eq(screen.random_seed, 0, "Tents forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(key_5), "Forced seed must leave cached entry intact")

	screen.start_new_game(5)
	assert_true(screen._is_initialized(), "Tents cache hit must initialize immediately")
	assert_false(screen._generator.is_running())
	assert_eq(screen.random_seed, cached_seed)
	assert_eq(screen.logic.puzzle.trees, cached_puzzle.trees)
	assert_false(PuzzlePrefetchCache.has_ready(key_5))

	# 3. Winning warms prefetch for the same size.
	var sol: PackedByteArray = screen.logic.puzzle.solve()
	for i in sol.size():
		if sol[i] == 1:
			screen._on_tent_toggled(i)
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_5), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key_5),
			"Winning Tents must warm PuzzlePrefetchCache for the same size")


func test_minesweeper_prefetch_menu_hit_forced_seed_bypass_and_win_warm() -> void:
	# 1. Menu warms default size and updates key on size switch.
	var menu := (load(Scenes.MINESWEEPER_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var default_key := PuzzlePrefetchCache.make_key("minesweeper", menu._get_current_option_value())
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(default_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(default_key))

	var sizes := menu.get_node("%SizeButton") as MenuChoices
	sizes.get_child(1).pressed.emit()
	var key_9 := PuzzlePrefetchCache.make_key("minesweeper", 9)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_9), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key_9))
	assert_false(PuzzlePrefetchCache.has_ready(default_key))
	menu.queue_free()
	await wait_process_frames(1)

	# 2. Forced seed bypasses warmed cache; normal launch consumes synchronously.
	PuzzlePrefetchCache.clear()
	var screen := _mount_screen(Scenes.MINESWEEPER_GAME)
	var key_6 := PuzzlePrefetchCache.make_key("minesweeper", 6)
	var cached_seed := 88902
	var cached_puzzle := MinesweeperGenerator.generate(6, cached_seed)
	PuzzlePrefetchCache.prefetch(key_6, cached_seed, func(_c: Callable) -> MinesweeperPuzzle:
		return cached_puzzle
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_6), 3.0)

	screen.start_new_game(6, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_eq(screen.random_seed, 0, "Minesweeper forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(key_6))

	screen.start_new_game(6)
	assert_true(screen._is_initialized(), "Minesweeper cache hit must initialize immediately")
	assert_false(screen._generator.is_running())
	assert_eq(screen.random_seed, cached_seed)
	assert_eq(screen.logic.puzzle.mines, cached_puzzle.mines)
	assert_false(PuzzlePrefetchCache.has_ready(key_6))

	# 3. Winning warms prefetch for the same size.
	for i in screen.logic.puzzle.cell_count():
		if screen.logic.puzzle.mines[i] == 0 and screen.logic.cells[i] == MinesweeperLogic.HIDDEN:
			screen._on_cell_tapped(i, false)
		if screen.logic.is_completed:
			break
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key_6), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(key_6),
			"Winning Minesweeper must warm PuzzlePrefetchCache for the same size")


func test_sudoku_prefetch_menu_variants_hit_forced_seed_bypass_and_win_warm() -> void:
	# 1. Cooperative cancellation in SudokuGenerator preserves multi-arg API.
	var cancelled := SudokuGenerator.new().generate(SudokuSolver.Difficulty.HARD, 42, [], null, func() -> bool: return true)
	assert_true(cancelled.is_empty(), "Pre-cancelled SudokuGenerator.generate must return {}")

	# 2. SudokuMenu warms default difficulty and re-keys across Mini and Extra variant switches.
	var menu := (load(Scenes.SUDOKU_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var default_key := SudokuVariants.prefetch_key(menu._get_current_option_value(), SudokuVariants.STANDARD)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(default_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(default_key))

	# Switch board to Mini 6x6 -> key must always use difficulty 0 + RULE_SET_MINI.
	var mini_btn: Button = menu._board_rules.get_child(2)
	mini_btn.button_pressed = true
	var mini_key := SudokuVariants.prefetch_key(0, SudokuVariants.MINI)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(mini_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(mini_key))
	assert_false(PuzzlePrefetchCache.has_ready(default_key))

	# Switch back to Standard and toggle X diagonal extra rule -> key includes SudokuVariants.X.
	(menu._board_rules.get_child(0) as Button).button_pressed = true
	(menu._extra_rules.get_child(0) as Button).button_pressed = true
	var x_diff := mini(menu._get_current_option_value(), SudokuSolver.Difficulty.EXPERT)
	var x_key := SudokuVariants.prefetch_key(x_diff, SudokuVariants.X)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(x_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(x_key))
	menu.queue_free()
	await wait_process_frames(1)

	# 3. Screen cache hit, forced-seed bypass, variant isolation, and post-win warming.
	PuzzlePrefetchCache.clear()
	var screen := _mount_screen(Scenes.SUDOKU_GAME)
	var std_key := SudokuVariants.prefetch_key(0, SudokuVariants.STANDARD)
	var cached_seed := 88903
	var cached_std := SudokuVariants.generate_for_mode(0, SudokuVariants.STANDARD, cached_seed)
	PuzzlePrefetchCache.prefetch(std_key, cached_seed, func(_c: Callable) -> Dictionary:
		return cached_std
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(std_key), 3.0)

	# Explicit forced_seed=0 bypasses cache without consuming it.
	screen.rule_set = SudokuVariants.STANDARD
	screen.start_new_game(0, 0)
	assert_eq(screen.random_seed, 0, "Sudoku forced_seed=0 must bypass prefetch")
	assert_true(PuzzlePrefetchCache.has_ready(std_key))

	# Normal launch consumes cached Standard puzzle synchronously.
	screen.rule_set = SudokuVariants.STANDARD
	screen.start_new_game(0)
	assert_true(screen._is_initialized())
	assert_eq(screen.random_seed, cached_seed)
	assert_eq(screen.logic.puzzle, cached_std["puzzle"])
	assert_false(PuzzlePrefetchCache.has_ready(std_key))

	# Variant (X) cache hit skips async spinner and initializes immediately.
	var x_seed := 88904
	var x_easy_key := SudokuVariants.prefetch_key(0, SudokuVariants.X)
	var cached_x := SudokuVariants.generate_for_mode(0, SudokuVariants.X, x_seed)
	PuzzlePrefetchCache.prefetch(x_easy_key, x_seed, func(_c: Callable) -> Dictionary:
		return cached_x
	)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(x_easy_key), 3.0)
	screen.rule_set = SudokuVariants.X
	screen.start_new_game(0)
	assert_true(screen._is_initialized(), "Sudoku X cache hit must initialize immediately")
	assert_false(screen._async_gen.is_running())
	assert_eq(screen.random_seed, x_seed)
	assert_eq(screen.logic.puzzle, cached_x["puzzle"])
	assert_false(PuzzlePrefetchCache.has_ready(x_easy_key))

	# Winning warms prefetch for the same difficulty + rule_set (Mini 6x6 for speed).
	PuzzlePrefetchCache.clear()
	screen.rule_set = SudokuVariants.MINI
	screen.start_new_game(0, 42)
	var last_empty := -1
	for i in screen.logic.grid_cells:
		if screen.logic.current_grid[i] == 0:
			last_empty = i
	for i in screen.logic.grid_cells:
		if i != last_empty and screen.logic.current_grid[i] == 0:
			screen.logic.current_grid[i] = screen.logic.solution[i]
	screen.interaction.set_selected_index(last_empty)
	screen._on_number_pressed(screen.logic.solution[last_empty])
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(mini_key), 5.0)
	assert_true(PuzzlePrefetchCache.has_ready(mini_key),
			"Winning Sudoku Mini must warm PuzzlePrefetchCache for Mini 6x6")
