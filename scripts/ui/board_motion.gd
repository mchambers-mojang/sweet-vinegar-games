class_name BoardMotion
extends RefCounted

## Short, independent visual tracks. The model is already at its destination.
## Replaying a key replaces its track; no move or callback waits in a queue.
var _board: Control
var _tweens: Dictionary[int, Tween] = {}
var _progress: Dictionary[int, float] = {}


func _init(board: Control) -> void:
	_board = board
	board.hidden.connect(clear)
	board.tree_exiting.connect(clear)


func progress(key := 0) -> float:
	return _progress.get(key, 1.0)


func play(duration: float, key := 0) -> void:
	if PlatformSettings.reduce_motion or not _board.is_visible_in_tree() \
			or _board.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		clear()
		return
	if _tweens.is_empty():
		PlatformSettings.settings_changed.connect(_settings_changed)
	if _tweens.has(key):
		_tweens[key].kill()
	var tween := _board.create_tween()
	_tweens[key] = tween
	_progress[key] = 0.0
	tween.tween_method(_advance.bind(key), 0.0, 1.0, duration)
	# The interpolated value can round to 1.0 a frame before the tween ends.
	tween.finished.connect(_finish.bind(key))
	_board.queue_redraw()


func _advance(value: float, key: int) -> void:
	_progress[key] = value
	_board.queue_redraw()


func _finish(key: int) -> void:
	_progress.erase(key)
	_tweens.erase(key)
	if _tweens.is_empty():
		PlatformSettings.settings_changed.disconnect(_settings_changed)
	_board.queue_redraw()


func _settings_changed() -> void:
	if PlatformSettings.reduce_motion:
		clear()


func stop(key: int) -> void:
	if _tweens.has(key):
		_tweens[key].kill()
		_finish(key)


func clear() -> void:
	for key in _tweens.keys():
		stop(key)


static func ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t)


## Small overshoot on contact, then a quick return to the exact resting pose.
static func settle(t: float) -> float:
	return 1.0 + (t - 1.0) * (t - 1.0) * (2.4 * t - 1.0)


## Draw a moving interval of a polyline at constant speed, including corners.
static func trace_line(canvas: CanvasItem, path: PackedVector2Array, tail: float, head: float,
		color: Color, width: float) -> void:
	if head <= 0.0 or tail >= 1.0:
		return
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	var distance := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var segment := a.distance_to(b)
		var start := maxf(0.0, tail * length - distance)
		var end := minf(segment, head * length - distance)
		if start < end:
			var p := a.move_toward(b, start)
			var q := a.move_toward(b, end)
			canvas.draw_line(p, q, Color(color, 0.35), width * 2.0, true)
			canvas.draw_line(p, q, color, width, true)
			if end < segment:
				canvas.draw_circle(q, width, Color.WHITE, true, -1, true)
		distance += segment
