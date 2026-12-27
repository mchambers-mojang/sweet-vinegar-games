class_name CaromHumanInput
extends CaromTurretInput

## Human input provider — reads keyboard, mouse, and touch to produce turret commands.
## Supports three aim modes (configured in CaromSettings):
##   Drag      — drag to aim; tap to fire or hold still to keep firing.
##   HoldZones — hold left/right half of screen to steer; speed scales with
##               distance from center; any tap fires.
##   Gyroscope — device tilt steers aim; tap to fire.
## A second finger can tap or hold to fire without moving the first finger's aim.

## Touch positions are logical viewport pixels, not device pixels.
const TAP_THRESHOLD_PIXELS: float = 10.0
const HOLD_SECONDS: float = 0.3
const FULL_ARC_WIDTH_FRACTION: float = 0.5

var _aim_target: float = 0.0
var _drag_target: float = 0.0
var _fire_requested: bool = false
var _reload_requested: bool = false

## Auto-reload: time remaining before triggering reload after last shot.
const AUTO_RELOAD_DELAY: float = 0.5
var _auto_reload_timer: float = -1.0

var _active_touches: Dictionary[int, Dictionary] = {}
var _aim_finger := -1
var _aim_mode := -1
var _pending_drag_x: float = 0.0

## Debug state — exposed for TouchDebugDraw overlay.
var debug_total_input: float = 0.0
var debug_last_fire: bool = false


## Returns touch state for the HUD debug overlay.
func get_touch_debug_state() -> Dictionary:
	return {
		"active_touches": _active_touches,
		"total_input": debug_total_input,
		"last_fire": debug_last_fire,
	}


func cancel_input() -> void:
	_active_touches.clear()
	_aim_finger = -1
	_pending_drag_x = 0.0
	_drag_target = _aim_target
	_fire_requested = false
	_reload_requested = false
	debug_total_input = 0.0


func _sync_aim_mode() -> void:
	CaromSettings.ensure_loaded()
	if _aim_mode != CaromSettings.aim_mode:
		cancel_input()
		_aim_mode = CaromSettings.aim_mode


func process(delta: float, turret_state: Dictionary) -> Dictionary:
	_sync_aim_mode()
	var aim_arc: float = turret_state.get("aim_arc", 160.0)
	var aim_speed: float = turret_state.get("aim_speed", 110.0)
	var viewport_width: float = turret_state.get("viewport_width", 390.0)
	for index in _active_touches:
		_active_touches[index].duration += delta

	# Keyboard / gamepad aim (works in all aim modes).
	var horizontal_input := Input.get_action_strength("ui_right") - Input.get_action_strength("ui_left")
	if absf(horizontal_input) > 0.0:
		_aim_target = clampf(
			_aim_target - horizontal_input * aim_speed * delta,
			-aim_arc * 0.5,
			aim_arc * 0.5
		)
		_drag_target = _aim_target
		_pending_drag_x = 0.0

	# Touch aim by mode.
	match _aim_mode:
		CaromSettings.AimMode.DRAG:
			# Limit the turn, not the input: a fast swipe may finish between frames.
			if _pending_drag_x != 0.0:
				var insets := SafeAreaManager.get_insets()
				var span := maxf(1.0, (viewport_width - insets.left - insets.right) * FULL_ARC_WIDTH_FRACTION)
				_drag_target = clampf(_drag_target - _pending_drag_x * aim_arc / span,
						-aim_arc * 0.5, aim_arc * 0.5)
				_pending_drag_x = 0.0
			_aim_target = move_toward(_aim_target, _drag_target, aim_speed * delta)

		CaromSettings.AimMode.HOLD_ZONES:
			_process_hold_zones(delta, aim_arc, aim_speed, viewport_width)

		CaromSettings.AimMode.GYROSCOPE:
			_process_gyroscope(delta, aim_arc, aim_speed)

	var fire := _fire_requested or Input.is_action_just_pressed("ui_accept")
	_fire_requested = false

	# Auto-reload: start countdown when we fire, trigger reload when it expires.
	var is_reloading: bool = turret_state.get("is_reloading", false)
	var current_ammo: int = turret_state.get("ammo", 0)
	var clip_size: int = turret_state.get("clip_size", 8)
	var held := is_holding_fire(current_ammo)
	debug_last_fire = fire or held
	if CaromSettings.auto_reload and (fire or held):
		_auto_reload_timer = AUTO_RELOAD_DELAY

	# Keyboard reload.
	var reload := _reload_requested
	_reload_requested = false

	if InputMap.has_action("reload") and Input.is_action_just_pressed("reload"):
		reload = true

	# Tick auto-reload timer.
	if CaromSettings.auto_reload and _auto_reload_timer > 0.0:
		_auto_reload_timer -= delta
		if _auto_reload_timer <= 0.0:
			_auto_reload_timer = -1.0
			if not is_reloading and current_ammo < clip_size:
				reload = true

	return {
		"aim_target": _aim_target,
		"fire": fire or held,
		"hold_only": held and not fire,
		"start_reload": reload,
		"cancel_reload": false,
	}


