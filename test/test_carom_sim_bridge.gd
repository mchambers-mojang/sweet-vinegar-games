extends GutTest

## Exercise the real arena and puck geometry with manually driven Sim ticks.

const PuckScene := preload("res://carom/scenes/carom_puck.tscn")

const CaromTestHarness := preload("res://test/helpers/carom_test_harness.gd")


# ---------------------------------------------------------------------------
# Helper — build a harness with arena and bridge wired up
# ---------------------------------------------------------------------------

func _make_harness() -> CaromTestHarness:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	h.setup_bridge()
	return h


func _add_puck(h: CaromTestHarness, start: Vector3, is_star := false) -> CaromPuck:
	var puck := PuckScene.instantiate() as CaromPuck
	puck.is_star = is_star
	puck.stall_nudge_force = 0.0
	h.arena.get_node("Actors").add_child(puck)
	puck.global_position = start
	puck.configure(h.arena.get_goal_targets(), start)
	h.bridge.register_puck(puck, start)
	return puck


func _fire_shot(h: CaromTestHarness, start: Vector3, direction: Vector3, speed := 18.0) -> CaromProjectile:
	var turret := CaromTurret.new()
	autofree(turret)
	h.bridge.register_turret(turret)
	var shot := CaromProjectile.new()
	h.arena.get_node("Actors").add_child(shot)
	shot.global_position = start
	shot.direction = direction
	shot.speed = speed
	turret.projectile_fired.emit(shot)
	return shot


func test_head_on_pucks_rebound_and_move_apart() -> void:
	var h := await _make_harness()
	var north := _add_puck(h, Vector3(0, 0, 11.5))
	var south := _add_puck(h, Vector3(0, 0, 12.5))
	var a := h.get_sim_body_for_puck(north)
	var b := h.get_sim_body_for_puck(south)
	a.velocity.y = FP.from_int(3)
	b.velocity.y = FP.from_int(-3)

	h.run_ticks(2)
	assert_lt(a.velocity.y, 0, "North puck should rebound on impact")
	assert_gt(b.velocity.y, 0, "South puck should rebound on impact")
	h.run_ticks(28)
	assert_gt(h.get_puck_position(south, 1.0).z - h.get_puck_position(north, 1.0).z,
		3.0, "Pucks should separate rather than stay pinned together for a second")


func test_overlapping_pucks_moving_apart_do_not_bounce_back() -> void:
	var h := await _make_harness()
	var a := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 11.66)))
	var b := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12.34)))
	a.velocity.y = FP.from_int(-2)
	b.velocity.y = FP.from_int(2)

	h.run_ticks(1)
	assert_lt(a.velocity.y, 0)
	assert_gt(b.velocity.y, 0)
	assert_gt(FP.to_float(b.position.y - a.position.y), 0.75)


func test_projectile_hits_puck_tip_without_a_sideways_kick(start_z = use_parameters([12.68, 12.8])) -> void:
	var h := await _make_harness()
	var body := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12)))
	_fire_shot(h, Vector3(0, 0, start_z), Vector3.FORWARD)
	h.run_ticks(1)
	assert_lt(body.velocity.y, -FP.ONE)
	assert_almost_eq(FP.to_float(body.velocity.x), 0.0, 0.001)
	assert_eq(body.angular_velocity, 0)


func test_projectile_clearing_puck_tip_does_not_hit() -> void:
	var h := await _make_harness()
	_add_puck(h, Vector3(0, 0, 12))
	# Pass within the bounding box but more than a shot radius from the right corner.
	var shot := _fire_shot(h, Vector3(0.69, 0, 11.78), Vector3(-1, 0, -1).normalized())
	watch_signals(shot)
	h.run_ticks(1)
	assert_signal_not_emitted(shot, "impact_occurred")


func test_projectile_enters_open_notch_then_rebounds_once() -> void:
	var h := await _make_harness()
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	var shot := _fire_shot(h, Vector3(1.1, 0, 12), Vector3.LEFT)
	watch_signals(shot)

	# The shot now overlaps the hexagonal hull, but not either notch face.
	h.run_ticks(1)
	assert_signal_not_emitted(shot, "impact_occurred")
	h.run_ticks(1)
	assert_signal_emit_count(shot, "impact_occurred", 1)
	assert_lt(star.velocity.x, -FP.ONE)
	assert_almost_eq(FP.to_float(star.velocity.y), 0.0, 0.002)
	assert_eq(star.angular_velocity, 0)


