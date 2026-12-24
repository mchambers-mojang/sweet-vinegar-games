class_name CaromSimBridge
extends Node

## Sync layer that owns the deterministic SimWorld and drives render adapters.
##
## Responsibilities:
##   • Runs SimWorld at 30 Hz using a fixed-timestep accumulator in _process.
##   • Provides interpolated positions to CaromPuck / CaromProjectile for smooth rendering.
##   • Registers pucks and projectiles and maintains sim↔scene object mappings.
##
## Stall-nudge gameplay policy is handled by StallDetector.
## Zone and collision event signaling is handled by SimEventDispatcher.
##
## Usage:
##   1. Call setup_arena(arena) once to create walls and goal zones.
##   2. Call register_puck(puck, start_pos) for each puck in the match.
##   3. Call register_turret(turret) so projectiles are auto-registered on fire.
##   4. Connect puck_zone_entered / projectile_zone_entered to respond to goals.

# ---------------------------------------------------------------------------
# Zone IDs (must match how the match controller interprets them)
# ---------------------------------------------------------------------------

## Zone entered by the puck when it reaches the north-side goal (z ≈ -0.4).
## The player ("south") scores when this zone is entered.
const ZONE_NORTH_GOAL: int = 1

## Zone entered by the puck when it reaches the south-side goal (z ≈ 24.4).
## The AI ("north") scores when this zone is entered.
const ZONE_SOUTH_GOAL: int = 2

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

const TICK_DURATION: float = 1.0 / 30.0

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

## Emitted once per tick when the puck body centre enters a goal zone.
signal puck_zone_entered(body_id: int, zone_id: int)

## Emitted once per tick when a projectile body centre enters a goal zone.
signal projectile_zone_entered(body_id: int, zone_id: int)

signal puck_contact(hit_puck: bool)

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var _sim: SimWorld = SimWorld.new()
var _accumulator: float = 0.0

## When true, _process() does NOT tick the sim autonomously.
## The multiplayer controller drives ticks via tick_external().
var multiplayer_mode: bool = false

var _stall_detector: StallDetector = StallDetector.new()
var _event_dispatcher: SimEventDispatcher = SimEventDispatcher.new()

## Puck tracking (parallel arrays — one entry per registered puck).
var _puck_body_ids: Array[int]    = []
var _puck_nodes: Array[CaromPuck] = []
var _puck_prev_pos: Array         = []  ## Array[FPVec2 Dictionary]
var _puck_curr_pos: Array         = []
var _puck_prev_rot: Array[int]    = []
var _puck_curr_rot: Array[int]    = []

## Projectile tracking: body_id → CaromProjectile node.
var _projectile_nodes: Dictionary = {}
## Interpolation state for projectiles.
var _proj_prev_pos: Dictionary = {}
var _proj_curr_pos: Dictionary = {}


func _ready() -> void:
	_event_dispatcher.puck_zone_entered.connect(puck_zone_entered.emit)
	_event_dispatcher.projectile_zone_entered.connect(projectile_zone_entered.emit)
	_event_dispatcher.puck_contact.connect(puck_contact.emit)


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Call once after the bridge is added to the scene tree, before registering
## pucks or turrets.  Reads goal positions from the live arena node.
func setup_arena(arena: CaromArena) -> void:
	_sim.max_speed = FP.from_int(20)
	_setup_walls()
	_setup_goal_zones(arena)


