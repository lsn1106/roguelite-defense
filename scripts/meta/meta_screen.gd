extends Control
## 성도 screen: shards and records, the node graph (owned nodes and their neighbours; the debug reveal
## toggle shows every node), and one launch button per stage.
## Debug edit mode: every node shows; press selects, dragging moves, shift-press links/unlinks the selected
## node, double-press on an empty cell adds a node, Cmd+Backspace removes it, the panel edits its fields. Edits go
## out as tree_edited; the app keeps the tree and saves it on tree_save_requested.

signal node_pressed(node_id: String)
signal launch_requested(stage: int)
signal reset_requested
signal debug_shards_requested
signal tree_edited(tree: Dictionary)
signal tree_save_requested

const BACKGROUND := Color(0.08, 0.09, 0.14)
const AFFORDABLE := Color(1.0, 0.9, 0.5)
const MAXED := Color(0.5, 0.9, 0.6)
const LOCKED := Color(0.6, 0.6, 0.65)
const HIDDEN := Color(0.4, 0.4, 0.45)
const NODE_SIZE := Vector2(124, 58)
const CELL := Vector2(150, 100)
const GRAPH_RECT := Rect2(40, 90, 1200, 500)
const LINE_OWNED := Color(0.55, 0.75, 0.95)
const LINE_OPEN := Color(0.35, 0.37, 0.45)
const LINE_WIDTH := 3.0
const LINK_BEND := 0.9  # sideways bulge of a bent link, in cell heights
const BEND_STEPS := 16
const NODE_FILL := Color(0.11, 0.12, 0.18)
const NODE_BORDER := 2
const STAGE_SIZE := Vector2(250, 64)
const STAGES_POS := Vector2(40, 600)
const GAP := 14
const RESET_POS := Vector2(1080, 20)
const RESET_SIZE := Vector2(160, 40)
const RESET_TEXT := "진행 초기화"
const RESET_ARMED_TEXT := "한 번 더 누르면 초기화"
const DANGER := Color(1.0, 0.45, 0.4)
const DEBUG_SHARDS_POS := Vector2(1080, 70)
const DEBUG_REVEAL_POS := Vector2(910, 70)
const REVEAL_TEXT := "[디버그] 전체 노드 보기"
const HIDE_TEXT := "[디버그] 숨김 노드 가리기"
const DEBUG_EDIT_POS := Vector2(740, 70)
const EDIT_TEXT := "[디버그] 편집 모드"
const EDIT_DONE_TEXT := "[디버그] 편집 끝내기"
const SAVE_POS := Vector2(740, 20)
const SELECTED := Color(1, 1, 1)
const SELECTED_BORDER := 4
const PANEL_POS := Vector2(320, 610)
const EDIT_HINT_POS := Vector2(320, 582)
const EDIT_HINT := "클릭 선택 · 드래그 이동 · Shift+클릭 연결/해제 · 빈 칸 더블클릭 추가 · Cmd+Backspace 삭제 · 저장 전엔 json에 반영 안 됨"
const NodePanel := preload("res://scripts/meta/meta_node_panel.gd")

var _header: Label
var _error: Label
var _graph: Control
var _reveal: Button
var _is_revealed := false
var _shown: Array = []
var _links: Array = []  # [from: Vector2, to: Vector2, color: Color, is_hidden: bool], drawn under the node buttons
var _last := {}  # refresh arguments, kept for the reveal toggle
var _stages: HBoxContainer
var _edit: Button
var _save: Button
var _panel: HBoxContainer
var _edit_hint: Label
var _is_editing := false
var _selected := ""
var _drag_from := ""  # node id pressed in edit mode, moved on release
var _origin := Vector2.ZERO  # graph layout of the last refresh: where cell (0, 0) lands, and the cell size
var _cell := CELL
var _reset: Button
var _default_stage := 0


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_preset(PRESET_FULL_RECT)
	add_child(background)
	_header = _make_label(Vector2(40, 20), 22)
	_error = _make_label(Vector2(40, 685), 16)
	_error.add_theme_color_override("font_color", Color(1, 0.4, 0.4))
	_graph = Control.new()
	_graph.position = GRAPH_RECT.position
	_graph.size = GRAPH_RECT.size
	_graph.draw.connect(_draw_links)
	add_child(_graph)
	_stages = _make_row(STAGES_POS)
	_reset = _make_button(RESET_TEXT, RESET_SIZE, LOCKED)
	_reset.position = RESET_POS
	_reset.pressed.connect(func(): reset_requested.emit())
	add_child(_reset)
	if OS.is_debug_build():
		var shards := _make_button("[디버그] 별가루 +100", RESET_SIZE, LOCKED)
		shards.position = DEBUG_SHARDS_POS
		shards.pressed.connect(func(): debug_shards_requested.emit())
		add_child(shards)
		_reveal = _make_button(REVEAL_TEXT, RESET_SIZE, LOCKED)
		_reveal.position = DEBUG_REVEAL_POS
		_reveal.pressed.connect(toggle_reveal)
		add_child(_reveal)
		_add_edit_controls()


