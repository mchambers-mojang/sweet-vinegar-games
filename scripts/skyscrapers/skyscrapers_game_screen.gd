extends DeductionGameScreen

@onready var notes_button: Button = %NotesButton


func _init() -> void:
	super()
	config = preload("res://assets/menu/skyscrapers_menu.tres")
	progress_unit = "towers"


func _on_game_screen_ready() -> void:
	super._on_game_screen_ready()
	(board as SkyscrapersBoard).note_requested.connect(_on_note)
	(board as SkyscrapersBoard).sightline_changed.connect(_refresh)
	notes_button.toggled.connect(_on_notes_toggled)


func _refresh() -> void:
	super._refresh()
	var view := (board as SkyscrapersBoard).sightline_text
	if _should_tick_timer() and not view.is_empty():
		%Layout.set_status(view, "text_secondary")


func _get_place_cue(_index: int) -> StringName:
	return &"stone"


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	return SkyscrapersGenerator.generate(tier, puzzle_seed, cancel_check)


func _get_prefetch_generator() -> Callable:
	return SkyscrapersGenerator.generate


func _setup_game(saved_data: Dictionary) -> void:
	notes_button.set_pressed_no_signal(false)
	(board as SkyscrapersBoard).set_notes_mode(false)
	super._setup_game(saved_data)


func _on_note(index: int, mask: int) -> void:
	_act("note_edit", {"index": index, "mask": mask})


func _on_notes_toggled(enabled: bool) -> void:
	(board as SkyscrapersBoard).set_notes_mode(enabled)
	if not _should_tick_timer():
		return
	var city := logic as SkyscrapersLogic
	if enabled and city:
		board.set_notice("Notes on: tap or type 1–%d to mark candidates." % city.n, "text_secondary")
	else:
		board.set_notice("")
	_sound.play_select()
	_haptic.vibrate_light()


func _handle_shortcut_key(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo \
			and not event.alt_pressed and not event.ctrl_pressed and not event.meta_pressed \
			and event.keycode == KEY_N:
		notes_button.button_pressed = not notes_button.button_pressed
		return true
	return false


func _refresh_extra_controls(active: bool) -> void:
	notes_button.disabled = not active
