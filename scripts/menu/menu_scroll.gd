extends ScrollContainer

## ScrollContainer only turns mouse drags into native swipes on touch displays.
const MOUSE_DRAG_THRESHOLD := 8.0
var _mouse_down_y := -1.0
var _mouse_scrolling := false


func _ready() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	follow_focus = true
	AppTheme.bind_theme_changed(self, _style_scroll)
	if not DisplayServer.is_touchscreen_available():
		gui_input.connect(_on_mouse_input)


func _style_scroll() -> void:
	var bar := get_v_scroll_bar()
	var track := StyleBoxEmpty.new()
	track.set_content_margin_all(3)
	bar.add_theme_stylebox_override("scroll", track)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var thumb := MenuStyle.panel(Color(MenuStyle.muted(), 0.28 if state == "grabber" else 0.52), 3)
		thumb.set_content_margin_all(3)
		bar.add_theme_stylebox_override(state, thumb)


func _on_mouse_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and get_viewport().gui_get_hovered_control() is HSlider:
			_mouse_down_y = -1.0
			return
		_mouse_down_y = event.position.y if event.pressed else -1.0
		if _mouse_scrolling:
			_mouse_scrolling = false
			propagate_notification(NOTIFICATION_SCROLL_END)
	elif event is InputEventMouseMotion and _mouse_down_y >= 0 and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var bar := get_v_scroll_bar()
		if not _mouse_scrolling:
			if bar.max_value <= bar.page or absf(event.position.y - _mouse_down_y) < MOUSE_DRAG_THRESHOLD:
				return
			_mouse_scrolling = true
			# Cancel the button's pending click, just like a native swipe.
			propagate_notification(NOTIFICATION_SCROLL_BEGIN)
		bar.value -= event.relative.y
