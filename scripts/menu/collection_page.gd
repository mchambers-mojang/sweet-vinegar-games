class_name CollectionPage
extends PanelContainer

@onready var back_button: Button = %BackButton
@onready var scroll: ScrollContainer = %Scroll
@onready var columns: GridContainer = %Columns


## Add up to two expanding vertical stacks to columns. They flow one below
## the other on phones; header and optional Hub tabs stay outside the scroll.
func setup_page(title: String, tab_scene: String = "") -> void:
	%PageTitle.text = title
	%PageTitle.add_theme_font_override("font", MenuStyle.bold())
	%Footer.visible = not tab_scene.is_empty()
	if %Footer.visible:
		%Footer.setup(tab_scene, scroll)
	scroll.resized.connect(_fit_columns)
	columns.child_order_changed.connect(_fit_columns)
	_fit_columns()
	AppTheme.bind_theme_changed(self, _style_page)


func _fit_columns() -> void:
	columns.columns = 2 if scroll.size.x >= 740 and columns.get_child_count() > 1 else 1


func _style_page() -> void:
	add_theme_stylebox_override("panel", MenuStyle.panel(MenuStyle.background(), 0))
	$MarginContainer.modulate = Color(0.81, 0.81, 0.81) if AppTheme.is_neon else Color.WHITE
	%PageTitle.add_theme_color_override("font_color", MenuStyle.ink())
	MenuStyle.circle(back_button)
