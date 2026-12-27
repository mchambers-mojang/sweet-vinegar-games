@abstract
extends MicroTutorialGuides


func _on_deduction_notice() -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as DeductionBoard
	if board and not board.notice.is_empty():
		_host.show_nudge(board.notice)
