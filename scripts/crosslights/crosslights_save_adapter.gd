class_name CrosslightsSaveAdapter
extends DeductionSaveAdapter


func _get_game_id() -> String:
	return "crosslights"


func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle:
	return CrosslightsLogic.from_puzzle(data, level)


func decode(data: Dictionary) -> DeductionPuzzle:
	if not DeductionPuzzle.in_range(data.get("generator_version", 1), 1, 2) or not data.get("puzzle") is Dictionary:
		return null
	if data.get("generator_version", 1) == 2:
		if not DeductionPuzzle.in_range(data.get("rule_set"), 0, 1) or data.rule_set != data.puzzle.get("rule_set"):
			return null
	elif data.puzzle.has("rule_set"):
		return null
	elif DeductionPuzzle.in_range(data.get("tier"), CrosslightsLogic.EXPERT, CrosslightsLogic.MASTER) \
			and not DeductionPuzzle.in_range(data.get("rule_set"), 1, 1):
		return null
	return super.decode(data)


func _can_resume_from(data: Dictionary) -> bool:
	return data.get("tier") is int and data.get("random_seed") is int \
			and data.random_seed >= 0 and super._can_resume_from(data)
