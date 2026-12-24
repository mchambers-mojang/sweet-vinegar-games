class_name DominoWeaveSolver
extends RefCounted

## A tray is a subset of a double-six set. A placement names the two squares
## in pip order, indexed by tray slot. Only doubles are orientation-independent.

const WIDTH := 5
# Keep the five-column cell indices in saves; reserve all six rows before the tray bits.
const AREA := WIDTH * 6
const BOARD_BITS := (1 << AREA) - 1
const LEFT_EDGE := BOARD_BITS / ((1 << WIDTH) - 1)
const RIGHT_EDGE := LEFT_EDGE << (WIDTH - 1)
const UNVERIFIED := -1

enum { RANK_SQUARE = 1, RANK_TILE, RANK_ISLAND, RANK_CHAIN }


class Clue:
	const KINDS := ["sum", "less", "more", "same", "distinct", "free"]
	enum { CONFLICT = -1, OPEN, MATCHED }

	var cells: Array[int]
	var kind: String
	var target: int

	func _init(squares: Array[int], rule: String, value := 0) -> void:
		cells = squares
		kind = rule
		target = value

	func status(pips: PackedInt32Array) -> int:
		if not domain(pips):
			return CONFLICT
		for cell in cells:
			if pips[cell] < 0:
				return OPEN
		return MATCHED

	## Seven-bit mask of possible values for any remaining square. On a full
	## region only the zero/nonzero distinction matters for live feedback.
	func domain(pips: PackedInt32Array) -> int:
		var missing := 0
		var total := 0
		var seen := 0
		for cell in cells:
			var value := pips[cell]
			if value < 0:
				missing += 1
				continue
			if kind == "distinct" and seen & (1 << value):
				return 0
			seen |= 1 << value
			total += value
		if kind == "same" and seen & (seen - 1):
			return 0
		if missing == 0:
			match kind:
				"sum": return int(total == target)
				"less": return int(total < target)
				"more": return int(total > target)
				"same", "distinct", "free": return 1
		var rest := 6 * (missing - 1)
		match kind:
			"sum": return _range_mask(target - total - rest, target - total)
			"less": return _range_mask(0, target - total - 1)
			"more": return _range_mask(target - total - rest + 1, 6)
			"same": return seen if seen else 127
			"distinct": return 127 & ~seen
			"free": return 127
		push_error("Unknown Domino Weave clue: " + kind)
		return 0

	func _range_mask(low: int, high: int) -> int:
		if low > 6 or high < 0:
			return 0
		return ((1 << (mini(high, 6) + 1)) - 1) & (127 << maxi(low, 0))


class Move:
	var slot: int
	var cells: Vector2i
	var cover: int

	func _init(index: int, pair: Vector2i) -> void:
		slot = index
		cells = pair
		cover = (1 << pair.x) | (1 << pair.y) | (1 << (AREA + slot))


var solutions: Array[Array] = []
var _tray: Array[Vector2i]
var _all: int
var _moves: Array[Move] = []
var _clues: Array[Clue]
var _by_cell: Array[Clue] = []
var _domains := PackedInt32Array()
var _pips := PackedInt32Array()
var _placed: Array[Vector2i] = []
var _even_cache: Dictionary[int, bool] = {}
var _cancel: Callable
var _nodes_left: int


static func rows(count: int) -> int:
	return maxi(4, (count + 1) / 2)


static func neighbors(mask: int) -> int:
	return ((mask & ~LEFT_EDGE) >> 1) | ((mask & ~RIGHT_EDGE) << 1) | (mask >> WIDTH) | (mask << WIDTH)


static func component(mask: int) -> int:
	var island := mask & -mask
	var frontier := island
	while frontier:
		frontier = neighbors(frontier) & mask & ~island
		island |= frontier
	return island


func _init(board: int, tray: Array[Vector2i], cancel := Callable()) -> void:
	_tray = tray
	_cancel = cancel
	_all = board | (((1 << tray.size()) - 1) << AREA)
	_pips.resize(AREA)
	_domains.resize(AREA)
	_by_cell.resize(AREA)
	_placed.resize(tray.size())
	for a in AREA:
		if not (board & (1 << a)):
			continue
		for b: int in [a + 1, a + WIDTH]:
			if not (neighbors(1 << a) & board & (1 << b)):
				continue
			for slot in tray.size():
				_moves.append(Move.new(slot, Vector2i(a, b)))
				if tray[slot].x != tray[slot].y:
					_moves.append(Move.new(slot, Vector2i(b, a)))


func _reset(clues: Array[Clue]) -> void:
	_clues = clues
	_pips.fill(-1)
	for clue in clues:
		for cell in clue.cells:
			_by_cell[cell] = clue


## Each connected component of remaining squares must be domino-coverable.
func _even_islands(mask: int) -> bool:
	if _even_cache.has(mask):
		return _even_cache[mask]
	var left := mask
	while left:
		var island := component(left)
		left ^= island
		var odd := false
		while island:
			island &= island - 1
			odd = not odd
		if odd:
			_even_cache[mask] = false
			return false
	_even_cache[mask] = true
	return true


