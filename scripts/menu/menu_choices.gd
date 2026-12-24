class_name MenuChoices
extends GridContainer

## One selection drives launch, persistence, and the leaderboard picker.
signal item_selected(index: int)

@export var labels: PackedStringArray
@export var captions: PackedStringArray
var _accent: Color
var selected := 0:
	set(index):
		selected = index
		if is_node_ready():
			(get_child(index) as Button).button_pressed = true


func _ready() -> void:
	var group := ButtonGroup.new()
	columns = 3 if labels.size() == 6 else labels.size()
	add_theme_constant_override("h_separation", 5 if columns == 5 else 8)
	add_theme_constant_override("v_separation", 8)
	for i in labels.size():
		var btn := Button.new()
		btn.button_group = group
		btn.toggle_mode = true
		btn.button_pressed = i == selected
		btn.size_flags_horizontal = SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 46 if captions.is_empty() else 68
		btn.accessibility_name = get_item_text(i)
		if captions.is_empty():
			btn.text = labels[i]
			btn.add_theme_font_size_override("font_size", 13 if columns == 5 else 15)
			btn.add_theme_font_override("font", MenuStyle.bold())
		else:
			var stack := VBoxContainer.new()
			stack.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
			stack.alignment = BoxContainer.ALIGNMENT_CENTER
			stack.add_theme_constant_override("separation", 1)
			btn.add_child(stack)
			stack.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
			var main := Label.new()
			main.text = labels[i]
			main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			main.add_theme_font_override("font", MenuStyle.bold())
			main.add_theme_font_size_override("font_size", 18)
			stack.add_child(main)
			var caption := Label.new()
			caption.text = captions[i]
			caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			caption.add_theme_font_size_override("font_size", 13)
			stack.add_child(caption)
			btn.toggled.connect(_color_labels.bind(stack))
		btn.pressed.connect(func() -> void:
			selected = i
			item_selected.emit(i)
		)
		add_child(btn)


func _color_labels(active: bool, stack: VBoxContainer) -> void:
	stack.get_child(0).add_theme_color_override("font_color", _accent if active else MenuStyle.ink())
	stack.get_child(1).add_theme_color_override("font_color", _accent if active else MenuStyle.muted())


func apply_theme(accent: Color) -> void:
	_accent = accent
	for btn: Button in get_children():
		MenuStyle.choice(btn, accent)
		if not captions.is_empty():
			_color_labels(btn.button_pressed, btn.get_child(0))


func get_item_text(index: int) -> String:
	return labels[index] if captions.is_empty() else captions[index] + " " + labels[index]
