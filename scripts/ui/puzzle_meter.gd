extends ProgressBar

## Keep Range.value (including its accessibility announcement) authoritative.
## Only the paint between successive values trails the count.
var _ink := Control.new()
var _displayed := 0.0
var _tween: Tween
var _initialized := false


func _init() -> void:
	_ink.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_ink)
	_ink.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_ink.draw.connect(_paint)
	_ink.hide()
	hidden.connect(_snap)
	tree_exiting.connect(_snap)


func set_count(current: int, total: int) -> void:
	if _initialized and total == max_value and current == value:
		return
	var animate := _initialized and total == max_value and is_visible_in_tree() and not PlatformSettings.reduce_motion
	_initialized = true
	max_value = total
	value = current
	if not animate or is_equal_approx(_displayed, ratio):
		_snap()
		return
	if _tween:
		_tween.kill()
	else:
		PlatformSettings.settings_changed.connect(_on_settings_changed)
	_ink.show()
	self_modulate.a = 0.0
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(func(amount: float) -> void:
		_displayed = amount
		_ink.queue_redraw()
	, _displayed, ratio, 0.10)
	_tween.finished.connect(_snap)


func _paint() -> void:
	_ink.draw_style_box(get_theme_stylebox("background"), Rect2(Vector2.ZERO, size))
	if _displayed > 0.0:
		_ink.draw_style_box(get_theme_stylebox("fill"), Rect2(0, 0, size.x * _displayed, size.y))


func _on_settings_changed() -> void:
	if PlatformSettings.reduce_motion:
		_snap()


func _snap() -> void:
	if _tween:
		_tween.kill()
		_tween = null
		PlatformSettings.settings_changed.disconnect(_on_settings_changed)
	_displayed = ratio
	self_modulate.a = 1.0
	_ink.hide()
