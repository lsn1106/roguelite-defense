extends Control
## Run status, XP bar, next-segment preview, per-muzzle targeting rows, debug key help,
## merge flashes, pause and end panels.

signal targeting_cycle_requested(muzzle_index: int, direction: int)
signal prefer_cycle_requested(muzzle_index: int, direction: int)

const FLASH_SECONDS := 1.5
const DANGER_RATIO := 0.8
const XP_BAR_RECT := Rect2(440, 14, 400, 14)
const TOWER_PANEL_POS := Vector2(16, 165)  # left column, clear of the orbit and of chests below it
const MUZZLE_LABEL_WIDTH := 216.0
const AXIS_BUTTON_SIZE := Vector2(105, 24)
const MUZZLE_FONT_SIZE := 13
const PICKS_POS := Vector2(1050, 60)
const FLASH_Y := 70.0
const HELP_TEXT := "총구 타겟/우선 버튼 좌/우클릭 변경 · P/Space 일시정지 · Q/W/E 속도 ×1/×2/×4 · D 커버 구간 · R 재시작 · F5 config 리로드"

var _info: Label
var _xp_bar: ProgressBar
var _xp_label: Label
var _preview: Label
var _picks: Label
var _flash: Label
var _pause: Control
var _end: Label
var _flash_left := 0.0
var _tower_panel: VBoxContainer
var _tower_panel_key := ""


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_info = _make_label(Vector2(16, 12), 18)
	_xp_bar = ProgressBar.new()
	_xp_bar.position = XP_BAR_RECT.position
	_xp_bar.size = XP_BAR_RECT.size
	_xp_bar.max_value = 1.0
	_xp_bar.show_percentage = false
	_xp_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_xp_bar)
	_xp_bar.custom_minimum_size = XP_BAR_RECT.size
	_xp_label = _make_label(XP_BAR_RECT.position + Vector2(0, XP_BAR_RECT.size.y + 16), 14)
	_preview = _make_label(Vector2(880, 12), 16)
	_preview.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	var help := _make_label(Vector2(16, 690), 14)
	help.text = HELP_TEXT
	help.modulate = Color(1, 1, 1, 0.5)
	_picks = _make_label(PICKS_POS, 14)
	_picks.modulate = Color(1, 1, 1, 0.8)
	_flash = _make_label(Vector2(0, FLASH_Y), 26)
	_flash.size = Vector2(get_viewport_rect().size.x if is_inside_tree() else 1280.0, 0)
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	_pause = _make_pause_overlay()
	_tower_panel = VBoxContainer.new()  # above the pause overlay so targeting can be changed while paused
	_tower_panel.position = TOWER_PANEL_POS
	_tower_panel.add_theme_constant_override("separation", 8)
	add_child(_tower_panel)
	_end = _make_label(Vector2(380, 260), 26)
	_end.hide()


func refresh(game: Node) -> void:
	if game.cfg.is_empty():
		return
	var cap := int(game.cfg.orbit_cap)
	var count: int = game.enemies.size()
	_info.text = "구간 %d/%d · 남은 %.1fs\n궤도 적 %d/%d\n속도 ×%.0f\n%s\n%s" % [
		game.segment + 1, game.plan.size(), game.segment_time_left(), count, cap, Engine.time_scale,
		_tower_line(game), _hero_line(game.run.hero),
	]
	_refresh_tower_panel(game)
	var danger := count >= cap * DANGER_RATIO
	_info.add_theme_color_override("font_color", Color(1, 0.4, 0.4) if danger else Color.WHITE)
	var progress: Dictionary = game.progress
	_xp_bar.value = XpTrack.ratio(progress, game.cfg.xp)
	_xp_label.text = "레벨 %d · XP %d/%d · %s" % [
		progress.level, progress.xp, XpTrack.xp_to_next(progress.level, game.cfg.xp), _muzzle_schedule(game),
	]
	_preview.text = CardText.preview_line(game.next_segment_preview(), game.next_segment_elites(), game.cfg.enemies)
	_picks.text = "획득 카드\n" + CardText.picks_summary(game.run, game.cfg)
	_flash_left -= get_process_delta_time()
	_flash.visible = _flash_left > 0.0


