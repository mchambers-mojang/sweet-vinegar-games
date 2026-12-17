extends Control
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

@onready var back_button: Button = get_node_or_null("%BackButton") as Button
@onready var title_label: Label = get_node_or_null("%Title") as Label
@onready var stats_list: VBoxContainer = get_node_or_null("%StatsList") as VBoxContainer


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


## Populate stats_list with game-specific sections.
## Called by _build_stats_ui() after clearing stats_list and before appending
## the standard "Reset All Statistics" button.
func _populate_stats() -> void:
	pass


# --- Lifecycle ---

func _ready() -> void:
	if back_button:
		back_button.pressed.connect(_on_back_pressed)
	if title_label and not _get_display_name().is_empty():
		title_label.text = "%s Statistics" % _get_display_name()
	_build_stats_ui()
	_apply_theme()
	AppTheme.theme_changed.connect(_on_theme_changed)


func _exit_tree() -> void:
	if AppTheme.theme_changed.is_connected(_on_theme_changed):
		AppTheme.theme_changed.disconnect(_on_theme_changed)


func _build_stats_ui() -> void:
	if stats_list == null:
		return
	for child in stats_list.get_children():
		stats_list.remove_child(child)
		if is_inside_tree():
			child.queue_free()
		else:
			child.free()

	_populate_stats()

	var reset_btn := Button.new()
	reset_btn.text = "Reset All Statistics"
	reset_btn.custom_minimum_size = Vector2(0, 44)
	reset_btn.pressed.connect(_on_reset_pressed)
	stats_list.add_child(reset_btn)


# --- Shared UI helpers ---

func _add_header(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	stats_list.add_child(label)


func _add_subheader(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 16)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	stats_list.add_child(label)


func _add_stat_row(label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	var value := Label.new()
	value.text = value_text
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(value)
	stats_list.add_child(row)


func _add_separator() -> void:
	var sep := HSeparator.new()
	sep.custom_minimum_size = Vector2(0, 10)
	sep.mouse_filter = Control.MOUSE_FILTER_PASS
	stats_list.add_child(sep)


func _add_time_graph(times: Array) -> void:
	var graph: Control = _TimeHistoryGraph.new()
	graph.custom_minimum_size = Vector2(0, 100)
	graph.mouse_filter = Control.MOUSE_FILTER_PASS
	stats_list.add_child(graph)
	graph.set_times(times)


## Render the standard "Overall" section (Total Games, Current Streak, Best Streak)
## followed by a separator.
func _add_overall_section() -> void:
	var game_id := _get_game_id()
	_add_header("Overall")
	var total_games: int = _stats.get_counter(game_id, "games_started")
	var current_streak: int = _stats.get_counter(game_id, "current_streak")
	var best_streak: int = _stats.get_counter(game_id, "best_streak")
	_add_stat_row("Total Games", str(total_games))
	_add_stat_row("Current Streak", str(current_streak))
	_add_stat_row("Best Streak", str(best_streak))
	_add_separator()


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
## extra_rows as [label, value] pairs, Completion Rate, and trailing separator).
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
	if use_subheader:
		_add_subheader(header_text)
	else:
		_add_header(header_text)

	_add_time_summary(best_ms, history)

	_add_stat_row("Started / Completed", "%d / %d" % [started, completed])
	if abandoned >= 0:
		_add_stat_row("Abandoned", str(abandoned))

	for row_pair in extra_rows:
		if row_pair is Array and row_pair.size() >= 2:
			_add_stat_row(str(row_pair[0]), str(row_pair[1]))

	var rate: float = (float(completed) / float(started) * 100.0) if started > 0 else 0.0
	_add_stat_row("Completion Rate", "%.0f%%" % rate)
	_add_separator()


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


# --- Theme & actions ---

func _apply_theme() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = AppTheme.get_color("background")
	add_theme_stylebox_override("panel", style)


func _on_theme_changed(_dark: bool) -> void:
	_apply_theme()


func _on_back_pressed() -> void:
	SceneTransition.navigate(_get_menu_scene_path())


func _on_reset_pressed() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset Statistics"
	var display_name := _get_display_name()
	if display_name.is_empty():
		dialog.dialog_text = "Are you sure? This will permanently\ndelete all statistics."
	else:
		dialog.dialog_text = "Are you sure? This will permanently\ndelete all %s statistics." % display_name
	dialog.ok_button_text = "Reset"
	dialog.cancel_button_text = "Cancel"
	dialog.min_size = Vector2i(300, 0)
	add_child(dialog)
	dialog.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.popup_centered()
	dialog.confirmed.connect(func() -> void:
		_reset_stats()
		dialog.queue_free()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())


func _reset_stats() -> void:
	_stats.clear(_get_game_id())
	_build_stats_ui()
