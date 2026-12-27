extends GutTest

const STEP := 1.0 / 60.0
const LEFT := Vector2(80, 400)
const RIGHT := Vector2(310, 400)

var _previous_mode: int
var _previous_auto_reload: bool
var _viewport: SubViewport
var _turret: CaromTurret
var _hud: CaromHUD


func before_each() -> void:
	CaromSettings.ensure_loaded()
	_previous_mode = CaromSettings.aim_mode
	_previous_auto_reload = CaromSettings.auto_reload
	CaromSettings.aim_mode = CaromSettings.AimMode.DRAG
	CaromSettings.auto_reload = false
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(390, 844)
	add_child_autofree(_viewport)
	var arena := CaromTestHarness.ArenaScene.instantiate() as CaromArena
	_viewport.add_child(arena)
	_hud = arena.get_node("%HUDController")
	var setup := arena.get_node("MatchSetup") as CaromMatchSetup
	setup.spawn_entities(arena, arena.get_node("Actors"), 1)
	_turret = setup.player_turret
	_turret.projectile_fired.connect(func(p: CaromProjectile) -> void: p.queue_free())
	await wait_process_frames(2)


func after_each() -> void:
	CaromSettings.aim_mode = _previous_mode
	CaromSettings.auto_reload = _previous_auto_reload


