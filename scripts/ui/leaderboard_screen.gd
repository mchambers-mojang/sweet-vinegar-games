class_name LeaderboardScreen
extends CollectionPage

## Full-screen leaderboard view. Shows top 10 + pinned player rank.
## Navigated from a Game Menu via SceneTransition.navigate() with a setup callback.

const TimeFormat := preload("res://scripts/utils/time_format.gd")
const Medal := preload("res://scripts/achievements/achievement_medal.gd")
const PODIUM := ["Gold", "Silver", "Bronze"]
const TROPHY := preload("res://assets/achievements/trophy.svg")
const ONLINE := preload("res://assets/icons/menu_online.svg")
const CACHE_TTL := 30.0

var _game_id: String = ""
var _modes: PackedStringArray = PackedStringArray()
var _mode_labels: PackedStringArray = PackedStringArray()
var _is_time_based: bool = true
var _return_scene: String = ""
var _current_mode: String = ""

var _cache: Dictionary = {}
var _inflight_key: String = ""
var _stats: Object = GameStatsManager
var _standings: Dictionary = {}
var _accent: Color

@onready var _mode_dropdown: OptionButton = %ModeDropdown
@onready var _mode_label := MenuStyle.section("Mode")
@onready var _players_label := MenuStyle.section("Top players")
@onready var _metric_label := MenuStyle.section("")
@onready var _status_label: Label = %StatusLabel
@onready var _entry_list: VBoxContainer = %EntryList
@onready var _player_row: MarginContainer = %PlayerRow
@onready var _http: HTTPRequest = $HTTPRequest


func _ready() -> void:
	setup_page("Leaderboard")
	%ModePicker.add_child(_mode_label)
	%ModePicker.move_child(_mode_label, 0)
	_players_label.size_flags_horizontal = SIZE_EXPAND_FILL
	%Heading.add_child(_players_label)
	%Heading.add_child(_metric_label)
	_http.request_completed.connect(_on_request_completed)
	LeaderboardManager.score_synced.connect(_on_score_synced)
	back_button.pressed.connect(_on_back_pressed)
	_mode_dropdown.item_selected.connect(_on_mode_selected)
	scroll.resized.connect(_fit_popup)
	AppTheme.bind_theme_changed(self, _apply_theme, false)
	if not _game_id.is_empty():
		_apply_setup()
	else:
		_style_controls()


## Called by the Game Menu after the screen enters the scene tree.
func setup(game_id: String, modes: PackedStringArray, mode_labels: PackedStringArray,
		is_time_based: bool, selected_index: int, return_scene: String) -> void:
	_game_id = game_id
	_modes = modes
	_mode_labels = mode_labels
	_is_time_based = is_time_based
	_return_scene = return_scene
	_pending_selected_index = selected_index
	if is_node_ready():
		_apply_setup()


var _pending_selected_index: int = 0

func _apply_setup() -> void:
	var entry := GameRegistry.get_entry(_game_id)
	set_game_heading(_game_id, entry.title + " Leaderboard" if entry else "Leaderboard")
	_metric_label.text = "BEST TIME" if _is_time_based else "HIGH SCORE"
	%ModePicker.visible = _modes.size() > 1
	_mode_dropdown.visible = %ModePicker.visible
	_mode_dropdown.clear()
	_current_mode = ""
	if _modes.size() > 1:
		for i in range(_modes.size()):
			_mode_dropdown.add_item(_mode_labels[i] if i < _mode_labels.size() else _modes[i], i)
		var clamped_idx := clampi(_pending_selected_index, 0, _modes.size() - 1)
		_mode_dropdown.selected = clamped_idx
		_current_mode = _modes[clamped_idx]
	elif _modes.size() == 1:
		_current_mode = _modes[0]

	_style_controls()
	_fetch()


func _on_mode_selected(index: int) -> void:
	if index >= 0 and index < _modes.size():
		_current_mode = _modes[index]
		_fetch()


func _fit_popup() -> void:
	# Long variant lists should scroll below the picker, clear of the safe area.
	_mode_dropdown.get_popup().max_size = Vector2i(scroll.size)