func test_projectile_hits_opposite_star_tip_head_on() -> void:
	var h := await _make_harness()
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	var shot := _fire_shot(h, Vector3(0, 0, 11.32), Vector3.BACK)
	watch_signals(shot)
	h.run_ticks(1)
	assert_signal_emit_count(shot, "impact_occurred", 1)
	assert_gt(star.velocity.y, FP.ONE)
	assert_almost_eq(FP.to_float(star.velocity.x), 0.0, 0.001)
	assert_eq(star.angular_velocity, 0)


func test_grazing_shot_crosses_rotated_tip_between_substeps() -> void:
	var h := await _make_harness()
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	star.rotation = SimWorld.FP_HALF_PI
	# Both endpoints of the first substep clear the tip, but the path clips it.
	var shot := _fire_shot(h, Vector3(0.581, 0, 11.877), Vector3(0.6, 0, 0.8))
	watch_signals(shot)
	h.run_ticks(1)
	assert_signal_emit_count(shot, "impact_occurred", 1)
	assert_lt(star.velocity.x, 0)
	assert_gt(star.angular_velocity, 0)


func test_fast_shot_hits_first_exposed_star_face(start_z = use_parameters([12.65, 12.79])) -> void:
	var h := await _make_harness()
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	var shot := _fire_shot(h, Vector3(0.36, 0, start_z), Vector3.FORWARD)
	watch_signals(shot)
	h.run_ticks(1)
	assert_signal_emit_count(shot, "impact_occurred", 1)
	assert_almost_eq(FP.to_float(star.velocity.x), 0.0, 0.001)
	assert_lt(star.velocity.y, -FP.ONE)
	assert_lt(star.angular_velocity, 0)


func test_centered_triangle_and_star_tips_rebound_without_sideways_kick() -> void:
	var h := await _make_harness()
	var triangle := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 11.45)))
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12.55), true))
	triangle.velocity.y = FP.from_int(6)
	star.velocity.y = FP.from_int(-6)
	h.run_ticks(2)
	assert_lt(triangle.velocity.y, 0)
	assert_gt(star.velocity.y, 0)
	assert_almost_eq(FP.to_float(triangle.velocity.x), 0.0, 0.001)
	assert_almost_eq(FP.to_float(star.velocity.x), 0.0, 0.001)


func test_triangle_point_striking_star_face_spins_only_the_off_center_puck() -> void:
	var h := await _make_harness()
	var triangle := h.get_sim_body_for_puck(_add_puck(h, Vector3(0.32, 0, 11.2)))
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	triangle.velocity.y = FP.from_int(3)
	h.run_ticks(1)
	assert_gt(star.velocity.y, triangle.velocity.y)
	assert_gt(star.angular_velocity, 0)
	assert_eq(triangle.angular_velocity, 0, "The impulse passes through the triangle's center")


func test_spin_scales_with_shot_speed_and_distance_from_center() -> void:
	var h := await _make_harness()
	var near := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 6)))
	var edge := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12)))
	var slow := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 18)))
	_fire_shot(h, Vector3(0.02, 0, 5.6), Vector3.BACK)
	_fire_shot(h, Vector3(0.32, 0, 11.6), Vector3.BACK)
	_fire_shot(h, Vector3(0.32, 0, 17.6), Vector3.BACK, 3.0)
	h.run_ticks(1)

	assert_gt(near.angular_velocity, 0)
	assert_gt(edge.angular_velocity, near.angular_velocity * 10)
	assert_almost_eq(edge.angular_velocity, slow.angular_velocity * 6, 12)
	assert_lt(edge.velocity.y, near.velocity.y, "An edge hit transfers more of the impulse into spin")


