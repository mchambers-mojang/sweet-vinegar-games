class_name AsyncPuzzleGenerator
extends RefCounted

## Runs puzzle generation on a background Thread with cooperative cancellation,
## monotonic generation tokens to suppress stale callbacks, clean main-thread
## joining, and an optional animated "Generating..." overlay or label spinner.
##
## Usage:
##   var _async_gen := AsyncPuzzleGenerator.new()
##   _async_gen.show_overlay(self, "Generating puzzle")
##   _async_gen.start(
##       func(is_cancelled: Callable) -> Dictionary:
##           return MyGenerator.generate(size, seed, is_cancelled),
##       _on_generation_complete
##   )
##
## Always call _async_gen.cancel() in _exit_tree() (and on back/navigation)
## so the worker thread is cooperatively cancelled and joined before teardown.

const OVERLAY_NODE_NAME := "_GeneratingOverlay"
const DOT_INTERVAL_SEC := 0.4
const DOT_CYCLE_COUNT := 4

var _thread: Thread = null
var _prefetch: PuzzlePrefetchCache.Job
var _mutex: Mutex = Mutex.new()
var _cancelled: bool = false
var _generation_id: int = 0

var _overlay_label: Label = null
var _animated_label: Label = null
var _overlay_tween: Tween = null


## Consume a ready board synchronously or continue its menu worker. Only a
## miss (including a failed prefetch) needs fresh work. Both callbacks carry
## the actual seed: work_fn(cancel_check, seed), on_complete(result, seed).
func start_puzzle(key: String, forced_seed: int, work_fn: Callable, on_complete: Callable,
		accept_cached := Callable()) -> void:
	if forced_seed < 0 and not key.is_empty():
		_join_worker()
		_prefetch = PuzzlePrefetchCache.claim(key)
		if _prefetch != null:
			_mutex.lock()
			_cancelled = false
			_mutex.unlock()
			if _prefetch.is_generating():
				_prefetch.finished.connect(_finish_prefetch.bind(key, work_fn, on_complete, accept_cached), CONNECT_ONE_SHOT)
			else:
				_finish_prefetch(key, work_fn, on_complete, accept_cached)
			return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()
	var puzzle_seed := forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	start(work_fn.bind(puzzle_seed), on_complete.bind(puzzle_seed))


func _finish_prefetch(key: String, work_fn: Callable, on_complete: Callable, accept_cached: Callable) -> void:
	var entry := _prefetch.take(key)
	_prefetch = null
	if entry.is_empty() or (accept_cached.is_valid() and not accept_cached.call(entry.result)):
		var puzzle_seed := PuzzlePrefetchCache.create_seed()
		start(work_fn.bind(puzzle_seed), on_complete.bind(puzzle_seed))
		return
	hide_overlay()
	on_complete.call(entry.result, entry.seed)


## Start a background generation task.
## Any in-progress run is cooperatively cancelled and joined before starting.
## work_fn receives a thread-safe cancel_check Callable (func() -> bool) and
## returns a result Variant (typically a Dictionary).
## on_complete(result: Variant) runs on the main thread via call_deferred ONLY
## if this run was not cancelled or superseded, AFTER joining the worker thread
## and hiding any managed overlay.
func start(work_fn: Callable, on_complete: Callable) -> void:
	if not work_fn.is_valid():
		push_error("AsyncPuzzleGenerator: start() called with invalid work_fn")
		return

	_join_worker()

	_mutex.lock()
	_cancelled = false
	_generation_id += 1
	var run_id := _generation_id
	_mutex.unlock()

	var cancel_check := _is_run_cancelled.bind(run_id)
	_thread = Thread.new()
	var err := _thread.start(_run_worker.bind(run_id, cancel_check, work_fn, on_complete))
	if err != OK:
		_thread = null
		push_error("AsyncPuzzleGenerator: failed to start worker thread (err=%d)" % err)


## True while a worker thread is active and has not yet been joined on the main thread.
func is_running() -> bool:
	return _thread != null or _prefetch != null


## Thread-safe read of the current cancellation flag.
func is_cancelled() -> bool:
	_mutex.lock()
	var val := _cancelled
	_mutex.unlock()
	return val


## Cooperatively cancel any active run, join the worker thread, invalidate any
## queued deferred completion callbacks, and hide any managed overlay/spinner.
## Safe to call when idle or multiple times.
func cancel() -> void:
	_join_worker()
	hide_overlay()


