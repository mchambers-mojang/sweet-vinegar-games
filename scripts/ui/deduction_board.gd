class_name DeductionBoard
extends GlassBoard

signal move_requested(index: int, value: int)
signal notice_changed

var puzzle: DeductionPuzzle
var highlight := -1
var notice := ""
var notice_role := ""
var keyboard_link := 0


func _ready() -> void:
	super()
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func setup(model: DeductionPuzzle) -> void:
	puzzle = model
	keyboard_link = 0
	focus_mode = FOCUS_ALL if model and mouse_filter != MOUSE_FILTER_IGNORE else FOCUS_NONE
	refresh()


func handle_link_key(event: InputEventKey, cycle: Callable) -> void:
	if not has_focus() or not event.pressed or event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
		return
	match event.keycode:
		KEY_LEFT, KEY_RIGHT:
			var direction := 1 if event.keycode == KEY_RIGHT else -1
			keyboard_link = posmod(keyboard_link + direction, puzzle.values.size())
			highlight = -1
			set_notice("")
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			if not event.echo:
				cycle.call(keyboard_link)
		_:
			return
	accept_event()


func refresh(highlight_index := -1, hint_reason := "") -> void:
	highlight = highlight_index
	if highlight >= 0 and not hint_reason.is_empty():
		set_notice(hint_reason, "text_secondary")
	else:
		set_notice("")


func set_notice(message: String, role := "") -> void:
	notice = message
	notice_role = role
	queue_redraw()
	notice_changed.emit()
