class_name SkyscrapersReplayAdapter
extends DeductionReplayAdapter


func _init() -> void:
	saves = SkyscrapersSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return SkyscrapersBoard.new()
