class_name CollectionPage
extends PanelContainer

@onready var back_button: Button = %BackButton
@onready var title_label: Label = %PageTitle
@onready var scroll: ScrollContainer = %Scroll
@onready var columns: GridContainer = %Columns
var _cover: TextureRect


## Add up to two expanding vertical stacks to columns. They flow one below
## the other on phones; header and optional Hub tabs stay outside the scroll.
func setup_page(title: String, tab_scene: String = "") -> void:
	MenuStyle.bind_back_shortcut(back_button)
	title_label.text = title
	title_label.add_theme_font_override("font", MenuStyle.bold())
	%Footer.visible = not tab_scene.is_empty()
	if %Footer.visible:
		%Footer.setup(tab_scene, scroll)
	scroll.resized.connect(_fit_columns)
	columns.child_order_changed.connect(_fit_columns)
	_fit_columns()
	AppTheme.bind_theme_changed(self, _style_page)


func set_game_heading(game_id: String, title: String) -> void:
	var entry := GameRegistry.get_entry(game_id)
	title_label.text = title
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_font_size_override("font_size", 23)
	if not _cover and entry and entry.cover:
		_cover = MenuStyle.game_cover(entry, 56)
		%TopBar.add_child(_cover)
	elif _cover:
		_cover.texture = entry.cover if entry else null
		_cover.visible = _cover.texture != null


func _fit_columns() -> void:
	columns.columns = 2 if scroll.size.x >= 740 and columns.get_child_count() > 1 else 1


func _style_page() -> void:
	add_theme_stylebox_override("panel", MenuStyle.panel(MenuStyle.background(), 0))
	$MarginContainer.modulate = MenuStyle.content_tint()
	$Sky.visible = MenuStyle.neon()
	title_label.add_theme_color_override("font_color", MenuStyle.ink())
	MenuStyle.circle(back_button)
