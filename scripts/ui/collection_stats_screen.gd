class_name CollectionStatsScreen
extends CollectionPage

## Unified Collection Overview Statistics screen across all public Games in
## GameRegistry.ENTRIES. Reads directly from GameStatsManager (injectable via
## _stats for isolated unit tests) with zero hardcoded game lists.

const _TimeFormat := preload("res://scripts/utils/time_format.gd")
const _TimeHistoryGraph := preload("res://scripts/ui/time_history_graph.gd")
const _STATS_ICON := preload("res://assets/icons/menu_stats.svg")

const RECENT_LIMIT := 8
const GRAPH_LIMIT := 20
const _DIFFICULTY_NAMES := ["Easy", "Medium", "Hard", "Expert", "Evil"]
const _NON_TIME_BEST_KEYS := {
	"best_streak": true,
	"best_turns": true,
}

var _stats: Object
var _entries: Array[GameEntry] = []
var _navigate_fn: Callable = Callable()
var _refresh_pending := false
var _last_summary: Dictionary = {}


func _init(p_stats: Object = null) -> void:
	_stats = p_stats if p_stats != null else GameStatsManager


func _ready() -> void:
	setup_page("Statistics", Scenes.COLLECTION_STATS)
	back_button.accessibility_name = "Back to games"
	back_button.pressed.connect(_go_home)
	AppTheme.bind_theme_changed(self, _build_ui)
	_connect_stats_signals()


func _exit_tree() -> void:
	_disconnect_stats_signals()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_home()


func _style_page() -> void:
	super._style_page()
	var title_color := _readable_on(MenuStyle.ink(), MenuStyle.background())
	title_label.add_theme_color_override("font_color", title_color)


func _connect_stats_signals() -> void:
	if _stats == null:
		return
	if _stats.has_signal("stats_recorded") and not _stats.is_connected("stats_recorded", _on_stats_changed):
		_stats.connect("stats_recorded", _on_stats_changed)
	if _stats.has_signal("stats_cleared") and not _stats.is_connected("stats_cleared", _on_stats_changed):
		_stats.connect("stats_cleared", _on_stats_changed)


func _disconnect_stats_signals() -> void:
	if _stats == null or not is_instance_valid(_stats):
		return
	if _stats.has_signal("stats_recorded") and _stats.is_connected("stats_recorded", _on_stats_changed):
		_stats.disconnect("stats_recorded", _on_stats_changed)
	if _stats.has_signal("stats_cleared") and _stats.is_connected("stats_cleared", _on_stats_changed):
		_stats.disconnect("stats_cleared", _on_stats_changed)


func _on_stats_changed(_game_id: String = "") -> void:
	if not _refresh_pending and is_inside_tree():
		_refresh_pending = true
		_build_ui.call_deferred()


func get_summary() -> Dictionary:
	return _last_summary


# ---------------------------------------------------------------------------
# Pure cross-game aggregation
# ---------------------------------------------------------------------------

