extends Control

const MEDAL := preload("res://assets/achievements/medal.svg")
const LOCK := preload("res://assets/achievements/lock.svg")
const METAL := {"Gold": Color("ffb438"), "Silver": Color("bbd5fa"), "Bronze": Color("d87748")}
const SHADE := {"Gold": Color("a34507"), "Silver": Color("4f6098"), "Bronze": Color("752844")}
const SHINE := {"Gold": Color("fff9a3"), "Silver": Color.WHITE, "Bronze": Color("ffe3a5")}
const MEDAL_SIZE := Vector2(47, 53)
const SPARKLE: Array[Vector2] = [
	Vector2.UP, Vector2(0.22, -0.22), Vector2.RIGHT, Vector2(0.22, 0.22),
	Vector2.DOWN, Vector2(-0.22, 0.22), Vector2.LEFT, Vector2(-0.22, -0.22),
]

var _tier: String
var _unlocked: bool
var _revealed: bool
var _inscription: Label
var _reveal := 1.0:
	set(value):
		_reveal = value
		queue_redraw()
var _reveal_tween: Tween


func _init(award: Dictionary, large := false) -> void:
	_tier = award.tier
	_unlocked = award.unlocked
	_revealed = award.is_visible
	custom_minimum_size = Vector2(112, 126) if large else MEDAL_SIZE
	size_flags_vertical = SIZE_SHRINK_CENTER
	size_flags_horizontal = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE


func _ready() -> void:
	PlatformSettings.settings_changed.connect(_sync_motion)


## Leaderboard medals show the numeric rank in place of the star.
func set_inscription(text: String) -> void:
	if not _inscription:
		_inscription = Label.new()
		_inscription.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_inscription.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inscription.add_theme_font_override("font", MenuStyle.bold())
		_inscription.add_theme_font_size_override("font_size", 14)
		_inscription.add_theme_color_override("font_color", Color("140e20"))
		add_child(_inscription)
		_inscription.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		_inscription.anchor_bottom = 43.0 / MEDAL_SIZE.y
		queue_redraw()
	_inscription.text = text


func celebrate() -> void:
	if _reveal_tween:
		_reveal_tween.kill()
	_reveal = 1.0
	if not _unlocked or PlatformSettings.reduce_motion or not PlatformSettings.particle_effects_enabled:
		return
	_reveal = 0.0
	_reveal_tween = create_tween()
	_reveal_tween.tween_property(self, "_reveal", 1.0, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _sync_motion() -> void:
	if PlatformSettings.reduce_motion or not PlatformSettings.particle_effects_enabled:
		if _reveal_tween:
			_reveal_tween.kill()
		_reveal = 1.0


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, size / MEDAL_SIZE)
	var center := Vector2(23.5, 21.5)
	var metal: Color = METAL[_tier]
	var shade: Color = SHADE[_tier]
	var shine: Color = SHINE[_tier]
	var ribbon := Color("a9486c") if _unlocked else MenuStyle.muted().darkened(0.6)
	draw_polygon([Vector2(11, 26), Vector2(24, 31), Vector2(18, 53), Vector2(13, 47), Vector2(5, 49)],
			[ribbon.darkened(0.5), ribbon, ribbon, ribbon.lightened(0.2), ribbon.darkened(0.25)])
	draw_polygon([Vector2(23, 31), Vector2(36, 26), Vector2(42, 49), Vector2(34, 47), Vector2(29, 53)],
			[ribbon, ribbon.darkened(0.5), ribbon.darkened(0.2), ribbon.lightened(0.3), ribbon])
	draw_line(Vector2(13, 37), Vector2(10, 46), Color(shine, 0.4), 0.8, true)
	draw_line(Vector2(33, 37), Vector2(36, 45), Color(shine, 0.4), 0.8, true)
	if _unlocked:
		draw_circle(center + Vector2(0, 1.5), 21.5, Color("02071688"), true, -1, true)
		for i in 64:
			var a := i * TAU / 64
			var b := (i + 1) * TAU / 64
			var light := (cos(a + 2.2) + 1.0) * 0.5
			var face := shade.lerp(shine, light)
			draw_colored_polygon([center, center + Vector2.from_angle(a) * 21,
					center + Vector2.from_angle(b) * 21], face)
		draw_circle(center, 19.1, shade, true, -1, true)
		for i in 40:
			var ray := Vector2.UP.rotated(i * TAU / 40)
			draw_line(center + ray * 19.3, center + ray * 20.3, Color(shine, 0.65), 0.6, true)
		draw_circle(center, 17.5, shine, true, -1, true)
		draw_circle(center, 16.6, metal, true, -1, true)
		draw_arc(center, 15, PI * 0.1, PI * 0.9, 24, Color(shade, 0.5), 0.7, true)
		draw_arc(center, 15, PI * 1.1, PI * 1.9, 24, Color(shine, 0.8), 0.7, true)
		_sparkle(center + Vector2(-13, -14), 3.1, Color(shine, 0.9))
		if _inscription:
			return
		var star := PackedVector2Array()
		for i in 10:
			star.append(center + Vector2.UP.rotated(i * TAU / 10) * (11 if i % 2 == 0 else 5.5))
		for i in 10:
			draw_colored_polygon([center, star[i], star[(i + 1) % 10]], shine if i % 2 == 0 else shade.lightened(0.2))
		star.append(star[0])
		draw_polyline(star, shade, 0.7, true)
		if _reveal < 1.0:
			for i in 8:
				var angle := i * TAU / 8 + 0.2
				var point := center + Vector2.from_angle(angle) * lerpf(13, 28, _reveal)
				_sparkle(point, 3.0 * sin(_reveal * PI), Color(shine, 1.0 - _reveal))
	else:
		draw_circle(center, 20.5, MenuStyle.background().lerp(MenuStyle.ink(), 0.07), true, -1, true)
		draw_circle(center, 20.5, Color(MenuStyle.muted(), 0.36), false, 1.2, true)
		draw_circle(center, 16, Color(MenuStyle.muted(), 0.16), false, 1, true)
		draw_texture_rect(MEDAL if _revealed else LOCK, Rect2(13.5, 11.5, 20, 20), false, MenuStyle.muted())


func _sparkle(at: Vector2, radius: float, color: Color) -> void:
	if radius < 0.01:
		return
	# Triangulate at unit size; tiny translated vertices lose precision during fade-out.
	var medal_scale := size / MEDAL_SIZE
	draw_set_transform(at * medal_scale, 0, medal_scale * radius)
	draw_colored_polygon(SPARKLE, color)
	draw_set_transform(Vector2.ZERO, 0, medal_scale)
