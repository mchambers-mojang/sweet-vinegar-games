extends PanelContainer

## Generic replay playback engine.
## Drives game-specific replay rendering through a GameReplayAdapter.
## Handles play/pause, speed cycling, and backward scrubbing for all games.

@onready var back_button: Button = %BackButton
@onready var play_button: Button = %PlayButton
@onready var speed_button: Button = %SpeedButton
@onready var step_back_button: Button = %StepBackButton
@onready var step_forward_button: Button = %StepForwardButton
@onready var restart_button: Button = %RestartButton
@onready var bookmark_button: Button = %BookmarkButton
@onready var practice_button: Button = %PracticeButton
@onready var scrub_bar: HSlider = %ScrubBar
@onready var progress_label: Label = %ProgressLabel
@onready var info_label: Label = %InfoLabel
@onready var adapter_container: Control = %AdapterContainer
@onready var _stage: Control = %Stage
@onready var _game_info: HBoxContainer = %GameInfo
@onready var _transport: PanelContainer = %Transport

var _adapter: GameReplayAdapter = null
var _replay: Dictionary = {}
var _metadata: Dictionary = {}
var _imported_code := ""
var _frames: Array[Dictionary] = []
var _current_frame: int = 0
var _playing: bool = false
var _playback_timer: float = 0.0
var _playback_speed: float = 1.0
var _visual: Control = null
var _initial_state: Dictionary = {}
var _practice_code: PuzzleCode

const SPEED_OPTIONS := [1, 2, 4]
var _speed_index: int = 0
const FRAME_INTERVAL := 0.6


func _ready() -> void:
	MenuStyle.bind_back_shortcut(back_button)
	back_button.pressed.connect(func() -> void:
		SceneTransition.navigate(Scenes.REPLAYS)
	)
	play_button.pressed.connect(_toggle_play)
	speed_button.pressed.connect(_cycle_speed)
	step_back_button.pressed.connect(_step_back)
	step_forward_button.pressed.connect(func() -> void: scrub_to(_current_frame + 1))
	restart_button.pressed.connect(scrub_to.bind(0))
	bookmark_button.pressed.connect(_toggle_bookmark)
	practice_button.pressed.connect(_play_from_here)
	%ShareButton.pressed.connect(_share)
	scrub_bar.value_changed.connect(_on_scrub_bar_value_changed)
	_stage.resized.connect(_layout)
	_game_info.minimum_size_changed.connect(_layout)
	_transport.minimum_size_changed.connect(_layout)
	AppTheme.bind_theme_changed(self, _apply_theme)
	set_process(false)

	var replay := ReplaySystem.get_pending_playback()
	if not replay.is_empty():
		_load_replay(replay)
	_layout()


## Only the library's index provides a local id. An imported replay can have
## the same id as a local one and must never read or change that recording.
func setup_actions(metadata: Dictionary, imported_code: String) -> void:
	_metadata = metadata
	_imported_code = imported_code
	bookmark_button.visible = not _metadata.is_empty()
	%ShareButton.visible = bookmark_button.visible or not _imported_code.is_empty()
	_style_bookmark()


func _share() -> void:
	var code := _imported_code if _metadata.is_empty() else ReplaySystem.export_replay_code(_metadata.id)
	ReplayUI.share(self, code)


func _toggle_bookmark() -> void:
	ReplayUI.toggle_bookmark(self, _metadata, func(deleted: bool) -> void:
		if deleted:
			SceneTransition.navigate(Scenes.REPLAYS)
		else:
			_style_bookmark()
	)


func _style_bookmark() -> void:
	var saved := bool(_metadata.get("bookmarked", false))
	bookmark_button.icon = ReplayUI.BOOKMARKED if saved else ReplayUI.BOOKMARK
	bookmark_button.accessibility_name = "Remove bookmark" if saved else "Bookmark"
	var tint := MenuStyle.ink()
	if saved:
		tint = Color("ffcf6c") if MenuStyle.neon() else MenuStyle.accent()
	MenuStyle.button(bookmark_button, tint, Color(MenuStyle.ink(), 0.05), Color(MenuStyle.ink(), 0.16), 21)