static func compute_collection_summary(stats_store: Object = null, entries: Array[GameEntry] = []) -> Dictionary:
	var store: Object = stats_store if stats_store != null else GameStatsManager
	var source_entries: Array[GameEntry] = entries if not entries.is_empty() else GameRegistry.ENTRIES
	var unassisted_tracked := _build_unassisted_tracked_ids()

	var public_game_count := 0
	var total_solved := 0
	var total_started := 0
	var total_completed := 0
	var total_solve_time := 0.0
	var timed_solve_count := 0
	var hintless_wins := 0
	var hintless_tracked_wins := 0
	var best_streak := 0
	var best_streak_game := ""

	var games: Array[Dictionary] = []
	var per_game_recent: Dictionary = {}

	for idx in source_entries.size():
		var entry: GameEntry = source_entries[idx]
		if entry == null or not entry.unlock_rule.is_empty():
			continue
		public_game_count += 1

		var game_id := entry.id
		var counters := _read_counters(store, game_id)
		var history: Array = store.get_history(game_id) if store.has_method("get_history") else []

		var has_timed_history := false
		var game_fastest := -1.0
		var game_recent_time := -1.0
		var game_recent_score := -1
		var game_entries_recent: Array[Dictionary] = []

		for h_idx in range(history.size()):
			var raw: Variant = history[h_idx]
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			var is_timed := item.has("time") and float(item.get("time", 0.0)) > 0.0
			var is_scored := not is_timed and item.has("score")
			if is_timed:
				var t := float(item["time"])
				has_timed_history = true
				total_solve_time += t
				timed_solve_count += 1
				game_recent_time = t
				if game_fastest < 0.0 or t < game_fastest:
					game_fastest = t
			elif is_scored:
				game_recent_score = int(item["score"])

			if is_timed or is_scored:
				game_entries_recent.append(_build_recent_record(entry, item, is_timed))

		var is_score_game := entry.menu_config != null and not entry.menu_config.leaderboard_is_time_based and not has_timed_history
		var started := maxi(int(counters.get("games_started", 0)), int(counters.get("games_played", 0)))
		var wins := 0
		if not is_score_game:
			wins = int(counters.get("games_won", 0))
			if wins == 0:
				wins = _sum_completed_buckets(counters)

		var completed := wins
		if is_score_game:
			completed = maxi(int(counters.get("games_completed", 0)), game_entries_recent.size())

		if not is_score_game:
			for key in counters.keys():
				var key_str := str(key)
				if key_str.begins_with("best_") and not _NON_TIME_BEST_KEYS.has(key_str):
					var ms := int(counters[key])
					if ms > 0:
						var sec := float(ms) / 1000.0
						if game_fastest < 0.0 or sec < game_fastest:
							game_fastest = sec

		var game_best_streak := maxi(int(counters.get("best_streak", 0)), int(counters.get("current_streak", 0)))
		var game_current_streak := int(counters.get("current_streak", 0))
		var high_score := int(counters.get("high_score", 0))
		if game_recent_score > high_score:
			high_score = game_recent_score

		var tracks_unassisted := not is_score_game and (counters.has("unassisted_wins") or unassisted_tracked.has(game_id))
		var unassisted := 0
		if tracks_unassisted and wins > 0:
			unassisted = clampi(int(counters.get("unassisted_wins", 0)), 0, wins)
			hintless_wins += unassisted
			hintless_tracked_wins += wins

		total_solved += wins
		total_started += started
		total_completed += completed
		if game_best_streak > best_streak:
			best_streak = game_best_streak
			best_streak_game = entry.title

		var is_played := wins > 0 or started > 0 or completed > 0 or not game_entries_recent.is_empty()
		if is_played:
			var game_summary := {
				"entry": entry,
				"id": game_id,
				"title": entry.title,
				"stats_scene_path": entry.stats_scene_path,
				"is_score_game": is_score_game,
				"started": started,
				"wins": wins,
				"completed": completed,
				"best_streak": game_best_streak,
				"current_streak": game_current_streak,
				"unassisted_wins": unassisted,
				"tracks_unassisted": tracks_unassisted,
				"fastest_time": game_fastest,
				"recent_time": game_recent_time,
				"high_score": high_score,
				"recent_score": game_recent_score,
				"history_count": game_entries_recent.size(),
				"registry_index": idx,
			}
			game_summary["summary_text"] = format_game_summary(game_summary)
			games.append(game_summary)
			if not game_entries_recent.is_empty():
				game_entries_recent.reverse()  # newest first per game
				per_game_recent[game_id] = game_entries_recent

	games.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["wins"]) != int(b["wins"]):
			return int(a["wins"]) > int(b["wins"])
		if int(a["started"]) != int(b["started"]):
			return int(a["started"]) > int(b["started"])
		if int(a["best_streak"]) != int(b["best_streak"]):
			return int(a["best_streak"]) > int(b["best_streak"])
		return int(a["registry_index"]) < int(b["registry_index"])
	)

	var combined_recent := _collect_recent_timeline(games, per_game_recent)
	var recent_solves := combined_recent.slice(0, RECENT_LIMIT)

	var recent_times: Array[float] = []
	for rec in combined_recent:
		if bool(rec["is_timed"]) and float(rec["time"]) > 0.0:
			recent_times.append(float(rec["time"]))
			if recent_times.size() >= GRAPH_LIMIT:
				break
	recent_times.reverse()  # oldest -> newest left-to-right for _TimeHistoryGraph

	var best_recent_time := -1.0
	var avg_recent_time := -1.0
	if not recent_times.is_empty():
		var sum_recent := 0.0
		for t in recent_times:
			sum_recent += t
			if best_recent_time < 0.0 or t < best_recent_time:
				best_recent_time = t
		avg_recent_time = sum_recent / float(recent_times.size())

	var completion_rate := -1.0
	if total_started > 0:
		completion_rate = clampf(float(total_completed) / float(total_started) * 100.0, 0.0, 100.0)

	var hintless_rate := -1.0
	if hintless_tracked_wins > 0:
		hintless_rate = clampf(float(hintless_wins) / float(hintless_tracked_wins) * 100.0, 0.0, 100.0)

	return {
		"public_game_count": public_game_count,
		"played_game_count": games.size(),
		"total_solved": total_solved,
		"total_started": total_started,
		"total_completed": total_completed,
		"completion_rate": completion_rate,
		"total_solve_time": total_solve_time,
		"timed_solve_count": timed_solve_count,
		"hintless_wins": hintless_wins,
		"hintless_tracked_wins": hintless_tracked_wins,
		"hintless_rate": hintless_rate,
		"best_streak": best_streak,
		"best_streak_game": best_streak_game,
		"games": games,
		"recent_solves": recent_solves,
		"recent_times": recent_times,
		"best_recent_time": best_recent_time,
		"avg_recent_time": avg_recent_time,
	}