## A held trigger must not keep postponing auto-reload on an empty clip.
func is_holding_fire(ammo: int) -> bool:
	if _aim_mode == CaromSettings.AimMode.DRAG and ammo > 0:
		for index in _active_touches:
			var data := _active_touches[index]
			if not data.is_drag and data.duration >= HOLD_SECONDS:
				return true
	return false


func handle_input_event(event: InputEvent, _aim_arc: float) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	_sync_aim_mode()

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not mb.canceled:
			_fire_requested = true

	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled:
			if touch.index == _aim_finger:
				_pending_drag_x = 0.0
				_drag_target = _aim_target
			_end_touch(touch.index)
		elif touch.pressed:
			if _aim_finger == -1:
				_aim_finger = touch.index
			_active_touches[touch.index] = {
				"start_pos": touch.position,
				"current_pos": touch.position,
				"total_movement": 0.0,
				"is_drag": false,
				"duration": 0.0,
			}
		elif _active_touches.has(touch.index):
			# Some devices coalesce the last movement into the release.
			_move_touch(touch.index, touch.position)
			var data := _active_touches[touch.index]
			if not data.is_drag and data.duration < HOLD_SECONDS:
				_fire_requested = true
			_end_touch(touch.index)

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _active_touches.has(drag.index):
			_move_touch(drag.index, drag.position)

	elif event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_R:
			_reload_requested = true


func _move_touch(index: int, pos: Vector2) -> void:
	var data := _active_touches[index]
	var previous: Vector2 = data.current_pos if data.is_drag else data.start_pos
	data.current_pos = pos
	# Latch the furthest excursion, not the path length of finger jitter.
	data.total_movement = maxf(data.total_movement, pos.distance_to(data.start_pos))
	if data.total_movement >= TAP_THRESHOLD_PIXELS:
		data.is_drag = true
		if _aim_mode == CaromSettings.AimMode.DRAG and index == _aim_finger:
			_pending_drag_x += pos.x - previous.x


func _end_touch(index: int) -> void:
	_active_touches.erase(index)
	if index == _aim_finger:
		_aim_finger = -1


## Hold Zones: each active touch contributes a turning force proportional to its
## horizontal distance from the screen centre.  Multiple touches are summed and
## clamped to [-1, 1] so opposing drags cancel out.
func _process_hold_zones(delta: float, aim_arc: float, aim_speed: float, viewport_width: float) -> void:
	if _active_touches.is_empty():
		debug_total_input = 0.0
		return
	var insets := SafeAreaManager.get_insets()
	var half_usable := maxf(1.0, (viewport_width - insets.left - insets.right) * 0.5)

	var total_input: float = 0.0
	for data: Dictionary in _active_touches.values():
		var touch_x: float = (data["current_pos"] as Vector2).x
		# Offset by left inset so centre of usable area maps to 0.
		var adjusted_x: float = touch_x - insets.left - half_usable
		total_input += adjusted_x / half_usable

	# Clamp so opposing touches cancel.
	total_input = clampf(total_input, -1.0, 1.0)
	debug_total_input = total_input

	# Negative aim = barrel swings right on screen (matching keyboard convention).
	# Touch right → total_input positive → aim decreases → turns right.
	_aim_target = clampf(
		_aim_target - total_input * aim_speed * delta,
		-aim_arc * 0.5,
		aim_arc * 0.5
	)


## Gyroscope: use the device rotation rate around Y to steer.
## Gracefully skipped when the device is not mobile / gyro not supported.
func _process_gyroscope(delta: float, aim_arc: float, aim_speed: float) -> void:
	if not CaromSettings.is_gyroscope_supported():
		return
	var gyro := Input.get_gyroscope()
	# Y-axis rotation rate in rad/s → deg/s.  On a landscape device this axis
	# corresponds to rolling the phone left/right.
	var rate_dps := rad_to_deg(gyro.y)
	# Scale by aim_speed so the sensitivity feels consistent with other modes.
	var scaled := clampf(rate_dps, -aim_speed, aim_speed)
	_aim_target = clampf(
		_aim_target - scaled * delta,
		-aim_arc * 0.5,
		aim_arc * 0.5
	)