func _apply_theme() -> void:
	var background := Color("05182c") if MenuStyle.neon() else MenuStyle.background()
	add_theme_stylebox_override("panel", MenuStyle.panel(background, 0))
	$Sky.visible = MenuStyle.neon()
	# Keep the board's own game-specific glow while toning down the chrome.
	for part in [%TopBar, _game_info, _transport]:
		part.modulate = MenuStyle.content_tint()
	for label in [%TopBar/Title, %GameTitle, info_label]:
		label.add_theme_color_override("font_color", MenuStyle.ink())
	for label in [%GameDetails, progress_label]:
		label.add_theme_color_override("font_color", MenuStyle.muted())
	for button in [back_button, bookmark_button, %ShareButton]:
		MenuStyle.circle(button)
	_style_bookmark()
	var panel := MenuStyle.card()
	panel.set_content_margin_all(18)
	_transport.add_theme_stylebox_override("panel", panel)
	for button in [restart_button, step_back_button, step_forward_button, speed_button]:
		MenuStyle.circle(button)
		MenuStyle.button(button, MenuStyle.ink(), Color.TRANSPARENT, Color.TRANSPARENT, 22)
	var accent := MenuStyle.accent()
	MenuStyle.button(practice_button, accent, Color(accent, 0.08), Color(accent, 0.32))
	MenuStyle.primary(play_button, accent, 27)
	var face := play_button.get_theme_stylebox("normal") as StyleBoxFlat
	face.shadow_color = Color(accent, 0.18)
	face.shadow_size = 14
	scrub_bar.self_modulate = accent
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := MenuStyle.panel(Color.WHITE if state != "slider" else Color(1, 1, 1, 0.22), 3)
		track.content_margin_top = 5
		scrub_bar.add_theme_stylebox_override(state, track)


## Rearrange the same three controls so resizing never resets playback.
func _layout() -> void:
	var bounds := _stage.size
	if bounds.x <= 0 or bounds.y <= 0:
		return
	var wide := bounds.x >= 740
	var gap := 58.0 if wide else 30.0
	var side := minf(floorf(bounds.x * 0.52), bounds.y - 24) if wide else minf(bounds.x, 540)
	var width := bounds.x - side - gap if wide else side
	_game_info.size = Vector2(width, 0)
	_transport.size = Vector2(width, 0)
	var text_height := _game_info.size.y + _transport.size.y
	if wide:
		adapter_container.position = Vector2(0, (bounds.y - side) * 0.5).floor()
		_game_info.position = Vector2(side + gap, (bounds.y - text_height) * 0.5).floor()
		_transport.position = _game_info.position + Vector2(0, _game_info.size.y + 26)
	else:
		side = minf(side, bounds.y - text_height - 2 * gap - 24)
		var space := bounds.y - text_height - side - 2 * gap
		_game_info.position = Vector2((bounds.x - width) * 0.5, space * 0.31).floor()
		adapter_container.position = Vector2((bounds.x - side) * 0.5, _game_info.position.y + _game_info.size.y + gap).floor()
		_transport.position = Vector2(_game_info.position.x, adapter_container.position.y + side + gap)
	adapter_container.size = Vector2.ONE * side


func _load_replay(replay: Dictionary) -> void:
	_replay = replay
	var header: Dictionary = _replay.get("header", {})
	var game_mode := str(header.get("game_mode", ""))

	_adapter = _create_adapter(game_mode)
	if _adapter == null:
		push_error("ReplayPlayer: Unknown game mode '%s'" % game_mode)
		return
	var entry := ReplayUI.game(replay)
	%GameTitle.text = ReplayUI.title(replay)
	%GameDetails.text = ReplayUI.details(replay)
	%Cover.texture = entry.cover if entry else null
	_initial_state = _adapter.get_initial_state(_replay)

	# Build the board visual and add it to the container.
	# add_child() triggers _ready() synchronously on the new node when the
	# parent is already inside the scene tree, so the board is fully
	# initialized by the time reset_to_state() is called below.
	_visual = _adapter.setup_playback(_initial_state)
	if _visual == null:
		push_error("ReplayPlayer: Adapter returned null visual for '%s'" % game_mode)
		return
	_visual.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_visual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	adapter_container.add_child(_visual)
	_visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Board _ready() has now run; initialize to the recorded initial state.
	_adapter.reset_to_state(_initial_state, _visual)

	# Collect only visually meaningful frames, applying both the type filter
	# and the adapter's fine-grained per-frame filter.
	var visual_types := _adapter.get_visual_event_types()
	_frames = []
	for frame in _replay.get("frames", []):
		var event_type := str(frame.get("input_event", {}).get("type", ""))
		if visual_types.is_empty() or event_type in visual_types:
			if _adapter.should_include_frame(frame):
				_frames.append(frame)

	_current_frame = 0
	_playing = false
	_practice_code = null
	if not _frames.is_empty() and _adapter.can_practice(_visual):
		var recorded_seed: Variant = header.get("seed")
		# JSON reads ordinary seeds as floats; ReplaySystem restores larger seeds as ints.
		if recorded_seed is float and absf(recorded_seed) <= ReplaySystem.MAX_JSON_INT \
				and recorded_seed == floorf(recorded_seed):
			recorded_seed = int(recorded_seed)
		var snapshot := _adapter.practice_state(_visual)
		snapshot["random_seed"] = recorded_seed
		# A replay's position contains the moves, not the generation metadata.
		var version: Variant = _initial_state.get("generator_version", 1)
		if version is float and version == floorf(version) and version >= 1 and version <= ReplaySystem.MAX_JSON_INT:
			version = int(version)
		snapshot["generator_version"] = version
		_practice_code = PuzzleCode.from_state(game_mode, snapshot)
	practice_button.visible = _practice_code != null
	_update_ui()