static func _build_unassisted_tracked_ids() -> Dictionary:
	var ids: Dictionary = {}
	for def in AchievementCatalog.DEFINITIONS.values():
		var trigger: Dictionary = def.get("trigger", {})
		var key := str(trigger.get("key", ""))
		if key.ends_with(".unassisted_wins"):
			ids[key.get_slice(".", 0)] = true
	return ids


static func _read_counters(store: Object, game_id: String) -> Dictionary:
	if store.has_method("get_counters"):
		var raw: Variant = store.get_counters(game_id)
		if raw is Dictionary:
			return raw
	var fallback: Dictionary = {}
	if store.has_method("get_counter"):
		for key in ["games_started", "games_played", "games_won", "games_completed",
				"best_streak", "current_streak", "unassisted_wins", "high_score"]:
			var val: int = store.get_counter(game_id, key)
			if val != 0:
				fallback[key] = val
	return fallback


static func _sum_completed_buckets(counters: Dictionary) -> int:
	var total := 0
	for key in counters.keys():
		var key_str := str(key)
		if key_str.begins_with("completed_") and key_str != "completed_after_failure":
			total += maxi(0, int(counters[key]))
	return total


static func _build_recent_record(entry: GameEntry, item: Dictionary, is_timed: bool) -> Dictionary:
	var t := float(item.get("time", 0.0)) if is_timed else -1.0
	var score := int(item.get("score", -1)) if not is_timed else -1
	var ts := float(item.get("timestamp", item.get("recorded_at", 0.0)))
	return {
		"entry": entry,
		"game_id": entry.id,
		"title": entry.title,
		"detail": _format_history_detail(entry, item),
		"value_text": _TimeFormat.format_time(t, true) if is_timed else ("%d pts" % score),
		"is_timed": is_timed,
		"time": t,
		"score": score,
		"timestamp": ts,
	}


static func _format_history_detail(entry: GameEntry, item: Dictionary) -> String:
	var parts: Array[String] = []
	var config := entry.menu_config

	if item.has("difficulty"):
		var diff := int(item["difficulty"])
		if int(item.get("rule_set", 0)) == 4:
			parts.append("Mini 6×6")
		elif diff >= 0 and diff < _DIFFICULTY_NAMES.size():
			parts.append(_DIFFICULTY_NAMES[diff])
	elif item.has("tier"):
		var tier := int(item["tier"])
		if config != null and not config.leaderboard_modes.is_empty():
			parts.append(DeductionPuzzle.mode_name(config.leaderboard_modes, tier))
		else:
			parts.append("Tier %d" % (tier + 1))
	elif item.has("size") or item.has("grid_size"):
		var n := int(item.get("size", item.get("grid_size", 0)))
		if n > 0:
			if config != null and not config.save_size_unit.is_empty():
				parts.append("%d %s" % [n, config.save_size_unit])
			else:
				parts.append("%d×%d" % [n, n])

	if item.has("turns"):
		var turns := int(item["turns"])
		parts.append("%d turn%s" % [turns, "" if turns == 1 else "s"])

	if item.has("hints_used"):
		var hints := int(item["hints_used"])
		if hints == 0:
			parts.append("Hintless")
		elif hints > 0:
			parts.append("%d hint%s" % [hints, "" if hints == 1 else "s"])

	if parts.is_empty():
		return "Completed"
	return " · ".join(parts)


