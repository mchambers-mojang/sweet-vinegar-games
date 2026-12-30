extends GutTest


func before_each() -> void:
	GameRegistry.begin_hub_visit()


func after_each() -> void:
	GameRegistry.begin_hub_visit()


func test_codes_round_trip_game_settings_without_using_the_current_menu() -> void:
	for sample in [
		["pipes", {"size": 4, "random_seed": 0}, "PIPES-4C-0"],
		["pipes", {"size": 6, "rule_set": 1, "random_seed": 42}, "PIPES-6W-42"],
		["pipes", {"size": 8, "rule_set": 2, "random_seed": 42}, "PIPES-8S-42"],
		["eclipse_grid", {"size": 8, "seed": 123}, "ECLIPSEGRID-8C-123"],
		["crosslights", {"tier": 3, "rule_set": 0, "generator_version": 2, "random_seed": 1}, "CROSSLIGHTS-3C2-1"],
		["crosslights", {"tier": 2, "rule_set": 1, "generator_version": 2, "random_seed": 1}, "CROSSLIGHTS-2D2-1"],
		["shikaku", {"width": 5, "mode": 1, "random_seed": 88}, "SHIKAKU-5S-88"],
		["shikaku", {"width": 5, "mode": 2, "random_seed": 0}, "SHIKAKU-5P-0"],
		["shikaku", {"width": 7, "mode": 2, "random_seed": 42}, "SHIKAKU-7P-42"],
		["shikaku", {"width": 8, "mode": 2, "random_seed": 42}, "SHIKAKU-8P-42"],
		["shikaku", {"width": 10, "mode": 2, "random_seed": 42}, "SHIKAKU-10P-42"],
		["shikaku", {"width": 12, "mode": 2, "random_seed": 42}, "SHIKAKU-12P-42"],
		["shikaku", {"width": 15, "mode": 2, "random_seed": 42}, "SHIKAKU-15P-42"],
		["crown_grid", {"tier": 2, "rule_set": 1, "random_seed": 73}, "CROWNGRID-2D-73"],
		["crown_grid", {"tier": 1, "generator_version": 2, "random_seed": 0}, "CROWNGRID-1C2-0"],
		["crown_grid", {"tier": 4, "generator_version": 3, "random_seed": 5}, "CROWNGRID-4C3-5"],
		["sudoku", {"difficulty": 0, "rule_set": 4, "random_seed": 15}, "SUDOKU-0V4-15"],
		["sudoku", {"difficulty": 1, "rule_set": 25, "random_seed": 8}, "SUDOKU-1V25-8"],
		["sudoku", {"difficulty": 1, "generation_difficulty": 2, "rule_set": 3, "random_seed": 99}, "SUDOKU-2V3-99"],
		["bridges", {"tier": 0, "random_seed": 9223372036854775807}, "BRIDGES-0C-9223372036854775807"],
	]:
		var saved := PuzzleCode.from_state(sample[0], sample[1])
		assert_not_null(saved, sample[0])
		if not saved:
			continue
		assert_eq(saved.text(), sample[2])
		var decoded := PuzzleCode.parse("  " + saved.text().to_lower() + "\n")
		assert_not_null(decoded)
		if decoded:
			assert_same(decoded.entry, saved.entry)
			assert_eq(decoded.option, saved.option)
			assert_eq(decoded.rules, saved.rules)
			assert_eq(decoded.seed_value, saved.seed_value)
			assert_false(decoded.description().is_empty())


func test_replay_codes_use_recorded_generation_settings_without_changing_the_header() -> void:
	for sample in [
		["sudoku", {"difficulty": 1, "generation_difficulty": 2, "rule_set": 3}, "SUDOKU-2V3-0"],
		["crown_grid", {"tier": 2, "rule_set": 1, "generator_version": 2}, "CROWNGRID-2D2-0"],
		["shikaku", {"width": 5, "height": 5, "mode": 2}, "SHIKAKU-5P-0"],
		["nonograms", {"size": 7, "picture_id": 5}, "NONOGRAMS-7P-5"],
		["tents", {"size": 5, "fallback_seed": -1}, "TENTS-5C-0"],
		["islands", {"size": 5, "fallback_seed": 2}, "ISLANDS-5F-2"],
	]:
		var header := {"game_mode": sample[0], "initial_state": sample[1], "seed": 0}
		var replay: Dictionary = JSON.parse_string(JSON.stringify({"header": header}))
		var before := replay.duplicate(true)
		var code := PuzzleCode.from_replay(replay)
		assert_not_null(code, sample[0])
		if code:
			assert_eq(code.text(), sample[2])
		assert_eq(replay, before)


func test_replay_codes_do_not_guess_missing_or_imprecise_generation_data() -> void:
	for header in [
		{"game_mode": "pipes", "initial_state": {"size": 4}},
		{"game_mode": "pipes", "initial_state": {"size": 4}, "seed": 1.5},
		{"game_mode": "pipes", "initial_state": {"size": 4}, "seed": 9007199254740992.0},
		{"game_mode": "akari", "initial_state": {"size": 5, "generator_version": 1.5}, "seed": 42},
		{"game_mode": "sudoku", "initial_state": {"difficulty": 1}, "seed": 17},
		{"game_mode": "tents", "initial_state": {"size": 5}, "seed": 42},
		{"game_mode": "blockudoku", "initial_state": {}, "seed": 42},
	]:
		assert_null(PuzzleCode.from_replay({"header": header}), str(header))


