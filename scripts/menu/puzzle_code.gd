class_name PuzzleCode
extends RefCounted

## A starting puzzle, never a save or a replay. Example: PIPES-6W-42.
var entry: GameEntry
var option: int
var rules: int
var seed_value: int
var fallback: bool
var generator_version := 1


static func current_version(game_id: String, choice: int, mode := 0) -> int:
	match game_id:
		"crosslights":
			return 2 if choice >= CrosslightsLogic.HARD or (choice == CrosslightsLogic.CHALLENGE and mode == CrosslightsLogic.WITH_WALLS) else 1
		"crown_grid":
			return CrownGridLogic.generator_version_for(mode)
		"parcel_post":
			return ParcelPostGenerator.GENERATOR_VERSION if choice >= ParcelPostGenerator.CHALLENGE else 1
		"akari", "domino_weave", "eclipse_grid", "number_path", "slitherlink":
			return 2
	return 1


static func supports(game: GameEntry) -> bool:
	return _supports_practice(game) and GameRegistry.is_visible_in_hub(game)


## Hiding a game stops new code entry, not restarts of an open practice puzzle.
func can_play() -> bool:
	return _supports_practice(entry) and GameRegistry.is_unlocked(entry)


static func _supports_practice(game: GameEntry) -> bool:
	return game != null and game.menu_config != null \
			and game.menu_config.has_save_support and (not game.menu_config.option_button_unique_name.is_empty() \
			or game.menu_config.option_values.size() == 1)


static func from_state(game_id: String, data: Dictionary) -> PuzzleCode:
	var game := GameRegistry.get_entry(game_id)
	if not supports(game):
		return null
	var value: Variant = data.get("random_seed", data.get("seed"))
	var choice: Variant = data.get(game.menu_config.abandon_stat_save_key)
	var mode: Variant = data.get("rule_set", data.get("mode", 0))
	if game_id == "sudoku":
		choice = data.get("generation_difficulty", choice)
	if game_id == "nonograms" and data.has("picture_id"):
		mode = NonogramsPicture.CODE_RULE
		value = data.picture_id
	if game_id == "shikaku" and data.get("height", choice) != choice:
		return null
	var use_fallback := data.has("fallback_seed")
	if use_fallback:
		value = data.fallback_seed
	if not value is int or not choice is int or not mode is int:
		return null
	var version: Variant = data.get("generator_version", 1)
	if not version is int:
		return null
	return _make(game, choice, mode, value, use_fallback, version)


## Both the library index and a shared replay carry the original header.
static func from_replay(replay: Dictionary) -> PuzzleCode:
	var header: Variant = replay.get("header")
	if not header is Dictionary or not header.get("initial_state") is Dictionary:
		return null
	var game_id := str(header.get("game_mode", ""))
	var data: Dictionary = header.initial_state.duplicate()
	data["random_seed"] = header.get("seed")
	# JSON numbers are floats. ReplaySystem restores larger string-encoded seeds as ints.
	for key in data:
		var value: Variant = data[key]
		if value is float and absf(value) <= ReplaySystem.MAX_JSON_INT and value == floorf(value):
			data[key] = int(value)
	# Older recordings don't distinguish rated difficulty or fallback layouts
	# from the original generation request. Don't share a different puzzle.
	if game_id == "sudoku" and not data.has("generation_difficulty"):
		return null
	if game_id in ["islands", "tents", "calcudoku"]:
		if not data.get("fallback_seed") is int:
			return null
		if data.fallback_seed == -1:
			data.erase("fallback_seed")
	return from_state(game_id, data)


static func parse(text: String) -> PuzzleCode:
	var normalized := text.strip_edges().to_upper().replace("‑", "-").replace("–", "-").replace("—", "-")
	var parts := normalized.split("-")
	if parts.size() != 3:
		return null
	var number := parts[2].strip_edges()
	if not number.is_valid_int() or number.length() > 19:
		return null
	var value := number.to_int()
	# Reject overflow, signs and partial numbers rather than playing a different board.
	if str(value) != number:
		return null
	for game in GameRegistry.ENTRIES:
		if _prefix(game) != parts[0].strip_edges() or not supports(game):
			continue
		var token := parts[1].strip_edges()
		var digits := 0
		while digits < token.length() and token[digits] >= "0" and token[digits] <= "9":
			digits += 1
		if digits == 0 or digits > 2:
			return null
		var choice := token.left(digits).to_int()
		var suffix := token.substr(digits)
		var version := 1
		if suffix in ["C2", "C3", "D2"]:
			version = suffix.right(1).to_int()
			suffix = suffix.left(1)
		var mode := 0
		if game.id == "pipes" and suffix == "S":
			mode = PipesPuzzle.RULE_SPLIT
		elif game.id == "nonograms" and suffix == "P":
			mode = NonogramsPicture.CODE_RULE
		elif suffix in ["W", "D", "S"]:
			mode = 1
		elif game.id == "shikaku" and suffix == "P":
			mode = ShikakuLogic.RULE_SET_PERIMETERS
		elif suffix.begins_with("V") and suffix.length() <= 3 and suffix.substr(1).is_valid_int():
			mode = suffix.substr(1).to_int()
		var result := _make(game, choice, mode, value, suffix == "F", version)
		if result and result._option_token() == token:
			return result
	return null


