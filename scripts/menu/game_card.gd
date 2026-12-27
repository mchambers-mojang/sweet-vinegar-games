extends Button

## One focus and tap target, including the miniature board on the resume card.
const PLAY_ICON := preload("res://assets/icons/play.svg")
const PREVIEW_SIZE := 336.0
const BADGE_BG := Color("061326dc")

var entry: GameEntry
var in_progress: bool = false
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


func set_in_progress(active: bool) -> void:
	if not _save.is_empty() or in_progress == active:
		return
	in_progress = active
	accessibility_name = entry.title + ", in progress" if active else entry.title
	queue_redraw()


func _ready() -> void:
	if _save.is_empty():
		return
	PlatformSettings.settings_changed.connect(queue_redraw)
	_preview = add_preview(self, entry, _save)
	if _preview:
		_preview.pivot_offset = _preview.size * 0.5
		_preview.rotation_degrees = 7
		resized.connect(_place_preview)
		_place_preview()


static func add_preview(parent: Control, game: GameEntry, data: Dictionary) -> Panel:
	var adapter := GameRegistry.create_replay_adapter(game.id)
	if not adapter:
		return null
	var board := adapter.setup_playback(data)
	if board == null:
		return null
	var preview := Panel.new()
	preview.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	preview.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	preview.process_mode = PROCESS_MODE_DISABLED
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("0c1c34")
	frame.set_corner_radius_all(24)
	frame.set_border_width_all(3)
	frame.border_color = Color("dffaffb0")
	frame.shadow_color = Color(game.accent, 0.38)
	frame.shadow_size = 34
	preview.add_theme_stylebox_override("panel", frame)
	preview.size = Vector2.ONE * PREVIEW_SIZE
	parent.add_child(preview)
	preview.add_child(board)
	board.position = Vector2(12, 12)
	board.size = preview.size - 2 * board.position
	adapter.show_saved_board(data, board)
	return preview


func _place_preview() -> void:
	var side := minf(size.y * 0.74, size.x * 0.36)
	_preview.scale = Vector2.ONE * (side / PREVIEW_SIZE)
	var x := maxf(size.x * 0.73, size.x - size.y * 0.96)
	_preview.position = Vector2(x, size.y * 0.5) - _preview.pivot_offset


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var art := entry.cover if _save.is_empty() else entry.banner
	var mode := get_draw_mode()
	var shade := 0.82 if mode == DRAW_PRESSED else (1.12 if mode == DRAW_HOVER else 1.0)
	if art and not _save.is_empty() and size.x > size.y * 2.5:
		_draw_wide_banner(art, Color(shade, shade, shade))
	elif art:
		draw_texture_rect(art, rect, false, Color(shade, shade, shade))
	else:
		var fallback := StyleBoxFlat.new()
		fallback.bg_color = Color("283354")
		fallback.set_corner_radius_all(20)
		draw_style_box(fallback, rect)
	if _save.is_empty():
		var margin := size.x * 0.08
		var baseline := size.y - margin
		var font_size := clampi(roundi(size.x * 0.09), 18, 23)
		_title(Vector2(margin, baseline), size.x - 2 * margin - 15, font_size)
		var tip := Vector2(size.x - margin, baseline - font_size * 0.33)
		draw_polyline([tip + Vector2(-5, -5), tip, tip + Vector2(-5, 5)], Color("ffffffcd"), 1.6, true)
		if in_progress:
			_draw_in_progress_badge()
	else:
		_draw_resume()
	if has_focus():
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.set_corner_radius_all(roundi(size.y * 0.12))
		ring.set_border_width_all(2)
		ring.border_color = Color.WHITE
		draw_style_box(ring, rect)


func _draw_wide_banner(art: Texture2D, tint: Color) -> void:
	# Extend the dark gradient behind the text, not the corners or illustration.
	var source := art.get_size()
	var left := size.y * 0.25
	var right := size.y * 1.75
	var cuts := [0.0, left, size.x - right, size.x]
	var uv := [0.0, source.x * 0.1, source.x * 0.3, source.x]
	for i in 3:
		var dest := Rect2(cuts[i], 0, cuts[i + 1] - cuts[i], size.y)
		var region := Rect2(uv[i], 0, uv[i + 1] - uv[i], source.y)
		draw_texture_rect_region(art, dest, region, tint)


