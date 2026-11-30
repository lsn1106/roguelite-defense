extends Control
## 성도 screen: shards and records, one column of node buttons per branch, and one launch button per stage.

signal buy_requested(node_id: String)
signal launch_requested(stage: int)
signal reset_requested
signal debug_shards_requested

const BACKGROUND := Color(0.08, 0.09, 0.14)
const AFFORDABLE := Color(1.0, 0.9, 0.5)
const MAXED := Color(0.5, 0.9, 0.6)
const LOCKED := Color(0.6, 0.6, 0.65)
const NODE_SIZE := Vector2(220, 74)
const STAGE_SIZE := Vector2(250, 64)
const COLUMNS_POS := Vector2(40, 110)
const STAGES_POS := Vector2(40, 600)
const GAP := 14
const RESET_POS := Vector2(1080, 20)
const RESET_SIZE := Vector2(160, 40)
const RESET_TEXT := "진행 초기화"
const RESET_ARMED_TEXT := "한 번 더 누르면 초기화"
const DANGER := Color(1.0, 0.45, 0.4)
const DEBUG_SHARDS_POS := Vector2(1080, 70)

var _header: Label
var _error: Label
var _columns: HBoxContainer
var _stages: HBoxContainer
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
	_columns = _make_row(COLUMNS_POS)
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


func refresh(meta: Dictionary, tree: Dictionary, stages: Array) -> void:
	_clear(_columns)
	_clear(_stages)
	if tree.is_empty():
		_header.text = "성도 데이터(meta_tree.json)를 읽지 못했습니다 — 콘솔 확인"
		return
	var unlocked := MetaState.unlocked_stages(meta, stages.size())
	_default_stage = unlocked - 1
	_header.text = "성도  ·  별가루 %d\n런 %d회 · 스테이지 %d/%d 개방 · Enter: 스테이지 %d 출격" % [
		int(meta.shards), int(meta.runs), unlocked, stages.size(), _default_stage + 1,
	]
	for branch in tree.get("branches", []):
		_columns.add_child(_make_column(branch, meta, tree))
	for i in stages.size():
		_stages.add_child(_make_stage_button(i, stages[i], meta, i < unlocked))


## Armed = the next reset press wipes progress.
func show_reset_armed(is_armed: bool) -> void:
	_reset.text = RESET_ARMED_TEXT if is_armed else RESET_TEXT
	_reset.add_theme_color_override("font_color", DANGER if is_armed else LOCKED)


func show_error(text: String) -> void:
	_error.text = text


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		launch_requested.emit(_default_stage)


func _make_column(branch: String, meta: Dictionary, tree: Dictionary) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = branch
	title.add_theme_font_size_override("font_size", 18)
	column.add_child(title)
	for entry in tree.nodes:
		if entry.branch == branch:
			column.add_child(_make_node_button(entry, meta, tree))
	return column


func _make_node_button(entry: Dictionary, meta: Dictionary, tree: Dictionary) -> Button:
	var level := MetaState.level(meta, entry.id)
	var is_maxed := MetaTree.is_maxed(meta, entry)
	var price := "최대" if is_maxed else "비용 %d" % MetaTree.cost(entry, level)
	if not MetaTree.is_available(meta, tree, entry):
		price = "필요: %s" % MetaTree.node(tree, entry.requires).name
	var can_buy := MetaTree.can_buy(meta, tree, entry.id)
	var color := MAXED if is_maxed else (AFFORDABLE if can_buy else LOCKED)
	var next := MetaTree.next_effect(entry, level)
	var desc: String = entry.desc if next == "" else "%s · %s" % [entry.desc, next]
	var button := _make_button("%s  Lv %d/%d\n%s\n%s" % [entry.name, level, int(entry.max_level), desc, price], NODE_SIZE, color)
	button.disabled = not can_buy
	button.pressed.connect(func(): buy_requested.emit(entry.id))
	return button


func _make_stage_button(index: int, stage: Dictionary, meta: Dictionary, is_open: bool) -> Button:
	var status := "잠김 — 이전 스테이지 클리어 필요"
	if is_open:
		var clears := MetaState.clears(meta, index)
		var best := "클리어 %d회" % clears if clears > 0 else "최고 구간 %d/%d" % [MetaState.best_segment(meta, index), stage.segments.size()]
		status = "출격 · 보상 ×%s · %s" % [str(stage.reward_mult), best]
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
