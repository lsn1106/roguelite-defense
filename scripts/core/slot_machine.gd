class_name SlotMachine
extends RefCounted
## 3×3 slot machine. A grid is 9 symbols, row-major. A line wins when its 3 cells show the same symbol;
## the joker counts as any symbol, and a line of jokers pays a random tower symbol.
## Symbols outside `towers` (towers the stage does not hand out) still fill cells but never win.

const CELLS := 9
const LINES: Array[Array] = [
	[0, 1, 2], [3, 4, 5], [6, 7, 8],  # rows
	[0, 3, 6], [1, 4, 7], [2, 5, 8],  # columns
	[0, 4, 8], [2, 4, 6],  # diagonals
]


## Draws every cell from `weights` ({symbol: weight}).
## Reel symbol weights from config.slot: every tower kind's `weight` and the joker's.
static func reel_weights(slot_cfg: Dictionary) -> Dictionary:
	var weights := {}
	for kind in slot_cfg.towers:
		weights[kind] = float(slot_cfg.towers[kind].weight)
	weights[slot_cfg.joker] = float(slot_cfg.joker_weight)
	return weights


static func spin(weights: Dictionary, rng: RandomNumberGenerator) -> Array[String]:
	var grid: Array[String] = []
	for i in CELLS:
		grid.append(_draw(weights, rng))
	return grid


## Moves `column` down one cell: its bottom symbol drops out and a new one is drawn on top.
static func nudge(grid: Array, column: int, weights: Dictionary, rng: RandomNumberGenerator) -> Array[String]:
	return nudged(grid, column, _draw(weights, rng))


## The grid after nudging `column` with `top` as its new top symbol.
static func nudged(grid: Array, column: int, top: String) -> Array[String]:
	var result: Array[String] = []
	result.assign(grid)
	result[column + 6] = grid[column + 3]
	result[column + 3] = grid[column]
	result[column] = top
	return result


static func _draw(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var symbols: Array = weights.keys()
	var odds := PackedFloat32Array(symbols.map(func(s): return float(weights[s])))
	return str(symbols[rng.rand_weighted(odds)])


## Every tower won, as {line: index into LINES, symbol}: one per winning line of `towers` (the symbols that
## can win), and one of every tower for a line of jokers.
static func winning_lines(grid: Array, joker: String, towers: Array) -> Array[Dictionary]:
	var wins: Array[Dictionary] = []
	for index in LINES.size():
		var symbol := _line_symbol(LINES[index].map(func(cell): return grid[cell]), joker)
		if symbol == joker:
			for tower in towers:
				wins.append({"line": index, "symbol": tower})
		elif symbol in towers:
			wins.append({"line": index, "symbol": symbol})
	return wins


## The symbol a line pays, the joker for a line of jokers, or "" when it does not win.
static func _line_symbol(cells: Array, joker: String) -> String:
	var symbol := joker
	for cell: String in cells:
		if cell == joker:
			continue
		if symbol != joker and cell != symbol:
			return ""
		symbol = cell
	return symbol
