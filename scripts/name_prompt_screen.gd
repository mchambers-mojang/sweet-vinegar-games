extends "res://scripts/menu/settings_page.gd"

## First-boot screen asking the player to choose a leaderboard display name.
## Shown once, before the Hub, when no display name has been saved.
## On completion, delegates to PlayerIdentity.complete_setup() and navigates to the Hub.

var _identity := PlayerIdentity

@onready var name_field: LineEdit = %NameField
@onready var data_toggle: CheckButton = %DataToggle
@onready var visible_toggle: CheckButton = %VisibleToggle
@onready var continue_button: Button = %ContinueButton


func _ready() -> void:
	setup_settings("Welcome")
	name_field.max_length = PlayerIdentity.MAX_DISPLAY_NAME_LENGTH
	name_field.placeholder_text = "Up to %d characters" % name_field.max_length
	name_field.text_changed.connect(_on_name_changed)
	name_field.text_submitted.connect(func(_t: String) -> void: _on_continue())
	data_toggle.button_pressed = _identity.leaderboard_data_enabled
	data_toggle.accessibility_description = %DataNote.text
	visible_toggle.button_pressed = _identity.leaderboard_visible
	visible_toggle.accessibility_description = %VisibilityNote.text
	continue_button.disabled = true
	continue_button.pressed.connect(_on_continue)
	AppTheme.bind_theme_changed(self, _apply_theme)


func _on_name_changed(text: String) -> void:
	continue_button.disabled = text.strip_edges().is_empty()


func _on_continue() -> void:
	var name_text := name_field.text.strip_edges()
	if name_text.is_empty():
		return
	_identity.complete_setup(name_text, visible_toggle.button_pressed, data_toggle.button_pressed)
	SceneTransition.navigate(Scenes.GAME_PICKER)


func _apply_theme() -> void:
	var accent := MenuStyle.accent()
	%Logo.add_theme_stylebox_override("panel", MenuStyle.panel(Color.WHITE, 20))
	%Welcome.add_theme_color_override("font_color", accent)
	%Brand.add_theme_font_override("font", MenuStyle.bold())
	for label in [%NameHeading, %PrivacyHeading]:
		label.add_theme_font_override("font", MenuStyle.bold())
		label.add_theme_color_override("font_color", MenuStyle.muted())
	for label in [%DataNote, %VisibilityNote, %ProfileNote]:
		label.add_theme_color_override("font_color", MenuStyle.muted())
	for toggle: CheckButton in [data_toggle, visible_toggle]:
		MenuStyle.button(toggle, MenuStyle.ink())
		toggle.add_theme_font_override("font", MenuStyle.bold())
		toggle.add_theme_stylebox_override("pressed", toggle.get_theme_stylebox("normal"))
		toggle.add_theme_stylebox_override("hover_pressed", toggle.get_theme_stylebox("hover"))
	name_field.add_theme_color_override("font_placeholder_color", MenuStyle.muted())
	name_field.add_theme_color_override("clear_button_color", MenuStyle.muted())
	name_field.add_theme_color_override("clear_button_color_pressed", MenuStyle.ink())
	MenuStyle.primary(continue_button, accent.lightened(0.25) if AppTheme.uses_glow() else accent)
	continue_button.add_theme_stylebox_override("disabled", MenuStyle.card())
	continue_button.add_theme_color_override("font_disabled_color", MenuStyle.muted())