func _title(at: Vector2, width: float, font_size: int) -> void:
	var font := get_theme_font("font")
	while font_size > 12 and font.get_string_size(entry.title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	draw_string(font, at, entry.title, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, Color.WHITE)


func _draw_in_progress_badge() -> void:
	var font := get_theme_font("font")
	var label_text := "Paused"
	var font_size := 11 if size.x >= 210 else 10
	var text_size := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var dot_radius := 3.2 if size.x >= 210 else 2.8
	var pad_x := 8.0
	var pill_h := 22.0 if size.x >= 210 else 20.0
	var pill_w := pad_x + dot_radius * 2.0 + 5.0 + text_size.x + pad_x
	var inset := clampf(size.x * 0.055, 8.0, 12.0)
	var bounds := Rect2(size.x - inset - pill_w, inset, pill_w, pill_h)

	var dot_color := AppTheme.custom_color("text_secondary", entry.accent)
	if ThemePalette.contrast_ratio(dot_color, BADGE_BG) < 4.5:
		dot_color = Color("f6f9ff")

	var pill := StyleBoxFlat.new()
	pill.bg_color = BADGE_BG
	pill.set_corner_radius_all(roundi(pill_h * 0.5))
	pill.set_border_width_all(1)
	pill.border_color = Color(dot_color, 0.72)
	draw_style_box(pill, bounds)

	var dot_center := Vector2(bounds.position.x + pad_x + dot_radius, bounds.get_center().y)
	draw_circle(dot_center, dot_radius, dot_color, true, -1.0, true)

	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var baseline := bounds.get_center().y + (ascent - descent) * 0.5
	var text_x := dot_center.x + dot_radius + 5.0
	draw_string(font, Vector2(text_x, baseline), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("f6f9ff"))


static func save_details(data: Dictionary, config: MenuConfig = null) -> String:
	var w := int(data.get("size", data.get("width", 0)))
	if data.has("current_grid"):
		w = roundi(sqrt(data.current_grid.size()))
	var details := "%d×%d" % [w, int(data.get("height", w))] if w > 0 else ""
	if w > 0 and config and not config.save_size_unit.is_empty():
		details = "%d %s" % [w, config.save_size_unit]
	if config and config.game_id in ["bridges", "slitherlink", "skyscrapers"] \
			and DeductionPuzzle.in_range(data.get("tier"), 0, config.leaderboard_modes.size() - 1):
		details = DeductionPuzzle.mode_name(config.leaderboard_modes, int(data.tier))
	if config and config.game_id == "crown_grid" and data.get("rule_set", 0) == CrownGridLogic.RULE_DOUBLE:
		details = "Double " + details
	if config and config.game_id == "pipes":
		var rules := int(data.get("rule_set", PipesPuzzle.RULE_CLASSIC))
		if rules in PipesPuzzle.RULES and rules != PipesPuzzle.RULE_CLASSIC:
			details = PipesPuzzle.MODE_NAMES[rules] + " " + details
	if config and config.game_id == "shikaku":
		var mode := int(data.get("mode", ShikakuLogic.RULE_SET_STANDARD))
		if mode in ShikakuLogic.MODE_NAMES and mode != ShikakuLogic.RULE_SET_STANDARD:
			details = ShikakuLogic.MODE_NAMES[mode] + " " + details
	if data.has("score"):
		details = "Score: %d" % data.score
	if PlatformSettings.show_timer and data.has("elapsed_time"):
		if not details.is_empty():
			details += "  ·  "
		details += TimeFormat.format_time(data.elapsed_time)
	return details


func _draw_resume() -> void:
	var font := get_theme_font("font")
	var wide := size.x >= 840
	var x := minf(roundf(size.x * 0.056), 42)
	var y := roundf(size.y * 0.5) + (22 if wide else 0)
	draw_string(font, Vector2(x, y - 52), "IN PROGRESS", HORIZONTAL_ALIGNMENT_LEFT, -1, 13 if wide else 11, entry.accent)
	_title(Vector2(x, y - 14), size.x * (0.36 if wide else 0.445), 34 if wide else 31)
	draw_string(font, Vector2(x, y + 9), save_details(_save, entry.menu_config), HORIZONTAL_ALIGNMENT_LEFT, -1, 16 if wide else 13, Color("d8f7ff"))
	var bounds := Rect2(size * 0.5 - Vector2(68, 25), Vector2(136, 50)) if wide else Rect2(x, y + 21, 108, 42)
	var chip := StyleBoxFlat.new()
	chip.bg_color = entry.accent
	chip.set_corner_radius_all(roundi(bounds.size.y * 0.5))
	draw_style_box(chip, bounds)
	var ink := Color("062138")
	var icon_size := Vector2.ONE * (24 if wide else 20)
	draw_texture_rect(PLAY_ICON, Rect2(bounds.position + Vector2(12, 1 + icon_size.y * 0.5), icon_size), false, ink)
	var label := bounds.get_center() + (Vector2(-23, 6) if wide else Vector2(-20, 5))
	draw_string(font, label, "Resume", HORIZONTAL_ALIGNMENT_LEFT, -1, 17 if wide else 14, ink)
