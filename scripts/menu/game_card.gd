extends Button

## One focus and tap target, including the miniature board on the resume card.
const PLAY_ICON := preload("res://assets/icons/play.svg")
const PREVIEW_SIZE := 336.0

var entry: GameEntry
var _save: Dictionary
var _preview: Panel


func _init(game: GameEntry, saved_data: Dictionary = {}) -> void:
	entry = game
	_save = saved_data
	accessibility_name = entry.title if _save.is_empty() else "Resume " + entry.title
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_PASS
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		add_theme_stylebox_override(state, empty)


func _ready() -> void:
	if _save.is_empty():
		return
	PlatformSettings.settings_changed.connect(queue_redraw)
	var adapter := GameRegistry.create_replay_adapter(entry.id)
	if not adapter:
		return
	var board := adapter.setup_playback(_save)
	_preview = Panel.new()
	_preview.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	_preview.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	_preview.process_mode = PROCESS_MODE_DISABLED
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("0c1c34")
	frame.set_corner_radius_all(24)
	frame.set_border_width_all(3)
	frame.border_color = Color("dffaffb0")
	frame.shadow_color = Color(entry.accent, 0.38)
	frame.shadow_size = 34
	_preview.add_theme_stylebox_override("panel", frame)
	_preview.size = Vector2.ONE * PREVIEW_SIZE
	_preview.pivot_offset = _preview.size * 0.5
	_preview.rotation_degrees = 7
	add_child(_preview)
	_preview.add_child(board)
	board.position = Vector2(12, 12)
	board.size = _preview.size - 2 * board.position
	adapter.show_saved_board(_save, board)
	resized.connect(_place_preview)
	_place_preview()


func _place_preview() -> void:
	var side := minf(size.y * 0.74, size.x * 0.36)
	_preview.scale = Vector2.ONE * (side / PREVIEW_SIZE)
	_preview.position = size * Vector2(0.73, 0.5) - _preview.pivot_offset


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var art := entry.cover if _save.is_empty() else entry.banner
	var mode := get_draw_mode()
	var shade := 0.82 if mode == DRAW_PRESSED else (1.12 if mode == DRAW_HOVER else 1.0)
	if art:
		draw_texture_rect(art, rect, false, Color(shade, shade, shade))
	else:
		var fallback := StyleBoxFlat.new()
		fallback.bg_color = Color("283354")
		fallback.set_corner_radius_all(20)
		draw_style_box(fallback, rect)
	if _save.is_empty():
		var margin := size.x * 0.08
		var baseline := size.y - margin
		_title(Vector2(margin, baseline), size.x - 2 * margin - 15, 18)
		var tip := Vector2(size.x - margin, baseline - 6)
		draw_polyline([tip + Vector2(-5, -5), tip, tip + Vector2(-5, 5)], Color("ffffffcd"), 1.6, true)
	else:
		_draw_resume()
	if has_focus():
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.set_corner_radius_all(roundi(size.y * 0.12))
		ring.set_border_width_all(2)
		ring.border_color = Color.WHITE
		draw_style_box(ring, rect)


func _title(at: Vector2, width: float, font_size: int) -> void:
	var font := get_theme_font("font")
	while font_size > 12 and font.get_string_size(entry.title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	draw_string(font, at, entry.title, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, Color.WHITE)


func _draw_resume() -> void:
	var font := get_theme_font("font")
	var x := roundf(size.x * 0.056)
	var y := roundf(size.y * 0.5)
	draw_string(font, Vector2(x, y - 52), "IN PROGRESS", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, entry.accent)
	_title(Vector2(x, y - 14), size.x * 0.445, 31)
	var w := int(_save.get("size", _save.get("width", 0)))
	if _save.has("current_grid"):
		w = roundi(sqrt(_save.current_grid.size()))
	var details := "%d×%d" % [w, int(_save.get("height", w))] if w > 0 else ""
	if _save.has("score"):
		details = "Score: %d" % _save.score
	if PlatformSettings.show_timer and _save.has("elapsed_time"):
		if not details.is_empty():
			details += "  ·  "
		details += TimeFormat.format_time(_save.elapsed_time)
	draw_string(font, Vector2(x, y + 9), details, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("d8f7ff"))
	var chip := StyleBoxFlat.new()
	chip.bg_color = entry.accent
	chip.set_corner_radius_all(21)
	draw_style_box(chip, Rect2(x, y + 21, 108, 42))
	var ink := Color("062138")
	draw_texture_rect(PLAY_ICON, Rect2(x + 10, y + 32, 20, 20), false, ink)
	draw_string(font, Vector2(x + 34, y + 47), "Resume", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
