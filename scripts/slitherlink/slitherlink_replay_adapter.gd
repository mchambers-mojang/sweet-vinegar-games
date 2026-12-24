class_name SlitherlinkReplayAdapter
extends DeductionReplayAdapter


func _init() -> void:
	saves = SlitherlinkSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return SlitherlinkBoard.new()