func flash(text: String) -> void:
	_flash.text = text
	_flash_left = FLASH_SECONDS


func show_pause(is_paused: bool) -> void:
	_pause.visible = is_paused


func show_end(text: String) -> void:
	_end.text = text
	_end.show()


func hide_end() -> void:
	_end.hide()


## "총구 2/4 · 다음 총구 레벨 7" (or "총구 최대").
func _muzzle_schedule(game: Node) -> String:
	var unlocks: Array = game.cfg.muzzle.unlock_levels
	var count: int = game.run.build.muzzles.size()
	var next := Progression.next_muzzle_level(game.progress.level, unlocks)
	if next < 0:
		return "총구 %d/%d (최대)" % [count, int(game.cfg.muzzle.max)]
	return "총구 %d/%d · 다음 총구 레벨 %d" % [count, int(game.cfg.muzzle.max), next]


func _tower_line(game: Node) -> String:
	if not game.run.tower_ready:
		return "%s · 설치까지 %.0fs (구간 %d 시작)" % [
			game.tower_cfg().name, game.tower_install_time_left(), int(game.cfg.tower_install_segment) + 1,
		]
	var stats := TowerBuild.stats(game.run.build, game.tower_cfg())
	return "%s · 피해 %.1f · 간격 %.2fs · 사거리 %d (%d%%)" % [
		game.tower_cfg().name, stats.damage, stats.interval, stats.range,
		roundi(game.orbit.coverage_ratio(stats.range) * 100.0),
	]


func _hero_line(hero: Dictionary) -> String:
	return "영웅 · 피해 %.1f · 반경 %d · 주기 %.2fs" % [hero.damage, hero.radius, hero.interval]


func _refresh_tower_panel(game: Node) -> void:
	var key := str(game.run.build) + str(game.run.tower_ready)
	if key == _tower_panel_key:
		return
	_tower_panel_key = key
	for child in _tower_panel.get_children():
		child.queue_free()
	if not game.run.tower_ready:
		return
	for i in game.run.build.muzzles.size():
		_tower_panel.add_child(_make_muzzle_button(game, i))


## Two lines per muzzle: abilities + stats label, then targeting-mode and preferred-type buttons.
func _make_muzzle_button(game: Node, index: int) -> Control:
	var muzzle: Dictionary = game.run.build.muzzles[index]
	var color := TowerSystem.muzzle_color(muzzle, game.tower_cfg(), game.cfg.abilities)
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	var label := Label.new()
	label.custom_minimum_size = Vector2(MUZZLE_LABEL_WIDTH, 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = "총구%d %s %s" % [
		index + 1, CardText.ability_tags(muzzle, game.cfg), CardText.muzzle_stats_text(game.run.build, index, game.cfg),
	]
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
	block.add_child(label)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	var prefer_name: String = "전체" if muzzle.prefer == TowerBuild.ANY_TYPE else game.cfg.enemies[muzzle.prefer].name
	buttons.add_child(_make_axis_button("타겟: " + Targeting.label(muzzle.targeting), color, targeting_cycle_requested, index))
	buttons.add_child(_make_axis_button("우선: " + prefer_name, color, prefer_cycle_requested, index))
	block.add_child(buttons)
	return block


func _make_axis_button(text: String, color: Color, cycle: Signal, index: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = AXIS_BUTTON_SIZE
	button.focus_mode = FOCUS_NONE
	button.text = text
	button.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color.lightened(0.3))
	button.gui_input.connect(_on_axis_button_input.bind(cycle, index))
	return button


func _on_axis_button_input(event: InputEvent, cycle: Signal, index: int) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		cycle.emit(index, 1)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		cycle.emit(index, -1)


func _make_label(at: Vector2, size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.add_theme_font_size_override("font_size", size)
	add_child(label)
	return label


func _make_pause_overlay() -> Control:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.set_anchors_preset(PRESET_FULL_RECT)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var label := Label.new()
	label.text = "일시정지\nP / Space / Esc 로 재개"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	center.add_child(label)
	overlay.hide()
	add_child(overlay)
	return overlay
