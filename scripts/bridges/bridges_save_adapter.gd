class_name BridgesSaveAdapter
extends DeductionSaveAdapter


func _get_game_id() -> String:
	return "bridges"


func _from_puzzle(data: Dictionary, level: int) -> DeductionPuzzle:
	return BridgesLogic.from_puzzle(data, level)
