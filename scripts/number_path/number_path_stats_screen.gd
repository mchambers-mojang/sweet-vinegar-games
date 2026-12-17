extends GameStatsScreen

## Number Path statistics display screen

const TIER_NAMES := {
	NumberPathLogic.TIER_EASY: "Easy (5×5)",
	NumberPathLogic.TIER_MEDIUM: "Medium (6×6)",
	NumberPathLogic.TIER_HARD: "Hard (7×7)",
	NumberPathLogic.TIER_EXPERT: "Expert (8×8)",
}

const TIER_KEYS := {
	NumberPathLogic.TIER_EASY: "easy",
	NumberPathLogic.TIER_MEDIUM: "medium",
	NumberPathLogic.TIER_HARD: "hard",
	NumberPathLogic.TIER_EXPERT: "expert",
}

const TIERS := [
	NumberPathLogic.TIER_EASY,
	NumberPathLogic.TIER_MEDIUM,
	NumberPathLogic.TIER_HARD,
	NumberPathLogic.TIER_EXPERT,
]


func _get_game_id() -> String:
	return "number_path"


func _get_display_name() -> String:
	return "Number Path"


func _get_menu_scene_path() -> String:
	return Scenes.NUMBER_PATH_MENU


func _populate_stats() -> void:
	_add_overall_section()

	for tier in TIERS:
		var tier_key: String = TIER_KEYS.get(tier, "easy")
		_add_timed_bucket_section(
			TIER_NAMES.get(tier, ""),
			_stats.get_counter("number_path", "best_%s" % tier_key),
			_get_time_history_for_tier(tier),
			_stats.get_counter("number_path", "started_%s" % tier_key),
			_stats.get_counter("number_path", "completed_%s" % tier_key),
			_stats.get_counter("number_path", "abandoned_%d" % tier)
		)


func _get_time_history_for_tier(tier: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("tier") == tier
	)
