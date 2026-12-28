class_name CrosslightsSaveAdapter
extends DeductionSaveAdapter


func _get_game_id() -> String:
	return "crosslights"


func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle:
	return CrosslightsLogic.from_puzzle(data, level)


func decode(data: Dictionary) -> DeductionPuzzle:
	if DeductionPuzzle.in_range(data.get("tier"), CrosslightsLogic.EXPERT, CrosslightsLogic.MASTER) \
			and not DeductionPuzzle.in_range(data.get("rule_set"), 1, 1):
		return null
	return super.decode(data)


func _can_resume_from(data: Dictionary) -> bool:
	return data.get("tier") is int and data.get("random_seed") is int \
			and data.random_seed >= 0 and super._can_resume_from(data)