static func _collect_recent_timeline(ranked_games: Array[Dictionary], per_game_recent: Dictionary) -> Array[Dictionary]:
	var timestamped: Array[Dictionary] = []
	var untimestamped_queues: Array[Array] = []

	for game in ranked_games:
		var gid := str(game["id"])
		if not per_game_recent.has(gid):
			continue
		var list: Array = per_game_recent[gid]
		var queue: Array = []
		for rec in list:
			if float(rec["timestamp"]) > 0.0:
				timestamped.append(rec)
			else:
				queue.append(rec)
		if not queue.is_empty():
			untimestamped_queues.append(queue)

	timestamped.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["timestamp"]) > float(b["timestamp"])
	)

	var combined: Array[Dictionary] = []
	combined.append_array(timestamped)

	# Interleave untimestamped game histories newest-first so each active game surfaces.
	var cursors: PackedInt32Array = PackedInt32Array()
	cursors.resize(untimestamped_queues.size())
	var remaining := true
	while remaining and combined.size() < maxi(RECENT_LIMIT, GRAPH_LIMIT):
		remaining = false
		for i in untimestamped_queues.size():
			var q: Array = untimestamped_queues[i]
			if cursors[i] < q.size():
				combined.append(q[cursors[i]])
				cursors[i] += 1
				remaining = true
				if combined.size() >= maxi(RECENT_LIMIT, GRAPH_LIMIT):
					break

	return combined


static func format_total_time(seconds: float) -> String:
	if seconds <= 0.0:
		return "--"
	if seconds >= 3600.0:
		var total_mins := int(seconds) / 60
		return "%dh %02dm" % [total_mins / 60, total_mins % 60]
	return _TimeFormat.format_time(seconds)


static func format_game_summary(game: Dictionary) -> String:
	var parts: Array[String] = []
	if bool(game["is_score_game"]):
		var high := int(game["high_score"])
		var recent_score := int(game["recent_score"])
		if high > 0:
			parts.append("High %d pts" % high)
		if recent_score >= 0 and (high <= 0 or (int(game["history_count"]) > 1 and recent_score != high)):
			parts.append("Last %d pts" % recent_score)
		if parts.is_empty():
			var played := int(game["started"])
			parts.append("%d game%s played" % [played, "" if played == 1 else "s"])
		return " · ".join(parts)

	var fastest := float(game["fastest_time"])
	var recent_t := float(game["recent_time"])
	var fastest_str := _TimeFormat.format_time(fastest) if fastest > 0.0 else ""
	var recent_str := _TimeFormat.format_time(recent_t) if recent_t > 0.0 else ""
	if not fastest_str.is_empty():
		parts.append("Best %s" % fastest_str)
	if not recent_str.is_empty() and recent_str != fastest_str:
		parts.append("Last %s" % recent_str)
	if parts.is_empty():
		var started := int(game["started"])
		if int(game["wins"]) > 0:
			parts.append("%d solved" % int(game["wins"]))
		elif started > 0:
			parts.append("%d started · No wins yet" % started)
		else:
			parts.append("Played")
	return " · ".join(parts)


# ---------------------------------------------------------------------------
# UI construction & live theming
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_refresh_pending = false
	if not is_inside_tree():
		return

	_clear(columns)
	_last_summary = compute_collection_summary(_stats, _entries)

	var colors := _theme_colors()

	var primary := _stack(14)
	primary.name = "PrimaryColumn"
	primary.size_flags_vertical = SIZE_SHRINK_BEGIN
	columns.add_child(primary)

	var secondary := _stack(14)
	secondary.name = "SecondaryColumn"
	secondary.size_flags_vertical = SIZE_SHRINK_BEGIN
	columns.add_child(secondary)

	_build_headline_card(primary, _last_summary, colors)
	if not (_last_summary["games"] as Array).is_empty():
		_build_recent_card(primary, _last_summary, colors)
	_build_games_card(secondary, _last_summary, colors)
	_fit_columns()


func _theme_colors() -> Dictionary:
	var bg := MenuStyle.background()
	var ink := MenuStyle.ink()
	var card_fill := Color(ink, 0.05)
	var card_surface := bg.blend(card_fill)
	var tile_fill := Color(ink, 0.03)
	var tile_surface := card_surface.blend(tile_fill)

	var ink_on_bg := _readable_on(ink, bg)
	var muted_on_bg := _readable_on(MenuStyle.muted(), bg, ink_on_bg)
	var ink_on_card := _readable_on(ink, card_surface)
	var muted_on_card := _readable_on(MenuStyle.muted(), card_surface, ink_on_card)
	var accent_on_card := _readable_on(MenuStyle.accent(), card_surface, ink_on_card)
	var ink_on_tile := _readable_on(ink, tile_surface)
	var muted_on_tile := _readable_on(MenuStyle.muted(), tile_surface, ink_on_tile)
	var accent_on_tile := _readable_on(MenuStyle.accent(), tile_surface, ink_on_tile)

	return {
		"bg": bg,
		"ink": ink,
		"card_surface": card_surface,
		"tile_fill": tile_fill,
		"tile_surface": tile_surface,
		"ink_on_bg": ink_on_bg,
		"muted_on_bg": muted_on_bg,
		"ink_on_card": ink_on_card,
		"muted_on_card": muted_on_card,
		"accent_on_card": accent_on_card,
		"ink_on_tile": ink_on_tile,
		"muted_on_tile": muted_on_tile,
		"accent_on_tile": accent_on_tile,
		"divider": Color(ink, 0.14),
		"tile_border": Color(ink, 0.12),
	}


