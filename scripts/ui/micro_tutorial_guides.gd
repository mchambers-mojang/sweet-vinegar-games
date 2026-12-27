@abstract
class_name MicroTutorialGuides
extends RefCounted

## Keep game-specific board types out of the shared menu load graph.
## Each supported game supplies a real-board guide in ui/guides/<id>.gd.
const SUPPORTED_GAMES: Array[String] = [
	"slitherlink",
	"charge_grid",
	"crosslights",
	"domino_weave",
	"islands",
	"minesweeper",
	"pipes",
	"tents",
	"harbor",
	"parcel_post",
	"calcudoku",
	"nonograms",
	"aquarium",
	"akari",
	"bridges",
	"crown_grid",
	"skyscrapers",
	"sudoku",
	"shikaku",
	"eclipse_grid",
	"number_path",
	"blockudoku",
]

var _host: MicroTutorial
var mode_title := ""


func _init(host: MicroTutorial) -> void:
	_host = host


static func is_supported(game_id: String) -> bool:
	return game_id in SUPPORTED_GAMES


static func needs_water_tick(game_id: String) -> bool:
	return game_id == "islands" or game_id == "aquarium"


@abstract func build() -> void
@abstract func update_status_strip() -> void
@abstract func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void


func board_aspect_ratio() -> float:
	return 1.0


func meter_colors() -> PackedColorArray:
	return []


func apply_theme() -> void:
	pass


func handle_key_input(_event: InputEventKey) -> bool:
	return false


func handle_action_button() -> void:
	pass


func update_action_button() -> void:
	var btn := _host.action_button()
	if btn == null:
		return
	if _host.is_completed:
		btn.visible = false
		btn.disabled = true
		return
	_configure_action_button(btn)


func _configure_action_button(btn: Button) -> void:
	btn.visible = false
	btn.disabled = true


func _draw_cell_target(rect: Rect2, pulse: float, cue_color: Color, backing: Color) -> void:
	var side := minf(rect.size.x, rect.size.y)
	var radius := maxi(4, roundi(side * 0.18))
	_host.draw_rounded_cue_box(rect.grow(-side * 0.04), radius, cue_color, backing, 2.8 + 1.4 * pulse)
	if _host.animations_enabled():
		_host.draw_rounded_cue_box(rect.grow(2.0 + 4.0 * pulse), radius + 2,
				Color(cue_color, 0.72 - 0.42 * pulse), Color.TRANSPARENT, 2.0)


func _draw_keypad_target(keys_rect: Rect2, key_count: int, digit: int, pulse: float, cue_color: Color, backing: Color) -> void:
	if digit < 1 or digit > key_count or keys_rect.size.x < 10.0:
		return
	var slot_w := keys_rect.size.x / float(key_count)
	var slot_rect := Rect2(
		Vector2(keys_rect.position.x + float(digit - 1) * slot_w, keys_rect.position.y),
		Vector2(slot_w, keys_rect.size.y)
	).grow(-2.0)
	_host.draw_rounded_cue_box(slot_rect, 10, cue_color, backing, 2.6 + 1.2 * pulse)


func _rect_in_overlay(ctrl: Control) -> Rect2:
	var inv := _host.cue_overlay().get_global_transform().affine_inverse()
	var g := ctrl.get_global_rect()
	var p0 := inv * g.position
	var p1 := inv * g.end
	return Rect2(p0, p1 - p0)
