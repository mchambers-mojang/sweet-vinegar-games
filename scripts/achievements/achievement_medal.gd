extends Control

const MEDAL := preload("res://assets/achievements/medal.svg")
const LOCK := preload("res://assets/achievements/lock.svg")
const METAL := {"Gold": Color("ffb438"), "Silver": Color("bbd5fa"), "Bronze": Color("d87748")}
const SHADE := {"Gold": Color("a34507"), "Silver": Color("4f6098"), "Bronze": Color("752844")}
const SHINE := {"Gold": Color("fff9a3"), "Silver": Color.WHITE, "Bronze": Color("ffe3a5")}

var _tier: String
var _unlocked: bool
var _revealed: bool


func _init(award: Dictionary, large := false) -> void:
	_tier = award.tier
	_unlocked = award.unlocked
	_revealed = award.is_visible
	custom_minimum_size = Vector2(84, 94) if large else Vector2(47, 53)
	size_flags_vertical = SIZE_SHRINK_CENTER
	size_flags_horizontal = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, size / Vector2(47, 53))
	var center := Vector2(23.5, 21.5)
	var metal: Color = METAL[_tier]
	var shade: Color = SHADE[_tier]
	var shine: Color = SHINE[_tier]
	var ribbon := Color("ce6f93", 1.0 if _unlocked else 0.42)
	var fold := ribbon.darkened(0.52)
	draw_polygon([Vector2(9, 20), Vector2(38, 20), Vector2(42, 53), Vector2(33, 47),
			Vector2(28, 53), Vector2(23.5, 38), Vector2(19, 53), Vector2(14, 47), Vector2(5, 53)],
			[fold, fold, fold, ribbon, fold, fold, fold, ribbon, fold])
	if _unlocked:
		draw_circle(center, 21.5, metal, true, -1, true)
		draw_circle(center, 19.5, shade, true, -1, true)
		draw_circle(center, 17, shine, true, -1, true)
		draw_circle(center, 16, metal, true, -1, true)
		var star := PackedVector2Array()
		for i in 10:
			star.append(center + Vector2.UP.rotated(i * TAU / 10) * (11 if i % 2 == 0 else 5.5))
		draw_colored_polygon(star, shine)
		star.append(star[0])
		draw_polyline(star, shade, 1.8, true)
	else:
		draw_circle(center, 20.5, Color("131d38"), true, -1, true)
		draw_circle(center, 20.5, Color(metal, 0.78), false, 2, true)
		draw_circle(center, 16, Color(Color.WHITE, 0.14), false, 1, true)
		draw_texture_rect(MEDAL if _revealed else LOCK, Rect2(13.5, 11.5, 20, 20), false, metal)