func _touch(index: int, pos: Vector2, down: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	_viewport.push_input(event, true)


func _drag(index: int, start: Vector2, end: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = end
	event.relative = end - start
	_viewport.push_input(event, true)


func _advance(frames: int) -> void:
	for i in frames:
		_turret._process(STEP)


func test_first_swipe_aims_without_firing_and_one_swipe_crosses_the_arc() -> void:
	# Godot delivers a synthetic mouse press before the native touch on mobile.
	var mouse := GutInputFactory.mouse_left_button_down(LEFT)
	mouse.device = InputEvent.DEVICE_ID_EMULATION
	_viewport.push_input(mouse, true)
	_touch(0, LEFT, true)
	_advance(1)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	_drag(0, LEFT, RIGHT)
	_advance(1)
	assert_almost_eq(_turret.aim_offset_degrees, -_turret.aim_speed_degrees * STEP, 0.001)
	_advance(59)
	assert_almost_eq(_turret.aim_offset_degrees, -_turret.aim_arc_degrees / 2.0, 0.001)
	mouse.pressed = false
	mouse.position = RIGHT
	_viewport.push_input(mouse, true)
	_touch(0, RIGHT, false)

	_touch(0, RIGHT, true)
	_drag(0, RIGHT, LEFT)
	_touch(0, LEFT, false)
	_advance(30)
	assert_almost_eq(_turret.aim_offset_degrees, -25.0, 0.001)
	_advance(60)
	assert_almost_eq(_turret.aim_offset_degrees, _turret.aim_arc_degrees / 2.0, 0.001)
	assert_eq(_turret.current_ammo, _turret.clip_size)


func test_release_only_swipe_and_sampled_drag_agree_on_wide_viewport() -> void:
	_viewport.size = Vector2i(780, 844)
	var end := LEFT + Vector2(100, 0)
	_touch(3, LEFT, true)
	_touch(3, end, false)
	_advance(60)
	assert_between(_turret.aim_offset_degrees, -50.0, -35.0)
	_touch(3, end, true)
	for i in 20:
		var start := end - Vector2(5 * i, 0)
		_drag(3, start, start - Vector2(5, 0))
		_advance(1)
	_touch(3, LEFT, false)
	_advance(60)
	assert_almost_eq(_turret.aim_offset_degrees, 0.0, 0.001)
	assert_eq(_turret.current_ammo, _turret.clip_size)


func test_jittery_second_finger_tap_fires_once_without_stealing_aim() -> void:
	_touch(4, LEFT, true)
	_drag(4, LEFT, LEFT + Vector2(40, 0))
	_advance(30)
	var aim := _turret.aim_offset_degrees
	_touch(1, RIGHT, true)
	for i in 8:
		_drag(1, RIGHT, RIGHT + Vector2(4, 2))
		_drag(1, RIGHT + Vector2(4, 2), RIGHT)
		_advance(1)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	_touch(1, RIGHT, false)
	_advance(20)
	assert_eq(_turret.current_ammo, _turret.clip_size - 1)
	assert_eq(_turret.aim_offset_degrees, aim)
	_drag(4, LEFT + Vector2(40, 0), RIGHT)
	_touch(4, RIGHT, false)
	_advance(20)
	assert_lt(_turret.aim_offset_degrees, aim)
	assert_eq(_turret.current_ammo, _turret.clip_size - 1)


func test_hold_repeats_at_turret_cooldown_and_stops_on_release_or_cancel() -> void:
	_touch(0, LEFT, true)
	_advance(10)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	_advance(12)
	assert_eq(_turret.current_ammo, _turret.clip_size - 1)
	_advance(11)
	assert_eq(_turret.current_ammo, _turret.clip_size - 2)
	_touch(0, LEFT, false)
	_advance(30)
	assert_eq(_turret.current_ammo, _turret.clip_size - 2)
	_touch(0, LEFT, true)
	_drag(0, LEFT, RIGHT)
	_touch(2, LEFT, true)
	_advance(22)
	_touch(2, LEFT, false, true)
	_advance(60)
	assert_eq(_turret.current_ammo, _turret.clip_size - 3)
	assert_almost_eq(_turret.aim_offset_degrees, -80.0, 0.001)


func test_holding_on_empty_does_not_block_auto_reload() -> void:
	CaromSettings.auto_reload = true
	_turret.current_ammo = 1
	_touch(0, LEFT, true)
	_advance(55)
	assert_eq(_turret.current_ammo, 0)
	assert_true(_turret.is_reloading)
	_touch(0, LEFT, false)
	_advance(45)
	assert_gt(_turret.current_ammo, 0)


func test_cancel_and_mode_switch_discard_unfinished_gestures() -> void:
	_touch(1, LEFT, true)
	_touch(1, LEFT, false, true)
	_touch(1, LEFT, true)
	_drag(1, LEFT, RIGHT)
	_advance(2)
	_touch(1, RIGHT, false, true)
	var aim := _turret.aim_offset_degrees
	_advance(60)
	assert_eq(_turret.aim_offset_degrees, aim)
	_touch(1, LEFT, true)
	CaromSettings.aim_mode = CaromSettings.AimMode.HOLD_ZONES
	_advance(30)
	_touch(1, LEFT, false)
	_advance(1)
	assert_eq(_turret.aim_offset_degrees, aim)
	assert_eq(_turret.current_ammo, _turret.clip_size)


func test_hud_and_unowned_drags_never_become_gameplay() -> void:
	var button := _hud._reload_button.get_global_rect().get_center()
	watch_signals(_hud)
	_touch(0, button, true)
	_drag(0, button, LEFT)
	_touch(0, LEFT, false, true)
	_touch(0, button, true)
	_drag(0, button, LEFT)
	_touch(0, LEFT, false)
	_drag(7, LEFT, RIGHT)
	_touch(7, RIGHT, false)
	_advance(30)
	assert_signal_not_emitted(_hud, "reload_requested")
	assert_eq(_turret.aim_offset_degrees, 0.0)
	_touch(1, LEFT, true)
	_drag(1, LEFT, button)
	_advance(30)
	assert_ne(_turret.aim_offset_degrees, 0.0, "An arena drag remains owned over a button")
	_touch(1, button, false)
	_advance(30)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	assert_signal_not_emitted(_hud, "reload_requested")
	_touch(0, button, true)
	_touch(0, button, false)
	assert_signal_emit_count(_hud, "reload_requested", 1)


func test_multiplayer_tap_is_one_tick_and_focus_loss_clears_pending_inputs() -> void:
	_turret.multiplayer_driven = true
	_touch(0, LEFT, true)
	_drag(0, LEFT, RIGHT)
	_advance(1)
	assert_false(_turret.consume_tick_events().fired)
	_touch(1, LEFT, true)
	_touch(1, LEFT, false)
	_advance(2)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	var commands := _turret.consume_tick_events()
	assert_true(commands.fired)
	assert_false(_turret.consume_tick_events().fired)
	_turret.apply_tick(_turret.aim_offset_degrees, commands.fired, false, 1.0 / 30.0)
	assert_eq(_turret.current_ammo, _turret.clip_size - 1)
	_touch(1, LEFT, true)
	_advance(30)
	assert_true(_turret.consume_tick_events().fired)
	_advance(1)
	_touch(1, LEFT, false)
	assert_false(_turret.consume_tick_events().fired, "Releasing a hold must not queue a shot")
	_touch(1, LEFT, true)
	_touch(1, LEFT, false)
	_advance(1)
	var aim := _turret.aim_offset_degrees
	_turret.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_advance(30)
	_touch(0, RIGHT, false)
	_touch(1, LEFT, false)
	_advance(2)
	assert_false(_turret.consume_tick_events().fired)
	assert_eq(_turret.aim_offset_degrees, aim)


func test_aiming_during_a_held_shot_uses_the_current_barrel_direction() -> void:
	var fired: Array[Vector3] = []
	_turret.projectile_fired.connect(func(p: CaromProjectile) -> void: fired.append(p.direction))
	_touch(0, LEFT, true)
	_drag(0, LEFT, RIGHT)
	_touch(1, LEFT, true)
	for i in 25:
		_advance(1)
		if not fired.is_empty():
			break
	assert_eq(fired.size(), 1)
	if not fired.is_empty():
		assert_true(fired[0].is_equal_approx(-_turret.projectile_spawn.global_transform.basis.z))


func test_hold_zones_steers_without_firing_on_release_and_mouse_still_fires() -> void:
	CaromSettings.aim_mode = CaromSettings.AimMode.HOLD_ZONES
	_touch(0, LEFT, true)
	_advance(30)
	_touch(0, LEFT, false)
	_advance(1)
	assert_gt(_turret.aim_offset_degrees, 0.0)
	assert_eq(_turret.current_ammo, _turret.clip_size)
	_viewport.push_input(GutInputFactory.mouse_left_button_down(LEFT), true)
	_advance(1)
	_viewport.push_input(GutInputFactory.mouse_left_button_up(LEFT), true)
	assert_eq(_turret.current_ammo, _turret.clip_size - 1)


func test_hold_zones_use_the_live_viewport_midpoint() -> void:
	CaromSettings.aim_mode = CaromSettings.AimMode.HOLD_ZONES
	_viewport.size = Vector2i(780, 844)
	var left := Vector2(300, 400)
	_touch(0, left, true)
	_advance(30)
	_touch(0, left, false)
	assert_gt(_turret.aim_offset_degrees, 0.0, "Left of center must turn left on wide screens")
	assert_eq(_turret.current_ammo, _turret.clip_size)
