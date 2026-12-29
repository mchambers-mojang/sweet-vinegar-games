extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/crosslights_menu.tres")
	progress_unit = "linked"


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	if _generator_version == 2:
		return CrosslightsGenerator.generate_open(tier, puzzle_seed, cancel_check, _rule_set)
	if tier == CrosslightsLogic.DETOURS and _practice_code:
		if _practice_code.rules == 0:
			return CrosslightsGenerator.generate_legacy_detours(puzzle_seed, cancel_check)
		return CrosslightsGenerator.generate_network(puzzle_seed, cancel_check)
	return CrosslightsGenerator.generate(tier, puzzle_seed, cancel_check)


func _get_prefetch_generator() -> Callable:
	return Callable() if _practice_code else CrosslightsGenerator.generate_open.bind(_rule_set)


func _get_place_cue(index: int) -> StringName:
	if index >= 0 and index < logic.values.size() and logic.values[index] != CrosslightsLogic.EMPTY:
		return &"mirror_turn"
	return &"mirror_place"


func _get_help_topic() -> String:
	return "crosslights_detours" if _rule_set == CrosslightsLogic.WITH_WALLS else config.help_topic


func _handle_shortcut_key(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and _has_no_modifiers(event):
		match _effective_keycode(event):
			KEY_BACKSPACE, KEY_Z: return _handle_shortcut_undo()
			KEY_Y: return _handle_shortcut_redo()
	return false


func _setup_game(saved_data: Dictionary) -> void:
	_rule_set = (logic as CrosslightsLogic).rule_set
	%Title.text = "Crosslights  ·  " + CrosslightsLogic.DIFFICULTIES[logic.tier]
	super._setup_game(saved_data)


func _get_analytics_params() -> Dictionary:
	return super._get_analytics_params().merged({"rule_set": _rule_set})


func _refresh() -> void:
	super._refresh()
	%Layout.set_hint_preview(board.highlight >= 0)
	if logic:
		var left := (logic as CrosslightsLogic).mirrors_left()
		%ProgressDetail.text = "%s  ·  %d %s" % [
				CrosslightsLogic.MODE_NAMES[_rule_set], left, "mirror" if left == 1 else "mirrors"]
		if logic.is_completed:
			%Layout.set_status("Lights aligned! Every ring is lit.")


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	if board.highlight >= 0:
		board.refresh()
		return
	var info := logic.hint_with_reason()
	logic.hints_used += 1
	board.refresh(info.index, info.reason)
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	_save_current_state()


func _on_checkpoint() -> void:
	board.highlight = -1
	super._on_checkpoint()


func _handle_win() -> void:
	if not _practice_code and logic.hints_used == 0:
		_stats.increment_counter(config.game_id, "unassisted_wins")
	super._handle_win()