func _play_from_here() -> void:
	if _playing or not _practice_code or SceneTransition.is_transitioning:
		return
	if not _adapter.can_practice(_visual) or not PuzzleCode.supports(_practice_code.entry):
		ReplayUI.toast(self, "Practice isn't available at this move.")
		return
	var snapshot := _adapter.practice_state(_visual)
	var config := _practice_code.entry.menu_config
	if not config.game_rules.is_empty():
		GameRulesRegistry.register_rules(config.game_id, config.game_rules)
	SceneTransition.push(config.game_scene_path, func(screen: GameScreen) -> void:
		screen.launch_practice(_practice_code, Scenes.REPLAY_VIEWER, snapshot)
	)


func _toggle_play() -> void:
	if _adapter == null or _visual == null or _frames.is_empty():
		return
	if _current_frame >= _frames.size():
		# Reset to beginning for replay
		_current_frame = 0
		_adapter.reset_to_state(_initial_state, _visual)

	_playing = not _playing
	_playback_timer = 0.0
	set_process(_playing)
	_update_ui()


func _cycle_speed() -> void:
	_speed_index = (_speed_index + 1) % SPEED_OPTIONS.size()
	_playback_speed = SPEED_OPTIONS[_speed_index]
	speed_button.text = str(int(_playback_speed)) + "×"


func _step_back() -> void:
	scrub_to(_current_frame - 1)


## Jump to an arbitrary frame index, rebuilding state from scratch when going backward.
func scrub_to(target_frame: int) -> void:
	if _adapter == null or _visual == null:
		return
	target_frame = clampi(target_frame, 0, _frames.size())
	_playing = false
	set_process(false)
	_adapter.reset_to_state(_initial_state, _visual)
	for i in range(maxi(target_frame - 1, 0)):
		_adapter.apply_frame(_frames[i], _visual, true)
	if target_frame > 0:
		_adapter.apply_frame(_frames[target_frame - 1], _visual, false)
	_current_frame = target_frame
	_update_ui()


func _on_scrub_bar_value_changed(value: float) -> void:
	scrub_to(int(value))


func _process(delta: float) -> void:
	if not _playing:
		return
	_playback_timer += delta * _playback_speed
	while _playback_timer >= FRAME_INTERVAL and _current_frame < _frames.size():
		_playback_timer -= FRAME_INTERVAL
		_adapter.apply_frame(_frames[_current_frame], _visual)
		_current_frame += 1
		_update_ui()

	if _current_frame >= _frames.size():
		_playing = false
		set_process(false)
		_update_ui()


func _update_ui() -> void:
	var total := _frames.size()
	progress_label.text = "%s / %s" % [
		TimeFormat.format_time(_get_current_time_seconds()),
		TimeFormat.format_time(_get_total_time_seconds()),
	]
	play_button.icon = AppTheme.get_icon("pause" if _playing else "play")
	play_button.accessibility_name = "Pause" if _playing else "Play"
	info_label.text = "Move %d of %d" % [_current_frame, total] if total else "No recorded moves"
	play_button.disabled = total == 0
	speed_button.disabled = total == 0
	restart_button.disabled = _current_frame == 0 and not _playing
	step_back_button.disabled = _current_frame <= 0
	step_forward_button.disabled = _current_frame >= total
	practice_button.disabled = not _practice_code or _playing or not _adapter.can_practice(_visual)
	scrub_bar.editable = total > 0
	scrub_bar.max_value = maxi(total, 1)
	scrub_bar.set_value_no_signal(_current_frame)


func _get_current_time_seconds() -> float:
	if _current_frame <= 0:
		return 0.0
	if _current_frame >= _frames.size():
		return _get_total_time_seconds()
	return float(_frames[_current_frame - 1].get("tick", 0)) / 1000.0


func _get_total_time_seconds() -> float:
	var footer: Dictionary = _replay.get("footer", {})
	return float(footer.get("duration", 0.0))


func _create_adapter(game_mode: String) -> GameReplayAdapter:
	return GameRegistry.create_replay_adapter(game_mode)
