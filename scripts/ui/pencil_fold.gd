extends BoardMotion

## A cell can switch direction before the notes have reached the digit.
## The snapshot exists only while drawing the transition, never in game state.
class Pose:
	var digit: int
	var mask: int
	var start: float
	var end: float
	var amount: float

	func note_position(slot: Vector2, center: Vector2) -> Vector2:
		return slot.lerp(center, amount)

	func note_alpha() -> float:
		return 1.0 - smoothstep(0.0, 0.59, amount)

	func digit_alpha() -> float:
		return 1.0 if mask & (1 << (digit - 1)) else smoothstep(0.18, 0.66, amount)

	func digit_scale() -> float:
		return lerpf(0.44, 1.0, amount)


var poses: Dictionary[int, Pose] = {}


func change(index: int, old_digit: int, old_mask: int, digit: int, mask: int) -> void:
	if not ((old_mask and digit) or (old_digit and mask)):
		stop(index)
		return
	var pose := Pose.new()
	pose.digit = maxi(old_digit, digit)
	pose.mask = old_mask if digit else mask
	pose.start = poses[index].amount if poses.has(index) else float(old_digit != 0)
	pose.end = float(digit != 0)
	pose.amount = pose.start
	play(0.15, index)
	if progress(index) < 1.0:
		poses[index] = pose


func _advance(value: float, key: int) -> void:
	var pose := poses[key]
	pose.amount = lerpf(pose.start, pose.end, smoothstep(0.0, 1.0, value))
	super(value, key)


func _finish(key: int) -> void:
	poses.erase(key)
	super(key)
