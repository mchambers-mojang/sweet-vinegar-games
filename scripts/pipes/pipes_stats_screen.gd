extends GameStatsScreen


func _get_game_id() -> String:
	return "pipes"


func _get_display_name() -> String:
	return "Pipes"


func _get_menu_scene_path() -> String:
	return Scenes.PIPES_MENU


func _populate_stats() -> void:
	_add_overall_section()
	_add_variant_buckets(PipesPuzzle.RULE_CLASSIC)
	_add_variant_buckets(PipesPuzzle.RULE_TORUS)


func _add_variant_buckets(rule_set: int) -> void:
	var is_torus := rule_set == PipesPuzzle.RULE_TORUS
	var prefix := "Torus " if is_torus else ""
	var key_prefix := "torus_s" if is_torus else "s"
	for n: int in PipesPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n \
				and int(entry.get("rule_set", PipesPuzzle.RULE_CLASSIC)) == rule_set
		)
		_add_timed_bucket_section(
			"%s%s (%d×%d)" % [prefix, PipesPuzzle.SIZE_LABELS[n], n, n],
			_stats.get_counter("pipes", "best_%s%d" % [key_prefix, n]),
			history,
			_stats.get_counter("pipes", "started_%s%d" % [key_prefix, n]),
			_stats.get_counter("pipes", "completed_%s%d" % [key_prefix, n]),
			_stats.get_counter("pipes", "abandoned_%s%d" % [key_prefix, n])
		)
