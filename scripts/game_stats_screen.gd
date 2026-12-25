extends CollectionPage
class_name GameStatsScreen

## Base class for all Game statistics screens in the Collection.
## Handles shared lifecycle ceremony (back navigation, theme updates, reset
## confirmation dialog, UI rebuilding) and common stat-building helpers.
## Subclasses override the virtual identity hooks and _populate_stats().
##
## Stats reads and clears go through _stats (defaulting to GameStatsManager) so
## unit tests can inject an isolated mock store without mutating global state.

const _TimeFormat := preload("res://scripts/utils/time_format.gd")
const _TimeHistoryGraph := preload("res://scripts/ui/time_history_graph.gd")

var _stats: Object
var _section: VBoxContainer
var return_scene: String = ""


func _init(p_stats: Object = null) -> void:
	_stats = p_stats if p_stats != null else GameStatsManager


# --- Virtual methods ---

## Unique game identifier used to read and clear statistics (e.g. "sudoku").
func _get_game_id() -> String:
	return ""


## Human-readable game name shown in the reset confirmation dialog.
func _get_display_name() -> String:
	return ""


## Scene path for this game's menu (destination for the Back button).
func _get_menu_scene_path() -> String:
	return ""


## Add one card per game-specific section before the shared reset button.
func _populate_stats() -> void:
	pass


# --- Lifecycle ---

func _ready() -> void:
	setup_page("Statistics")
	set_game_heading(_get_game_id(), "%s Statistics" % _get_display_name())
	back_button.pressed.connect(_on_back_pressed)
	AppTheme.bind_theme_changed(self, _build_stats_ui)


func _build_stats_ui() -> void:
	for child in columns.get_children():
		columns.remove_child(child)
		child.queue_free()

	_populate_stats()

	var reset_btn := Button.new()
	reset_btn.text = "Reset All Statistics"
	reset_btn.custom_minimum_size.y = 48
	reset_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	reset_btn.size_flags_vertical = SIZE_SHRINK_BEGIN
	var warning := MenuStyle.warning(Color("ff969e"))
	MenuStyle.button(reset_btn, warning, Color(warning, 0.05), Color(warning, 0.3))
	reset_btn.pressed.connect(_on_reset_pressed)
	columns.add_child(reset_btn)


# --- Shared UI helpers ---

func _add_header(text: String, font_size := 20) -> void:
	var card := PanelContainer.new()
	card.mouse_filter = MOUSE_FILTER_PASS
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.size_flags_vertical = SIZE_SHRINK_BEGIN
	var style := MenuStyle.card()
	style.set_content_margin_all(16)
	card.add_theme_stylebox_override("panel", style)
	columns.add_child(card)
	_section = VBoxContainer.new()
	_section.add_theme_constant_override("separation", 9)
	card.add_child(_section)
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_font_override("font", MenuStyle.bold())
	label.add_theme_color_override("font_color", MenuStyle.game_accent(GameRegistry.get_entry(_get_game_id())))
	_section.add_child(label)


func _add_stat_row(label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", MenuStyle.muted())
	row.add_child(label)
	var value := Label.new()
	value.text = value_text
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_override("font", MenuStyle.bold())
	value.add_theme_color_override("font_color", MenuStyle.ink())
	row.add_child(value)
	_section.add_child(row)


func _add_time_graph(times: Array) -> void:
	var graph: Control = _TimeHistoryGraph.new()
	graph.custom_minimum_size = Vector2(0, 100)
	graph.mouse_filter = Control.MOUSE_FILTER_PASS
	_section.add_child(graph)
	graph.set_times(times)


## Render the standard "Overall" section (Total Games, Current Streak, Best Streak).
func _add_overall_section() -> void:
	var game_id := _get_game_id()
	_add_header("Overall")
	var total_games: int = _stats.get_counter(game_id, "games_started")
	var current_streak: int = _stats.get_counter(game_id, "current_streak")
	var best_streak: int = _stats.get_counter(game_id, "best_streak")
	_add_stat_row("Total Games", str(total_games))
	_add_stat_row("Current Streak", str(current_streak))
	_add_stat_row("Best Streak", str(best_streak))


## Render Best Time, Average Time, and (when non-empty) a time history graph.
func _add_time_summary(best_ms: int, history: Array) -> void:
	var best: float = float(best_ms) / 1000.0 if best_ms > 0 else -1.0
	_add_stat_row("Best Time", _TimeFormat.format_time(best, true) if best >= 0 else "--")

	var avg: float = _compute_average(history)
	_add_stat_row("Average Time", _TimeFormat.format_time(avg, true) if avg >= 0 else "--")

	if not history.is_empty():
		_add_time_graph(history)


## Render a standard timed bucket section (header or subheader, best/average time,
## optional time graph, Started / Completed, optional Abandoned row, optional
## extra_rows as [label, value] pairs, and Completion Rate).
func _add_timed_bucket_section(
	header_text: String,
	best_ms: int,
	history: Array,
	started: int,
	completed: int,
	abandoned: int = -1,
	extra_rows: Array = [],
	use_subheader: bool = false
) -> void:
	_add_header(header_text, 16 if use_subheader else 20)

	_add_time_summary(best_ms, history)

	_add_stat_row("Started / Completed", "%d / %d" % [started, completed])
	if abandoned >= 0:
		_add_stat_row("Abandoned", str(abandoned))

	for row_pair in extra_rows:
		if row_pair is Array and row_pair.size() >= 2:
			_add_stat_row(str(row_pair[0]), str(row_pair[1]))

	var rate: float = (float(completed) / float(started) * 100.0) if started > 0 else 0.0
	_add_stat_row("Completion Rate", "%.0f%%" % rate)


# --- Stat aggregation helpers ---

func _compute_average(times: Array) -> float:
	if times.is_empty():
		return -1.0
	var total := 0.0
	for t in times:
		total += float(t)
	return total / float(times.size())


## Return the "time" values from all history entries for this game where
## filter_fn.call(entry) returns true.
func _get_filtered_time_history(filter_fn: Callable) -> Array:
	var all_history: Array = _stats.get_history(_get_game_id())
	var times: Array = []
	for entry in all_history:
		if entry is Dictionary and entry.has("time") and filter_fn.call(entry):
			times.append(entry["time"])
	return times


# --- Actions ---

func _on_back_pressed() -> void:
	SceneTransition.navigate(return_scene if not return_scene.is_empty() else _get_menu_scene_path())


func _on_reset_pressed() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset Statistics"
	var display_name := _get_display_name()
	var subject := "statistics" if display_name.is_empty() else display_name + " statistics"
	dialog.dialog_text = "Reset all %s?\nThis cannot be undone." % subject
	dialog.ok_button_text = "Reset"
	dialog.cancel_button_text = "Cancel"
	MenuStyle.destructive_confirmation(self, dialog, _reset_stats)


func _reset_stats() -> void:
	_stats.clear(_get_game_id())
	_build_stats_ui()
