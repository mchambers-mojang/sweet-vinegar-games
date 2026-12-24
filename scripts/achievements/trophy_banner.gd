extends Control

const Medal := preload("res://scripts/achievements/achievement_medal.gd")
const TROPHY := preload("res://assets/achievements/trophy.svg")
const SKY := preload("res://assets/achievements/sky.svg")

var _total: int
var _unlocked := 0
var _counts := {"Gold": 0, "Silver": 0, "Bronze": 0}


func _init(awards: Array[Dictionary]) -> void:
	name = "TrophyBanner"
	custom_minimum_size.y = 190
	mouse_filter = MOUSE_FILTER_PASS
	add_theme_font_override("font", MenuStyle.bold())
	_total = awards.size()
	for award in awards:
		if award.unlocked:
			_counts[award.tier] += 1
			_unlocked += 1
	accessibility_name = "%d of %d unlocked" % [_unlocked, _total]
	for tier in _counts:
		accessibility_name += ", %d %s" % [_counts[tier], tier]


func _draw() -> void:
	draw_texture_rect(SKY, Rect2(Vector2.ZERO, size), false)
	for x in range(13, int(size.x) - 8, 45):
		for y in range(23, 180, 37):
			draw_circle(Vector2(x, y), 0.65, Color("ffffff44"), true, -1, true)
	for x in range(34, int(size.x) - 8, 78):
		for y in range(23, 180, 58):
			draw_circle(Vector2(x, y), 0.55, Color("ffefcd77"), true, -1, true)
	var side := minf(size.y * 0.90, size.x * 0.50)
	draw_texture_rect(TROPHY, Rect2(size.x * 0.765 - side * 0.5, size.y * 0.44 - side * 0.5, side, side), false)

	var font := get_theme_font("font")
	var x := roundf(size.x * 0.06)
	var font_size := clampi(roundi(size.x * 0.13), 40, 62)
	var baseline := roundf(94 + font_size * 0.16)
	var number := str(_unlocked)
	var number_width := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, Vector2(x, 64 - font_size * 0.42), "UNLOCKED", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("dfdbff"))
	draw_string(font, Vector2(x, baseline), number, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font, Vector2(x + number_width + 8, baseline), "/ %d" % _total, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("dad7ff"))
	var meter := Rect2(x, baseline + 17, size.x * 0.43, 6)
	draw_style_box(MenuStyle.panel(Color("faf5ff29"), 3), meter)
	if _unlocked > 0:
		var start := meter.position + Vector2(3, 3)
		var end := start + Vector2(maxf(0, meter.size.x * _unlocked / _total - 6), 0)
		var gold := Color("ffa933")
		var light := Color("fff5a3")
		draw_circle(start, 3, gold, true, -1, true)
		if end.x > start.x:
			draw_polyline_colors([start, end], [gold, light], 6, true)
			draw_circle(end, 3, light, true, -1, true)
	var y := baseline + 54
	var count_size := 11 if size.x < 370 else 12
	for tier in _counts:
		var text := "%d %s" % [_counts[tier], tier]
		draw_circle(Vector2(x + 5, y), 5, Medal.METAL[tier], true, -1, true)
		draw_circle(Vector2(x + 4, y - 2), 2, Color("ffffff55"), true, -1, true)
		draw_string(font, Vector2(x + 15, y + 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, count_size, Color("f8ecff"))
		x += 26 + font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, count_size).x
