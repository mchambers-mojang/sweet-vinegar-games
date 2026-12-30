extends Node

## Shared, cached sound palette and touch vibration. See docs/audio-design.md.


# ============================================================
# Sound
# ============================================================

var _players: Array[AudioStreamPlayer] = []
const POOL_SIZE := 12
const SAMPLE_RATE := 44100
const SFX_BUS_NAME := &"SFX"
const MIN_AUDIBLE_VOLUME := 0.0001
const MUTED_VOLUME_DB := -80.0
const QUIET_MIN_PRIORITY := 2  # Hints, errors, milestones and outcomes.
const SOUNDS := {
	&"select": [preload("res://assets/audio/select_1.wav"), preload("res://assets/audio/select_2.wav")],
	&"place": [preload("res://assets/audio/place_1.wav"), preload("res://assets/audio/place_2.wav")],
	&"pencil": [preload("res://assets/audio/pencil_1.wav"), preload("res://assets/audio/pencil_2.wav")],
	&"erase": [preload("res://assets/audio/erase_1.wav"), preload("res://assets/audio/erase_2.wav")],
	&"error": [preload("res://assets/audio/error_1.wav")],
	&"unit_complete": [preload("res://assets/audio/unit_complete_1.wav")],
	&"hint": [preload("res://assets/audio/hint_1.wav")],
	&"win": [preload("res://assets/audio/win_1.wav")],
	&"shot": [preload("res://assets/audio/shot_1.wav"), preload("res://assets/audio/shot_2.wav")],
	&"impact": [preload("res://assets/audio/impact_1.wav"), preload("res://assets/audio/impact_2.wav")],
	&"wall": [preload("res://assets/audio/wall_1.wav"), preload("res://assets/audio/wall_2.wav")],
	&"reload": [preload("res://assets/audio/reload_1.wav")],
	&"goal": [preload("res://assets/audio/goal_1.wav")],
	&"loss": [preload("res://assets/audio/loss_1.wav")],
	&"water": [preload("res://assets/audio/water_1.wav"), preload("res://assets/audio/water_2.wav")],
	&"pour": [preload("res://assets/audio/pour_1.wav"), preload("res://assets/audio/pour_2.wav")],
	&"drain": [preload("res://assets/audio/drain_1.wav"), preload("res://assets/audio/drain_2.wav")],
	&"mirror_place": [preload("res://assets/audio/mirror_place_1.wav"), preload("res://assets/audio/mirror_place_2.wav")],
	&"mirror_turn": [preload("res://assets/audio/mirror_turn_1.wav"), preload("res://assets/audio/mirror_turn_2.wav")],
	&"electric": [preload("res://assets/audio/electric_1.wav"), preload("res://assets/audio/electric_2.wav")],
	&"wood": [preload("res://assets/audio/wood_1.wav"), preload("res://assets/audio/wood_2.wav")],
	&"pop": [preload("res://assets/audio/pop_1.wav"), preload("res://assets/audio/pop_2.wav")],
	&"stone": [preload("res://assets/audio/stone_1.wav"), preload("res://assets/audio/stone_2.wav")],
	&"shatter": [preload("res://assets/audio/shatter_1.wav"), preload("res://assets/audio/shatter_2.wav")],
}
# Gain, pitch spread, minimum interval (ms), priority. All sources are -18 dBFS RMS.
const PROFILES := {
	&"select": [-24.0, 0.035, 80, 0],
	&"place": [-18.0, 0.018, 75, 1],
	&"pencil": [-23.0, 0.035, 75, 0],
	&"erase": [-21.0, 0.03, 90, 1],
	&"error": [-20.0, 0.0, 250, 2],
	&"unit_complete": [-16.0, 0.0, 300, 2],
	&"hint": [-17.0, 0.0, 450, 2],
	&"win": [-14.0, 0.0, 1050, 3],
	&"shot": [-19.0, 0.08, 45, 0],
	&"impact": [-18.0, 0.10, 65, 1],
	&"wall": [-24.0, 0.12, 90, 0],
	&"reload": [-18.0, 0.035, 100, 1],
	&"goal": [-10.0, 0.015, 250, 2],
	&"loss": [-18.0, 0.0, 700, 3],
	&"water": [-19.0, 0.025, 90, 1],
	&"pour": [-21.0, 0.025, 90, 1],
	&"drain": [-21.0, 0.025, 90, 1],
	&"mirror_place": [-20.0, 0.018, 80, 1],
	&"mirror_turn": [-21.0, 0.018, 75, 1],
	&"electric": [-19.0, 0.018, 75, 1],
	&"wood": [-19.0, 0.025, 75, 1],
	&"pop": [-19.0, 0.03, 70, 1],
	&"stone": [-18.0, 0.025, 75, 1],
	&"shatter": [-18.0, 0.015, 350, 2],
}