static func _readable_on(preferred: Color, surface: Color, fallback: Color = Color.TRANSPARENT) -> Color:
	var candidate := preferred.clamp()
	var tint := MenuStyle.content_tint()
	var uses_tint := AppTheme.uses_glow()
	var target_tinted := 5.5
	if _meets_contrast(candidate, surface, tint, uses_tint, target_tinted):
		return candidate
	var target := fallback.clamp() if fallback.a > 0.0 else Color.TRANSPARENT
	if target.a <= 0.0 or not _meets_contrast(target, surface, tint, uses_tint, target_tinted):
		var light := Color.WHITE
		var dark := Color("0a1120")
		target = light if ThemePalette.contrast_ratio(light, surface) >= ThemePalette.contrast_ratio(dark, surface) else dark
	# Lift low-luminance accent hues toward the readable target so custom palettes keep their tint.
	for step in [0.35, 0.55, 0.75, 1.0]:
		var lifted := candidate.lerp(target, step)
		if _meets_contrast(lifted, surface, tint, uses_tint, target_tinted):
			return lifted
	return target


static func _meets_contrast(fg: Color, bg: Color, tint: Color, uses_tint: bool, tinted_min: float) -> bool:
	if ThemePalette.contrast_ratio(fg, bg) < 4.5:
		return false
	if uses_tint:
		var tinted_fg := Color(fg.r * tint.r, fg.g * tint.g, fg.b * tint.b, 1.0)
		var tinted_bg := Color(bg.r * tint.r, bg.g * tint.g, bg.b * tint.b, 1.0)
		return ThemePalette.contrast_ratio(tinted_fg, tinted_bg) >= tinted_min
	return true


func _build_headline_card(parent: VBoxContainer, summary: Dictionary, colors: Dictionary) -> void:
	parent.add_child(_section_heading("Collection Overview", colors["muted_on_bg"]))

	var card := _card_panel("HeadlineCard", 16)
	parent.add_child(card)

	var body := _stack(12)
	card.add_child(body)

	# Hero strip: total puzzles solved + games started + completion bar
	var hero_row := _row(12)
	body.add_child(hero_row)

	var hero_copy := _stack(2)
	hero_copy.size_flags_horizontal = SIZE_EXPAND_FILL
	hero_row.add_child(hero_copy)

	var solved := int(summary["total_solved"])
	var played_count := int(summary["played_game_count"])
	var public_count := int(summary["public_game_count"])
	var hero_value := _label(str(solved), 34, colors["accent_on_card"], true)
	hero_value.name = "HeroSolvedValue"
	hero_copy.add_child(hero_value)

	var solved_caption := "Puzzle Solved" if solved == 1 else "Puzzles Solved"
	hero_copy.add_child(_label(solved_caption, 14, colors["ink_on_card"], true))
	hero_copy.add_child(_label("%d of %d games played" % [played_count, public_count], 12, colors["muted_on_card"]))

	var started := int(summary["total_started"])
	var started_copy := _stack(2)
	started_copy.size_flags_horizontal = SIZE_SHRINK_END
	started_copy.size_flags_vertical = SIZE_SHRINK_CENTER
	hero_row.add_child(started_copy)

	var started_val := _label(str(started), 24, colors["ink_on_card"], true)
	started_val.name = "HeroStartedValue"
	started_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	started_copy.add_child(started_val)
	var started_lbl := _label("Games Started", 12, colors["muted_on_card"])
	started_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	started_copy.add_child(started_lbl)

	var completion_rate := float(summary["completion_rate"])
	var bar := _meter(completion_rate if completion_rate >= 0.0 else 0.0, 100.0, 6, colors)
	body.add_child(bar)

	# 2x2 KPI metric grid (zero duplication with Hero strip)
	var grid := GridContainer.new()
	grid.name = "HeadlineMetrics"
	grid.columns = 2
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.mouse_filter = MOUSE_FILTER_PASS
	body.add_child(grid)

	var completion_text := ("%.0f%%" % completion_rate) if completion_rate >= 0.0 else "--"
	var completion_sub := ("%d / %d runs" % [int(summary["total_completed"]), started]) if started > 0 else "No runs yet"

	var solve_time_text := format_total_time(float(summary["total_solve_time"]))
	var timed_count := int(summary["timed_solve_count"])
	var solve_time_sub := ("%d recorded solve%s" % [timed_count, "" if timed_count == 1 else "s"]) if timed_count > 0 else "No timed solves"

	var hintless_rate := float(summary["hintless_rate"])
	var hintless_text := ("%.0f%%" % hintless_rate) if hintless_rate >= 0.0 else "--"
	var hintless_tracked := int(summary["hintless_tracked_wins"])
	var hintless_sub := ("%d / %d tracked" % [int(summary["hintless_wins"]), hintless_tracked]) if hintless_tracked > 0 else "No tracked wins"

	var streak := int(summary["best_streak"])
	var streak_game := str(summary["best_streak_game"])
	var streak_sub := streak_game if (streak > 0 and not streak_game.is_empty()) else "Win in a row"

	_add_kpi_tile(grid, "Completion Rate", completion_text, completion_sub, colors)
	_add_kpi_tile(grid, "Total Solve Time", solve_time_text, solve_time_sub, colors)
	_add_kpi_tile(grid, "Hintless Wins", hintless_text, hintless_sub, colors)
	_add_kpi_tile(grid, "Best Streak", str(streak), streak_sub, colors)


