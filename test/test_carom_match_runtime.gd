extends GutTest

## Unit tests for CaromMatchRuntime — shared Carom offline/online runtime seam.

const CaromTestHarness := preload("res://test/helpers/carom_test_harness.gd")
const PuckScene := preload("res://carom/scenes/carom_puck.tscn")


func _find_projectile(node: Node) -> CaromProjectile:
	if node is CaromProjectile:
		return node as CaromProjectile
	for child in node.get_children():
		var projectile := _find_projectile(child)
		if projectile != null:
			return projectile
	return null


# ---------------------------------------------------------------------------
# Initial state
# ---------------------------------------------------------------------------

func test_getters_return_null_before_setup() -> void:
	var runtime := CaromMatchRuntime.new()
	assert_null(runtime.get_bridge())
	assert_null(runtime.get_effects())


# ---------------------------------------------------------------------------
# create_sim_bridge()
# ---------------------------------------------------------------------------

func test_create_sim_bridge_sets_multiplayer_mode_and_replaces_existing_bridge() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var first_bridge := runtime.create_sim_bridge(h.arena, false)
	assert_not_null(first_bridge)
	assert_eq(runtime.get_bridge(), first_bridge)
	assert_eq(h.arena.get_node_or_null("SimBridge"), first_bridge)
	assert_false(first_bridge.multiplayer_mode)

	# Fire a projectile tracked by first_bridge so we can verify cleanup on replacement
	var player_turret := h.get_player_turret()
	first_bridge.register_turret(player_turret)
	assert_true(player_turret.try_fire())
	var projectile := _find_projectile(get_tree().root)
	assert_not_null(projectile)

	var second_bridge := runtime.create_sim_bridge(h.arena, true)
	assert_not_null(second_bridge)
	assert_ne(second_bridge, first_bridge)
	assert_eq(runtime.get_bridge(), second_bridge)
	assert_eq(h.arena.get_node_or_null("SimBridge"), second_bridge)
	assert_true(second_bridge.multiplayer_mode)
	assert_true(first_bridge.is_queued_for_deletion(), "Replaced bridge must be queued for deletion")
	assert_true(projectile.is_queued_for_deletion(), "Replaced bridge must clean up tracked projectiles")

	# Stale signals from replaced bridge must not score on arena
	watch_signals(h.arena)
	first_bridge.puck_zone_entered.emit(1, CaromSimBridge.ZONE_NORTH_GOAL)
	assert_signal_not_emitted(h.arena, "goal_scored")

	await get_tree().process_frame
	assert_false(is_instance_valid(first_bridge), "Replaced bridge should be freed after process frame")


func test_create_sim_bridge_routes_puck_zone_entries_to_arena() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var bridge := runtime.create_sim_bridge(h.arena)
	var puck := h.setup.pucks[0]
	bridge.register_puck(puck, puck.global_position)
	var puck_body_id: int = bridge._puck_body_ids[0]

	var goals: Array = []
	h.arena.goal_scored.connect(func(side: StringName, scored_puck: CaromPuck) -> void:
		goals.append({ "side": side, "puck": scored_puck })
	)

	# ZONE_NORTH_GOAL -> south scores
	bridge.puck_zone_entered.emit(puck_body_id, CaromSimBridge.ZONE_NORTH_GOAL)
	assert_eq(goals.size(), 1)
	assert_eq(goals[0]["side"], &"south")
	assert_eq(goals[0]["puck"], puck)

	# ZONE_SOUTH_GOAL -> north scores
	h.arena.reset_goal_lock()
	bridge.puck_zone_entered.emit(puck_body_id, CaromSimBridge.ZONE_SOUTH_GOAL)
	assert_eq(goals.size(), 2)
	assert_eq(goals[1]["side"], &"north")
	assert_eq(goals[1]["puck"], puck)

	# Unrecognized zone or unknown body_id should be ignored
	h.arena.reset_goal_lock()
	bridge.puck_zone_entered.emit(puck_body_id, 999)
	bridge.puck_zone_entered.emit(99999, CaromSimBridge.ZONE_NORTH_GOAL)
	assert_eq(goals.size(), 2)


func test_create_sim_bridge_routes_projectile_zone_entry_to_enter_goal() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var bridge := runtime.create_sim_bridge(h.arena)
	var player_turret := h.get_player_turret()
	bridge.register_turret(player_turret)

	assert_true(player_turret.try_fire())
	var projectile := _find_projectile(get_tree().root)
	assert_not_null(projectile)
	assert_false(projectile.is_queued_for_deletion())

	bridge.projectile_zone_entered.emit(projectile._sim_body_id, CaromSimBridge.ZONE_NORTH_GOAL)
	assert_true(
		projectile.is_queued_for_deletion(),
		"Projectile zone entry must invoke projectile.enter_goal()"
	)

	await get_tree().process_frame


