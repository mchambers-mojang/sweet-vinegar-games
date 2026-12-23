class_name SimWorld
extends RefCounted

## Deterministic physics world — fixed timestep 1/30 s.
## All arithmetic uses the FP (48.16 fixed-point) library.
## No floats, no Godot nodes, no scene-tree dependencies.

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

## Fixed-point representation of 1/30 (one tick duration).
## FP.from_float(1.0/30.0) = round(65536/30) = 2185
const DT: int = 2185

## Integrate and resolve contacts three times per tick to reduce tunneling.
const SUBSTEPS: int = 3

## Tick rate: the sim advances 30 steps per real second.
const TICKS_PER_SECOND: int = 30

## Cap total spin at 1.5 revolutions per second, in radians per tick.
const MAX_ANGULAR: int = 20588

## Maximum speed a body may reach (FP). Clamp applied after integration.
## Default: 30 units/tick  → 900 units/second at 30 Hz
const DEFAULT_MAX_SPEED: int = TICKS_PER_SECOND * FP.ONE

## Match duration in ticks (30 ticks/sec × 180 sec = 3 minutes).
## Tunable constant — adjust here to change match length.
const MATCH_DURATION_TICKS: int = TICKS_PER_SECOND * 180

## Max int64 sentinel used to initialise a "smallest depth found so far" accumulator.
const _MAX_INT: int = 0x7FFFFFFFFFFFFFFF

## Allow for rounding when comparing projected distances and substep fractions.
const _DEPTH_EPSILON := 4
const _TIME_EPSILON := FP.ONE / 1024

## Fixed-point π constants (48.16 format).
const FP_PI: int      = 205887   # ≈ π   * 65536
const FP_TWO_PI: int  = 411774   # ≈ 2π  * 65536
const FP_HALF_PI: int = 102944   # ≈ π/2 * 65536

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var _bodies: Dictionary = {}   ## id -> SimBody
var _walls: Array  = []        ## Array[SimWall]
var _zones: Array  = []        ## Array[SimZone]
var _next_id: int  = 1

## Maximum speed cap applied each tick (can be overridden before a sim starts).
var max_speed: int = DEFAULT_MAX_SPEED

## Bodies that entered a zone during the last advance() call.
## Each entry is {body_id: int, zone_id: int}.
var zone_events: Array = []

## Ticks remaining until time expires. Counts down from MATCH_DURATION_TICKS.
var _timer_ticks_remaining: int = MATCH_DURATION_TICKS

## When true, the timer does not decrement (sudden-death play-until-next-goal).
var sudden_death: bool = false

## Set to true on the tick the timer first reaches 0. Stays true thereafter.
var time_expired: bool = false

## Collision events recorded during the last advance() call.
## Each entry is {body_id: int, other_id: int, pos_x: int, pos_y: int}.
## other_id = -1 for wall collisions.
var collision_events: Array = []

# ---------------------------------------------------------------------------
# Body management
# ---------------------------------------------------------------------------

func add_body(body: SimBody) -> void:
	if body.id == 0:
		body.id = _next_id
		_next_id += 1
	_bodies[body.id] = body

func remove_body(id: int) -> void:
	_bodies.erase(id)

func get_body(id: int) -> SimBody:
	return _bodies.get(id, null)

func add_wall(wall: SimWall) -> void:
	_walls.append(wall)

func add_zone(zone: SimZone) -> void:
	_zones.append(zone)

# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

## Advance the simulation by one fixed tick.
## `inputs` is reserved for future player-input integration and is unused here.
func advance(_inputs: Dictionary = {}) -> void:
	zone_events = []
	collision_events = []
	for _sub in range(SUBSTEPS):
		_integrate_substep(SUBSTEPS)
		_detect_and_resolve()
	_apply_angular_damping()
	_clamp_speed()
	_check_zones()
	_tick_timer()


## Returns the number of ticks remaining on the match timer.
func get_timer_ticks_remaining() -> int:
	return _timer_ticks_remaining

# ---------------------------------------------------------------------------
# Serialisation
# ---------------------------------------------------------------------------

