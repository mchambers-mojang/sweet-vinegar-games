class_name CaromMatchRuntime
extends RefCounted

## Shared scene-runtime seam for Carom offline and online match controllers.
##
## Owns the duplicated bridge lifecycle, goal/projectile zone routing, lazy
## effects attachment, scored-puck reset, and turret-to-HUD ammo bindings while
## leaving scoring authority, tick loops, pause policy, and rematch flows to
## each controller.

var _bridge: CaromSimBridge = null
var _effects: CaromEffectsController = null
var _ammo_bindings: Dictionary = {}  ## int (turret instance_id) -> { "ammo": Callable, "reload": Callable, "update_hud_fn": Callable }


## Return the active CaromSimBridge, or null if none has been created/valid.
func get_bridge() -> CaromSimBridge:
	return _bridge if is_instance_valid(_bridge) else null


## Return the active CaromEffectsController, or null if not yet attached/valid.
func get_effects() -> CaromEffectsController:
	return _effects if is_instance_valid(_effects) else null


## Tear down any prior CaromSimBridge and attach a fresh one named "SimBridge"
## on arena, wired to route puck and projectile zone entries.
func create_sim_bridge(arena: CaromArena, multiplayer_mode: bool = false) -> CaromSimBridge:
	if not is_instance_valid(arena):
		return null

	_dispose_bridge()

	var bridge := CaromSimBridge.new()
	bridge.name = "SimBridge"
	bridge.multiplayer_mode = multiplayer_mode
	arena.add_child(bridge)
	bridge.setup_arena(arena)
	bridge.puck_zone_entered.connect(_on_bridge_puck_zone_entered.bind(arena, bridge))
	bridge.projectile_zone_entered.connect(_on_bridge_projectile_zone_entered.bind(bridge))
	bridge.puck_contact.connect(_on_bridge_puck_contact.bind(bridge))
	_bridge = bridge
	return _bridge


func _on_bridge_puck_contact(hit_puck: bool, bridge: CaromSimBridge) -> void:
	if bridge != _bridge:
		return
	FeedbackManager.play_cue(&"impact" if hit_puck else &"wall")


## Lazily attach a single CaromEffectsController named "EffectsController" on
## arena and register every valid non-null turret in turrets.
func setup_effects(arena: CaromArena, turrets: Array) -> CaromEffectsController:
	if not is_instance_valid(arena):
		return null

	if not is_instance_valid(_effects) or _effects.is_queued_for_deletion():
		var existing := arena.get_node_or_null("EffectsController") as CaromEffectsController
		if is_instance_valid(existing) and not existing.is_queued_for_deletion():
			_effects = existing
		else:
			_effects = CaromEffectsController.new()
			_effects.name = "EffectsController"
			arena.add_child(_effects)

	for turret_variant in turrets:
		var turret := turret_variant as CaromTurret
		if is_instance_valid(turret):
			_effects.register_turret(turret)

	return _effects


## Reset goal_puck to its spawn position matching its index in setup.pucks
## (falling back to arena.get_puck_spawn_position() when out of range).
func reset_scored_puck(arena: CaromArena, setup: CaromMatchSetup, goal_puck: CaromPuck) -> void:
	if not is_instance_valid(arena) or not is_instance_valid(setup) or not is_instance_valid(goal_puck):
		return

	var puck_index := setup.pucks.find(goal_puck)
	if puck_index < 0:
		return

	var spawn_positions := arena.get_puck_spawn_positions()
	var reset_pos: Vector3 = (
		spawn_positions[puck_index]
		if puck_index < spawn_positions.size()
		else arena.get_puck_spawn_position()
	)
	goal_puck.reset_to_center(reset_pos)


## Map the scoring side (&"north" or &"south") to the goal zone Area3D entered
## when that side scores.
func get_goal_zone_for_scoring_side(arena: CaromArena, scoring_side: StringName) -> Area3D:
	if not is_instance_valid(arena):
		return null
	if scoring_side == &"north":
		return arena.south_goal
	if scoring_side == &"south":
		return arena.north_goal
	return null


