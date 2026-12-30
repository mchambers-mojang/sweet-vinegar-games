extends RefCounted

## Only use completed local records. Aggregate best counters can include
## continued Sudoku losses and scores restored from the server.
static func from_history(config: MenuConfig, entry: Dictionary) -> Dictionary:
	if config.game_id == "blockudoku":
		if entry.get("type") != "game_over":
			return {}
		return _score(config, entry, entry.get("score"))
	if entry.get("type") != "completion" or (config.game_id == "sudoku" and entry.get("won") != true):
		return {}
	return _score(config, entry, entry.get("time"))


static func from_replay(replay: Dictionary) -> Dictionary:
	var header: Variant = replay.get("header")
	var footer: Variant = replay.get("footer")
	if not header is Dictionary or not footer is Dictionary or not header.get("initial_state") is Dictionary \
			or not footer.get("final_state") is Dictionary or _integer(replay.get("frame_count")) < 1:
		return {}
	var game := GameRegistry.get_entry(str(header.get("game_mode", "")))
	if not game or not game.menu_config:
		return {}
	var points := game.id == "blockudoku"
	if footer.get("outcome") != ("game_over" if points else "win"):
		return {}
	var state: Dictionary = header.initial_state.merged(footer.final_state, true)
	var score := _score(game.menu_config, state, footer.get("final_score" if points else "duration"))
	if not score.is_empty():
		var code := PuzzleCode.from_replay(replay)
		if code:
			score["puzzle_code"] = code.text()
	return score


static func _integer(value: Variant) -> int:
	if value is int or (value is float and is_finite(value) and value == floorf(value) and absf(value) <= ReplaySystem.MAX_JSON_INT):
		return int(value)
	return -1


static func _score(config: MenuConfig, state: Dictionary, value: Variant) -> Dictionary:
	if config.leaderboard_modes.is_empty() or not (value is int or value is float) or not is_finite(value):
		return {}
	if config.game_id == "blockudoku":
		if _integer(value) < 0:
			return {}
	elif value <= 0:
		return {}
	var mode := _mode(config, state)
	if mode.is_empty():
		return {}
	return {"game": config.game_id, "mode": mode, "value": float(value)}


static func _mode(config: MenuConfig, state: Dictionary) -> String:
	var game := config.game_id
	if game == "blockudoku":
		return "standard"
	var option := _integer(state.get(config.abandon_stat_save_key, state.get("grid_size")))
	if option < 0:
		return ""
	var rules := _integer(state.get("rule_set", state.get("mode", 0)))
	if game == "sudoku":
		return SudokuVariants.leaderboard_mode(option, rules)
	if config.abandon_stat_save_key == "tier":
		if option >= config.tier_modes.size():
			return ""
		if game == "crown_grid" and rules == CrownGridLogic.RULE_DOUBLE:
			return "double_" + config.tier_modes[option] if DoubleCrownGenerator.TIER_SIZES.has(option) else ""
		if game == "crosslights":
			if not state.has("rule_set"):
				rules = CrosslightsLogic.original_rules(option)
			if rules not in [CrosslightsLogic.CLASSIC, CrosslightsLogic.WITH_WALLS] \
					or (rules == CrosslightsLogic.WITH_WALLS and option < CrosslightsLogic.CHALLENGE):
				return ""
			return config.tier_board(option, rules)
		return config.tier_modes[option] if rules == 0 else ""
	var index := config.option_values.find(option)
	if index < 0 or index >= config.leaderboard_modes.size():
		return ""
	if game == "pipes" and rules in PipesPuzzle.RULES:
		return PipesPuzzle.leaderboard_mode(rules, option)
	if game == "shikaku" and ShikakuLogic.MODE_PREFIXES.has(rules):
		if _integer(state.get("height", option)) != option:
			return ""
		return ShikakuLogic.MODE_PREFIXES[rules] + str(option)
	return config.leaderboard_modes[index] if rules == 0 else ""