## Show (creating on first use) a full-rect "Generating..." overlay Label on
## host with cycling dots. Automatically hidden on completion or cancel().
func show_overlay(host: Control, text: String = "Generating puzzle") -> void:
	if not is_instance_valid(host):
		return
	_animated_label = null
	var overlay := host.get_node_or_null(OVERLAY_NODE_NAME) as Label
	if overlay == null:
		overlay = Label.new()
		overlay.name = OVERLAY_NODE_NAME
		overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay.z_index = 10
		var style := StyleBoxFlat.new()
		style.bg_color = AppTheme.get_color("background")
		style.bg_color.a = 0.85
		overlay.add_theme_stylebox_override("panel", style)
		host.add_child(overlay)
	overlay.text = text
	overlay.visible = true
	_overlay_label = overlay
	_start_dots_tween(host, overlay, text)


## Animate an existing Label (e.g. a top-bar status label) with cycling dots.
## Automatically stopped and cleared by hide_overlay(), completion, or cancel().
func animate_label(host: Node, label: Label, text: String = "Generating") -> void:
	_kill_overlay_tween()
	_animated_label = null
	if not is_instance_valid(host) or not is_instance_valid(label):
		return
	_animated_label = label
	label.text = text
	_start_dots_tween(host, label, text)


## Stop any active dot-animation tween, hide the managed full-rect overlay, and
## clear any animated external label. Safe to call when no overlay is active.
func hide_overlay() -> void:
	_kill_overlay_tween()
	if is_instance_valid(_overlay_label):
		_overlay_label.visible = false
	if is_instance_valid(_animated_label):
		_animated_label.text = ""
	_animated_label = null


## Run callback immediately if SceneTransition is idle, or defer it to the next
## idle frame after the active transition completes.
## CONNECT_DEFERRED is required because transition_completed fires inside
## SceneTransition's fade-in tween callback, where starting a new navigate()
## synchronously prevents Godot from processing the redirect tween.
static func run_after_transition(callback: Callable) -> void:
	if not callback.is_valid():
		return
	if SceneTransition.is_transitioning:
		SceneTransition.transition_completed.connect(
				callback, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	else:
		callback.call()


# --- Internals ---

func _join_worker() -> void:
	# Mark cancelled and advance the generation token under the mutex, then
	# release the mutex BEFORE waiting so the worker can still poll cancellation.
	_mutex.lock()
	_cancelled = true
	_generation_id += 1
	_mutex.unlock()

	if _prefetch != null:
		_prefetch.cancel()
		_prefetch = null
	if _thread != null:
		if _thread.is_started():
			_thread.wait_to_finish()
		_thread = null


func _is_run_cancelled(run_id: int) -> bool:
	_mutex.lock()
	var cancelled := _cancelled or _generation_id != run_id
	_mutex.unlock()
	return cancelled


func _run_worker(
		run_id: int,
		cancel_check: Callable,
		work_fn: Callable,
		on_complete: Callable) -> void:
	var result: Variant = null
	if not cancel_check.call():
		result = work_fn.call(cancel_check)
	if not cancel_check.call():
		call_deferred("_finish_on_main_thread", run_id, result, on_complete)


func _finish_on_main_thread(
		run_id: int,
		result: Variant,
		on_complete: Callable) -> void:
	if _is_run_cancelled(run_id):
		return
	if _thread != null:
		if _thread.is_started():
			_thread.wait_to_finish()
		_thread = null
	hide_overlay()
	if on_complete.is_valid():
		on_complete.call(result)


func _start_dots_tween(host: Node, label: Label, base_text: String) -> void:
	_kill_overlay_tween()
	if not is_instance_valid(host) or not host.is_inside_tree():
		return
	label.set_meta("dot_frame", 0)
	_overlay_tween = host.create_tween().set_loops()
	_overlay_tween.tween_callback(func() -> void:
		if is_instance_valid(label) and label.visible:
			var frame: int = (int(label.get_meta("dot_frame", 0)) + 1) % DOT_CYCLE_COUNT
			label.set_meta("dot_frame", frame)
			label.text = base_text + ".".repeat(frame)
	).set_delay(DOT_INTERVAL_SEC)


func _kill_overlay_tween() -> void:
	if _overlay_tween != null:
		_overlay_tween.kill()
		_overlay_tween = null
