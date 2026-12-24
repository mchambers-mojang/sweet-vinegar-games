extends MarginContainer

## Limit the whole menu, including its safe area, without hard-coding a device.
@export var max_width := 592


func _enter_tree() -> void:
	size_flags_horizontal = SIZE_SHRINK_CENTER
	get_viewport().size_changed.connect(_fit_width)
	_fit_width()


func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_fit_width)


func _fit_width() -> void:
	# Use the viewport, not this container's previous minimum, when shrinking.
	custom_minimum_size.x = minf(get_viewport_rect().size.x, max_width)
