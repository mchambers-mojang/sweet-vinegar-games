extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/parcel_post_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	return ParcelPostGenerator.prefetch_spec(_get_current_option_value())
