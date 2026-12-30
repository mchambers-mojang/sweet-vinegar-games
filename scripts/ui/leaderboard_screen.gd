class_name LeaderboardScreen
extends CollectionPage

## Full-screen leaderboard view. Shows top 10 + pinned player rank.
## Navigated from a Game Menu via SceneTransition.navigate() with a setup callback.

const TimeFormat := preload("res://scripts/utils/time_format.gd")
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

@onready var _mode_dropdown: OptionButton = %ModeDropdown
@onready var _status_label: Label = %StatusLabel
@onready var _entry_list: VBoxContainer = %EntryList
@onready var _player_row: MarginContainer = %PlayerRow
@onready var _http: HTTPRequest = $HTTPRequest


func _ready() -> void:
	setup_page("Leaderboard")
	_http.request_completed.connect(_on_request_completed)
	back_button.pressed.connect(_on_back_pressed)
	_mode_dropdown.item_selected.connect(_on_mode_selected)
	AppTheme.bind_theme_changed(self, _apply_theme)
	if not _game_id.is_empty():
		_apply_setup()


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
	_mode_dropdown.clear()
	_current_mode = ""
	if _modes.size() > 1:
		_mode_dropdown.visible = true
		for i in range(_modes.size()):
			_mode_dropdown.add_item(_mode_labels[i] if i < _mode_labels.size() else _modes[i], i)
		var clamped_idx := clampi(_pending_selected_index, 0, _modes.size() - 1)
		_mode_dropdown.selected = clamped_idx
		_current_mode = _modes[clamped_idx]
	elif _modes.size() == 1:
		_mode_dropdown.visible = false
		_current_mode = _modes[0]
	else:
		_mode_dropdown.visible = false

	_fetch()


func _on_mode_selected(index: int) -> void:
	if index >= 0 and index < _modes.size():
		_current_mode = _modes[index]
		_fetch()


func _on_back_pressed() -> void:
	SceneTransition.navigate(_return_scene)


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
	_status_label.visible = true
	_status_label.text = msg
	_entry_list.visible = false
	_player_row.visible = false


func _show_data(data: Dictionary) -> void:
	_sync_personal_best(data.get("player_score"))
	_standings = data
	_render_rows()


func _render_rows() -> void:
	var top: Array = _standings.get("top", [])
	var player_rank = _standings.get("player_rank")
	var player_score = _standings.get("player_score")
	_status_label.visible = top.is_empty()
	if top.is_empty():
		_status_label.text = "No scores yet"

	_entry_list.visible = not top.is_empty()
	for list in [_entry_list, _player_row]:
		for child in list.get_children():
			list.remove_child(child)
			child.queue_free()

	var device_id: String = PlayerIdentity.device_id
	var player_in_top := false

	for entry in top.slice(0, 10):
		var is_player: bool = not device_id.is_empty() and entry.get("device_id", "") == device_id
		if is_player:
			player_in_top = true
		var rank: int = entry.get("rank", 0)
		var display_name: String = entry.get("display_name", "???")
		var value: float = entry.get("value", 0.0)
		var row := _create_entry_row(rank, display_name, value, is_player, entry.get("puzzle_code"))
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
		puzzle_code: Variant) -> PanelContainer:
	var accent := MenuStyle.game_accent(GameRegistry.get_entry(_game_id))
	var card := PanelContainer.new()
	card.mouse_filter = MOUSE_FILTER_PASS
	card.custom_minimum_size.y = 52
	var style := MenuStyle.card()
	style.set_content_margin_all(12)
	if is_player:
		style.bg_color = Color(accent, 0.13)
		style.border_color = Color(accent, 0.8)
	card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var rank_label := Label.new()
	rank_label.text = "#%d" % rank
	rank_label.custom_minimum_size.x = 36
	rank_label.add_theme_font_override("font", MenuStyle.bold())
	rank_label.add_theme_color_override("font_color", accent if rank <= 3 or is_player else MenuStyle.muted())
	row.add_child(rank_label)

	var name_label := Label.new()
	name_label.text = "You · " + display_name if is_player else display_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_color_override("font_color", MenuStyle.ink())
	row.add_child(name_label)

	if puzzle_code is String:
		var code := PuzzleCode.parse(puzzle_code)
		if code and code.entry.id == _game_id:
			style.content_margin_top = 4
			style.content_margin_bottom = 4
			row.add_child(PuzzleCodeDialog.details_button(self, code))

	var value_label := Label.new()
	value_label.text = _format_value(value)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_override("font", MenuStyle.bold())
	value_label.add_theme_color_override("font_color", accent if is_player else MenuStyle.ink())
	row.add_child(value_label)
	return card


func _format_value(value: float) -> String:
	if _is_time_based:
		return TimeFormat.format_time(value)
	return str(int(value))


func _apply_theme() -> void:
	MenuStyle.button(_mode_dropdown, MenuStyle.ink(), Color(MenuStyle.ink(), 0.06), Color(MenuStyle.ink(), 0.18))
	MenuStyle.pad_button(_mode_dropdown, 14)
	_status_label.add_theme_stylebox_override("normal", MenuStyle.card())
	_status_label.add_theme_color_override("font_color", MenuStyle.muted())
	if not _standings.is_empty():
		_render_rows()
