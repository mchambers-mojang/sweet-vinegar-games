class_name SudokuVariants
extends RefCounted

## Preserve the original save/launch IDs 0..4 in the low bits. Only 9x9
## Standard and the two chess rule sets accept extra rules.
const STANDARD := 0
const ANTI_KNIGHT := 1
const ANTI_KING := 2
const KILLER := 3
const MINI := 4
const BASE_MASK := 7
const X := 8
const THERMO := 16
const KROPKI := 32
const EXTRAS := [X, THERMO, KROPKI]
const EXTRA_MASK := X | THERMO | KROPKI
const LABELS := {ANTI_KNIGHT: "Anti-Knight", ANTI_KING: "Anti-King", X: "X", THERMO: "Thermo", KROPKI: "Kropki"}


static func prefetch_key(difficulty: int, rule_set: int) -> String:
	var eff_diff := 0 if rule_set == MINI else difficulty
	return PuzzlePrefetchCache.make_key("sudoku", eff_diff, rule_set)


static func generate_for_mode(
		difficulty: int,
		rule_set: int,
		gen_seed: int,
		cancel_check: Callable = Callable()
) -> Dictionary:
	if rule_set == KILLER:
		var result: Dictionary = KillerSudokuGenerator.new().generate(difficulty, gen_seed, cancel_check)
		if result.is_empty():
			return {}
		return {
			"puzzle": result.get("puzzle", []),
			"solution": result.get("solution", []),
			"cages": result.get("cages", []),
			"difficulty": result.get("difficulty", difficulty),
			"random_seed": gen_seed,
		}
	if rule_set >= X:
		return SudokuVariantGenerator.new().generate_variant(difficulty, gen_seed, rule_set, cancel_check)
	var mode_spec := SudokuGridSpec.MINI_6X6 if rule_set == MINI else SudokuGridSpec.STANDARD_9X9
	var mode_diff := 0 if rule_set == MINI else difficulty
	var mode_constraints: Array[SudokuConstraint] = []
	if rule_set in [ANTI_KNIGHT, ANTI_KING]:
		mode_constraints = constraints(rule_set, {})
	return SudokuGenerator.new().generate(mode_diff, gen_seed, mode_constraints, mode_spec, cancel_check)


static func supported(rules: int) -> bool:
	if rules >= STANDARD and rules <= MINI:
		return true
	return (rules & ~(BASE_MASK | EXTRA_MASK)) == 0 and (rules & BASE_MASK) <= ANTI_KING


static func help_topic(rules: int) -> String:
	match rules:
		STANDARD: return "sudoku"
		ANTI_KNIGHT: return "sudoku_anti_knight"
		ANTI_KING: return "sudoku_anti_king"
		KILLER: return "sudoku_killer"
		MINI: return "sudoku_mini"
		X: return "sudoku_x"
		THERMO: return "sudoku_thermo"
		KROPKI: return "sudoku_kropki"
		_: return "sudoku_variants"


static func label(rules: int) -> String:
	var parts := PackedStringArray()
	for flag in LABELS:
		if rules & flag:
			parts.append(LABELS[flag])
	return " + ".join(parts)


static func mode_prefix(rules: int) -> String:
	return label(rules).to_lower().replace("-", "").replace(" + ", "_")


static func leaderboard_mode(difficulty: int, rules: int) -> String:
	if not supported(rules):
		return ""
	if rules == MINI:
		return "mini"
	var modes := GameRegistry.get_entry("sudoku").menu_config.leaderboard_modes
	if difficulty < 0 or difficulty >= modes.size() or (difficulty == SudokuSolver.Difficulty.EVIL and rules != STANDARD):
		return ""
	if rules == STANDARD:
		return modes[difficulty]
	var prefix := "killer" if rules == KILLER else mode_prefix(rules)
	return prefix + "_" + modes[difficulty]


static func constraints(rules: int, clues: Dictionary) -> Array[SudokuConstraint]:
	var result: Array[SudokuConstraint] = []
	match rules & BASE_MASK:
		ANTI_KNIGHT:
			result.append(AntiKnightConstraint.new())
		ANTI_KING:
			result.append(AntiKingConstraint.new())
	if rules & X:
		result.append(DiagonalConstraint.new())
	if rules & THERMO:
		result.append(ThermoConstraint.new(clues["thermos"]))
	if rules & KROPKI:
		result.append(KropkiConstraint.new(clues["dots"]))
	return result


static func adjacent(a: int, b: int) -> bool:
	return absi(a / 9 - b / 9) + absi(a % 9 - b % 9) == 1


## JSON replays can contain integral floats; reject fractional indices before drawing.
static func _valid_index(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value < 81 and value == int(value)


static func valid_clues(rules: int, clues: Variant) -> bool:
	if not supported(rules) or rules < X or not clues is Dictionary:
		return false
	var paths: Variant = clues.get("thermos")
	var dots: Variant = clues.get("dots")
	if not paths is Array or not dots is Array:
		return false
	if bool(rules & THERMO) != (not paths.is_empty()) or bool(rules & KROPKI) != (not dots.is_empty()):
		return false
	var cells := {}
	for path in paths:
		if not path is Array or path.size() < 2 or path.size() > 9:
			return false
		var prev := -1
		for index in path:
			if not _valid_index(index) or cells.has(int(index)):
				return false
			if prev != -1 and not adjacent(prev, int(index)):
				return false
			prev = int(index)
			cells[prev] = true
	var edges := {}
	for dot in dots:
		if not dot is Array or dot.size() != 3 or not _valid_index(dot[0]) or not _valid_index(dot[1]):
			return false
		var a := int(dot[0])
		var b := int(dot[1])
		var edge := Vector2i(a, b)
		if a >= b or not adjacent(a, b) or edges.has(edge):
			return false
		if not _valid_index(dot[2]) or int(dot[2]) not in [KropkiConstraint.WHITE, KropkiConstraint.BLACK]:
			return false
		edges[edge] = true
	return true