func test_shot_rebounds_faster_from_an_oncoming_spinning_face() -> void:
	var h := await _make_harness()
	var approaching := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 9)))
	var receding := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 15)))
	approaching.angular_velocity = FP.from_float(-0.15)
	receding.angular_velocity = FP.from_float(0.15)
	var first := _fire_shot(h, Vector3(0.27, 0, 8.52), Vector3.BACK, 12.0)
	var second := _fire_shot(h, Vector3(0.27, 0, 14.52), Vector3.BACK, 12.0)
	h.run_ticks(1)

	var first_shot := h.bridge._sim.get_body(first._sim_body_id)
	var second_shot := h.bridge._sim.get_body(second._sim_body_id)
	assert_lt(second_shot.velocity.y, 0)
	assert_lt(first_shot.velocity.y, second_shot.velocity.y - FP.ONE)


func test_wall_turns_an_off_center_corner_but_not_a_symmetric_pair_of_tips() -> void:
	var h := await _make_harness()
	var triangle := h.get_sim_body_for_puck(_add_puck(h, Vector3(3.55, 0, 9)))
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(3.55, 0, 15), true))
	triangle.velocity.x = FP.from_int(3)
	star.velocity.x = FP.from_int(3)
	h.run_ticks(1)

	assert_lt(triangle.angular_velocity, 0)
	assert_eq(star.angular_velocity, 0)
	assert_lt(star.velocity.x, triangle.velocity.x)


func test_spinning_corner_pushes_a_stationary_puck_away_from_the_wall() -> void:
	var h := await _make_harness()
	var puck := h.get_sim_body_for_puck(_add_puck(h, Vector3(3.565, 0, 12)))
	puck.angular_velocity = FP.from_float(0.1)
	h.run_ticks(1)
	assert_lt(puck.velocity.x, 0)
	assert_lt(puck.angular_velocity, FP.from_float(0.08))


func test_star_edge_hit_spins_and_replays_identically_after_rollback() -> void:
	var h := await _make_harness()
	var puck := _add_puck(h, Vector3(0, 0, 12), true)
	_fire_shot(h, Vector3(0.32, 0, 12.78), Vector3.FORWARD)
	var manager := RollbackManager.new()
	manager.initialize(h.bridge._sim)
	for i in 4:
		manager.advance_frame(0, 0, false)
	var expected := h.bridge._sim.get_body_state()
	var star := h.get_sim_body_for_puck(puck)
	assert_lt(star.velocity.y, -FP.ONE)
	assert_lt(star.angular_velocity, 0)
	assert_ne(star.rotation, 0)

	manager.receive_remote_input(0, 1)
	manager.execute_rollback()
	assert_ne(h.get_sim_body_for_puck(puck), star, "Rollback should restore a new sim body")
	assert_eq_deep(h.bridge._sim.get_body_state(), expected)
	puck.reset_to_center()
	star = h.get_sim_body_for_puck(puck)
	assert_eq(star.rotation, 0)
	assert_eq(star.angular_velocity, 0)
	assert_eq(star.shape, SimBody.Shape.STAR)


func test_triangle_tip_fits_between_star_points_then_bounces_out() -> void:
	var h := await _make_harness()
	var triangle := h.get_sim_body_for_puck(_add_puck(h, Vector3(0.9, 0, 12)))
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(0, 0, 12), true))
	triangle.rotation = SimWorld.FP_HALF_PI
	triangle.velocity.x = FP.from_int(-2)
	h.run_ticks(1)
	assert_lt(triangle.velocity.x, 0, "The tip should enter the notch without hitting the hull")
	assert_eq(star.velocity.x, 0)
	h.run_ticks(1)
	assert_lt(star.velocity.x, -FP.ONE)
	assert_gt(triangle.velocity.x, star.velocity.x)
	h.run_ticks(18)
	assert_gt(triangle.position.x - star.position.x, FP.ONE, "Pucks should not stay interlocked")


func test_rotated_star_bounces_off_wall_at_its_outermost_tip() -> void:
	var h := await _make_harness()
	var star := h.get_sim_body_for_puck(_add_puck(h, Vector3(3.45, 0, 12), true))
	star.rotation = SimWorld.FP_HALF_PI
	star.velocity.x = FP.from_int(4)
	h.run_ticks(1)
	assert_lt(star.velocity.x, 0)
	assert_lte(FP.to_float(star.position.x), 3.501)


