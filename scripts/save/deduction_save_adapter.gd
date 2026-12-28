@abstract
class_name DeductionSaveAdapter
extends GameSaveAdapter


@abstract func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle


func decode(data: Dictionary) -> DeductionPuzzle:
	# Each game's from_puzzle validates its own tiers, including retired ones.
	if not DeductionPuzzle.in_range(data.get("tier"), 0, 0x7fffffff) \
			or not data.get("puzzle") is Dictionary or data.get("is_completed", false):
		return null
	var model := _from_puzzle(data.puzzle, int(data.tier))
	if not model or model.is_completed or not model.restore_history(data):
		return null
	return model


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0 \
			or not data.get("random_seed") is int or not data.get("replay_id", "") is String \
			or not decode(data):
		push_warning("%s: invalid or finished saved puzzle" % _get_game_id())
		return false
	return true