func _add_kpi_tile(
	parent: GridContainer,
	title_text: String,
	value_text: String,
	sub_text: String,
	colors: Dictionary,
	highlight := false
) -> void:
	var tile := PanelContainer.new()
	tile.mouse_filter = MOUSE_FILTER_PASS
	tile.size_flags_horizontal = SIZE_EXPAND_FILL
	var style := MenuStyle.panel(colors["tile_fill"], 12, colors["tile_border"])
	style.set_content_margin_all(12)
	tile.add_theme_stylebox_override("panel", style)
	parent.add_child(tile)

	var content := _stack(3)
	content.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	tile.add_child(content)

	var heading := _label(title_text.to_upper(), 11, colors["muted_on_tile"], true)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(heading)

	var val_color: Color = colors["accent_on_tile"] if highlight else colors["ink_on_tile"]
	var val := _label(value_text, 21, val_color, true)
	val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(val)

	var sub := _label(sub_text, 11, colors["muted_on_tile"])
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(sub)


func _build_recent_card(parent: VBoxContainer, summary: Dictionary, colors: Dictionary) -> void:
	var recent_solves: Array = summary["recent_solves"]
	var recent_times: Array = summary["recent_times"]

	var header_row := _row(8)
	var heading := _section_heading("Recent Solves", colors["muted_on_bg"])
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	header_row.add_child(heading)
	if not recent_solves.is_empty():
		header_row.add_child(_section_heading("%d shown" % recent_solves.size(), colors["muted_on_bg"]))
	parent.add_child(header_row)

	var card := _card_panel("RecentSolvesCard", 16)
	parent.add_child(card)

	var body := _stack(10)
	card.add_child(body)

	if recent_solves.is_empty():
		var empty_title := _label("No recent solves yet", 16, colors["ink_on_card"], true)
		empty_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(empty_title)
		var empty_msg := _label(
			"Complete a puzzle to chart your solve-time trend and recent activity across the collection.",
			13,
			colors["muted_on_card"]
		)
		empty_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(empty_msg)
		return

	if not recent_times.is_empty():
		var trend_header := _row(8)
		var trend_title := _label("Solve Time Trend", 15, colors["ink_on_card"], true)
		trend_title.size_flags_horizontal = SIZE_EXPAND_FILL
		trend_header.add_child(trend_title)
		var best_t := float(summary["best_recent_time"])
		var avg_t := float(summary["avg_recent_time"])
		var trend_stats := _label(
			"Best %s · Avg %s" % [_TimeFormat.format_time(best_t), _TimeFormat.format_time(avg_t)],
			12,
			colors["muted_on_card"]
		)
		trend_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		trend_header.add_child(trend_stats)
		body.add_child(trend_header)

		var graph: Control = _TimeHistoryGraph.new()
		graph.name = "SolveTimeGraph"
		graph.custom_minimum_size = Vector2(0, 108)
		graph.size_flags_horizontal = SIZE_EXPAND_FILL
		graph.mouse_filter = MOUSE_FILTER_PASS
		body.add_child(graph)
		graph.set_times(recent_times)

		var legend := _label(
			"● Fastest  ·  — Average  ·  Last %d timed solve%s" % [
				recent_times.size(),
				"" if recent_times.size() == 1 else "s",
			],
			11,
			colors["muted_on_card"]
		)
		legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(legend)

		body.add_child(_divider(colors["divider"]))

	var timeline := _stack(0)
	timeline.name = "RecentTimeline"
	body.add_child(timeline)

	for i in recent_solves.size():
		if i > 0:
			timeline.add_child(_divider(colors["divider"]))
		_add_recent_row(timeline, recent_solves[i], colors)