var _rng := RandomNumberGenerator.new()
var _last_played: Dictionary = {}
var _last_variant: Dictionary = {}
var _last_pitch: Dictionary = {}
var _priorities: Array[int] = []
var _started: Array[int] = []
var _last_sound_frame: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	for i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = "SFX"
		add_child(player)
		_players.append(player)
		_priorities.append(-1)
		_started.append(0)
	get_tree().node_added.connect(_on_node_added)
	_bind_existing_controls(get_tree().root)
	apply_sfx_bus_volume()
	if is_instance_valid(PlatformSettings) and not PlatformSettings.settings_changed.is_connected(_on_settings_changed):
		PlatformSettings.settings_changed.connect(_on_settings_changed)


func _exit_tree() -> void:
	if is_instance_valid(PlatformSettings) and PlatformSettings.settings_changed.is_connected(_on_settings_changed):
		PlatformSettings.settings_changed.disconnect(_on_settings_changed)


func _on_settings_changed() -> void:
	apply_sfx_bus_volume()
	if not PlatformSettings.sound_enabled:
		stop_all_sounds()


func apply_sfx_bus_volume() -> void:
	var bus_idx := AudioServer.get_bus_index(SFX_BUS_NAME)
	if bus_idx < 0:
		return
	var volume := PlatformSettings.sfx_volume if is_instance_valid(PlatformSettings) else 1.0
	if volume <= MIN_AUDIBLE_VOLUME:
		AudioServer.set_bus_mute(bus_idx, true)
		AudioServer.set_bus_volume_db(bus_idx, MUTED_VOLUME_DB)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(volume))


func stop_all_sounds() -> void:
	for player in _players:
		if player.playing:
			player.stop()


func _get_player(priority: int) -> AudioStreamPlayer:
	var candidate := -1
	for i in _players.size():
		if not _players[i].playing:
			return _players[i]
		if _priorities[i] > priority:
			continue
		if candidate < 0 or _priorities[i] < _priorities[candidate] \
				or (_priorities[i] == _priorities[candidate] and _started[i] < _started[candidate]):
			candidate = i
	return _players[candidate] if candidate >= 0 else null


func play_cue(cue: StringName) -> void:
	if not SOUNDS.has(cue):
		push_error("FeedbackManager: unknown sound cue '%s'" % cue)
		return
	if not PlatformSettings.sound_enabled:
		stop_all_sounds()
		return
	if _players.is_empty():
		return
	var profile: Array = PROFILES[cue]
	if PlatformSettings.quiet_sounds and int(profile[3]) < QUIET_MIN_PRIORITY:
		return
	var now := _now_msec()
	if _last_played.has(cue) and now - int(_last_played[cue]) < int(profile[2]):
		return
	var player := _get_player(int(profile[3]))
	if player == null:
		return  # The voice budget is occupied by more important feedback.
	var variants: Array = SOUNDS[cue]
	var variant := _rng.randi_range(0, variants.size() - 1)
	if variants.size() > 1 and variant == int(_last_variant.get(cue, -1)):
		variant = (variant + 1) % variants.size()
	var spread := float(profile[1])
	var pitch := _rng.randf_range(1.0 - spread, 1.0 + spread)
	if spread > 0.0 and absf(pitch - float(_last_pitch.get(cue, 0.0))) < spread * 0.2:
		pitch = 1.0 + spread if pitch <= 1.0 else 1.0 - spread
	player.stop()
	player.stream = variants[variant]
	player.volume_db = float(profile[0])
	player.pitch_scale = pitch
	player.play()
	var slot := _players.find(player)
	_priorities[slot] = int(profile[3])
	_started[slot] = now
	_last_played[cue] = now
	_last_variant[cue] = variant
	_last_pitch[cue] = pitch
	_last_sound_frame = Engine.get_process_frames()


