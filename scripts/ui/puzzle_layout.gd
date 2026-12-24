extends Container

## Keep the board square and the controls within thumb reach in portrait.
## Wide screens put the same controls beside the board without reparenting it.
@export var scenery: Texture2D
@export var accent := Color("ffdf93")


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN or not is_node_ready():
		return
	var header: Vector2 = %Header.get_combined_minimum_size()
	var deck: Vector2 = %Deck.get_combined_minimum_size()
	var gap := 22.0
	if size.x > size.y and size.x >= header.x + 400.0:
		# Expand stretch keeps 844 logical units of height even on a landscape phone.
		var zoom := clampf(size.x / 1080.0, 1.0, 1.8)
		var width := maxf(maxf(deck.x, header.x), clampf(size.x * 0.38 / zoom, 358, 440))
		var side := minf(size.x - width * zoom - 48, size.y - 76)
		var left := (size.x - side - 48 - width * zoom) * 0.5
		var right := left + side + 48
		var top := (size.y - (header.y + deck.y + gap) * zoom) * 0.5
		fit_child_in_rect(%BoardArea, Rect2(left, (size.y - side) * 0.5, side, side))
		fit_child_in_rect(%Header, Rect2(right, top, width, header.y))
		fit_child_in_rect(%Deck, Rect2(right, top + (header.y + gap) * zoom, width, deck.y))
		%Header.scale = Vector2.ONE * zoom
		%Deck.scale = Vector2.ONE * zoom
	else:
		var room := size.y - header.y - deck.y
		var side := minf(size.x, room - gap * 2.0)
		var left := (size.x - side) * 0.5
		var top := (room - side - gap * 2.0) * 0.5
		fit_child_in_rect(%Header, Rect2(left, top, side, header.y))
		fit_child_in_rect(%BoardArea, Rect2(left, top + header.y + gap, side, side))
		fit_child_in_rect(%Deck, Rect2(left, size.y - top - deck.y, side, deck.y))
	queue_redraw()


func _draw() -> void:
	if not scenery:
		return
	var page := Rect2(-global_position, owner.size)
	var bg := Color("0e0b24") if MenuStyle.neon() else MenuStyle.background()
	draw_rect(page, bg)
	var sky := Rect2(page.position, Vector2(page.size.x, page.size.y * 0.46))
	var source := scenery.get_size()
	var crop := sky.size / maxf(sky.size.x / source.x, sky.size.y / source.y)
	draw_texture_rect_region(scenery, sky, Rect2((source - crop) * 0.5, crop), MenuStyle.content_tint())
	var top := Color("100b28a8")
	var middle := Color("100b2833")
	draw_polygon([sky.position, sky.position + Vector2(sky.size.x, 0), sky.end,
			sky.position + Vector2(0, sky.size.y)], [top, top, middle, middle])
	var fade := sky.position + Vector2(0, sky.size.y * 0.38)
	draw_polygon([fade, fade + Vector2(sky.size.x, 0), sky.end, sky.position + Vector2(0, sky.size.y)],
			[Color(bg, 0), Color(bg, 0), bg, bg])


func set_progress(label: String, current: int, total: int, detail := "") -> void:
	%Progress.text = label
	%ProgressMeter.visible = true
	%ProgressMeter.max_value = total
	%ProgressMeter.value = current
	%ProgressDetail.visible = not detail.is_empty()
	%ProgressDetail.text = detail


func apply_theme() -> void:
	var key := accent if MenuStyle.neon() else MenuStyle.accent()
	var ink := MenuStyle.ink()
	%Header.modulate = MenuStyle.content_tint()
	%Deck.modulate = MenuStyle.content_tint()
	for label: Label in [%Title, %TimerLabel, %Progress, %ProgressDetail]:
		label.add_theme_color_override("font_color", Color.WHITE)
	for label: Label in [%TimerLabel, %Title]:
		label.add_theme_color_override("font_outline_color", Color("0d0a25aa"))
		label.add_theme_constant_override("outline_size", 4)
	for node in %TopBar.get_children():
		if node == %PauseButton:
			MenuStyle.button(node, Color.WHITE, Color("140d29a8"), Color("ffffff44"), 22)
		elif node is Button:
			MenuStyle.circle(node, true)
	var panel := MenuStyle.panel(Color("110e27d9"), 15, Color("ffffff36"))
	panel.content_margin_left = 14
	panel.content_margin_right = 14
	%ProgressPanel.add_theme_stylebox_override("panel", panel)
	%ProgressMeter.add_theme_stylebox_override("background", MenuStyle.panel(Color("ffffff38"), 3))
	%ProgressMeter.add_theme_stylebox_override("fill", MenuStyle.panel(accent, 3))
	%Status.add_theme_color_override("font_color", MenuStyle.muted())
	%Paused.add_theme_color_override("font_color", ink)
	for btn: Button in %Tools.get_children():
		btn.expand_icon = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_constant_override("icon_max_width", 21)
		btn.add_theme_constant_override("h_separation", 8)
		btn.add_theme_font_size_override("font_size", 15)
		MenuStyle.button(btn, ink, Color(ink, 0.06), Color(ink, 0.2), 16)
		for state in ["pressed", "hover_pressed"]:
			btn.add_theme_stylebox_override(state, MenuStyle.panel(key, 16))
			btn.add_theme_color_override("font_%s_color" % state, MenuStyle.on_accent(key))
			btn.add_theme_color_override("icon_%s_color" % state, MenuStyle.on_accent(key))
		var align := _center_tool.bind(btn)
		if not btn.resized.is_connected(align):
			btn.resized.connect(align)
			btn.minimum_size_changed.connect(align)
		_center_tool(btn)
	for btn: Button in %Actions.get_children():
		btn.expand_icon = true
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		btn.add_theme_constant_override("icon_max_width", 24)
		btn.add_theme_font_size_override("font_size", 13)
		MenuStyle.button(btn, key if btn == %HintButton else MenuStyle.muted())
	queue_redraw()


func _center_tool(btn: Button) -> void:
	# Godot centers the caption but pins its icon to the button's left margin.
	var font := btn.get_theme_font("font")
	var width := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, btn.get_theme_font_size("font_size")).x
	width += btn.get_theme_constant("icon_max_width") + btn.get_theme_constant("h_separation")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		btn.get_theme_stylebox(state).content_margin_left = maxf(0, floorf((btn.size.x - width) * 0.5))