func _add_recent_row(parent: VBoxContainer, rec: Dictionary, colors: Dictionary) -> void:
	var pad := MarginContainer.new()
	pad.mouse_filter = MOUSE_FILTER_PASS
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	parent.add_child(pad)

	var row := _row(10)
	row.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	pad.add_child(row)

	var entry: GameEntry = rec["entry"]
	if entry != null and entry.cover != null:
		row.add_child(MenuStyle.game_cover(entry, 34))

	var copy := _stack(2)
	copy.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(copy)

	var title := _label(str(rec["title"]), 14, colors["ink_on_card"], true)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(title)

	var detail := _label(str(rec["detail"]), 12, colors["muted_on_card"])
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(detail)

	var value := _label(str(rec["value_text"]), 14, colors["accent_on_card"], true)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(value)


func _build_games_card(parent: VBoxContainer, summary: Dictionary, colors: Dictionary) -> void:
	var games: Array = summary["games"]

	var header_row := _row(8)
	var heading := _section_heading("Top Games", colors["muted_on_bg"])
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	header_row.add_child(heading)
	if not games.is_empty():
		header_row.add_child(_section_heading("%d played" % games.size(), colors["muted_on_bg"]))
	parent.add_child(header_row)

	if games.is_empty():
		_build_empty_games_card(parent, colors)
		return

	var card := _card_panel("FavoriteGamesCard", 0)
	parent.add_child(card)

	var list := _stack(0)
	list.name = "FavoriteGames"
	card.add_child(list)

	for i in games.size():
		if i > 0:
			list.add_child(_divider(colors["divider"]))
		_add_game_row(list, games[i], colors)


