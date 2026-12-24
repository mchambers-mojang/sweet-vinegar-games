class_name SlitherlinkSaveAdapter
extends DeductionSaveAdapter


func _get_game_id() -> String:
	return "slitherlink"


func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle:
	return SlitherlinkLogic.from_puzzle(data, level)
