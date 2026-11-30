extends PanelContainer
## Popup with every tower's tally this run (hp removed, kills, DPS since it was granted) and its targeting
## and preferred-type buttons (left/right click cycles). Opened with T or the HUD button; works while paused.

signal targeting_cycle_requested(muzzle_index: int, direction: int)
signal prefer_cycle_requested(muzzle_index: int, direction: int)

const PANEL_POS := Vector2(272, 120)
const COLUMNS := ["타워", "준 피해", "잡은 적", "DPS", "타겟", "우선"]
const FONT_SIZE := 14
const AXIS_BUTTON_SIZE := Vector2(110, 26)
const TITLE := "타워 현황 — T로 닫기 · 타겟/우선 버튼 좌/우클릭으로 변경"

var _grid: GridContainer
var _stat_labels: Array = []  # per tower: [damage, kills, dps] labels
var _rows_key := ""


func _init() -> void:
	position = PANEL_POS
	mouse_filter = MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var title := Label.new()
	title.text = TITLE
	title.add_theme_font_size_override("font_size", FONT_SIZE)
	box.add_child(title)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS.size()
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 4)
	box.add_child(_grid)
	hide()


func toggle() -> void:
	visible = not visible
	_rows_key = ""


func row_count() -> int:
	return _stat_labels.size()


func has_targeting_buttons() -> bool:
	return _grid.get_children().any(func(child): return child is Button)


func refresh(game: Node) -> void:
	if not visible or game.stage_run == null:
		return
	var run: StageRun = game.stage_run
	var muzzles: Array = run.loadout.build.muzzles
	var key := str(muzzles.map(func(m): return [m.get("id"), m.get("level"), m.get("tech"), m.targeting, m.prefer]))
	if key != _rows_key:
		_rows_key = key
		_rebuild(run)
	var stats := run.tower_stats()
	for i in mini(stats.size(), _stat_labels.size()):
		_stat_labels[i][0].text = "%d" % roundi(stats[i].damage)
		_stat_labels[i][1].text = "%d" % stats[i].kills
		_stat_labels[i][2].text = "%.1f" % stats[i].dps


func _rebuild(run: StageRun) -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_stat_labels = []
	for header in COLUMNS:
		_grid.add_child(_label(header, Color(1, 1, 1, 0.6)))
	var muzzles: Array = run.loadout.build.muzzles
	for i in muzzles.size():
		var muzzle: Dictionary = muzzles[i]
		var color := TowerSystem.muzzle_color(muzzle, run.tower_cfg(), run.cfg.abilities)
		_grid.add_child(_label("%d. %s" % [i + 1, _tower_name(muzzle)], color))
		var labels := [_label("0", Color.WHITE), _label("0", Color.WHITE), _label("0", Color.WHITE)]
		for label in labels:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_grid.add_child(label)
		_stat_labels.append(labels)
		if str(muzzle.get("attack", "shot")) in ["none", "melee"] or "sticky" in muzzle.abilities:  # these never pick a target
			_grid.add_child(_label("—", color))
			_grid.add_child(_label("—", color))
			continue
		var prefer: String = "전체" if muzzle.prefer.is_empty() else ">".join(muzzle.prefer.map(func(type): return run.cfg.enemies[type].name))
		_grid.add_child(_axis_button(Targeting.label(muzzle.targeting), color, targeting_cycle_requested, i))
		_grid.add_child(_axis_button(prefer, color, prefer_cycle_requested, i))


## "저격 Lv4" (tech name once picked), "총 Lv2".
func _tower_name(muzzle: Dictionary) -> String:
	var tech := str(muzzle.get("tech", ""))
	var name: String = muzzle.techs[tech].name if tech != "" else str(muzzle.get("name", "타워"))
	return "%s Lv%d" % [name, int(muzzle.get("level", 1))]


func _label(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	label.add_theme_color_override("font_color", color)
	return label


func _axis_button(text: String, color: Color, cycle: Signal, index: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = AXIS_BUTTON_SIZE
	button.focus_mode = FOCUS_NONE
	button.text = text
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.add_theme_color_override("font_color", color)
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				cycle.emit(index, 1)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				cycle.emit(index, -1))
	return button