func _setup_walls() -> void:
	# Six-segment octagonal arena boundary (walls + angled corners).
	# Coordinate mapping: sim.x = 3D.x,  sim.y = 3D.z
	# SimWall.make(a, b) computes left-hand perpendicular of (b-a) as the
	# inward normal, so endpoints are ordered so the interior is on the left.

	var fp := FP  # alias for readability

	# Left wall  (inner face x = -4)  — normal points +x
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(-4.0), fp.from_float(21.0)),
		fp.FPVec2.make(fp.from_float(-4.0), fp.from_float(3.0))))

	# Right wall (inner face x = +4)  — normal points -x
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(4.0), fp.from_float(3.0)),
		fp.FPVec2.make(fp.from_float(4.0), fp.from_float(21.0))))

	# SouthWest corner (low-z, left side) — normal (+1, +1)/√2
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(-4.0), fp.from_float(3.0)),
		fp.FPVec2.make(fp.from_float(-2.0), fp.from_float(1.0))))

	# SouthEast corner (low-z, right side) — normal (-1, +1)/√2
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(2.0), fp.from_float(1.0)),
		fp.FPVec2.make(fp.from_float(4.0), fp.from_float(3.0))))

	# NorthWest corner (high-z, left side) — normal (+1, -1)/√2
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(-2.0), fp.from_float(23.0)),
		fp.FPVec2.make(fp.from_float(-4.0), fp.from_float(21.0))))

	# NorthEast corner (high-z, right side) — normal (-1, -1)/√2
	_sim.add_wall(SimWall.make(
		fp.FPVec2.make(fp.from_float(4.0), fp.from_float(21.0)),
		fp.FPVec2.make(fp.from_float(2.0), fp.from_float(23.0))))


func _setup_goal_zones(arena: CaromArena) -> void:
	# Goal zones are wide enough to catch pucks with lateral drift after
	# passing the corner walls, and extend inward past the corner tips (y≈1/23)
	# so detection fires as soon as the puck clears the opening.
	var half_w: int = FP.from_float(6.0)

	var ng_z: int = FP.from_float(arena.north_goal.global_position.z)
	_sim.add_zone(SimZone.make(
		FP.FPVec2.make(-half_w, ng_z - FP.from_float(2.0)),
		FP.FPVec2.make( half_w, ng_z + FP.from_float(2.0)),
		ZONE_NORTH_GOAL))

	var sg_z: int = FP.from_float(arena.south_goal.global_position.z)
	_sim.add_zone(SimZone.make(
		FP.FPVec2.make(-half_w, sg_z - FP.from_float(2.0)),
		FP.FPVec2.make( half_w, sg_z + FP.from_float(2.0)),
		ZONE_SOUTH_GOAL))


# ---------------------------------------------------------------------------
# Puck registration
# ---------------------------------------------------------------------------

## Register a puck render adapter with the sim.  Call once per puck after
## the puck node has been added to the scene tree and positioned.
func register_puck(puck: CaromPuck, start_pos: Vector3) -> void:
	var body := SimBody.new()
	body.shape = SimBody.Shape.STAR if puck.is_star else SimBody.Shape.POLYGON
	for vertex in puck.get_outline():
		body.vertices.append(FP.FPVec2.make(FP.from_float(vertex.x), FP.from_float(vertex.y)))
	body.radius     = FP.from_float(CaromPuck.RADIUS)
	body.position   = FP.FPVec2.make(FP.from_float(start_pos.x), FP.from_float(start_pos.z))
	body.velocity   = FP.FPVec2.make(0, 0)
	body.mass       = FP.from_int(3)
	body.restitution = FP.from_float(0.75)
	# Jolt linear_damp=0.35 → per-tick factor ≈ 0.35/30
	body.damping    = FP.from_float(0.35 / 30.0)

	_sim.add_body(body)

	_puck_body_ids.append(body.id)
	_puck_nodes.append(puck)
	_puck_prev_pos.append(body.position)
	_puck_curr_pos.append(body.position)
	_puck_prev_rot.append(0)
	_puck_curr_rot.append(0)

	puck.setup_sim_bridge(self)


# ---------------------------------------------------------------------------
# Turret / projectile registration
# ---------------------------------------------------------------------------

## Connect a turret so every projectile it fires is automatically registered
## with the sim.  Call once per turret after setup_arena().
func register_turret(turret: CaromTurret) -> void:
	if turret == null:
		return
	if not turret.projectile_fired.is_connected(_on_turret_projectile_fired):
		turret.projectile_fired.connect(_on_turret_projectile_fired)