func _on_back_pressed() -> void:
	SceneTransition.navigate(_return_scene)


func _on_score_synced(game_id: String, mode: String) -> void:
	_cache.erase("%s:%s" % [game_id, mode])
	if game_id == _game_id and mode == _current_mode and is_inside_tree():
		_fetch()


func _fetch() -> void:
	# A cached selection must also cancel any request for the previous mode.
	_http.cancel_request()
	scroll.scroll_vertical = 0
	if _current_mode.is_empty():
		_show_status("No leaderboard for this mode")
		return

	var key := "%s:%s" % [_game_id, _current_mode]
	_inflight_key = key

	# Serve from cache if fresh
	if _cache.has(key):
		var entry: Dictionary = _cache[key]
		var cache_time := float(entry.get("time", 0.0))
		if Time.get_unix_time_from_system() - cache_time < CACHE_TTL:
			_show_data(entry.get("data", {}))
			return

	_show_status("Loading…")

	var device_id: String = PlayerIdentity.device_id
	var url := "%s/leaderboard?game=%s&mode=%s&device_id=%s" % [
		PlayerIdentity.REST_BASE_URL, _game_id, _current_mode, device_id,
	]
	if _http.request(url) != OK:
		_show_status("Network error")


func _on_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray,
) -> void:
	var key := "%s:%s" % [_game_id, _current_mode]
	if _inflight_key != key:
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_show_status("Leaderboard unavailable")
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		_show_status("Leaderboard unavailable")
		return
	_cache[key] = {
		"time": Time.get_unix_time_from_system(),
		"data": parsed,
	}
	_show_data(parsed)


func _show_status(msg: String) -> void:
	_standings = {}
	_set_board_message(msg, ONLINE)
	_player_row.visible = false


func _set_board_message(msg: String, icon: Texture2D = null) -> void:
	%Status.visible = not msg.is_empty()
	%StatusIcon.texture = icon
	%StatusIcon.modulate = _accent if icon == ONLINE else Color.WHITE
	_status_label.text = msg
	%Heading.visible = msg.is_empty()
	_entry_list.visible = msg.is_empty()


func _show_data(data: Dictionary) -> void:
	_sync_personal_best(data.get("player_score"))
	_standings = data
	_render_rows()


func _render_rows() -> void:
	var top: Array = _standings.get("top", [])
	var player_rank = _standings.get("player_rank")
	var player_score = _standings.get("player_score")
	if top.is_empty():
		_set_board_message("No scores yet", TROPHY)
	else:
		_set_board_message("")

	for list in [_entry_list, _player_row]:
		for child in list.get_children():
			list.remove_child(child)
			child.queue_free()

	var device_id: String = PlayerIdentity.device_id
	var player_in_top := false

	var count := mini(top.size(), 10)
	for i in count:
		var entry: Dictionary = top[i]
		var is_player: bool = not device_id.is_empty() and entry.get("device_id", "") == device_id
		if is_player:
			player_in_top = true
		var rank: int = entry.get("rank", 0)
		var display_name: String = entry.get("display_name", "???")
		var value: float = entry.get("value", 0.0)
		var row := _create_entry_row(rank, display_name, value, is_player, entry.get("puzzle_code"), i < count - 1)
		_entry_list.add_child(row)

	# Pinned player row (shown only if not in top 10)
	if player_rank != null and not player_in_top and player_score != null:
		_player_row.visible = true
		_player_row.add_child(_create_entry_row(int(player_rank), PlayerIdentity.display_name,
				float(player_score), true, _standings.get("player_puzzle_code")))
	else:
		_player_row.visible = false


func _sync_personal_best(player_score: Variant) -> void:
	if player_score == null or _game_id != "blockudoku" or _current_mode != "standard":
		return
	var remote_best := int(player_score)
	var local_best: int = _stats.get_counter("blockudoku", "high_score")
	if remote_best > local_best:
		_stats.set_counter("blockudoku", "high_score", remote_best)