## Returns a snapshot of body state, _next_id, max_speed, and timer state.
## Walls and zones are NOT included — they are static geometry that the
## caller is expected to re-add after calling set_body_state().
## Use this pair for rollback snapshots where geometry never changes.
func get_body_state() -> Dictionary:
	var bodies_state: Dictionary = {}
	for id: int in _bodies:
		bodies_state[str(id)] = (_bodies[id] as SimBody).get_state()
	return {
		bodies   = bodies_state,
		next_id  = _next_id,
		max_speed = max_speed,
		timer_ticks_remaining = _timer_ticks_remaining,
		sudden_death = sudden_death,
		time_expired = time_expired,
	}

## Restores body state from a snapshot produced by get_body_state().
## Walls and zones are cleared and must be re-added by the caller.
func set_body_state(state: Dictionary) -> void:
	_bodies = {}
	_walls  = []
	_zones  = []
	var bodies_dict: Dictionary = state.bodies
	for key: String in bodies_dict:
		var b: SimBody = SimBody.new()
		b.set_state(bodies_dict[key])
		_bodies[b.id] = b
	_next_id  = state.next_id
	max_speed = state.max_speed
	_timer_ticks_remaining = state.get("timer_ticks_remaining", MATCH_DURATION_TICKS)
	sudden_death = state.get("sudden_death", false)
	time_expired = state.get("time_expired", false)

# ---------------------------------------------------------------------------
# Timer
# ---------------------------------------------------------------------------

func _tick_timer() -> void:
	if sudden_death or time_expired:
		return
	_timer_ticks_remaining -= 1
	if _timer_ticks_remaining == 0:
		time_expired = true

# ---------------------------------------------------------------------------
# 1. Integration
# ---------------------------------------------------------------------------

func _integrate() -> void:
	_integrate_substep(1)


func _integrate_substep(substeps: int) -> void:
	var sub_dt: int = DT / substeps if substeps > 1 else DT
	for id: int in _bodies:
		var b: SimBody = _bodies[id]
		# position += velocity * sub_dt
		var dpos: Dictionary = FP.FPVec2.scale(b.velocity, sub_dt)
		b.position = FP.FPVec2.add(b.position, dpos)
		# Damping: velocity *= (ONE - damping/substeps)
		if b.damping != 0:
			var sub_damping: int = b.damping / substeps if substeps > 1 else b.damping
			var keep: int = FP.ONE - sub_damping
			b.velocity = FP.FPVec2.scale(b.velocity, keep)
		# Polygon rotation (advance by angular_velocity / substeps)
		if b.shape != SimBody.Shape.CIRCLE and b.angular_velocity != 0:
			b.rotation = (b.rotation + b.angular_velocity / substeps) % FP_TWO_PI
			if b.rotation < 0:
				b.rotation += FP_TWO_PI


## Apply angular damping once per full tick (not per substep).
func _apply_angular_damping() -> void:
	for id: int in _bodies:
		var b: SimBody = _bodies[id]
		if b.shape == SimBody.Shape.CIRCLE or b.angular_velocity == 0:
			continue
		b.angular_velocity = clampi(b.angular_velocity, -MAX_ANGULAR, MAX_ANGULAR)
		# Gentle damping: ~5% per tick for natural spin-down
		b.angular_velocity = FP.mul(b.angular_velocity, FP.ONE - (FP.ONE / 20))
		if absi(b.angular_velocity) < 64:
			b.angular_velocity = 0

# ---------------------------------------------------------------------------
# 2 & 3. Collision detection + impulse resolution
# ---------------------------------------------------------------------------

