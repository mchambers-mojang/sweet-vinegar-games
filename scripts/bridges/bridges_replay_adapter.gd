class_name BridgesReplayAdapter
extends DeductionReplayAdapter


func _init() -> void:
	saves = BridgesSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return BridgesBoard.new()