func refresh(meta: Dictionary, tree: Dictionary, stages: Array) -> void:
	_last = {"meta": meta, "tree": tree, "stages": stages}
	_clear(_graph)
	_clear(_stages)
	_shown = []
	_links = []
	_graph.queue_redraw()
	if tree.is_empty():
		_header.text = "성도 데이터(meta_tree.json)를 읽지 못했습니다 — 콘솔 확인"
		return
	var unlocked := MetaState.unlocked_stages(meta, stages.size())
	_default_stage = unlocked - 1
	_header.text = "성도  ·  별가루 %d\n런 %d회 · 스테이지 %d/%d 개방 · Enter: 스테이지 %d 출격" % [
		int(meta.shards), int(meta.runs), unlocked, stages.size(), _default_stage + 1,
	]
	_build_graph(meta, tree)
	if _panel != null:
		_panel.visible = _is_editing
		_edit_hint.visible = _is_editing
		_panel.show_node(MetaTree.node(tree, _selected))
	for i in stages.size():
		_stages.add_child(_make_stage_button(i, stages[i], meta, i < unlocked))


## Ids of the nodes on screen.
func shown_node_ids() -> Array:
	return _shown.duplicate()


## Debug: shows every node, hidden ones dimmed, or back to owned nodes and their neighbours.
func toggle_reveal() -> void:
	_is_revealed = not _is_revealed
	if _reveal != null:
		_reveal.text = HIDE_TEXT if _is_revealed else REVEAL_TEXT
	_rerender()


## Armed = the next reset press wipes progress.
func show_reset_armed(is_armed: bool) -> void:
	_reset.text = RESET_ARMED_TEXT if is_armed else RESET_TEXT
	_reset.add_theme_color_override("font_color", DANGER if is_armed else LOCKED)


func show_error(text: String) -> void:
	_error.text = text


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if _is_editing and event.keycode == KEY_BACKSPACE and event.meta_pressed:
		get_viewport().set_input_as_handled()
		delete_selected()
	elif not _is_editing and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		launch_requested.emit(_default_stage)


func _build_graph(meta: Dictionary, tree: Dictionary) -> void:
	_shown = tree.nodes.filter(func(n): return _is_revealed or _is_editing or MetaTree.is_visible(meta, tree, n.id)).map(func(n): return n.id)
	var cells := {}  # every node, so positions stay put as nodes are revealed
	for entry in tree.nodes:
		cells[entry.id] = Vector2(float(entry.pos[0]), float(entry.pos[1]))
	var cell := _cell_size(cells.values())
	var origin := _graph_origin(cells.values(), cell)
	_origin = origin
	_cell = cell
	for id in _shown:
		for other in MetaTree.neighbors(tree, id):
			if _shown.has(other) and str(id) < str(other):
				var is_owned_link := MetaTree.is_owned(meta, tree, id) and MetaTree.is_owned(meta, tree, other)
				var is_hidden := MetaTreeEdit.is_hidden_link(tree, id, other)
				_links.append([origin + cells[id] * cell, origin + cells[other] * cell, LINE_OWNED if is_owned_link else LINE_OPEN, is_hidden])
	for id in _shown:
		var button := _make_node_button(MetaTree.node(tree, id), meta, tree)
		button.position = origin + cells[id] * cell - NODE_SIZE / 2.0
		_graph.add_child(button)
	_graph.queue_redraw()


