class_name SudokuHelp
extends RefCounted

## The menu also explains choices the player has not selected yet.
const RULES := [SudokuVariants.STANDARD, SudokuVariants.ANTI_KNIGHT, SudokuVariants.ANTI_KING,
	SudokuVariants.X, SudokuVariants.THERMO, SudokuVariants.KROPKI, SudokuVariants.KILLER, SudokuVariants.MINI]


static func content(rule: int) -> HelpContent:
	return HowToPlay._load_help(SudokuVariants.help_topic(rule))


static func show_for(parent: Control, rules: int, show_other_rules: bool) -> void:
	var dialog := GameDialog.new()
	dialog.setup(parent, "sudoku", "How to Play", "Got it")
	dialog.confirmed.connect(dialog.queue_free)

	var base := rules & SudokuVariants.BASE_MASK
	var active := [SudokuVariants.MINI if base == SudokuVariants.MINI else SudokuVariants.STANDARD]
	if base != SudokuVariants.STANDARD and base != SudokuVariants.MINI:
		active.append(base)
	for flag: int in SudokuVariants.EXTRAS:
		if rules & flag:
			active.append(flag)

	for rule: int in active:
		_rule(dialog, rule)
	var controls := HowToPlay._load_help("sudoku_controls")
	dialog.add_section(controls.title, controls.body)
	if show_other_rules:
		dialog.add_section("Other rules", HowToPlay._load_help("sudoku_variants").body)
		for rule: int in RULES:
			if rule not in active:
				_rule(dialog, rule)
	if MicroTutorial.is_supported("sudoku"):
		dialog.add_action("Interactive guide (3 moves)", &"interactive_guide")
		dialog.custom_action.connect(func(action: StringName) -> void:
			if action == &"interactive_guide":
				dialog.hide()
				dialog.queue_free()
				MicroTutorial.present(parent, "sudoku")
		)
	dialog.present()


static func _rule(dialog: GameDialog, rule: int) -> void:
	var entry := content(rule)
	dialog.add_section("Standard" if rule == SudokuVariants.STANDARD else entry.title, entry.body)
