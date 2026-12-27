extends VBoxContainer

signal level_selected(n: int, picture_id: int)
signal resume_requested

var progress_text: String
var _wins: Dictionary
var _saved_size := -1
var _saved_id := -1

@onready var _sizes := MenuChoices.new()
@onready var _levels: GridContainer = %Levels
@onready var _scroll: ScrollContainer = %LevelScroll


func _ready() -> void:
	_wins = GameStatsManager.get_counters("nonograms")
	var revealed := 0
	var total := 0
	for n in NonogramsLogic.SIZES:
		var count := NonogramsPicture.count(n)
		var solved := 0
		for id in count:
			if _has_won(n, id):
				solved += 1
		_sizes.labels.append("%d×%d" % [n, n])
		_sizes.captions.append("%d / %d" % [solved, count])
		revealed += solved
		total += count
	progress_text = "%d / %d" % [revealed, total]
	%GalleryCount.text = progress_text + " revealed"
	%GalleryProgress.max_value = total
	%GalleryProgress.value = revealed
	%GalleryTitle.add_theme_font_override("font", MenuStyle.bold())
	%GalleryTop.add_child(_sizes)
	for i in _sizes.labels.size():
		_sizes.get_child(i).accessibility_name = "%s, %s revealed" % [_sizes.labels[i], _sizes.captions[i]]
	_sizes.item_selected.connect(_show_size)
	_scroll.resized.connect(_fit_grid, CONNECT_DEFERRED)
	MenuStyle.bind_back_shortcut(%GalleryBack)
	AppTheme.bind_theme_changed(self, _apply_theme)


func open(index: int, saved: Dictionary, picture_id := -1, scroll_y := 0) -> void:
	_saved_size = saved.get("size", -1)
	_saved_id = saved.get("picture_id", -1)
	_sizes.selected = index
	show()
	_show_size(index)
	if picture_id < 0:
		_sizes.get_child(index).grab_focus()
		return
	# Wait for the responsive grid and scroll range. MenuScroll follows focus
	# if a resize or Next unsolved put this tile outside the old view.
	var tile := _levels.get_child(picture_id) as Button
	await _levels.sort_children
	await get_tree().process_frame
	if is_instance_valid(tile) and tile.is_visible_in_tree():
		_scroll.scroll_vertical = scroll_y
		tile.grab_focus.call_deferred()


func _has_won(n: int, id: int) -> bool:
	return _wins.get(NonogramsPicture.win_counter(n, id), 0) > 0


func _show_size(index: int) -> void:
	for tile in _levels.get_children():
		_levels.remove_child(tile)
		tile.queue_free()
	var n := NonogramsLogic.SIZES[index]
	for id in NonogramsPicture.count(n):
		var tile := Button.new()
		tile.size_flags_horizontal = SIZE_EXPAND_FILL
		tile.add_theme_font_override("font", MenuStyle.bold())
		var level := "%d×%d · Level %d" % [n, n, id + 1]
		if _has_won(n, id):
			var picture := NonogramsPicture.new(n, id)
			var art := _artwork(_texture(n, picture))
			tile.add_child(art)
			art.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 12)
			tile.accessibility_name = "%s · View %s" % [level, picture.subject]
			tile.tooltip_text = tile.accessibility_name
			tile.pressed.connect(_view_picture.bind(n, picture, level, art.texture))
		elif n == _saved_size and id == _saved_id:
			tile.text = "%d\nResume" % (id + 1)
			tile.add_theme_font_size_override("font_size", 15)
			tile.accessibility_name = "Resume " + level
			tile.pressed.connect(resume_requested.emit)
		else:
			tile.text = str(id + 1)
			tile.add_theme_font_size_override("font_size", 21)
			tile.accessibility_name = "Play " + level
			tile.pressed.connect(level_selected.emit.bind(n, id))
		_levels.add_child(tile)
	_scroll.scroll_vertical = 0
	_fit_grid()
	_apply_theme()