func test_rendered_puck_follows_sim_tip_through_angle_wrap() -> void:
	var h := await _make_harness()
	var puck := _add_puck(h, Vector3(0, 0, 12))
	var body := h.get_sim_body_for_puck(puck)
	body.angular_velocity = FP.from_float(-0.1)
	h.run_ticks(1)

	var mid_tick := h.bridge.get_puck_rotation(puck, 0.5)
	var tip := Vector3.BACK.rotated(Vector3.UP, mid_tick)
	assert_gt(tip.z, 0.99, "Spin through zero should take the short arc")
	assert_almost_eq(tip.x, 0.05, 0.001, "The rendered tip should move along the sim's XZ arc")
	var end_tip := Vector3.BACK.rotated(Vector3.UP, h.bridge.get_puck_rotation(puck, 1.0))
	assert_almost_eq(end_tip.x, 0.1, 0.001)


func test_network_frame_interpolates_exactly_one_star_spin_tick(lockstep = use_parameters([true, false])) -> void:
	var h := await _make_harness()
	h.bridge.multiplayer_mode = true
	var star := _add_puck(h, Vector3(0, 0, 12), true)
	h.get_sim_body_for_puck(star).angular_velocity = FP.from_float(0.12)
	var controller := CaromMultiplayerController.new()
	add_child_autofree(controller)
	var network := CaromLocalNetwork.new()
	controller.setup(h.bridge, null, null, network)
	controller.lockstep = lockstep
	network.connected.emit()
	network.sync_received.emit()
	controller._on_remote_input(0, 0)
	controller.advance_with_input(0.0, false, false)

	assert_eq(controller._rollback.get_current_frame(), 1)
	assert_almost_eq(h.bridge.get_puck_rotation(star, 0.0), 0.0, 0.001)
	assert_almost_eq(h.bridge.get_puck_rotation(star, 0.5), -0.06, 0.001)
	assert_almost_eq(h.bridge.get_puck_rotation(star, 1.0), -0.12, 0.001)


# ---------------------------------------------------------------------------
# 1. Bridge instantiates and sets up without errors
# ---------------------------------------------------------------------------

func test_bridge_setup_arena_does_not_crash() -> void:
	var h := await _make_harness()
	assert_not_null(h.bridge)


# ---------------------------------------------------------------------------
# 2. Registering a puck gives it a sim body and calls setup_sim_bridge
# ---------------------------------------------------------------------------

func test_register_puck_sets_bridge_on_puck() -> void:
	var h := await _make_harness()

	var puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(puck)
	await get_tree().process_frame

	h.bridge.register_puck(puck, puck.global_position)
	assert_eq(puck._bridge, h.bridge, "Puck should hold a reference to the bridge after registration")


# ---------------------------------------------------------------------------
# 3. After advancing one tick, the puck position changes (it was nudged by
#    the stall force toward a goal — start from centre with no velocity)
# ---------------------------------------------------------------------------

func test_puck_position_changes_after_tick() -> void:
	var h := await _make_harness()

	var puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(puck)
	await get_tree().process_frame

	var start_pos := Vector3(0.0, 0.0, 12.0)
	puck.global_position = start_pos
	puck.configure(h.arena.get_goal_targets(), start_pos)
	h.bridge.register_puck(puck, start_pos)

	# Force at least one sim tick by advancing time.
	# Simulate process(delta) manually.
	h.bridge._process(1.0 / 30.0)

	var new_pos := h.get_puck_position(puck, 1.0)
	# Stall nudge must have moved the puck at least a tiny amount.
	var moved := start_pos.distance_to(new_pos)
	assert_gt(moved, 0.0, "Puck should move after sim tick")


# ---------------------------------------------------------------------------
# 4. get_render_alpha returns 0 before any delta, ~0.5 after half tick
# ---------------------------------------------------------------------------

func test_render_alpha_interpolates_between_zero_and_one() -> void:
	var h := await _make_harness()

	# No time has passed — accumulator is 0
	assert_almost_eq(h.bridge.get_render_alpha(), 0.0, 0.01)

	# Advance half a tick
	h.bridge._process(1.0 / 60.0)
	var alpha := h.bridge.get_render_alpha()
	assert_gt(alpha, 0.0, "Alpha should be > 0 after half-tick delta")
	assert_lt(alpha, 1.0, "Alpha should be < 1 before full tick completes")