func _detect_and_resolve() -> void:
	var bodies := _bodies.values()
	# Body–body
	for i in range(bodies.size()):
		var a: SimBody = bodies[i]
		var a_circle := a.shape == SimBody.Shape.CIRCLE
		for j in range(i + 1, bodies.size()):
			var b: SimBody = bodies[j]
			var b_circle := b.shape == SimBody.Shape.CIRCLE
			# Reject distant pairs before allocating vectors or rotating vertices.
			var reach := a.radius + b.radius
			if a_circle != b_circle:
				# A grazing projectile can already be outside at the end of the sweep.
				var speed := maxi(absi(b.velocity.x - a.velocity.x), absi(b.velocity.y - a.velocity.y))
				reach += FP.mul(speed, DT / SUBSTEPS) + 1
			if a.radius > 0 and b.radius > 0 and (
					absi(b.position.x - a.position.x) > reach or absi(b.position.y - a.position.y) > reach):
				continue
			if a_circle and b_circle:
				_resolve_circle_circle(a, b)
			elif a_circle:
				_resolve_polygon_circle(b, a)
			elif b_circle:
				_resolve_polygon_circle(a, b)
			else:
				_resolve_polygon_polygon(a, b)
	# Body–wall
	for body: SimBody in bodies:
		for wall: SimWall in _walls:
			if body.shape == SimBody.Shape.CIRCLE:
				_resolve_circle_wall(body, wall)
			else:
				_resolve_polygon_wall(body, wall)

# --- Circle–Circle ---

func _resolve_circle_circle(a: SimBody, b: SimBody) -> void:
	var diff: Dictionary = FP.FPVec2.sub(b.position, a.position)
	var dist_sq: int     = FP.FPVec2.length_squared(diff)
	var radii_sum: int   = a.radius + b.radius
	var touch_sq: int    = FP.mul(radii_sum, radii_sum)

	if dist_sq >= touch_sq:
		return  # no collision

	var dist: int = FP.FPVec2.length(diff)
	if dist == 0:
		# Degenerate: push apart along x-axis
		diff = FP.FPVec2.make(radii_sum, 0)
		dist = radii_sum

	# Unit normal from a → b
	var n: Dictionary = FP.FPVec2.normalize(diff)

	# Positional correction (push apart so they just touch)
	var penetration: int = radii_sum - dist
	# Split penetration equally between both bodies.
	# Integer >> 1 may lose the LSB for odd values; the sub-unit rounding is
	# negligible for game physics and preserves determinism.
	var half_pen: int    = penetration >> 1
	a.position = FP.FPVec2.sub(a.position, FP.FPVec2.scale(n, half_pen))
	b.position = FP.FPVec2.add(b.position, FP.FPVec2.scale(n, half_pen))

	# Relative velocity along normal
	var rel_v: Dictionary = FP.FPVec2.sub(b.velocity, a.velocity)
	var vn: int           = FP.FPVec2.dot(rel_v, n)

	if vn > 0:
		return  # already separating

	# Combined restitution (min of the two)
	var e: int = _min_int(a.restitution, b.restitution)

	# Impulse scalar: j = -(1+e)*vn / (1/ma + 1/mb)
	var num: int   = FP.mul(-(FP.ONE + e), vn)
	var inv_ma: int = FP.div(FP.ONE, a.mass)
	var inv_mb: int = FP.div(FP.ONE, b.mass)
	var denom: int  = inv_ma + inv_mb
	var j: int      = FP.div(num, denom)

	var impulse: Dictionary = FP.FPVec2.scale(n, j)
	a.velocity = FP.FPVec2.sub(a.velocity, FP.FPVec2.scale(impulse, FP.div(FP.ONE, a.mass)))
	b.velocity = FP.FPVec2.add(b.velocity, FP.FPVec2.scale(impulse, FP.div(FP.ONE, b.mass)))

	# Record collision event for render adapters (e.g. projectile impact effects)
	var contact_x: int = (a.position.x + b.position.x) >> 1
	var contact_y: int = (a.position.y + b.position.y) >> 1
	collision_events.append({body_id = a.id, other_id = b.id, pos_x = contact_x, pos_y = contact_y})
	collision_events.append({body_id = b.id, other_id = a.id, pos_x = contact_x, pos_y = contact_y})

# --- Circle–Wall ---