static func example(game: GameEntry, params: LaunchParams) -> PuzzleCode:
	if not supports(game):
		return null
	if game.id == "nonograms":
		return _make(game, params.option_value, NonogramsPicture.CODE_RULE, 0)
	return _make(game, params.option_value, params.rule_set, 42 if game.id == "parcel_post" else 1403,
			false, current_version(game.id, params.option_value, params.rule_set))


static func _prefix(game: GameEntry) -> String:
	return game.id.replace("_", "").to_upper()


static func _make(game: GameEntry, choice: int, mode: int, value: int, use_fallback := false,
		version := 1) -> PuzzleCode:
	if value < 0:
		return null
	if version < 1 or version > current_version(game.id, choice, mode):
		return null
	if use_fallback and (game.id not in ["islands", "tents", "calcudoku"] or mode != 0 or value > 7):
		return null
	if game.id == "sudoku":
		if not SudokuVariants.supported(mode) or choice < 0 or choice > SudokuSolver.Difficulty.EVIL:
			return null
		if mode == SudokuVariants.MINI and choice != 0:
			return null
		if choice == SudokuSolver.Difficulty.EVIL and (mode == SudokuVariants.KILLER or mode >= SudokuVariants.X):
			return null
	else:
		if not game.menu_config.option_values.has(choice) \
				and not (choice >= 0 and choice < game.menu_config.retired_tier_modes.size()):
			return null
		# Only the original tiers have legacy generators.
		if game.id == "parcel_post" and choice > ParcelPostGenerator.CHALLENGE and version == 1:
			return null
		if game.id == "crosslights" and version == 1 and choice > CrosslightsLogic.DETOURS and mode == 0:
			return null
		if mode != 0:
			match game.id:
				"pipes":
					if mode not in PipesPuzzle.RULES:
						return null
				"shikaku":
					if mode == ShikakuLogic.RULE_SET_PERIMETERS:
						if choice not in ShikakuLogic.PERIMETER_SIZES:
							return null
					elif mode != ShikakuLogic.RULE_SET_SHAPES:
						return null
				"crown_grid":
					if mode != CrownGridLogic.RULE_DOUBLE or not DoubleCrownGenerator.TIER_SIZES.has(choice):
						return null
				"crosslights":
					if mode != CrosslightsLogic.WITH_WALLS or choice < CrosslightsLogic.CHALLENGE \
							or (version == 1 and choice == CrosslightsLogic.CHALLENGE):
						return null
				"nonograms":
					if mode != NonogramsPicture.CODE_RULE or value >= NonogramsPicture.count(choice):
						return null
				_:
					return null
	var result := PuzzleCode.new()
	result.entry = game
	result.option = choice
	result.rules = mode
	result.seed_value = value
	result.fallback = use_fallback
	result.generator_version = version
	return result


func _option_token() -> String:
	if fallback:
		return "%dF" % option
	if rules == 0 or entry.id in ["crown_grid", "crosslights"]:
		var suffix := "C" if rules == 0 else "D"
		return str(option) + suffix + (str(generator_version) if generator_version > 1 else "")
	if entry.id == "sudoku":
		return "%dV%d" % [option, rules]
	if entry.id == "pipes" and rules == PipesPuzzle.RULE_SPLIT:
		return "%dS" % option
	if entry.id == "shikaku" and rules == ShikakuLogic.RULE_SET_PERIMETERS:
		return "%dP" % option
	return str(option) + {"pipes": "W", "shikaku": "S", "nonograms": "P"}[entry.id]


func text() -> String:
	return "%s-%s-%d" % [_prefix(entry), _option_token(), seed_value]


func description() -> String:
	var config := entry.menu_config
	var size := "%d×%d" % [option, option]
	match entry.id:
		"pipes":
			if rules == PipesPuzzle.RULE_SPLIT:
				return "Split Circuit · " + size
			return ("Wrap-Around" if rules == PipesPuzzle.RULE_TORUS else "Classic") + " · " + size
		"shikaku":
			return ShikakuLogic.MODE_NAMES[rules] + " · " + size
		"sudoku":
			if rules == SudokuVariants.MINI:
				return "Mini · 6×6"
			var label := SudokuVariants.label(rules)
			if rules == SudokuVariants.STANDARD:
				label = "Standard"
			elif rules == SudokuVariants.KILLER:
				label = "Killer"
			return label + " · " + config.leaderboard_modes[option].capitalize()
		"crown_grid":
			return ("Double Crown · " if rules == CrownGridLogic.RULE_DOUBLE else "") \
					+ config.leaderboard_modes[option].capitalize()
	if config.abandon_stat_save_key == "tier":
		if entry.id == "crosslights" and generator_version == 1 and rules == CrosslightsLogic.CLASSIC:
			return config.tier_label(option)
		return config.tier_label(option, rules)
	if not config.save_size_unit.is_empty():
		return "%d %s" % [option, config.save_size_unit]
	return size


func play(return_scene: String) -> void:
	if SceneTransition.is_transitioning:
		return
	if not can_play():
		push_warning("This puzzle no longer supports practice.")
		return
	var config := entry.menu_config
	if not config.game_rules.is_empty():
		GameRulesRegistry.register_rules(entry.id, config.game_rules)
	PuzzlePrefetchCache.cancel()
	var puzzle := self
	SceneTransition.navigate(config.game_scene_path, func(screen: Node) -> void:
		screen.launch_practice(puzzle, return_scene)
	)