# ---------------------------------------------------------------------------
# reset_scored_puck()
# ---------------------------------------------------------------------------

func test_reset_scored_puck_resets_matching_puck_and_supports_fallback() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var spawn_positions := h.arena.get_puck_spawn_positions()
	assert_gte(h.setup.pucks.size(), 2)

	var puck0 := h.setup.pucks[0]
	var puck1 := h.setup.pucks[1]
	puck0.global_position = Vector3(3.0, 0.0, 1.5)
	puck1.global_position = Vector3(-3.0, 0.0, 22.5)

	runtime.reset_scored_puck(h.arena, h.setup, puck1)

	var expected_puck1 := Vector3(spawn_positions[1].x, puck1.reset_height, spawn_positions[1].z)
	assert_almost_eq(puck1.global_position.x, expected_puck1.x, 0.001)
	assert_almost_eq(puck1.global_position.z, expected_puck1.z, 0.001)
	assert_almost_eq(puck0.global_position.x, 3.0, 0.001, "Non-scoring puck should not be moved")
	assert_almost_eq(puck0.global_position.z, 1.5, 0.001, "Non-scoring puck should not be moved")

	# Fallback when puck index exceeds spawn_positions size
	var extra_puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(extra_puck)
	extra_puck.global_position = Vector3(2.5, 0.0, 20.0)
	h.setup.pucks.append(extra_puck)

	runtime.reset_scored_puck(h.arena, h.setup, extra_puck)
	var fallback := h.arena.get_puck_spawn_position()
	assert_almost_eq(extra_puck.global_position.x, fallback.x, 0.001)
	assert_almost_eq(extra_puck.global_position.z, fallback.z, 0.001)

	# Unregistered puck should be ignored
	var stray_puck := PuckScene.instantiate() as CaromPuck
	h.arena.get_node("Actors").add_child(stray_puck)
	stray_puck.global_position = Vector3(1.25, 0.0, 4.5)
	runtime.reset_scored_puck(h.arena, h.setup, stray_puck)
	assert_almost_eq(stray_puck.global_position.x, 1.25, 0.001)
	assert_almost_eq(stray_puck.global_position.z, 4.5, 0.001)


# ---------------------------------------------------------------------------
# setup_effects()
# ---------------------------------------------------------------------------

func test_setup_effects_creates_single_controller_and_registers_turrets() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var player_turret := h.get_player_turret()
	var ai_turret := h.get_ai_turret()

	var player_conns_before := player_turret.projectile_fired.get_connections().size()
	var ai_conns_before := ai_turret.projectile_fired.get_connections().size()

	var effects_first := runtime.setup_effects(h.arena, [player_turret, null])
	assert_not_null(effects_first)
	assert_eq(runtime.get_effects(), effects_first)
	assert_eq(h.arena.get_node_or_null("EffectsController"), effects_first)
	assert_eq(player_turret.projectile_fired.get_connections().size(), player_conns_before + 1)
	assert_eq(ai_turret.projectile_fired.get_connections().size(), ai_conns_before)

	# Calling setup_effects again reuses the existing CaromEffectsController
	var effects_second := runtime.setup_effects(h.arena, [null, player_turret, ai_turret])
	assert_eq(effects_second, effects_first, "setup_effects() must lazily reuse a single CaromEffectsController")
	assert_eq(player_turret.projectile_fired.get_connections().size(), player_conns_before + 1)
	assert_eq(ai_turret.projectile_fired.get_connections().size(), ai_conns_before + 1)

	var effects_child_count := 0
	for child in h.arena.get_children():
		if child is CaromEffectsController:
			effects_child_count += 1
	assert_eq(effects_child_count, 1)


# ---------------------------------------------------------------------------
# get_goal_zone_for_scoring_side()
# ---------------------------------------------------------------------------

func test_get_goal_zone_for_scoring_side_maps_sides() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)

	var runtime := CaromMatchRuntime.new()
	assert_eq(runtime.get_goal_zone_for_scoring_side(h.arena, &"north"), h.arena.south_goal)
	assert_eq(runtime.get_goal_zone_for_scoring_side(h.arena, &"south"), h.arena.north_goal)
	assert_null(runtime.get_goal_zone_for_scoring_side(h.arena, &"unknown"))