func _resolve_circle_wall(body: SimBody, wall: SimWall) -> void:
	# Signed distance from body centre to the wall line
	var to_a: Dictionary = FP.FPVec2.sub(body.position, wall.a)
	var signed_dist: int = FP.FPVec2.dot(to_a, wall.normal)

	if signed_dist >= body.radius:
		return  # not penetrating

	# Project onto segment parameter t ∈ [0,1] to check the segment (not just infinite line)
	var ab: Dictionary  = FP.FPVec2.sub(wall.b, wall.a)
	var ab_len_sq: int  = FP.FPVec2.length_squared(ab)
	if ab_len_sq == 0:
		return  # degenerate wall

	var t_num: int = FP.FPVec2.dot(to_a, ab)
	# t = dot(to_a, ab) / |ab|² in FP — compare before clamping to detect endpoint
	var t: int = FP.div(t_num, ab_len_sq)
	var at_endpoint: bool = t < 0 or t > FP.ONE
	var t_clamped: int = _clamp_fp(t, 0, FP.ONE)

	# Closest point on segment
	var closest: Dictionary = FP.FPVec2.add(wall.a, FP.FPVec2.scale(ab, t_clamped))
	var to_centre: Dictionary = FP.FPVec2.sub(body.position, closest)
	var dist: int = FP.FPVec2.length(to_centre)

	if dist >= body.radius:
		return  # outside radius

	# Choose push direction and penetration depth.
	# At a segment endpoint: push radially away from that endpoint so corner
	# reflections are physically correct (wall.normal is only valid on the face).
	# On the wall face: use wall.normal with the signed depth so that a centre
	# that has already crossed through (signed_dist < 0) is pushed back to
	# radius distance rather than only to the wall surface.
	var push_normal: Dictionary
	var penetration: int
	if at_endpoint and dist > 0:
		push_normal = FP.FPVec2.normalize(to_centre)
		penetration = body.radius - dist
	else:
		push_normal = wall.normal
		penetration = body.radius - signed_dist

	body.position = FP.FPVec2.add(body.position,
		FP.FPVec2.scale(push_normal, penetration))

	# Reflect velocity component along the push normal
	var vn: int = FP.FPVec2.dot(body.velocity, push_normal)
	if vn >= 0:
		return  # moving away from wall

	# v_reflected = v - (1+e)*vn*n
	var e: int = body.restitution
	var delta_vn: int = FP.mul(FP.ONE + e, vn)
	var correction: Dictionary = FP.FPVec2.scale(push_normal, delta_vn)
	body.velocity = FP.FPVec2.sub(body.velocity, correction)

	# Record collision event for render adapters
	collision_events.append({body_id = body.id, other_id = -1, pos_x = body.position.x, pos_y = body.position.y})

# --- Puck contacts ---

## The star is the union of two triangles, not the convex hull of its tips.
## Test both before moving either body so a notch produces just one impulse.
func _convex_parts(body: SimBody) -> Array:
	var v := _world_vertices(body)
	if body.shape == SimBody.Shape.STAR:
		return [[v[0], v[4], v[8]], [v[2], v[6], v[10]]]
	return [v]


