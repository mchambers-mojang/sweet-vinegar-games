class_name PuzzlePrefetchCache
extends RefCounted

## Thread-safe single-slot background puzzle pre-generation cache.
##
## Menus and post-win handlers warm the next puzzle for the active mode via
## prefetch(). Game screens can take a finished board or claim the worker
## itself on Play. Explicit deterministic seeds bypass the cache.
##
## The owning screen cancels on exit. The root's tree_exiting hook also
## cancels and joins any active worker before engine shutdown.

class Job extends RefCounted:
	signal finished

	var _mutex: Mutex = Mutex.new()
	var _thread: Thread = null
	var _cancelled: bool = false
	var _generation_id: int = 0

	var _pending_key: String = ""
	var _pending_seed: int = 0
	var _worker_done: bool = true

	var _ready_key: String = ""
	var _ready_seed: int = 0
	var _ready_result: Variant = null

	var _exit_hook_registered: bool = false

	func prefetch(key: String, puzzle_seed: int, work_fn: Callable) -> void:
		if key.is_empty() or not work_fn.is_valid():
			return

		_mutex.lock()
		var already_ready := (_ready_key == key and _is_valid_result(_ready_result))
		var already_running := (
				_pending_key == key and not _worker_done and not _cancelled)
		_mutex.unlock()
		if already_ready or already_running:
			return

		_ensure_exit_hook()
		cancel()

		_mutex.lock()
		_cancelled = false
		_generation_id += 1
		var run_id := _generation_id
		_pending_key = key
		_pending_seed = puzzle_seed
		_worker_done = false
		_mutex.unlock()

		var cancel_check := _is_run_cancelled.bind(run_id)
		_thread = Thread.new()
		var err := _thread.start(
				_run_worker.bind(run_id, key, puzzle_seed, cancel_check, work_fn))
		if err != OK:
			_thread = null
			_mutex.lock()
			_pending_key = ""
			_pending_seed = 0
			_worker_done = true
			_mutex.unlock()
			push_error("PuzzlePrefetchCache: failed to start worker thread (err=%d)" % err)

	func take(key: String) -> Dictionary:
		if key.is_empty():
			return {}

		_mutex.lock()
		var found := (_ready_key == key and _is_valid_result(_ready_result))
		var entry: Dictionary = {}
		var should_reap := false
		if found:
			entry = {"seed": _ready_seed, "result": _ready_result}
			_ready_key = ""
			_ready_seed = 0
			_ready_result = null
			should_reap = _worker_done
		_mutex.unlock()

		if should_reap and _thread != null:
			if _thread.is_started():
				_thread.wait_to_finish()
			_thread = null
		return entry

	func cancel() -> void:
		# Mark cancelled and advance the generation token under the mutex, then
		# release the mutex BEFORE waiting so the worker can still poll cancellation.
		_mutex.lock()
		_cancelled = true
		_generation_id += 1
		_pending_key = ""
		_pending_seed = 0
		_worker_done = true
		_ready_key = ""
		_ready_seed = 0
		_ready_result = null
		_mutex.unlock()

		if _thread != null:
			if _thread.is_started():
				_thread.wait_to_finish()
			_thread = null

	func is_generating(key: String = "") -> bool:
		_mutex.lock()
		var running := (
				not _pending_key.is_empty() and not _worker_done and not _cancelled)
		if running and not key.is_empty():
			running = (_pending_key == key)
		_mutex.unlock()
		return running

	func has_ready(key: String = "") -> bool:
		_mutex.lock()
		var ready := (not _ready_key.is_empty() and _is_valid_result(_ready_result))
		if ready and not key.is_empty():
			ready = (_ready_key == key)
		_mutex.unlock()
		return ready

	func active_key() -> String:
		_mutex.lock()
		var current := ""
		if not _pending_key.is_empty() and not _worker_done and not _cancelled:
			current = _pending_key
		elif not _ready_key.is_empty() and _is_valid_result(_ready_result):
			current = _ready_key
		_mutex.unlock()
		return current

	func _is_run_cancelled(run_id: int) -> bool:
		_mutex.lock()
		var cancelled := _cancelled or _generation_id != run_id
		_mutex.unlock()
		return cancelled

	func _run_worker(
			run_id: int,
			key: String,
			puzzle_seed: int,
			cancel_check: Callable,
			work_fn: Callable) -> void:
		var result: Variant = null
		if not cancel_check.call():
			result = work_fn.call(cancel_check)

		_mutex.lock()
		var still_active := (not _cancelled and _generation_id == run_id)
		if still_active:
			if _is_valid_result(result):
				_ready_key = key
				_ready_seed = puzzle_seed
				_ready_result = result
			_pending_key = ""
			_pending_seed = 0
			_worker_done = true
		_mutex.unlock()

		if still_active:
			call_deferred("_reap_finished_thread", run_id)

	func _reap_finished_thread(run_id: int) -> void:
		_mutex.lock()
		var matches := (_generation_id == run_id and _worker_done)
		_mutex.unlock()
		if not matches:
			return
		if _thread != null:
			if _thread.is_started():
				_thread.wait_to_finish()
			_thread = null
		finished.emit()

	func _ensure_exit_hook() -> void:
		if _exit_hook_registered:
			return
		var loop := Engine.get_main_loop()
		if loop is SceneTree:
			var root := (loop as SceneTree).root
			if is_instance_valid(root):
				if not root.tree_exiting.is_connected(_on_tree_exiting):
					root.tree_exiting.connect(_on_tree_exiting, CONNECT_ONE_SHOT)
				_exit_hook_registered = true

	func _on_tree_exiting() -> void:
		_exit_hook_registered = false
		cancel()

	static func _is_valid_result(result: Variant) -> bool:
		if result == null:
			return false
		if result is Dictionary and (result as Dictionary).is_empty():
			return false
		return true