func _put(move: Move) -> void:
	var piece := _tray[move.slot]
	_pips[move.cells.x] = piece.x
	_pips[move.cells.y] = piece.y


func _remove(move: Move) -> void:
	_pips[move.cells.x] = -1
	_pips[move.cells.y] = -1


func _legal(free: int, pool: Array[Move]) -> Array[Move]:
	for clue in _clues:
		var allowed := clue.domain(_pips)
		for cell in clue.cells:
			_domains[cell] = allowed
	var moves: Array[Move] = []
	for move in pool:
		if (free & move.cover) != move.cover:
			continue
		var a := move.cells.x
		var b := move.cells.y
		var piece := _tray[move.slot]
		if not (_domains[a] & (1 << piece.x)) or not (_domains[b] & (1 << piece.y)):
			continue
		if _by_cell[a] == _by_cell[b]:
			# Both ends spend the same clue's remaining total.
			_pips[a] = piece.x
			var joint := _by_cell[b].domain(_pips)
			_pips[a] = -1
			if not (joint & (1 << piece.y)):
				continue
		moves.append(move)
	return moves


## Exact cover: every open square and every unused piece is a requirement.
## Prefer a square on ties so that a simple cell deduction wins over a tray scan.
func _fewest(free: int, moves: Array[Move]) -> int:
	var counts := PackedInt32Array()
	counts.resize(AREA + _tray.size())
	for move in moves:
		counts[move.cells.x] += 1
		counts[move.cells.y] += 1
		counts[AREA + move.slot] += 1
	var best := -1
	for i in counts.size():
		if free & (1 << i) and (best == -1 or counts[i] < counts[best]):
			best = i
	return best


## Count up to two. A stopped search never returns a partial solution count.
func count_solutions(clues: Array[Clue], node_limit := 2000) -> int:
	_reset(clues)
	solutions.clear()
	_nodes_left = node_limit
	_search(_all, _moves)
	if _nodes_left < 0:
		solutions.clear()
		return UNVERIFIED
	return solutions.size()


func _search(free: int, pool: Array[Move]) -> void:
	_nodes_left -= 1
	if _nodes_left < 0 or (_cancel.is_valid() and _cancel.call()):
		_nodes_left = -1
		return
	if not free:
		solutions.append(_placed.duplicate())
		return
	var moves := _legal(free, pool)
	var required := 1 << _fewest(free, moves)
	for move in moves:
		if not (required & move.cover):
			continue
		var remaining := free ^ move.cover
		if not _even_islands(remaining & BOARD_BITS):
			continue
		_placed[move.slot] = move.cells
		_put(move)
		_search(remaining, moves)
		_remove(move)
		if solutions.size() == 2 or _nodes_left < 0:
			return


## Use the simplest available deduction, never the planted answer or the
## solution counter. A partial trace means deductions stalled.
func deduce(clues: Array[Clue]) -> Array[Dictionary]:
	_reset(clues)
	var steps: Array[Dictionary] = []
	var free := _all
	var pool := _moves
	while free:
		if _cancel.is_valid() and _cancel.call():
			return []
		pool = _legal(free, pool)
		var required := _fewest(free, pool)
		var choice := _forced(required, pool)
		var rank := RANK_SQUARE if required < AREA else RANK_TILE
		if not choice:
			var viable: Array[Move] = []
			for move in pool:
				if _even_islands((free ^ move.cover) & BOARD_BITS):
					viable.append(move)
			# Keep geometry eliminations local to this step. The next hint
			# should be justifiable from its visible board, not hidden history.
			required = _fewest(free, viable)
			choice = _forced(required, viable)
			rank = RANK_ISLAND
			if not choice:
				choice = _supported_fit(free, required, viable)
				rank = RANK_CHAIN
		if not choice:
			break
		steps.append({"rank": rank, "required": required, "slot": choice.slot, "cells": choice.cells})
		free ^= choice.cover
		_put(choice)
	return steps


func _forced(required: int, moves: Array[Move]) -> Move:
	var only: Move
	for move in moves:
		if (1 << required) & move.cover:
			if only:
				return null
			only = move
	return only


## Compare at most three fits. An alternative is impossible if it strands a
## square or tile immediately or after a short chain of forced placements.
func _supported_fit(free: int, required: int, moves: Array[Move]) -> Move:
	var options: Array[Move] = []
	for move in moves:
		if (1 << required) & move.cover:
			options.append(move)
			if options.size() > 3:
				return null
	var only: Move
	for move in options:
		if _cancel.is_valid() and _cancel.call():
			return null
		if _has_support(free, move, moves, 2):
			if only:
				return null
			only = move
	return only


func _has_support(free: int, move: Move, pool: Array[Move], depth: int) -> bool:
	var remaining := free ^ move.cover
	if not remaining:
		return true
	if not _even_islands(remaining & BOARD_BITS):
		return false
	_put(move)
	var moves := _legal(remaining, pool)
	var supported := 0
	for other in moves:
		supported |= other.cover
	var possible := supported == remaining
	if possible and depth > 0:
		var forced := _forced(_fewest(remaining, moves), moves)
		if forced:
			possible = _has_support(remaining, forced, moves, depth - 1)
	_remove(move)
	return possible