## Connect turret ammo_changed and reload_state_changed signals to update_hud_fn
## (signature: (current_ammo: int, max_ammo: int, is_reloading: bool) -> void),
## guarding against duplicate connections if re-bound.
func bind_turret_ammo_hud(turret: CaromTurret, update_hud_fn: Callable) -> void:
	if not is_instance_valid(turret) or not update_hud_fn.is_valid():
		return

	var turret_id := turret.get_instance_id()
	if _ammo_bindings.has(turret_id):
		var prev: Dictionary = _ammo_bindings[turret_id]
		var prev_ammo: Callable = prev["ammo"]
		var prev_reload: Callable = prev["reload"]
		if prev["update_hud_fn"] == update_hud_fn \
				and turret.ammo_changed.is_connected(prev_ammo) \
				and turret.reload_state_changed.is_connected(prev_reload):
			return
		if turret.ammo_changed.is_connected(prev_ammo):
			turret.ammo_changed.disconnect(prev_ammo)
		if turret.reload_state_changed.is_connected(prev_reload):
			turret.reload_state_changed.disconnect(prev_reload)

	var on_ammo := _on_turret_ammo_changed.bind(turret, update_hud_fn)
	var on_reload := _on_turret_reload_state_changed.bind(turret, update_hud_fn)
	if not turret.ammo_changed.is_connected(on_ammo):
		turret.ammo_changed.connect(on_ammo)
	if not turret.reload_state_changed.is_connected(on_reload):
		turret.reload_state_changed.connect(on_reload)
	_ammo_bindings[turret_id] = {
		"ammo": on_ammo,
		"reload": on_reload,
		"update_hud_fn": update_hud_fn,
	}


## Push the turret's current ammo and reload state immediately to update_hud_fn.
func sync_turret_ammo_hud(turret: CaromTurret, update_hud_fn: Callable) -> void:
	if not is_instance_valid(turret) or not update_hud_fn.is_valid():
		return
	update_hud_fn.call(turret.current_ammo, turret.clip_size, turret.is_reloading)


func _dispose_bridge() -> void:
	if not is_instance_valid(_bridge):
		_bridge = null
		return
	var old_bridge := _bridge
	_bridge = null
	old_bridge.cleanup_all_projectiles()
	old_bridge.queue_free()
	var parent := old_bridge.get_parent()
	if is_instance_valid(parent):
		parent.remove_child(old_bridge)


func _on_bridge_puck_zone_entered(body_id: int, zone_id: int, arena: CaromArena, bridge: CaromSimBridge) -> void:
	if bridge != _bridge or not is_instance_valid(bridge) or not is_instance_valid(arena):
		return
	var puck_node := bridge.get_puck_node(body_id)
	if puck_node == null:
		return
	var scoring_side: StringName
	if zone_id == CaromSimBridge.ZONE_NORTH_GOAL:
		scoring_side = &"south"
	elif zone_id == CaromSimBridge.ZONE_SOUTH_GOAL:
		scoring_side = &"north"
	else:
		return
	arena.on_sim_puck_scored(puck_node, scoring_side)


func _on_bridge_projectile_zone_entered(body_id: int, _zone_id: int, bridge: CaromSimBridge) -> void:
	if bridge != _bridge or not is_instance_valid(bridge):
		return
	var projectile := bridge.get_projectile_node(body_id)
	if is_instance_valid(projectile):
		projectile.enter_goal()


func _on_turret_ammo_changed(current_ammo: int, max_ammo: int, turret: CaromTurret, update_hud_fn: Callable) -> void:
	if not is_instance_valid(turret) or not update_hud_fn.is_valid():
		return
	update_hud_fn.call(current_ammo, max_ammo, turret.is_reloading)


func _on_turret_reload_state_changed(is_reloading: bool, turret: CaromTurret, update_hud_fn: Callable) -> void:
	if not is_instance_valid(turret) or not update_hud_fn.is_valid():
		return
	update_hud_fn.call(turret.current_ammo, turret.clip_size, is_reloading)
