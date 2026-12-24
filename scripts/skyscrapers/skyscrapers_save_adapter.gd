class_name SkyscrapersSaveAdapter
extends DeductionSaveAdapter


func _get_game_id() -> String:
	return "skyscrapers"


func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle:
	return SkyscrapersLogic.from_puzzle(data, level)
