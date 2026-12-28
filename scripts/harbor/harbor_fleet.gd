class_name HarborFleet
extends GridContainer

signal changed

var _plate: Color
var _hull: Color
var _ink: Color


func _init() -> void:
	add_theme_constant_override("v_separation", 4)


func _ready() -> void:
	AppTheme.bind_theme_changed(self, _apply_theme)


func setup(lengths: Array[int], marks: Variant = 0) -> void:
	for child in get_children():
		child.free()
	columns = maxi(4, ceili(lengths.size() / 2.0))
	add_theme_constant_override("h_separation", 4 if columns == 6 else 6)
	if not marks is int or marks < 0 or marks >= (1 << lengths.size()):
		push_warning("Harbor: ignoring invalid fleet checklist")
		marks = 0
	for i in lengths.size():
		var length := lengths[i]
		var button := Button.new()
		button.toggle_mode = true
		button.button_pressed = (marks & (1 << i)) != 0
		button.custom_minimum_size = Vector2(44, 44)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.size_flags_vertical = SIZE_EXPAND_FILL
		button.accessibility_name = "%d-square ship" % length
		var copies := lengths.count(length)
		if copies > 1:
			button.accessibility_name += ", %d of %d" % [i - lengths.find(length) + 1, copies]
		_describe(button)
		button.pressed.connect(_on_pressed.bind(button))
		button.draw.connect(_draw_ship.bind(button, length, lengths[0]))
		add_child(button)
	_apply_theme()


# Each position owns a bit, even when several ships have the same length.
func marks() -> int:
	var result := 0
	for button: Button in get_children():
		if button.button_pressed:
			result |= 1 << button.get_index()
	return result


func _on_pressed(button: Button) -> void:
	_describe(button)
	changed.emit()


func _describe(button: Button) -> void:
	button.accessibility_description = ("Crossed off. Activate to restore." if button.button_pressed
			else "Activate to cross off. This does not check the chart.")
	button.tooltip_text = button.accessibility_name + (" · Restore" if button.button_pressed else " · Cross off")


func _apply_theme() -> void:
	var custom := AppTheme.palette.is_custom()
	_plate = MenuStyle.background() if custom else HarborBoard.INK
	_ink = MenuStyle.ink() if custom else HarborBoard.SEA
	_hull = MenuStyle.accent() if custom else HarborBoard.HULL
	if custom and AppTheme.uses_glow():
		_hull = _hull.lightened(0.55)
	for button: Button in get_children():
		MenuStyle.button(button, _ink, _plate, Color(_ink, 0.34), 12)


func _draw_ship(button: Button, length: int, longest: int) -> void:
	var side := minf(26, floorf((button.size.x - 8) / longest))
	if side < 2:
		return
	var center := button.size * 0.5
	var cabin := MenuStyle.panel(_plate, 2)
	# In a six-wide checklist the deck still needs room for one cabin per square.
	var height := maxf(side, 15.0)
	var extent := Vector2(maxf(4.0, side * 0.42), height * 0.34)
	# Use the chart's outline with a single clear cabin per square at icon scale.
	for i in length:
		var pos := center + Vector2.RIGHT * (i - (length - 1) * 0.5) * side
		var shape := Transform2D(0.0, Vector2(side - 1, height * 1.25), 0.0, pos)
		button.draw_colored_polygon(shape * HarborBoard.hull_outline(i == 0, i == length - 1), _hull)
		button.draw_style_box(cabin, Rect2(pos - extent * 0.5, extent))
		button.draw_line(pos - Vector2.DOWN * height * 0.11, pos + Vector2.DOWN * height * 0.11, _hull, 1.5, true)
	if button.button_pressed:
		var stroke := Vector2(maxf(8, length * side * 0.5), -height * 0.5)
		button.draw_line(center - stroke, center + stroke, _plate, 7, true)
		button.draw_line(center - stroke, center + stroke, _ink, 3, true)