# ---------------------------------------------------------------------------
# bind_turret_ammo_hud() / sync_turret_ammo_hud()
# ---------------------------------------------------------------------------

func test_bind_and_sync_turret_ammo_hud_updates_without_duplicate_connections() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)
	await h.spawn_entities(self, 1)

	var runtime := CaromMatchRuntime.new()
	var turret := h.get_player_turret()
	var calls: Array = []
	var update_fn := func(current_ammo: int, max_ammo: int, is_reloading: bool) -> void:
		calls.append({ "current": current_ammo, "max": max_ammo, "reloading": is_reloading })

	# Bind twice with the same callable — must not create duplicate connections
	runtime.bind_turret_ammo_hud(turret, update_fn)
	runtime.bind_turret_ammo_hud(turret, update_fn)

	# Initial sync pushes current turret state
	runtime.sync_turret_ammo_hud(turret, update_fn)
	assert_eq(calls.size(), 1)
	assert_eq(calls[0], { "current": turret.current_ammo, "max": turret.clip_size, "reloading": false })

	# ammo_changed triggers exactly one HUD update
	turret.current_ammo = 5
	turret.ammo_changed.emit(5, turret.clip_size)
	assert_eq(calls.size(), 2, "Duplicate ammo_changed binding must not fire twice")
	assert_eq(calls[1], { "current": 5, "max": turret.clip_size, "reloading": false })

	# reload_state_changed triggers exactly one HUD update on start and cancel
	turret.start_reload()
	assert_eq(calls.size(), 3, "Duplicate reload_state_changed binding must not fire twice")
	assert_eq(calls[2], { "current": 5, "max": turret.clip_size, "reloading": true })

	turret.cancel_reload()
	assert_eq(calls.size(), 4)
	assert_eq(calls[3], { "current": 5, "max": turret.clip_size, "reloading": false })

	# Re-binding the same turret to a new callback replaces the prior binding cleanly
	var second_calls: Array = []
	var second_fn := func(current_ammo: int, max_ammo: int, is_reloading: bool) -> void:
		second_calls.append({ "current": current_ammo, "max": max_ammo, "reloading": is_reloading })
	runtime.bind_turret_ammo_hud(turret, second_fn)

	turret.ammo_changed.emit(4, turret.clip_size)
	assert_eq(calls.size(), 4, "Previous callback should be disconnected on re-bind")
	assert_eq(second_calls.size(), 1)
	assert_eq(second_calls[0], { "current": 4, "max": turret.clip_size, "reloading": false })


# ---------------------------------------------------------------------------
# Offline controller delegation integration
# ---------------------------------------------------------------------------

func test_offline_match_controller_delegates_runtime_lifecycle_and_rematch() -> void:
	var h := CaromTestHarness.new()
	await h.setup_arena(self)

	var ctrl := h.arena.get_node("MatchController") as CaromMatchController
	assert_not_null(ctrl)

	ctrl.start_match(1)
	var first_bridge := ctrl._bridge
	var first_effects := ctrl._effects
	assert_not_null(first_bridge)
	assert_not_null(first_effects)
	assert_eq(first_bridge, ctrl._runtime.get_bridge())
	assert_eq(first_effects, ctrl._runtime.get_effects())
	assert_false(first_bridge.multiplayer_mode)
	assert_eq(ctrl.state.phase, CaromMatchState.Phase.PLAYING)

	# Scoring through the bridge routes to arena, increments player score, and resets puck
	var puck0 := ctrl.setup.pucks[0]
	var spawn_positions := h.arena.get_puck_spawn_positions()
	puck0.global_position = Vector3(2.0, 0.0, 1.0)
	first_bridge.puck_zone_entered.emit(first_bridge._puck_body_ids[0], CaromSimBridge.ZONE_NORTH_GOAL)

	assert_eq(ctrl.state.player_score, 1)
	assert_almost_eq(puck0.global_position.x, spawn_positions[0].x, 0.001)
	assert_almost_eq(puck0.global_position.z, spawn_positions[0].z, 0.001)

	# Rematch replaces the bridge cleanly while reusing the single EffectsController
	ctrl._on_rematch()
	assert_ne(ctrl._bridge, first_bridge)
	assert_eq(ctrl._bridge, ctrl._runtime.get_bridge())
	assert_eq(ctrl._effects, first_effects)
	assert_eq(ctrl.state.player_score, 0)
	assert_true(first_bridge.is_queued_for_deletion())

	await get_tree().process_frame
	assert_false(is_instance_valid(first_bridge))