func _fit_grid() -> void:
	var width := _scroll.size.x
	_levels.columns = clampi(floori(width / 82.0), 3, 12)
	var side := clampi(floori(width / _levels.columns) - 10, 70, 110)
	for tile: Button in _levels.get_children():
		tile.custom_minimum_size.y = side
	var focused := get_viewport().gui_get_focus_owner()
	if focused and focused.get_parent() == _levels:
		await get_tree().process_frame
		if is_instance_valid(focused) and focused.has_focus():
			_scroll.ensure_control_visible(focused)


func _apply_theme() -> void:
	var accent := MenuStyle.game_accent(GameRegistry.get_entry("nonograms"))
	var ink := MenuStyle.ink()
	MenuStyle.circle(%GalleryBack)
	%GalleryTitle.add_theme_color_override("font_color", ink)
	%GalleryCount.add_theme_color_override("font_color", ink)
	%GalleryHint.add_theme_color_override("font_color", MenuStyle.muted())
	%GalleryProgress.add_theme_stylebox_override("background", MenuStyle.panel(Color(ink, 0.13), 3))
	%GalleryProgress.add_theme_stylebox_override("fill", MenuStyle.panel(accent, 3))
	_sizes.apply_theme(accent)
	var n := NonogramsLogic.SIZES[_sizes.selected]
	for tile: Button in _levels.get_children():
		if _has_won(n, tile.get_index()):
			MenuStyle.button(tile, accent, NonogramsPicture.CANVAS, Color(accent, 0.65))
		elif n == _saved_size and tile.get_index() == _saved_id:
			MenuStyle.button(tile, ink, Color(accent, 0.14), accent)
		else:
			MenuStyle.button(tile, ink, Color(ink, 0.05), Color(ink, 0.16))


## Thumbnails use the authored pixels directly, without building puzzle models.
func _texture(n: int, picture: NonogramsPicture) -> Texture2D:
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for i in picture.pixels.length():
		var pixel := picture.pixels[i]
		if pixel != ".":
			image.set_pixel(i % n, i / n, NonogramsPicture.COLORS[pixel])
	return ImageTexture.create_from_image(image)


func _artwork(texture: Texture2D) -> TextureRect:
	var art := TextureRect.new()
	art.texture = texture
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = MOUSE_FILTER_IGNORE
	return art


func _view_picture(n: int, picture: NonogramsPicture, level: String, texture: Texture2D) -> void:
	var code := PuzzleCode.from_state("nonograms", {"size": n, "picture_id": picture.id})
	var title := picture.subject.trim_prefix("a ").trim_prefix("an ").capitalize()
	var dialog := GameDialog.new()
	dialog.setup(self, "nonograms", title, "Play in practice", level)
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = SIZE_SHRINK_CENTER
	frame.mouse_filter = MOUSE_FILTER_PASS
	var paper := MenuStyle.panel(NonogramsPicture.CANVAS, 16, Color(MenuStyle.accent(), 0.65))
	paper.set_content_margin_all(18)
	frame.add_theme_stylebox_override("panel", paper)
	var art := _artwork(texture)
	var side := 140 if get_viewport_rect().size.y < 640 else 200
	art.custom_minimum_size = Vector2.ONE * (side - side % n)
	art.accessibility_name = title
	frame.add_child(art)
	dialog.add_custom_content(frame)
	if code:
		dialog.set_result("Practice won't change your saved game or progress.")
		PuzzleCodeDialog.add_copy_action(dialog, code)
		dialog.add_action("Back to gallery", &"back")
		dialog.custom_action.connect(func(_action: StringName) -> void: dialog.queue_free())
		dialog.confirmed.connect(func() -> void: code.play(Scenes.NONOGRAMS_MENU))
	else:
		dialog.set_result("Puzzle codes and practice are unavailable for this game.")
		dialog.ok_button_text = "Back to gallery"
	dialog.confirmed.connect(dialog.queue_free)
	dialog.present()
