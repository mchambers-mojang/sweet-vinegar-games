extends CanvasLayer

## Keep failures visible across Back and scene transitions without blocking play.
static func present(message: String, host: Node) -> void:
	var previous := host.get_node_or_null("SaveNotice")
	if previous:
		host.remove_child(previous)
		previous.queue_free()
	var layer := CanvasLayer.new()
	layer.name = "SaveNotice"
	layer.layer = 121
	host.add_child(layer)
	var margin := MarginContainer.new()
	margin.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	margin.add_theme_constant_override("margin_bottom", 16 + int(SafeAreaManager.get_insets().bottom))
	layer.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = minf(360, host.get_viewport().get_visible_rect().size.x - 32)
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var box := MenuStyle.panel(MenuStyle.background(), 14, MenuStyle.warning())
	box.set_content_margin_all(12)
	label.add_theme_stylebox_override("normal", box)
	label.add_theme_color_override("font_color", MenuStyle.ink())
	label.add_theme_font_size_override("font_size", 16)
	label.modulate = MenuStyle.content_tint()
	margin.add_child(label)
	layer.get_tree().create_timer(6.0).timeout.connect(layer.queue_free)
