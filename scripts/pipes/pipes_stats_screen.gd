extends GameStatsScreen


func _get_game_id() -> String:
	return "pipes"


func _get_display_name() -> String:
	return "Pipes"


func _get_menu_scene_path() -> String:
	return Scenes.PIPES_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for rules in PipesPuzzle.RULES:
		_add_variant_buckets(rules)


func _add_variant_buckets(rule_set: int) -> void:
	var prefix: String = PipesPuzzle.MODE_NAMES[rule_set] + " " if rule_set != PipesPuzzle.RULE_CLASSIC else ""
	for n: int in PipesPuzzle.SIZES:
		var suffix := PipesPuzzle.stat_suffix(rule_set, n)
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n \
				and int(entry.get("rule_set", PipesPuzzle.RULE_CLASSIC)) == rule_set
		)
		_add_timed_bucket_section(
			"%s%s (%d×%d)" % [prefix, PipesPuzzle.SIZE_LABELS[n], n, n],
			_stats.get_counter("pipes", "best_" + suffix),
			history,
			_stats.get_counter("pipes", "started_" + suffix),
			_stats.get_counter("pipes", "completed_" + suffix),
			_stats.get_counter("pipes", "abandoned_" + suffix)
		)