## CELL, shrunk on an axis when the cells would not fit the graph area.
func _cell_size(cells: Array) -> Vector2:
	var span := _span(cells)
	var room := GRAPH_RECT.size - NODE_SIZE
	return Vector2(minf(CELL.x, room.x / maxf(span.size.x, 1.0)), minf(CELL.y, room.y / maxf(span.size.y, 1.0)))


## Where cell (0, 0) lands so the cells sit centred in the graph area.
func _graph_origin(cells: Array, cell: Vector2) -> Vector2:
	var span := _span(cells)
	return GRAPH_RECT.size / 2.0 - span.get_center() * cell


func _span(cells: Array) -> Rect2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for c in cells:
		low = low.min(c)
		high = high.max(c)
	return Rect2(low, high - low)


## A link that would pass behind another node bends around it instead.
func _draw_links() -> void:
	for link in _links:
		if link[3]:
			_graph.draw_polyline(_bend(link[0], link[1]), link[2], LINE_WIDTH)
		else:
			_graph.draw_line(link[0], link[1], link[2], LINE_WIDTH)


## Points of a quadratic curve from `a` to `b` bulging sideways by LINK_BEND of the cell height.
func _bend(a: Vector2, b: Vector2) -> PackedVector2Array:
	var control := (a + b) / 2.0 + (b - a).orthogonal().normalized() * _cell.y * LINK_BEND
	var points := PackedVector2Array()
	for i in BEND_STEPS + 1:
		var u := float(i) / BEND_STEPS
		points.append(a.lerp(control, u).lerp(control.lerp(b, u), u))
	return points


func _make_node_button(entry: Dictionary, meta: Dictionary, tree: Dictionary) -> Button:
	var is_owned := MetaTree.is_owned(meta, tree, entry.id)
	var can_buy := MetaTree.can_buy(meta, tree, entry.id)
	var can_refund := MetaTree.can_refund(meta, tree, entry.id)
	var status := "비용 %d" % MetaTree.cost(tree, entry.id)
	if entry.id == tree.root:
		status = "시작"
	elif is_owned:
		status = "환불 +%d" % MetaTree.cost(tree, entry.id) if can_refund else "보유"
	elif not MetaTree.is_stage_met(meta, tree, entry.id):
		status = "스테이지 %d 클리어 필요" % int(entry.clear_stage)
	elif not MetaTree.is_available(meta, tree, entry.id):
		status = "잠김"
	var color := MAXED if is_owned else (AFFORDABLE if can_buy else (LOCKED if MetaTree.is_available(meta, tree, entry.id) else HIDDEN))
	var effect := MetaTree.effect_text(entry)
	var button := _make_button("%s%s\n%s" % [entry.name, "" if effect == "" else " " + effect, status], NODE_SIZE, color)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var box := StyleBoxFlat.new()  # opaque, so links stop at the box edge
	box.bg_color = NODE_FILL
	box.border_color = color
	box.set_border_width_all(NODE_BORDER)
	for state in ["normal", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, box)
	var hover: StyleBoxFlat = box.duplicate()
	hover.bg_color = NODE_FILL.lightened(0.15)
	button.add_theme_stylebox_override("hover", hover)
	button.tooltip_text = entry.desc
	button.disabled = not (can_buy or can_refund)
	button.pressed.connect(func(): node_pressed.emit(entry.id))
	if _is_editing:  # the graph takes the clicks; the id helps when editing the json by hand
		button.text = "%s%s\n%s" % [entry.name, "" if effect == "" else " " + effect, entry.id]
		button.mouse_filter = MOUSE_FILTER_IGNORE
		if entry.id == _selected:
			box.border_color = SELECTED
			box.set_border_width_all(SELECTED_BORDER)
	return button


func is_editing() -> bool:
	return _is_editing


func selected_id() -> String:
	return _selected


## Debug: enters or leaves edit mode (every node shown, presses edit instead of buying).
func toggle_edit() -> void:
	_is_editing = not _is_editing
	_selected = ""
	_drag_from = ""
	if _edit != null:
		_edit.text = EDIT_DONE_TEXT if _is_editing else EDIT_TEXT
		_save.visible = _is_editing
	_rerender()