func _bind_existing_controls(node: Node) -> void:
	_bind_control(node)
	for child in node.get_children():
		_bind_existing_controls(child)


func _on_node_added(node: Node) -> void:
	if node is BaseButton or node is Slider:
		_bind_added_control.call_deferred(weakref(node))


func _bind_added_control(reference: WeakRef) -> void:
	var node := reference.get_ref() as Node
	if node != null:
		_bind_control(node)


func _bind_control(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is BaseButton and not node.pressed.is_connected(_queue_ui_sound):
		node.pressed.connect(_queue_ui_sound)
	if node is OptionButton and not node.item_selected.is_connected(_on_item_selected):
		node.item_selected.connect(_on_item_selected)
	if node is Slider and not node.gui_input.is_connected(_on_slider_input.bind(node)):
		node.gui_input.connect(_on_slider_input.bind(node))


func _on_item_selected(_index: int) -> void:
	_queue_ui_sound()


func _on_slider_input(event: InputEvent, slider: Slider) -> void:
	if not slider.editable:
		return
	var wheel: bool = slider.scrollable and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	var pointer_press: bool = wheel or (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT)
	var pointer_drag: bool = event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT
	var touch: bool = event is InputEventScreenDrag or (event is InputEventScreenTouch and event.pressed)
	var keyboard := event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") \
			or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") \
			or event.is_action_pressed("ui_home") or event.is_action_pressed("ui_end")
	if pointer_press or pointer_drag or touch or keyboard:
		_queue_ui_sound()


func _queue_ui_sound() -> void:
	_play_ui_sound.call_deferred(Engine.get_process_frames())


func _play_ui_sound(input_frame: int) -> void:
	# Gameplay feedback wins over the generic button cue, including keyboard actions.
	if _last_sound_frame < input_frame:
		play_select()


func play_place() -> void:
	play_cue(&"place")


func play_pencil() -> void:
	play_cue(&"pencil")


func play_erase() -> void:
	play_cue(&"erase")


func play_error() -> void:
	play_cue(&"error")


func play_select() -> void:
	play_cue(&"select")


func play_win() -> void:
	play_cue(&"win")


func play_unit_complete() -> void:
	play_cue(&"unit_complete")


# ============================================================
# Haptic (previously HapticManager)
# ============================================================

const THROTTLE_MS := 50

## Optional seams for deterministic testing; default to engine APIs when unset.
var vibrate_handler: Callable = Callable()
var clock_msec_provider: Callable = Callable()

# Initialised to -THROTTLE_MS so the very first vibrate call is never suppressed.
var _last_vibrate_msec: int = -THROTTLE_MS


func vibrate_light() -> void:
	if not PlatformSettings.haptic_enabled:
		return
	_do_vibrate(15)


func vibrate_medium() -> void:
	if not PlatformSettings.haptic_enabled:
		return
	_do_vibrate(30)


func vibrate_heavy() -> void:
	if not PlatformSettings.haptic_enabled:
		return
	_do_vibrate(50)


func vibrate_error() -> void:
	if not PlatformSettings.haptic_enabled:
		return
	_do_vibrate(80)


func vibrate_success() -> void:
	if not PlatformSettings.haptic_enabled:
		return
	_do_vibrate(40)
	var t := create_tween()
	t.tween_callback(func() -> void: _do_vibrate(40)).set_delay(0.1)


## Cancel any active vibration immediately.
## Intentionally skips the haptic_enabled check — stopping must always work
## to prevent a stuck vibration even if the setting is toggled mid-session.
func stop() -> void:
	_invoke_vibrate(0)


func _do_vibrate(duration_ms: int) -> void:
	var now := _now_msec()
	if now - _last_vibrate_msec < THROTTLE_MS:
		return  # Suppress rapid-fire calls to prevent vibration stacking
	_last_vibrate_msec = now
	_invoke_vibrate(duration_ms)


func _now_msec() -> int:
	if clock_msec_provider.is_valid():
		return int(clock_msec_provider.call())
	return Time.get_ticks_msec()


func _invoke_vibrate(duration_ms: int) -> void:
	if vibrate_handler.is_valid():
		vibrate_handler.call(duration_ms)
		return
	Input.vibrate_handheld(duration_ms)