func _on_turret_projectile_fired(projectile: CaromProjectile) -> void:
	var body := SimBody.new()
	body.shape       = SimBody.Shape.CIRCLE
	body.radius      = FP.from_float(0.14)
	body.position    = FP.FPVec2.make(
		FP.from_float(projectile.global_position.x),
		FP.from_float(projectile.global_position.z))
	body.velocity    = FP.FPVec2.make(
		FP.from_float(projectile.direction.x * projectile.speed),
		FP.from_float(projectile.direction.z * projectile.speed))
	body.mass        = FP.from_float(0.3)
	body.restitution = FP.ONE  # perfectly elastic
	body.damping     = 0

	_sim.add_body(body)

	_projectile_nodes[body.id] = projectile
	_proj_prev_pos[body.id]    = body.position
	_proj_curr_pos[body.id]    = body.position

	projectile.setup_sim_bridge(self, body.id)
	projectile.tree_exiting.connect(_on_projectile_removed.bind(body.id))


func _on_projectile_removed(body_id: int) -> void:
	_sim.remove_body(body_id)
	_projectile_nodes.erase(body_id)
	_proj_prev_pos.erase(body_id)
	_proj_curr_pos.erase(body_id)


## Remove all tracked projectiles (and their trails) immediately.
## Called before rematch to prevent orphaned visuals.
func cleanup_all_projectiles() -> void:
	for body_id: int in _projectile_nodes.keys():
		var projectile := _projectile_nodes[body_id] as CaromProjectile
		if is_instance_valid(projectile):
			projectile.queue_free()
	_projectile_nodes.clear()
	_proj_prev_pos.clear()
	_proj_curr_pos.clear()
	# Also clean up any orphaned trails still in the arena
	var arena_node := get_parent()
	if arena_node:
		for child in arena_node.get_children():
			if child is CaromProjectileTrail:
				child.queue_free()


## Return the CaromProjectile node for a given sim body id, or null.
func get_projectile_node(body_id: int) -> CaromProjectile:
	return _projectile_nodes.get(body_id, null) as CaromProjectile


## Return the CaromPuck node for a given sim body id, or null.
func get_puck_node(body_id: int) -> CaromPuck:
	for i in _puck_body_ids.size():
		if _puck_body_ids[i] == body_id:
			return _puck_nodes[i]
	return null


# ---------------------------------------------------------------------------
# Puck state accessors (called by CaromPuck._process)
# ---------------------------------------------------------------------------

## Fraction [0, 1] to use when interpolating between the previous and current
## sim tick for smooth rendering at display refresh rate.
func get_render_alpha() -> float:
	return clampf(_accumulator / TICK_DURATION, 0.0, 1.0)


## Interpolated 3D position for a puck render adapter.
## Returns Vector3.ZERO if the puck is not registered.
func get_puck_position(puck: CaromPuck, alpha: float) -> Vector3:
	var idx := _puck_nodes.find(puck)
	if idx < 0:
		return Vector3.ZERO
	var px: float = lerpf(FP.to_float(_puck_prev_pos[idx].x), FP.to_float(_puck_curr_pos[idx].x), alpha)
	var pz: float = lerpf(FP.to_float(_puck_prev_pos[idx].y), FP.to_float(_puck_curr_pos[idx].y), alpha)
	return Vector3(px, 0.0, pz)


## Interpolated Y-rotation (radians) for a puck render adapter.
func get_puck_rotation(puck: CaromPuck, alpha: float) -> float:
	var idx := _puck_nodes.find(puck)
	if idx < 0:
		return 0.0
	# Positive XZ rotation in the sim is negative yaw about Godot's Y axis.
	return -lerp_angle(FP.to_float(_puck_prev_rot[idx]), FP.to_float(_puck_curr_rot[idx]), alpha)