static var _slot: Job = null


static func _shared() -> Job:
	if _slot == null:
		_slot = Job.new()
	return _slot


## Build a stable cache key for a game mode and optional rule set.
static func make_key(game_id: String, option_value: int, rule_set: int = 0) -> String:
	return "%s:%d:%d" % [game_id, option_value, rule_set]


## Generate a non-zero random seed suitable for prefetching and GameScreen.begin_session().
static func create_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var s := int(Time.get_ticks_usec() ^ rng.randi())
	return s if s != 0 else 1


## Warm the single background cache slot for key.
## No-op if a valid entry for key is already cached or currently generating.
## Otherwise cooperatively cancels any prior prefetch for a different key first.
static func prefetch(key: String, puzzle_seed: int, work_fn: Callable) -> void:
	_shared().prefetch(key, puzzle_seed, work_fn)


## Consume and return {"seed": seed, "result": result} if a completed entry for
## key is ready; returns {} on cache miss or while generation is still running.
static func take(key: String) -> Dictionary:
	if _slot == null:
		return {}
	return _slot.take(key)


## Transfer ownership on the main thread before the outgoing menu exits.
## The game now owns cancellation, even if another menu warms a new slot.
static func claim(key: String) -> Job:
	if key.is_empty() or _slot == null or _slot.active_key() != key:
		return null
	var job := _slot
	_slot = null
	return job


## Cooperatively cancel and join any active worker thread and discard cached state.
static func cancel() -> void:
	if _slot != null:
		_slot.cancel()


## Alias for cancel() — joins any active worker thread and empties the cache.
static func clear() -> void:
	cancel()


## True while a worker thread is actively generating (matching key if provided).
static func is_generating(key: String = "") -> bool:
	if _slot == null:
		return false
	return _slot.is_generating(key)


## True when a completed valid entry is ready to take (matching key if provided).
static func has_ready(key: String = "") -> bool:
	if _slot == null:
		return false
	return _slot.has_ready(key)


## Return the currently generating or cached key, or "" when empty.
static func active_key() -> String:
	if _slot == null:
		return ""
	return _slot.active_key()