## Clear both planes with one correction. A centered hit uses their bisector
## rather than amplifying a few bits of rounding error into sideways spin.
func _merge_contacts(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.is_empty():
		return b
	if b.is_empty():
		return a
	if b.depth > a.depth:
		return _merge_contacts(b, a)
	var alignment := FP.FPVec2.dot(a.normal, b.normal)
	if FP.mul(a.depth, alignment) >= b.depth or absi(alignment) >= FP.ONE - _DEPTH_EPSILON:
		return a
	var normal: Dictionary
	if a.depth - b.depth <= _DEPTH_EPSILON:
		normal = FP.FPVec2.normalize(FP.FPVec2.add(a.normal, b.normal))
	else:
		# Slide along the deeper plane until the other is also clear.
		var tangent := FP.FPVec2.make(-a.normal.y, a.normal.x)
		var across := FP.FPVec2.dot(tangent, b.normal)
		if across == 0:
			return a
		var slope := FP.div(FP.div(b.depth, a.depth) - alignment, across)
		normal = FP.FPVec2.normalize(FP.FPVec2.add(a.normal, FP.FPVec2.scale(tangent, slope)))
	var projection := FP.FPVec2.dot(normal, a.normal)
	if projection <= 0:
		return a
	return {normal = normal, depth = FP.div(a.depth, projection)}


# --- Polygon–Circle ---

func _resolve_polygon_circle(poly: SimBody, circle: SimBody) -> void:
	var rel_v := FP.FPVec2.sub(circle.velocity, poly.velocity)
	var travel := FP.FPVec2.scale(rel_v, DT / SUBSTEPS)
	var contact := {}
	for part: Array in _convex_parts(poly):
		var hit := _convex_circle_contact(part, circle, travel)
		if hit.is_empty():
			continue
		# Larger rewind means earlier in the flight. A later hit can be on
		# a hidden edge; only combine simultaneous hits at the notch.
		if contact.is_empty() or hit.rewind > contact.rewind + _TIME_EPSILON:
			contact = hit
		elif absi(hit.rewind - contact.rewind) <= _TIME_EPSILON:
			contact = _merge_contacts(contact, hit)
	if not contact.is_empty():
		if contact.get("rewind", 0) > 0:
			contact.correction = FP.FPVec2.scale(travel, -contact.rewind)
		_resolve_puck_contact(poly, circle, contact)


## Intersect the relative path with the faces and rounded tips of a triangle
## expanded by the shot radius. The nearest face at the end of a fast shot
## is not necessarily the one it crossed.
func _convex_circle_contact(verts: Array, circle: SimBody, travel: Dictionary) -> Dictionary:
	var min_depth := _MAX_INT
	var best_normal := {}
	var best_edge := 0
	for i in verts.size():
		var start: Dictionary = verts[i - 1]
		var edge := FP.FPVec2.sub(verts[i], start)
		var normal := FP.FPVec2.normalize(FP.FPVec2.make(-edge.y, edge.x))
		var offset := FP.FPVec2.sub(circle.position, start)
		var depth := circle.radius - FP.FPVec2.dot(offset, normal)
		var approach := -FP.FPVec2.dot(travel, normal)
		if depth <= 0 and depth <= approach:
			return {}
		if depth > 0 and approach >= depth:
			var rewind := FP.div(depth, approach)
			var at_hit := FP.FPVec2.sub(offset, FP.FPVec2.scale(travel, rewind))
			var along := FP.FPVec2.dot(at_hit, edge)
			if along >= 0 and along <= FP.FPVec2.length_squared(edge):
				return {normal = normal, depth = depth, rewind = rewind}
		if depth < min_depth:
			min_depth = depth
			best_normal = normal
			best_edge = i

	var tip := _sweep_tips(verts, circle, travel)
	if not tip.is_empty():
		return tip

	# Rotation or an existing overlap can put the shot inside at the start.
	if min_depth <= 0 or verts.is_empty():
		return {}
	var start: Dictionary = verts[best_edge - 1]
	var edge := FP.FPVec2.sub(verts[best_edge], start)
	var along := FP.FPVec2.dot(FP.FPVec2.sub(circle.position, start), edge)
	if along < 0 or along > FP.FPVec2.length_squared(edge):
		var corner: Dictionary = start if along < 0 else verts[best_edge]
		var offset := FP.FPVec2.sub(circle.position, corner)
		var dist := FP.FPVec2.length(offset)
		if dist >= circle.radius:
			return {}
		if dist > 0:
			best_normal = FP.FPVec2.normalize(offset)
			min_depth = circle.radius - dist
	return {normal = best_normal, depth = min_depth, rewind = 0}


func _sweep_tips(verts: Array, circle: SimBody, travel: Dictionary) -> Dictionary:
	var length := FP.FPVec2.length(travel)
	if length == 0:
		return {}
	var direction := FP.FPVec2.make(FP.div(travel.x, length), FP.div(travel.y, length))
	var tangent := FP.FPVec2.make(-direction.y, direction.x)
	var radius_sq := FP.mul(circle.radius, circle.radius)
	for i in verts.size():
		var offset := FP.FPVec2.sub(circle.position, verts[i])
		var lateral := FP.FPVec2.dot(offset, tangent)
		if absi(lateral) >= circle.radius:
			continue
		var back := FP.sqrt(radius_sq - FP.mul(lateral, lateral))
		var distance := FP.FPVec2.dot(offset, direction) + back
		if distance <= 0 or distance > length:
			continue
		var radial := FP.FPVec2.sub(FP.FPVec2.scale(tangent, lateral), FP.FPVec2.scale(direction, back))
		var to_prev := FP.FPVec2.sub(verts[i - 1], verts[i])
		var to_next := FP.FPVec2.sub(verts[(i + 1) % verts.size()], verts[i])
		if FP.FPVec2.dot(radial, to_prev) < 0 and FP.FPVec2.dot(radial, to_next) < 0:
			var normal := FP.FPVec2.normalize(radial)
			return {normal = normal, depth = circle.radius - FP.FPVec2.dot(offset, normal),
				rewind = FP.div(distance, length)}
	return {}


# --- Polygon–Polygon (SAT on both sets of edge normals) ---

func _resolve_polygon_polygon(a: SimBody, b: SimBody) -> void:
	# Broad phase: check if bounding circles overlap
	var diff: Dictionary = FP.FPVec2.sub(b.position, a.position)
	var dist_sq: int = FP.FPVec2.length_squared(diff)
	var radii_sum: int = a.radius + b.radius
	if dist_sq > FP.mul(radii_sum, radii_sum):
		return

	var parts_a := _convex_parts(a)
	var parts_b := _convex_parts(b)
	var contact := {}
	for part_a: Array in parts_a:
		for part_b: Array in parts_b:
			contact = _merge_contacts(contact, _convex_contact(part_a, part_b))
	if not contact.is_empty():
		_resolve_puck_contact(a, b, contact)


## For clockwise vertices the left normal points out. Each edge is a
## separating axis if every vertex of the opposite part is outside it.
func _convex_contact(verts_a: Array, verts_b: Array) -> Dictionary:
	var best := {}
	var tied := {}
	for side in 2:
		var verts := verts_a if side == 0 else verts_b
		var other := verts_b if side == 0 else verts_a
		for i in verts.size():
			var start: Dictionary = verts[i - 1]
			var edge := FP.FPVec2.sub(verts[i], start)
			var normal := FP.FPVec2.normalize(FP.FPVec2.make(-edge.y, edge.x))
			var plane := FP.FPVec2.dot(start, normal)
			var depth := -_MAX_INT
			var point := {}
			for v: Dictionary in other:
				var penetration := plane - FP.FPVec2.dot(v, normal)
				if penetration > depth + _DEPTH_EPSILON:
					point = v
				elif absi(penetration - depth) <= _DEPTH_EPSILON:
					point = {}  # Parallel faces, not a single point of impact.
				depth = maxi(depth, penetration)
			if depth <= 0:
				return {}
			if side == 1:
				normal = FP.FPVec2.make(-normal.x, -normal.y)
			if best.is_empty() or depth < best.depth - _DEPTH_EPSILON:
				best = {normal = normal, depth = depth, point = point}
				tied = {}
			elif absi(depth - best.depth) <= _DEPTH_EPSILON and normal != best.normal:
				# A centered tip-to-tip hit has two equally valid face normals.
				tied = {normal = normal, depth = depth, point = point}
	return _merge_contacts(best, tied)


## The normal points from puck A toward B. A wall is a stationary, infinite
## mass contact (null B). Position correction never imparts spin.
func _resolve_puck_contact(a: SimBody, b: SimBody, contact: Dictionary) -> void:
	var normal: Dictionary = contact.normal
	var inv_a := FP.div(FP.ONE, a.mass)
	var inv_b := FP.div(FP.ONE, b.mass) if b != null else 0
	var total_inv := inv_a + inv_b
	var correction: Dictionary = contact.get("correction", FP.FPVec2.scale(normal, contact.depth))
	a.position = FP.FPVec2.sub(a.position, FP.FPVec2.scale(correction, FP.div(inv_a, total_inv)))
	var point: Dictionary = contact.get("point", {})
	if b != null:
		b.position = FP.FPVec2.add(b.position, FP.FPVec2.scale(correction, FP.div(inv_b, total_inv)))
		if b.shape == SimBody.Shape.CIRCLE:
			point = FP.FPVec2.sub(b.position, FP.FPVec2.scale(normal, b.radius))
		elif point.is_empty():
			point = FP.FPVec2.scale(FP.FPVec2.add(a.position, b.position), FP.HALF)

	# The contact point moves with the rim. Linear speeds are per second,
	# while snapshots store angular velocity in radians per tick.
	var arm_a := _normal_arm(a, point, normal)
	var spin_a := _spin_per_impulse(a, arm_a)
	var closing := FP.FPVec2.dot(a.velocity, normal) + FP.mul(a.angular_velocity * TICKS_PER_SECOND, arm_a)
	var effective_inv_mass := total_inv + FP.mul(arm_a, spin_a)
	var restitution := a.restitution
	var spin_b := 0
	if b != null:
		var arm_b := _normal_arm(b, point, normal)
		spin_b = _spin_per_impulse(b, arm_b)
		closing -= FP.FPVec2.dot(b.velocity, normal) + FP.mul(b.angular_velocity * TICKS_PER_SECOND, arm_b)
		effective_inv_mass += FP.mul(arm_b, spin_b)
		restitution = mini(restitution, b.restitution)
	if closing <= 0:
		return

	var j := FP.div(FP.mul(FP.ONE + restitution, closing), effective_inv_mass)
	var impulse := FP.FPVec2.scale(normal, j)
	a.velocity = FP.FPVec2.sub(a.velocity, FP.FPVec2.scale(impulse, inv_a))
	a.angular_velocity = clampi(a.angular_velocity - FP.mul(j, spin_a) / TICKS_PER_SECOND, -MAX_ANGULAR, MAX_ANGULAR)
	if b == null:
		return

	b.velocity = FP.FPVec2.add(b.velocity, FP.FPVec2.scale(impulse, inv_b))
	if b.shape != SimBody.Shape.CIRCLE:
		b.angular_velocity = clampi(b.angular_velocity + FP.mul(j, spin_b) / TICKS_PER_SECOND, -MAX_ANGULAR, MAX_ANGULAR)
		collision_events.append({body_id = a.id, other_id = b.id, pos_x = point.x, pos_y = point.y})
	collision_events.append({body_id = b.id, other_id = a.id, pos_x = point.x, pos_y = point.y})


func _normal_arm(body: SimBody, point: Dictionary, normal: Dictionary) -> int:
	if body.shape == SimBody.Shape.CIRCLE:
		return 0
	var arm := FP.FPVec2.sub(point, body.position)
	return FP.mul(arm.x, normal.y) - FP.mul(arm.y, normal.x)


func _spin_per_impulse(body: SimBody, arm: int) -> int:
	if arm == 0:
		return 0
	# Uniform thin rims: the mean squared radius along an edge is R²/2
	# for the triangle and 11R²/18 for the star (tip to notch).
	var mr2 := FP.mul(body.mass, FP.mul(body.radius, body.radius))
	var inertia := mr2 * 11 / 18 if body.shape == SimBody.Shape.STAR else mr2 / 2
	return FP.div(arm, inertia) if inertia > 0 else 0

# --- Polygon–Wall (vertex penetration checks) ---

func _resolve_polygon_wall(body: SimBody, wall: SimWall) -> void:
	var centre_distance := FP.FPVec2.dot(FP.FPVec2.sub(body.position, wall.a), wall.normal)
	if body.radius > 0 and centre_distance > body.radius:
		return
	var deepest := _MAX_INT
	var point := {}
	for v: Dictionary in _world_vertices(body):
		var distance := FP.FPVec2.dot(FP.FPVec2.sub(v, wall.a), wall.normal)
		if distance < deepest - _DEPTH_EPSILON:
			point = v
		elif absi(distance - deepest) <= _DEPTH_EPSILON:
			# A flat edge or two equally deep star tips share the load.
			point = FP.FPVec2.scale(FP.FPVec2.add(point, v), FP.HALF)
		deepest = mini(deepest, distance)
	if deepest >= 0:
		return
	_resolve_puck_contact(body, null, {
		normal = FP.FPVec2.make(-wall.normal.x, -wall.normal.y),
		depth = -deepest,
		point = point,
	})

# ---------------------------------------------------------------------------
# 4. Speed cap
# ---------------------------------------------------------------------------

func _clamp_speed() -> void:
	for id: int in _bodies:
		var b: SimBody = _bodies[id]
		var spd_sq: int = FP.FPVec2.length_squared(b.velocity)
		var cap_sq: int = FP.mul(max_speed, max_speed)
		if spd_sq > cap_sq:
			var spd: int = FP.FPVec2.length(b.velocity)
			if spd > 0:
				var scale: int = FP.div(max_speed, spd)
				b.velocity = FP.FPVec2.scale(b.velocity, scale)

# ---------------------------------------------------------------------------
# 5. Zone checks
# ---------------------------------------------------------------------------

func _check_zones() -> void:
	for id: int in _bodies:
		var b: SimBody = _bodies[id]
		for zone: SimZone in _zones:
			if zone.contains(b.position):
				zone_events.append({body_id = b.id, zone_id = zone.id})

# ---------------------------------------------------------------------------
# Polygon helper — world-space vertices using integer trig
# ---------------------------------------------------------------------------

## Transform body-local polygon vertices to world space.
func _world_vertices(body: SimBody) -> Array:
	var out: Array = []
	var cos_r: int = _fp_cos(body.rotation)
	var sin_r: int = _fp_sin(body.rotation)
	for v: Dictionary in body.vertices:
		# Rotate then translate
		var wx: int = FP.mul(v.x, cos_r) - FP.mul(v.y, sin_r) + body.position.x
		var wy: int = FP.mul(v.x, sin_r) + FP.mul(v.y, cos_r) + body.position.y
		out.append(FP.FPVec2.make(wx, wy))
	return out

# ---------------------------------------------------------------------------
# Integer trig (no floats — Taylor series with range reduction)
# ---------------------------------------------------------------------------

## Fixed-point sine.  Input is FP radians.
## Uses: sin(x) ≈ x − x³/6 + x⁵/120 − x⁷/5040  (max absolute error ≤ 0.0002 for |x| ≤ π/2)
##
## Two-step range reduction:
##  1. Normalise to [−π, π] via modulo.
##  2. Reduce to [−π/2, π/2] via sin(π − x) = sin(x), keeping the series
##     in the interval where the 7th-order polynomial is highly accurate.
static func _fp_sin(angle: int) -> int:
	# Step 1: normalise to [−π, π]
	var a: int = angle % FP_TWO_PI
	if a > FP_PI:
		a -= FP_TWO_PI
	elif a < -FP_PI:
		a += FP_TWO_PI

	# Step 2: further reduce to [−π/2, π/2] using sin(π − x) = sin(x)
	if a > FP_HALF_PI:
		a = FP_PI - a
	elif a < -FP_HALF_PI:
		a = -FP_PI - a

	var x2: int = FP.mul(a, a)
	var x3: int = FP.mul(x2, a)
	var x4: int = FP.mul(x2, x2)
	var x5: int = FP.mul(x4, a)
	var x7: int = FP.mul(x4, x3)
	# 1/6    ≈ 0.16667 → 10923 in 48.16
	# 1/120  ≈ 0.00833 →   546 in 48.16
	# 1/5040 ≈ 0.000198 →   13 in 48.16
	return a - FP.mul(x3, 10923) + FP.mul(x5, 546) - FP.mul(x7, 13)

## Fixed-point cosine.  cos(x) = sin(x + π/2).
static func _fp_cos(angle: int) -> int:
	return _fp_sin(angle + FP_HALF_PI)

# ---------------------------------------------------------------------------
# Utility helpers
# ---------------------------------------------------------------------------

static func _min_int(a: int, b: int) -> int:
	return a if a < b else b

static func _clamp_fp(v: int, lo: int, hi: int) -> int:
	if v < lo:
		return lo
	if v > hi:
		return hi
	return v
