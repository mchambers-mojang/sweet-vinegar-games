extends Container

## Fit the board (including any tray) and keep controls within thumb reach.
## Wide screens put the same controls beside the board without reparenting it.
@export var scenery: Texture2D
@export var accent := Color("ffdf93")
@export var board_gap := 22.0
@export_range(1.0, 2.0) var portrait_board_ratio := 1.0


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN or not is_node_ready():
		return
	var header: Vector2 = %Header.get_combined_minimum_size()
	var deck: Vector2 = %Deck.get_combined_minimum_size()
	if size.x > size.y and size.x >= header.x + 400.0:
		# Expand stretch keeps 844 logical units of height even on a landscape phone.
		var zoom := clampf(size.x / 1080.0, 1.0, 1.8)
		var width := maxf(maxf(deck.x, header.x), clampf(size.x * 0.38 / zoom, 358, 440))
		var side := minf(size.x - width * zoom - 48, size.y - 76)
		var left := (size.x - side - 48 - width * zoom) * 0.5
		var right := left + side + 48
		var top := (size.y - (header.y + deck.y + board_gap) * zoom) * 0.5
		fit_child_in_rect(%BoardArea, Rect2(left, (size.y - side) * 0.5, side, side))
		fit_child_in_rect(%Header, Rect2(right, top, width, header.y))
		fit_child_in_rect(%Deck, Rect2(right, top + (header.y + board_gap) * zoom, width, deck.y))
		%Header.scale = Vector2.ONE * zoom
		%Deck.scale = Vector2.ONE * zoom
	else:
		var room := size.y - header.y - deck.y
		var width := minf(size.x, (room - board_gap * 2.0) / portrait_board_ratio)
		var height := width * portrait_board_ratio
		var left := (size.x - width) * 0.5
		var top := (room - height - board_gap * 2.0) * 0.5
		fit_child_in_rect(%Header, Rect2(left, top, width, header.y))
		fit_child_in_rect(%BoardArea, Rect2(left, top + header.y + board_gap, width, height))
		fit_child_in_rect(%Deck, Rect2(left, size.y - top - deck.y, width, deck.y))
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
	var neon := AppTheme.is_neon
	var ink := AppTheme.get_color("button_text") if neon else MenuStyle.ink()
	var hint := AppTheme.get_color("timer_text") if neon else MenuStyle.accent()
	var action := ink if neon else MenuStyle.muted()
	var shade := Color(AppTheme.get_color("background"), 0.85)
	var rim := ink.clamp()
	%Header.modulate = MenuStyle.content_tint()
	%Deck.modulate = MenuStyle.content_tint()
	for label: Label in [%Progress, %ProgressDetail]:
		label.add_theme_color_override("font_color", Color.WHITE)
	for label: Label in [%TimerLabel, %Title]:
		label.add_theme_color_override("font_color", ink if neon else Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color("0d0a25aa"))
		label.add_theme_constant_override("outline_size", 4)
	for node in %TopBar.get_children():
		if not node is Button:
			continue
		if neon:
			if node != %PauseButton:
				MenuStyle.size_circle(node)
			MenuStyle.button(node, ink, shade, Color(rim, 0.61), 22)
		elif node == %PauseButton:
			MenuStyle.button(node, Color.WHITE, Color("140d29a8"), Color("ffffff44"), 22)
		else:
			MenuStyle.circle(node, true)
	var panel := MenuStyle.panel(Color("110e27d9"), 15, Color("ffffff36"))
	panel.content_margin_left = 14
	panel.content_margin_right = 14
	%ProgressPanel.add_theme_stylebox_override("panel", panel)
	%ProgressMeter.add_theme_stylebox_override("background", MenuStyle.panel(Color("ffffff38"), 3))
	%ProgressMeter.add_theme_stylebox_override("fill", MenuStyle.panel(ink if neon else accent, 3))
	%Status.add_theme_color_override("font_color", MenuStyle.muted())
	%Paused.add_theme_color_override("font_color", MenuStyle.ink())
	for btn: Button in %Tools.get_children():
		btn.expand_icon = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_constant_override("icon_max_width", 21)
		btn.add_theme_constant_override("h_separation", 8)
		btn.add_theme_font_size_override("font_size", 15)
		var fill := AppTheme.get_color("button_bg") if neon else Color(ink, 0.06)
		MenuStyle.button(btn, ink, fill, Color(rim, 0.58 if neon else 0.2), 16)
		if btn.toggle_mode or not neon:
			var selected := fill.lerp(rim, 0.13) if neon else MenuStyle.accent()
			var foreground := ink if neon else MenuStyle.on_accent(selected)
			for state in ["pressed", "hover_pressed"]:
				btn.add_theme_stylebox_override(state, MenuStyle.panel(selected, 16, ink if neon else Color.TRANSPARENT))
				btn.add_theme_color_override("font_%s_color" % state, foreground)
				btn.add_theme_color_override("icon_%s_color" % state, foreground)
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
		MenuStyle.button(btn, hint if btn == %HintButton else action)
	queue_redraw()


func _center_tool(btn: Button) -> void:
	# Godot centers the caption but pins its icon to the button's left margin.
	var font := btn.get_theme_font("font")
	var width := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, btn.get_theme_font_size("font_size")).x
	width += btn.get_theme_constant("icon_max_width") + btn.get_theme_constant("h_separation")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		btn.get_theme_stylebox(state).content_margin_left = maxf(0, floorf((btn.size.x - width) * 0.5))