func _create_entry_row(rank: int, display_name: String, value: float, is_player: bool,
		puzzle_code: Variant, divider := false) -> PanelContainer:
	var podium := rank >= 1 and rank <= PODIUM.size()
	var card := PanelContainer.new()
	card.mouse_filter = MOUSE_FILTER_PASS
	card.custom_minimum_size.y = 64 if podium else 50
	var style := MenuStyle.panel(Color.TRANSPARENT, 0)
	if is_player:
		style = MenuStyle.panel(Color(_accent, 0.13), 15, Color(_accent, 0.8))
		style.border_width_left = 4
	elif divider:
		style.border_width_bottom = 1
		style.border_color = Color(MenuStyle.ink(), 0.12)
	style.content_margin_left = 10
	style.content_margin_right = 14
	card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	if podium:
		var medal := Medal.new({"tier": PODIUM[rank - 1], "unlocked": true, "is_visible": true})
		medal.set_inscription("#%d" % rank)
		row.add_child(medal)
	else:
		row.add_child(_rank_label(rank, is_player))

	var name_label := Label.new()
	name_label.text = "You · " + display_name if is_player else display_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_color_override("font_color", MenuStyle.ink())
	if podium or is_player:
		name_label.add_theme_font_override("font", MenuStyle.bold())
	row.add_child(name_label)

	if puzzle_code is String:
		var code := PuzzleCode.parse(puzzle_code)
		if code and code.entry.id == _game_id:
			row.add_child(PuzzleCodeDialog.details_button(self, code))

	var value_label := Label.new()
	value_label.text = _format_value(value)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_override("font", MenuStyle.bold())
	value_label.add_theme_font_size_override("font_size", 18 if podium or is_player else 16)
	var ink := MenuStyle.ink()
	value_label.add_theme_color_override("font_color", _accent.lerp(ink, 0.35) if is_player else ink)
	row.add_child(value_label)
	return card


func _rank_label(rank: int, is_player: bool) -> Label:
	var label := Label.new()
	label.text = "#%d" % rank
	label.custom_minimum_size.x = Medal.MEDAL_SIZE.x
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", MenuStyle.bold())
	if is_player:
		var fill := _accent.lightened(0.2) if AppTheme.uses_glow() else _accent
		var badge := MenuStyle.panel(fill, 12)
		badge.set_content_margin_all(5)
		label.add_theme_stylebox_override("normal", badge)
		label.add_theme_color_override("font_color", MenuStyle.on_accent(fill))
	else:
		label.add_theme_color_override("font_color", MenuStyle.muted())
	return label


func _format_value(value: float) -> String:
	if _is_time_based:
		return TimeFormat.format_time(value)
	return str(int(value))


func _apply_theme() -> void:
	_style_controls()
	if not _standings.is_empty():
		_render_rows()


func _style_controls() -> void:
	_accent = MenuStyle.game_accent(GameRegistry.get_entry(_game_id))
	var ink := MenuStyle.ink()
	for label in [_mode_label, _players_label, _metric_label]:
		label.add_theme_color_override("font_color", MenuStyle.muted())
	%Trophy.modulate = _accent
	var board := MenuStyle.card()
	board.set_content_margin_all(4)
	%Board.add_theme_stylebox_override("panel", board)
	_status_label.add_theme_font_override("font", MenuStyle.bold())
	_status_label.add_theme_color_override("font_color", ink)
	if %StatusIcon.texture == ONLINE:
		%StatusIcon.modulate = _accent
	MenuStyle.button(_mode_dropdown, ink, Color(_accent, 0.09), Color(_accent, 0.45))
	MenuStyle.pad_button(_mode_dropdown, 14)
	_mode_dropdown.add_theme_font_override("font", MenuStyle.bold())
	var popup := _mode_dropdown.get_popup()
	var panel := MenuStyle.panel(MenuStyle.background().lerp(ink, 0.06), 0, Color(_accent, 0.4))
	panel.set_content_margin_all(8)
	popup.add_theme_stylebox_override("panel", panel)
	popup.add_theme_stylebox_override("hover", MenuStyle.panel(Color(_accent, 0.14), 8))
	popup.add_theme_font_size_override("font_size", 15)
	popup.add_theme_color_override("font_color", ink)
	popup.add_theme_color_override("font_hover_color", ink)
	popup.add_theme_constant_override("v_separation", 22)