## Edit mode press on `at`: shift links/unlinks the selected node, double on an empty cell adds a node,
## otherwise selects the node there (and starts dragging it) or clears the selection.
func edit_press(at: Vector2i, is_shift: bool, is_double: bool) -> void:
	var tree: Dictionary = _last.tree
	var hit := MetaTreeEdit.node_at(tree, at)
	if is_shift and hit != "" and _selected != "":
		tree_edited.emit(MetaTreeEdit.toggle_link(tree, _selected, hit))
		return
	if is_double and hit == "":
		var added := MetaTreeEdit.add_node(tree, at)
		_selected = added.id
		tree_edited.emit(added.tree)
		return
	_selected = hit
	_drag_from = hit
	_rerender()


## Edit mode release on `at`: drops a dragged node there when the cell is empty.
func edit_release(at: Vector2i) -> void:
	var from := _drag_from
	_drag_from = ""
	if from != "" and MetaTreeEdit.node_at(_last.tree, at) == "":
		tree_edited.emit(MetaTreeEdit.move(_last.tree, from, at))


## Applies panel fields to the selected node; refuses an effect aimed at a config path that doesn't exist.
func apply_fields(fields: Dictionary) -> void:
	if _selected == "":
		return
	var missing: Array = fields.get("effect", {}).get("paths", []).filter(func(path): return MetaTree.get_path_value(Config.data, path) == null)
	if not missing.is_empty():
		show_error("config에 없는 경로: %s" % ", ".join(missing))
		return
	show_error("")
	tree_edited.emit(MetaTreeEdit.set_fields(_last.tree, _selected, fields))


func delete_selected() -> void:
	if _selected == "" or _selected == _last.tree.root:
		return
	var id := _selected
	_selected = ""
	tree_edited.emit(MetaTreeEdit.remove_node(_last.tree, id))


func _add_edit_controls() -> void:
	_edit = _make_button(EDIT_TEXT, RESET_SIZE, LOCKED)
	_edit.position = DEBUG_EDIT_POS
	_edit.pressed.connect(toggle_edit)
	add_child(_edit)
	_save = _make_button("[편집] json 저장", RESET_SIZE, AFFORDABLE)
	_save.position = SAVE_POS
	_save.visible = false
	_save.pressed.connect(func(): tree_save_requested.emit())
	add_child(_save)
	_panel = NodePanel.new()
	_panel.position = PANEL_POS
	_panel.visible = false
	_panel.applied.connect(apply_fields)
	add_child(_panel)
	_edit_hint = _make_label(EDIT_HINT_POS, 13)
	_edit_hint.text = EDIT_HINT
	_edit_hint.modulate = LOCKED
	_edit_hint.visible = false
	_graph.gui_input.connect(_on_graph_input)


func _on_graph_input(event: InputEvent) -> void:
	if not _is_editing or not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var at := Vector2i(((event.position - _origin) / _cell).round())
	if event.pressed:
		edit_press(at, event.shift_pressed, event.double_click)
	else:
		edit_release(at)


func _rerender() -> void:
	if not _last.is_empty():
		refresh(_last.meta, _last.tree, _last.stages)


func _make_stage_button(index: int, stage: Dictionary, meta: Dictionary, is_open: bool) -> Button:
	var status := "잠김 — 이전 스테이지 클리어 필요"
	if is_open:
		var clears := MetaState.clears(meta, index)
		var best := "클리어 %d회" % clears if clears > 0 else "최고 구간 %d/%d" % [MetaState.best_segment(meta, index), stage.segments.size()]
		status = "출격 · %s" % best
	var button := _make_button("%s\n%s" % [stage.name, status], STAGE_SIZE, AFFORDABLE if is_open else LOCKED)
	button.disabled = not is_open
	button.pressed.connect(func(): launch_requested.emit(index))
	return button


func _make_button(text: String, min_size: Vector2, color: Color) -> Button:
	var button := Button.new()
	button.custom_minimum_size = min_size
	button.focus_mode = FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = text
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_disabled_color", color)
	return button


func _make_row(at: Vector2) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.position = at
	row.add_theme_constant_override("separation", GAP)
	add_child(row)
	return row


func _clear(container: Node) -> void:
	for child in container.get_children():
		child.queue_free()


func _make_label(at: Vector2, size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.add_theme_font_size_override("font_size", size)
	add_child(label)
	return label
