extends HBoxContainer

const DESTINATIONS := [Scenes.GAME_PICKER, Scenes.COLLECTION_STATS, Scenes.REPLAYS, Scenes.ACHIEVEMENTS]
var _active: Button


func setup(current: String, scroll: ScrollContainer) -> void:
	var group := ButtonGroup.new()
	for tab: Button in get_children():
		var path: String = DESTINATIONS[tab.get_index()]
		tab.button_group = group
		tab.toggle_mode = true
		tab.button_pressed = current == path
		if current == path:
			_active = tab
			tab.item_rect_changed.connect(queue_redraw)
			tab.pressed.connect(func() -> void: scroll.scroll_vertical = 0)
		else:
			tab.pressed.connect(func() -> void: SceneTransition.navigate(path))
	resized.connect(_resize_tabs)
	_resize_tabs()
	AppTheme.bind_theme_changed(self, _apply_theme)


func _resize_tabs() -> void:
	var font_size := 14 if size.x >= 520 else (12 if size.x >= 400 else 11)
	var icon_size := 25 if size.x >= 520 else 22
	for tab: Button in get_children():
		tab.add_theme_font_size_override("font_size", font_size)
		tab.add_theme_constant_override("icon_max_width", icon_size)
	queue_redraw()


func _apply_theme() -> void:
	for tab: Button in get_children():
		MenuStyle.button(tab, MenuStyle.accent() if tab == _active else MenuStyle.muted(), Color.TRANSPARENT, Color.TRANSPARENT, 0)
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var box := tab.get_theme_stylebox(state) as StyleBoxFlat
			box.content_margin_top = 15
			box.content_margin_bottom = 10
	queue_redraw()


func _draw() -> void:
	if not _active:
		return
	draw_line(Vector2.ZERO, Vector2(size.x, 0), Color(MenuStyle.ink(), 0.16))
	draw_rect(Rect2(_active.position.x + 0.32 * _active.size.x, 0, _active.size.x * 0.36, 2), MenuStyle.accent())
