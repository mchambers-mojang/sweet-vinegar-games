extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/crosslights_menu.tres")
	progress_unit = "linked"


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	if tier == CrosslightsLogic.DETOURS and _practice_code:
		if _practice_code.rules == 0:
			return CrosslightsGenerator.generate_legacy_detours(puzzle_seed, cancel_check)
		return CrosslightsGenerator.generate_network(puzzle_seed, cancel_check)
	return CrosslightsGenerator.generate(tier, puzzle_seed, cancel_check)


func _get_prefetch_generator() -> Callable:
	return Callable() if _practice_code else CrosslightsGenerator.generate


func _get_place_cue() -> StringName:
	return &"electric"


func _get_help_topic() -> String:
	return "crosslights_detours" if _get_difficulty() >= CrosslightsLogic.DETOURS else config.help_topic


func _handle_shortcut_key(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and _has_no_modifiers(event):
		match _effective_keycode(event):
			KEY_BACKSPACE, KEY_Z: return _handle_shortcut_undo()
			KEY_Y: return _handle_shortcut_redo()
	return false


func _setup_game(saved_data: Dictionary) -> void:
	%Title.text = "Crosslights  ·  " + DeductionPuzzle.mode_name(config.tier_modes, logic.tier)
	super._setup_game(saved_data)


func _refresh() -> void:
	super._refresh()
	%Layout.set_hint_preview(board.highlight >= 0)
	if logic:
		%ProgressDetail.text = "Mirrors left  %d" % (logic as CrosslightsLogic).mirrors_left()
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