func test_reject_incomplete_codes_unsupported_combinations_and_hidden_games() -> void:
	for text in ["", "42", "PIPES-42", "PIPES-4-42", "PIPES-4C-", "PIPES-4C--1",
			"CROWNGRID-2D3-73", "CROWNGRID-3D2-73", "CROWNGRID-4C4-42", "PARCELPOST-2C3-42", "PIPES-4C2-42",
			"SLITHERLINK-0D2-42", "ECLIPSEGRID-4C3-42", "NUMBERPATH-0C1-42", "AKARI-5C3-42",
			"CROSSLIGHTS-4C-42", "CROSSLIGHTS-5C-42", "CROSSLIGHTS-6D-42", "PARCELPOST-3C-0",
			"CROSSLIGHTS-2C2-0", "CROSSLIGHTS-1D2-0", "CROSSLIGHTS-2D-0", "CROSSLIGHTS-5C3-0",
			"PARCELPOST-4C-42", "PARCELPOST-5C2-42", "HARBOR-8C-42", "HARBOR-11C-42",
			"PIPES-4C-12.0", "PIPES-4C-9223372036854775808", "PIPES-5C-42", "PIPES-4D-42",
			"AKARI-7W-42", "PIPES-6F-2", "TENTS-5F-8", "CROWNGRID-3D-42", "SUDOKU-1V4-1",
			"SUDOKU-4V3-1", "SUDOKU-0V5-1", "PIPES-5S-42", "PIPES-6V2-42",
			"SHIKAKU-9P-42", "SHIKAKU-7V2-42", "AKARI-5P-42", "PIPES-6P-42",
			"NONOGRAMS-6P-1", "CAROM-0C-42", "BLOCKUDOKU-0C-42", "MISSING-1C-42"]:
		assert_null(PuzzleCode.parse(text), text)
	assert_null(PuzzleCode.from_state("pipes", {"size": 4}))
	assert_null(PuzzleCode.from_state("crown_grid", {"tier": 2, "rule_set": 1, "generator_version": 3, "random_seed": 73}))
	assert_null(PuzzleCode.from_state("domino_weave", {"size": 8, "generator_version": 3, "random_seed": 42}))


func test_fallback_codes_open_the_exact_saved_layout_not_the_primary_generator() -> void:
	for text in ["TENTS-5F-2", "ISLANDS-5F-3", "CALCUDOKU-4F-7"]:
		var code := PuzzleCode.parse(text)
		assert_not_null(code)
		if not code:
			continue
		var screen := load(code.entry.menu_config.game_scene_path).instantiate() as GameScreen
		add_child_autofree(screen)
		screen.launch_practice(code, Scenes.GAME_PICKER)
		await wait_until(screen._is_initialized, 5.0)
		assert_true(screen._is_initialized(), text)
		if not screen._is_initialized():
			continue
		var data := screen._serialize_state()
		match code.entry.id:
			"tents":
				assert_eq(data.trees, Array(TentsGenerator.fallback_puzzle(5, 2).trees))
			"islands":
				assert_eq(data.clues, Array(IslandsGenerator.fallback_puzzle(5, 3).clues))
			"calcudoku":
				assert_eq(data.cages, CalcudokuGenerator.fallback_puzzle(4, 7).cages)
		data.random_seed = 12345
		assert_eq(PuzzleCode.from_state(code.entry.id, data).text(), text)
		var header := {"game_mode": code.entry.id, "seed": 12345, "initial_state": screen._get_initial_state()}
		assert_eq(PuzzleCode.from_replay({"header": header}).text(), text)


func test_nonogram_codes_keep_legacy_seeds_separate_from_picture_ids() -> void:
	assert_null(PuzzleCode.parse("NONOGRAMS-7P-%d" % NonogramsPicture.count(7)))
	assert_null(PuzzleCode.parse("PIPES-6P-1"))
	for text in ["NONOGRAMS-7P-0", "NONOGRAMS-7C-0"]:
		var code := PuzzleCode.parse(text)
		assert_not_null(code)
		if not code:
			continue
		var screen := load(Scenes.NONOGRAMS_GAME).instantiate() as GameScreen
		add_child_autofree(screen)
		screen.launch_practice(code, Scenes.GAME_PICKER)
		await wait_until(screen._is_initialized, 4.0)
		var data := screen._serialize_state()
		if text == "NONOGRAMS-7P-0":
			assert_eq(NonogramsLogic.from_save(data).picture.subject, "a mug")
			data.random_seed = 4321
		else:
			var legacy := NonogramsGenerator.generate_legacy(7, 0, Callable())
			assert_eq(data.row_clues, legacy.row_clues)
			assert_eq(data.col_clues, legacy.col_clues)
			assert_false(data.has("picture_id"))
		assert_eq(PuzzleCode.from_state("nonograms", data).text(), text)
