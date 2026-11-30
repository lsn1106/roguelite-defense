extends Control
## Left column (20% of the screen): the 3×3 slot machine, nudge buttons under its columns, the spin
## button and the last result. Stays usable while the game is paused.
## Winning cells are lit; towers the stage does not hand out show as X. The tower list (HUD) sits below it.

signal spin_requested
signal nudge_requested(column: int)

const WIDTH := 256.0
const BACKGROUND := Color(0.11, 0.12, 0.17)
const CELL_SIZE := Vector2(72, 72)
const CELL_GAP := 6
const GRID_POS := Vector2(17, 74)
const CELL_IDLE := Color(0.2, 0.21, 0.27)
const CELL_LIT := Color(0.45, 0.4, 0.15)
const LOCKED_COLOR := Color(1.0, 0.45, 0.4)
const BLOCKED_TEXT := "X"
const BLOCKED_COLOR := Color(0.45, 0.45, 0.5)

var _status: Label
var _cells: Array[Label] = []
var _spin: Button
var _nudges: Array[Button] = []
var _result: Label
var _spin_key := ""


func _init() -> void:
	position = Vector2.ZERO
	size = Vector2(WIDTH, 720)
	mouse_filter = MOUSE_FILTER_IGNORE
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.size = Vector2(WIDTH, 720)
	background.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(background)
	_make_label("슬롯머신", Vector2(16, 10), 20)
	_status = _make_label("", Vector2(16, 42), 14)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.position = GRID_POS
	grid.add_theme_constant_override("h_separation", CELL_GAP)
	grid.add_theme_constant_override("v_separation", CELL_GAP)
	add_child(grid)
	for i in SlotMachine.CELLS:
		_cells.append(_make_cell(grid))
	var nudge_y := GRID_POS.y + CELL_SIZE.y * 3 + CELL_GAP * 2 + 6
	for column in 3:
		var nudge := Button.new()
		nudge.position = Vector2(GRID_POS.x + column * (CELL_SIZE.x + CELL_GAP), nudge_y)
		nudge.custom_minimum_size = Vector2(CELL_SIZE.x, 26)
		nudge.focus_mode = FOCUS_NONE
		nudge.text = "▼ %d" % (column + 1)
		nudge.tooltip_text = "넛지: 이 열을 한 칸 내림 (키 %d)" % (column + 1)
		nudge.pressed.connect(func(): nudge_requested.emit(column))
		add_child(nudge)
		_nudges.append(nudge)
	_spin = Button.new()
	_spin.position = Vector2(16, nudge_y + 36)
	_spin.custom_minimum_size = Vector2(WIDTH - 32, 40)
	_spin.focus_mode = FOCUS_NONE
	_spin.add_theme_font_size_override("font_size", 16)
	_spin.pressed.connect(func(): spin_requested.emit())
	add_child(_spin)
	_result = _make_label("", _spin.position + Vector2(0, 50), 14)
	_result.custom_minimum_size = Vector2(WIDTH - 32, 0)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func refresh(run: StageRun) -> void:
	var slot: Dictionary = run.cfg.slot
	var locked := run.is_slot_locked()
	_status.text = "타워 %d/%d · 넛지 적립 %d · 지금 %d%s" % [run.tower_count(), run.max_towers(), run.nudge_bank, run.nudges_usable(), " · 잠김 (융합 필요)" if locked else ""]
	for nudge in _nudges:
		nudge.disabled = not run.can_nudge()
	_status.add_theme_color_override("font_color", LOCKED_COLOR if locked else Color.WHITE)
	_spin.text = "스핀 (S) · 골드 %d" % run.spin_cost()
	_spin.disabled = not run.can_spin()
	var key := str(run.last_spin)
	if key == _spin_key:
		return
	_spin_key = key
	_show_spin(run.last_spin, slot, run.stage_towers())


func _show_spin(spin: Dictionary, slot: Dictionary, in_play: Array) -> void:
	var lit := {}
	for win in spin.get("wins", []):
		for cell in SlotMachine.LINES[win.line]:
			lit[cell] = true
	for i in _cells.size():
		var symbol: String = spin.grid[i] if spin.has("grid") else ""
		_paint_cell(_cells[i], symbol, slot, in_play, lit.has(i))
	if not spin.has("wins"):
		_result.text = "가로·세로·대각선 3칸 일치 = 당첨\n★ 조커 = 아무 심볼"
	elif spin.wins.is_empty():
		_result.text = "꽝"
	else:
		_result.text = "당첨 %d줄: %s" % [spin.wins.size(), ", ".join(spin.wins.map(func(w): return slot.towers[w.symbol].name))]


func _paint_cell(cell: Label, symbol: String, slot: Dictionary, in_play: Array, is_lit: bool) -> void:
	var is_joker := symbol == str(slot.joker)
	var is_blocked: bool = slot.towers.has(symbol) and not symbol in in_play
	var tower: Dictionary = slot.towers.get(symbol, {})
	if is_joker:
		cell.text = "★"
		cell.add_theme_color_override("font_color", Color.html(slot.joker_color))
	elif is_blocked:
		cell.text = BLOCKED_TEXT
		cell.add_theme_color_override("font_color", BLOCKED_COLOR)
	else:
		cell.text = str(tower.get("short", ""))
		cell.add_theme_color_override("font_color", Color.html(tower.get("color", "#ffffff")))
	(cell.get_child(0) as ColorRect).color = CELL_LIT if is_lit else CELL_IDLE


func _make_cell(grid: GridContainer) -> Label:
	var cell := Label.new()
	cell.custom_minimum_size = CELL_SIZE
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.add_theme_font_size_override("font_size", 30)
	var back := ColorRect.new()
	back.color = CELL_IDLE
	back.size = CELL_SIZE
	back.show_behind_parent = true
	back.mouse_filter = MOUSE_FILTER_IGNORE
	cell.add_child(back)
	grid.add_child(cell)
	return cell


func _make_label(text: String, at: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.position = at
	label.add_theme_font_size_override("font_size", font_size)
	add_child(label)
	return label