func _build_empty_games_card(parent: VBoxContainer, colors: Dictionary) -> void:
	var card := _card_panel("EmptyStateCard", 22)
	parent.add_child(card)

	var content := _stack(12)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_child(content)

	var badge := PanelContainer.new()
	badge.mouse_filter = MOUSE_FILTER_PASS
	badge.custom_minimum_size = Vector2(56, 56)
	badge.size_flags_horizontal = SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", MenuStyle.panel(colors["tile_fill"], 16, colors["tile_border"]))
	var icon := TextureRect.new()
	icon.texture = _STATS_ICON
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(28, 28)
	icon.size_flags_horizontal = SIZE_SHRINK_CENTER
	icon.size_flags_vertical = SIZE_SHRINK_CENTER
	icon.modulate = colors["accent_on_tile"]
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	badge.add_child(icon)
	content.add_child(badge)

	var title := _label("No puzzles completed yet", 20, colors["ink_on_card"], true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(title)

	var msg := _label(
		"Start any puzzle in the collection to see your favorite games, best streaks, solve times, and hintless win rate.",
		14,
		colors["muted_on_card"]
	)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(msg)

	var cta := Button.new()
	cta.name = "BrowseGamesButton"
	cta.text = "Browse Games"
	cta.custom_minimum_size = Vector2(176, 48)
	cta.size_flags_horizontal = SIZE_SHRINK_CENTER
	MenuStyle.primary(cta, MenuStyle.accent())
	MenuStyle.pad_button(cta, 18)
	cta.pressed.connect(_go_home)
	content.add_child(cta)


func _add_game_row(parent: VBoxContainer, game: Dictionary, colors: Dictionary) -> void:
	var entry: GameEntry = game["entry"]
	var stats_path := str(game["stats_scene_path"])
	var has_stats := not stats_path.is_empty() and ResourceLoader.exists(stats_path)

	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_PASS
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 76
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	parent.add_child(panel)

	var padding := MarginContainer.new()
	padding.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	padding.add_theme_constant_override("margin_left", 14)
	padding.add_theme_constant_override("margin_right", 14)
	padding.add_theme_constant_override("margin_top", 12)
	padding.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(padding)

	var row := _row(12)
	padding.add_child(row)

	if entry != null and entry.cover != null:
		row.add_child(MenuStyle.game_cover(entry, 46))

	var copy := _stack(3)
	copy.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(copy)

	var title := _label(str(game["title"]), 16, colors["ink_on_card"], true)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(title)

	var summary_lbl := _label(str(game["summary_text"]), 12, colors["muted_on_card"])
	summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(summary_lbl)

	var metrics := _stack(2)
	metrics.size_flags_horizontal = SIZE_SHRINK_END
	row.add_child(metrics)

	var primary_metric := _primary_game_metric(game)
	var wins_lbl := _label(primary_metric, 14, colors["accent_on_card"], true)
	wins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	metrics.add_child(wins_lbl)

	var secondary_metric := _secondary_game_metric(game)
	if not secondary_metric.is_empty():
		var sub_lbl := _label(secondary_metric, 12, colors["muted_on_card"])
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		metrics.add_child(sub_lbl)

	if has_stats:
		var chevron := _label("›", 21, colors["muted_on_card"])
		chevron.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(chevron)

	var btn := Button.new()
	btn.name = "GameRow_" + str(game["id"])
	btn.disabled = not has_stats
	var caption := "%s, %s" % [str(game["title"]), primary_metric]
	if not secondary_metric.is_empty():
		caption += ", " + secondary_metric
	caption += ", " + str(game["summary_text"])
	if has_stats:
		caption += ", open statistics"
	btn.accessibility_name = caption
	MenuStyle.button(btn, colors["accent_on_card"], Color.TRANSPARENT, Color.TRANSPARENT, 14)
	if has_stats:
		btn.pressed.connect(_open_game_stats.bind(stats_path))
	panel.add_child(btn)


static func _primary_game_metric(game: Dictionary) -> String:
	if bool(game["is_score_game"]):
		var played := int(game["started"])
		return "%d played" % played if played > 0 else "%d runs" % int(game["completed"])
	var wins := int(game["wins"])
	if wins > 0:
		return "1 win" if wins == 1 else "%d wins" % wins
	return "%d started" % int(game["started"])


static func _secondary_game_metric(game: Dictionary) -> String:
	var streak := int(game["best_streak"])
	if streak > 0:
		return "Streak %d" % streak
	var started := int(game["started"])
	var completed := int(game["completed"])
	if started > 0 and completed > 0:
		var rate := clampf(float(completed) / float(started) * 100.0, 0.0, 100.0)
		return "%.0f%% done" % rate
	return ""


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _open_game_stats(stats_scene_path: String) -> void:
	if stats_scene_path.is_empty():
		return
	var setup := func(stats_scene: Node) -> void:
		if stats_scene is GameStatsScreen:
			(stats_scene as GameStatsScreen).return_scene = Scenes.COLLECTION_STATS
	_navigate_to(stats_scene_path, setup)


func _go_home() -> void:
	_navigate_to(Scenes.GAME_PICKER)


func _navigate_to(scene_path: String, setup: Callable = Callable()) -> void:
	if _navigate_fn.is_valid():
		_navigate_fn.call(scene_path, setup)
	else:
		SceneTransition.navigate(scene_path, setup)


# ---------------------------------------------------------------------------
# Layout primitives
# ---------------------------------------------------------------------------

func _card_panel(panel_name: String, padding: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = panel_name
	card.mouse_filter = MOUSE_FILTER_PASS
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.size_flags_vertical = SIZE_SHRINK_BEGIN
	var style := MenuStyle.card()
	style.set_content_margin_all(padding)
	card.add_theme_stylebox_override("panel", style)
	return card


func _section_heading(text: String, color: Color) -> Label:
	var label := MenuStyle.section(text)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	return label


func _meter(value: float, max_val: float, height: int, colors: Dictionary) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = MOUSE_FILTER_IGNORE
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.custom_minimum_size.y = height
	bar.max_value = max_val
	bar.value = clampf(value, 0.0, max_val)
	var track := MenuStyle.panel(Color(colors["ink"], 0.14), 3, Color(colors["ink"], 0.22))
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", MenuStyle.panel(colors["accent_on_card"], 3))
	return bar


func _divider(color: Color) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.custom_minimum_size.y = 1
	line.mouse_filter = MOUSE_FILTER_IGNORE
	return line


func _stack(gap: int) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.size_flags_vertical = SIZE_SHRINK_CENTER
	stack.mouse_filter = MOUSE_FILTER_PASS
	stack.add_theme_constant_override("separation", gap)
	return stack


func _row(gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_SHRINK_CENTER
	row.mouse_filter = MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", gap)
	return row


func _label(text: String, font_size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", MenuStyle.bold())
	return label


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
