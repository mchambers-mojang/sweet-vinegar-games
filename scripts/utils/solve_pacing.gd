class_name SolvePacing
extends RefCounted

## Compare only proved boards. The search budget counts candidates, not
## milliseconds: a slower device must pick the same board for a puzzle code.
var _remaining: int
var _best := -1


func _init(limit: int) -> void:
	_remaining = limit


func improves(penalty: int) -> bool:
	_remaining -= 1
	if _best >= 0 and penalty >= _best:
		return false
	_best = penalty
	return true


func finished() -> bool:
	return _best == 0 or _remaining <= 0


## Each position is the number of placements made before a new decision.
## Reward spread, not just a flurry of deductions before the first move.
static func penalty(length: int, positions: PackedInt32Array, target: int, run_limit: int) -> int:
	var previous := 0
	var longest := 0
	for position in positions:
		longest = maxi(longest, position - previous)
		previous = position
	var finish := length - previous
	longest = maxi(longest, finish)
	# Prefer a second decision over shaving a few moves off a single run.
	return length * maxi(0, 2 - positions.size()) + 4 * maxi(0, target - positions.size()) \
			+ 2 * maxi(0, finish - run_limit) + maxi(0, longest - run_limit)


## Number Path, Eclipse Grid and Domino Weave record one ranked step per
## placement. Both solver step objects and step dictionaries expose rank.
static func ranked_positions(steps: Array, direct_rank: int) -> PackedInt32Array:
	var positions := PackedInt32Array()
	for i in steps.size():
		if steps[i].rank > direct_rank:
			positions.append(i)
	return positions