## Interpolated 3D position for a projectile render adapter.
func get_projectile_position(body_id: int, alpha: float) -> Vector3:
	if not _proj_prev_pos.has(body_id):
		return Vector3.ZERO
	var prev: Dictionary = _proj_prev_pos[body_id]
	var curr: Dictionary = _proj_curr_pos[body_id]
	var px: float = lerpf(FP.to_float(prev.x), FP.to_float(curr.x), alpha)
	var pz: float = lerpf(FP.to_float(prev.y), FP.to_float(curr.y), alpha)
	return Vector3(px, 0.0, pz)


# ---------------------------------------------------------------------------
# Puck reset (called by CaromPuck.reset_to_center)
# ---------------------------------------------------------------------------

## Teleport the puck's sim body to pos and zero its velocity.
## Also snaps interpolation state so there is no visual jump on the next frame.
func reset_puck_to(puck: CaromPuck, pos: Vector3) -> void:
	var idx := _puck_nodes.find(puck)
	if idx < 0:
		return
	var body := _sim.get_body(_puck_body_ids[idx])
	if body == null:
		return
	body.position        = FP.FPVec2.make(FP.from_float(pos.x), FP.from_float(pos.z))
	body.velocity        = FP.FPVec2.make(0, 0)
	body.angular_velocity = 0
	body.rotation        = 0
	_puck_prev_pos[idx]  = body.position
	_puck_curr_pos[idx]  = body.position
	_puck_prev_rot[idx]  = 0
	_puck_curr_rot[idx]  = 0


# ---------------------------------------------------------------------------
# Fixed-timestep loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if multiplayer_mode:
		# In multiplayer, the accumulator still grows for interpolation alpha.
		_accumulator += delta
		if _accumulator > TICK_DURATION:
			_accumulator = TICK_DURATION
		return
	_accumulator += delta
	while _accumulator >= TICK_DURATION:
		_accumulator -= TICK_DURATION
		_tick()


## Rollback advances the same SimWorld. Capture both ends of that step
## instead of advancing again and discarding the first step's events.
func tick_external(advance_frame: Callable) -> void:
	_accumulator = 0.0
	_tick(advance_frame)


func _tick(advance_frame: Callable = _sim.advance) -> void:
	var _expired_projectiles_oob: Array[int] = []

	# Apply stall nudge to each registered puck before advancing the sim.
	_stall_detector.apply_to_all(_sim, _puck_body_ids, _puck_nodes, TICK_DURATION)

	# Snapshot previous positions for interpolation.
	for i in _puck_nodes.size():
		var body := _sim.get_body(_puck_body_ids[i])
		if body != null:
			_puck_prev_pos[i] = body.position
			_puck_prev_rot[i] = body.rotation

	for body_id: int in _proj_curr_pos:
		_proj_prev_pos[body_id] = _proj_curr_pos[body_id]

	# Advance the deterministic simulation one tick.
	advance_frame.call()

	# Update current positions after the tick.
	for i in _puck_nodes.size():
		var body := _sim.get_body(_puck_body_ids[i])
		if body != null:
			_puck_curr_pos[i] = body.position
			_puck_curr_rot[i] = body.rotation

	for body_id: int in _projectile_nodes:
		var body := _sim.get_body(body_id)
		if body != null:
			_proj_curr_pos[body_id] = body.position
			# Out-of-bounds safety: remove projectiles that escaped the arena
			var px: float = FP.to_float(body.position.x)
			var pz: float = FP.to_float(body.position.y)
			if abs(px) > 8.0 or pz < -3.0 or pz > 28.0:
				_expired_projectiles_oob.append(body_id)

	# Remove out-of-bounds projectiles.
	for body_id: int in _expired_projectiles_oob:
		var projectile := _projectile_nodes.get(body_id) as CaromProjectile
		if is_instance_valid(projectile):
			projectile.queue_free()

	# Dispatch zone and collision events via SimEventDispatcher.
	_event_dispatcher.dispatch_zone_events(_sim.zone_events, _puck_body_ids, _projectile_nodes)
	_event_dispatcher.dispatch_collision_events(_sim.collision_events, _puck_body_ids, _projectile_nodes)