# ---------------------------------------------------------------------------
# 5. Zone event fires when puck body enters a goal zone
# ---------------------------------------------------------------------------

func test_puck_zone_event_fires_when_puck_enters_goal() -> void:
	var h := await _make_harness()

	var puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(puck)
	await get_tree().process_frame

	# Place puck just above the north goal (z ≈ -0.4 in world space) so that
	# a single tick with velocity -5 u/s carries it inside the zone.
	var north_goal_z: float = h.arena.north_goal.global_position.z  # ≈ -0.4
	var start_pos := Vector3(0.0, 0.0, north_goal_z + 0.6)  # 0.6 units north of the goal line
	puck.global_position = start_pos
	puck.configure(h.arena.get_goal_targets(), start_pos)
	h.bridge.register_puck(puck, start_pos)

	# Give the puck a velocity aimed into the goal zone.
	var body := h.get_sim_body_for_puck(puck)
	body.velocity = FP.FPVec2.make(0, FP.from_int(-5))  # moving toward z = negative

	watch_signals(h.bridge)

	# Run enough ticks to cross into the goal zone.
	h.run_ticks(10)

	assert_signal_emitted(h.bridge, "puck_zone_entered",
		"puck_zone_entered should fire when puck crosses into ZONE_NORTH_GOAL")
	var params: Array = get_signal_parameters(h.bridge, "puck_zone_entered")
	var puck_body_id := h.get_puck_body_id(puck)
	assert_eq(params[0], puck_body_id, "Signal body_id should match the registered puck")
	assert_eq(params[1], CaromSimBridge.ZONE_NORTH_GOAL, "Signal zone_id should be ZONE_NORTH_GOAL")


# ---------------------------------------------------------------------------
# 6. reset_puck_to teleports sim body and zeroes velocity
# ---------------------------------------------------------------------------

func test_reset_puck_to_zeroes_velocity_and_sets_position() -> void:
	var h := await _make_harness()

	var puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(puck)
	await get_tree().process_frame

	h.bridge.register_puck(puck, Vector3(0, 0, 12))

	var body := h.get_sim_body_for_puck(puck)
	# Give it some velocity
	body.velocity = FP.FPVec2.make(FP.from_int(3), FP.from_int(3))

	h.bridge.reset_puck_to(puck, Vector3(1.0, 0.0, 12.0))

	assert_almost_eq(FP.to_float(body.velocity.x), 0.0, 0.001, "velocity.x should be zero after reset")
	assert_almost_eq(FP.to_float(body.velocity.y), 0.0, 0.001, "velocity.y should be zero after reset")
	assert_almost_eq(FP.to_float(body.position.x), 1.0, 0.01, "position.x should be reset target")
	assert_almost_eq(FP.to_float(body.position.y), 12.0, 0.01, "position.y should be reset target")


# ---------------------------------------------------------------------------
# 7. CaromMatchSetup.configure_sim_bridge registers all spawned actors
# ---------------------------------------------------------------------------

func test_configure_sim_bridge_registers_pucks() -> void:
	var h := await _make_harness()
	var bridge: CaromSimBridge = h.bridge
	var arena: CaromArena = h.arena

	var setup := arena.get_node("MatchSetup") as CaromMatchSetup
	setup.spawn_entities(arena, arena.get_node("Actors"), 1)
	await get_tree().process_frame

	setup.configure_sim_bridge(bridge)

	assert_eq(h.get_sim_body_for_puck(setup.pucks[0]).shape, SimBody.Shape.POLYGON)
	assert_eq(h.get_sim_body_for_puck(setup.pucks[1]).shape, SimBody.Shape.STAR)
	# The puck should now hold a back-reference to the bridge
	assert_not_null(setup.pucks[0]._bridge,
		"Puck should be registered with the bridge after configure_sim_bridge()")
	assert_eq(setup.pucks[0]._bridge, bridge,
		"Puck _bridge reference should point to the provided bridge")
