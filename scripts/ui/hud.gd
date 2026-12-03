extends Control
## Run status, XP bar, next-segment preview, the tower list (left column, under the slot machine: level,
## fusion, tech), the tower stats popup (tallies, targeting), debug key help, flashes, pause and end panels.
## Debug builds add a row of "+tower" buttons (any kind, locked or not) and a "Lv+" button per tower.

signal targeting_cycle_requested(muzzle_index: int, direction: int)
signal prefer_cycle_requested(muzzle_index: int, direction: int)
signal fuse_requested(from: int, into: int)
signal tech_requested(muzzle_index: int, tech: String)
signal forfeit_requested
signal debug_tower_requested(kind: String)
signal debug_level_requested(muzzle_index: int)

const SlotPanel := preload("res://scripts/ui/slot_panel.gd")
const TowerStatsPanel := preload("res://scripts/ui/tower_stats_panel.gd")
const STATS_BUTTON_RECT := Rect2(272, 648, 150, 30)
const FORFEIT_BUTTON_RECT := Rect2(430, 648, 170, 30)
const FORFEIT_TEXT := "포기 (성도로)"
const FORFEIT_ARMED_TEXT := "한 번 더 누르면 포기"
const FLASH_SECONDS := 1.5
const DANGER_RATIO := 0.8
const XP_BAR_RECT := Rect2(440, 14, 400, 14)
const INFO_POS := Vector2(272, 12)  # right of the slot machine column
const TOWER_PANEL_POS := Vector2(16, 455)  # left column, under the slot machine
const TOWER_PANEL_BOTTOM := 712.0  # the list scrolls when its towers do not fit above this
const MUZZLE_LABEL_WIDTH := 216.0
const AXIS_BUTTON_SIZE := Vector2(105, 24)
const FUSE_BUTTON_SIZE := Vector2(60, 22)
const DEBUG_LEVEL_BUTTON_SIZE := Vector2(36, 22)
const DEBUG_ROW_POS := Vector2(610, 648)
const DEBUG_TOWER_BUTTON_SIZE := Vector2(40, 30)
const MUZZLE_FONT_SIZE := 13
const PICKS_POS := Vector2(1050, 60)
const FLASH_Y := 70.0
const HELP_TEXT := "S 스핀 · 1/2/3 넛지 · N 구간 스킵 · T 타워 현황(피해·타겟·우선) · P/Space 일시정지 · Q/W/E 속도 ×1/×2/×4 · D 커버 구간 · [디버그] [ / ] 구간 이동 · G 골드 +100 · K 적 전부 제거"
const DEBUG_HELP := " · R 재시작 · F5 config 리로드"  # disabled in meta runs so shards are never lost

var _info: Label
var _help: Label
var _xp_bar: ProgressBar
var _xp_label: Label
var _preview: Label
var _picks: Label
var _flash: Label
var _pause: Control
var _forfeit: Button
var _end: Label
var _flash_left := 0.0
var _tower_panel: VBoxContainer
var tower_scroll: ScrollContainer
var _tower_panel_key := ""
var _fuse_from := -1  # tower picked as fusion material, -1 when not fusing
var _debug_row: HBoxContainer  # debug builds: "+tower" buttons, built on the first refresh
var stats_panel: PanelContainer


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_info = _make_label(INFO_POS, 18)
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
	_help = _make_label(Vector2(INFO_POS.x, 690), 14)
	_help.modulate = Color(1, 1, 1, 0.5)
	_picks = _make_label(PICKS_POS, 14)
	_picks.modulate = Color(1, 1, 1, 0.8)
	_flash = _make_label(Vector2(0, FLASH_Y), 26)
	_flash.size = Vector2(get_viewport_rect().size.x if is_inside_tree() else 1280.0, 0)
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	_pause = _make_pause_overlay()
	tower_scroll = ScrollContainer.new()  # above the pause overlay so towers can be changed while paused
	tower_scroll.position = TOWER_PANEL_POS
	tower_scroll.size = Vector2(SlotPanel.WIDTH - TOWER_PANEL_POS.x, TOWER_PANEL_BOTTOM - TOWER_PANEL_POS.y)
	tower_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(tower_scroll)
	_tower_panel = VBoxContainer.new()
	_tower_panel.add_theme_constant_override("separation", 8)
	tower_scroll.add_child(_tower_panel)
	var stats_button := Button.new()
	stats_button.text = "타워 현황 (T)"
	stats_button.position = STATS_BUTTON_RECT.position
	stats_button.size = STATS_BUTTON_RECT.size
	stats_button.focus_mode = FOCUS_NONE
	stats_button.pressed.connect(toggle_stats)
	add_child(stats_button)
	_forfeit = Button.new()
	_forfeit.position = FORFEIT_BUTTON_RECT.position
	_forfeit.size = FORFEIT_BUTTON_RECT.size
	_forfeit.focus_mode = FOCUS_NONE
	_forfeit.pressed.connect(func(): forfeit_requested.emit())
	add_child(_forfeit)  # above the pause overlay so it works while paused
	stats_panel = TowerStatsPanel.new()  # above the pause overlay so it works while paused
	stats_panel.targeting_cycle_requested.connect(func(i, direction): targeting_cycle_requested.emit(i, direction))
	stats_panel.prefer_cycle_requested.connect(func(i, direction): prefer_cycle_requested.emit(i, direction))
	add_child(stats_panel)
	_end = _make_label(Vector2(380, 260), 26)
	_end.hide()


func refresh(game: Node) -> void:
	if game.stage_run == null:
		return
	var cap := int(game.stage_run.cfg.orbit_cap)
	var count: int = game.stage_run.swarm.size()
	_info.text = "%s\n궤도 적 %d/%d · 골드 %d · 별가루 %d\n속도 ×%.0f\n%s\n%s" % [
		_segment_label(game), count, cap, floori(game.stage_run.harvest.gold), floori(game.stage_run.harvest.shards), Engine.time_scale,
		_tower_line(game), _hero_line(game.stage_run.loadout.hero) if game.stage_run.is_hero_enabled() else "",
	]
	_refresh_tower_panel(game)
	_ensure_debug_row(game)
	stats_panel.refresh(game)
	_help.text = HELP_TEXT if game.is_meta_run else HELP_TEXT + DEBUG_HELP
	_forfeit.visible = game.is_meta_run and not game.stage_run.is_over()
	_forfeit.text = FORFEIT_ARMED_TEXT if game.is_forfeit_armed() else FORFEIT_TEXT
	var danger := count >= cap * DANGER_RATIO
	_info.add_theme_color_override("font_color", Color(1, 0.4, 0.4) if danger else Color.WHITE)
	var has_cards: bool = game.stage_run.cfg.cards_enabled
	_xp_bar.visible = has_cards
	_xp_label.visible = has_cards
	_picks.visible = has_cards
	if has_cards:
		var progress: Dictionary = game.stage_run.progress
		_xp_bar.value = XpTrack.ratio(progress, game.stage_run.cfg.xp)
		_xp_label.text = "레벨 %d · XP %d/%d · %s" % [
			progress.level, progress.xp, XpTrack.xp_to_next(progress.level, game.stage_run.cfg.xp), _muzzle_schedule(game),
		]
		_picks.text = "획득 카드\n" + CardText.picks_summary(game.stage_run.loadout, game.stage_run.cfg)
	_preview.text = CardText.preview_line(game.stage_run.next_segment_preview(), game.stage_run.cfg.enemies)
	_flash_left -= get_process_delta_time()
	_flash.visible = _flash_left > 0.0


func flash(text: String) -> void:
	_flash.text = text
	_flash_left = FLASH_SECONDS


func toggle_stats() -> void:
	stats_panel.toggle()


func show_pause(is_paused: bool) -> void:
	_pause.visible = is_paused


func show_end(text: String) -> void:
	_end.text = text
	_end.show()


func hide_end() -> void:
	_end.hide()


## "1. 외곽 궤도 · 구간 3/6 · 남은 4.2s", or the remaining enemy count once spawning is over,
## plus the clear time limit once the last segment has spawned everything.
func _segment_label(game: Node) -> String:
	var r: StageRun = game.stage_run
	var head := "%s · 구간 %d/%d" % [r.stage_info().name, r.segment + 1, r.plan.size()]
	var text := head + (" · 남은 적 %d 처치" % r.swarm.size() if r.is_final_sweep() else " · 남은 %.1fs" % r.segment_time_left())
	if r.sweep_time_left() < INF:
		text += " · 제한 %ds" % ceili(r.sweep_time_left())
	if r.can_skip():
		text += " · N 스킵"
	return text


## "총구 2/4 · 다음 총구 레벨 7" (or "총구 최대").
func _muzzle_schedule(game: Node) -> String:
	var unlocks: Array = game.stage_run.cfg.muzzle.unlock_levels
	var count: int = game.stage_run.loadout.build.muzzles.size()
	var next := Progression.next_muzzle_level(game.stage_run.progress.level, unlocks)
	if next < 0:
		return "총구 %d/%d (최대)" % [count, int(game.stage_run.cfg.muzzle.max)]
	return "총구 %d/%d · 다음 총구 레벨 %d" % [count, int(game.stage_run.cfg.muzzle.max), next]


func _tower_line(game: Node) -> String:
	if not game.stage_run.loadout.tower_ready:
		return "타워 없음 — 골드로 슬롯 스핀 (S)"
	return "타워 %d개 (사거리·상태는 왼쪽 목록)" % game.stage_run.tower_count()


func _hero_line(hero: Dictionary) -> String:
	return "영웅 · 피해 %.1f · 반경 %d · 주기 %.2fs" % [hero.damage, hero.radius, hero.interval]


func _refresh_tower_panel(game: Node) -> void:
	if _fuse_from >= game.stage_run.tower_count():
		_fuse_from = -1
	var key := str(game.stage_run.loadout.build) + str(game.stage_run.loadout.tower_ready) + str(_fuse_from)
	if key == _tower_panel_key:
		return
	_tower_panel_key = key
	for child in _tower_panel.get_children():
		child.queue_free()
	if not game.stage_run.loadout.tower_ready:
		return
	for i in game.stage_run.loadout.build.muzzles.size():
		_tower_panel.add_child(_make_muzzle_button(game, i))


## Debug builds: one "+" button per tower kind (config order) that adds that tower.
func _ensure_debug_row(game: Node) -> void:
	if _debug_row != null or not OS.is_debug_build():
		return
	_debug_row = HBoxContainer.new()
	_debug_row.position = DEBUG_ROW_POS
	_debug_row.add_theme_constant_override("separation", 4)
	var towers: Dictionary = game.stage_run.cfg.slot.towers
	for kind: String in towers:
		var button := Button.new()
		button.custom_minimum_size = DEBUG_TOWER_BUTTON_SIZE
		button.focus_mode = FOCUS_NONE
		button.text = "+" + str(towers[kind].short)
		button.tooltip_text = "[디버그] %s 추가" % towers[kind].name
		button.pressed.connect(func(): debug_tower_requested.emit(kind))
		_debug_row.add_child(button)
	add_child(_debug_row)  # above the pause overlay so it works while paused


## Per muzzle: name, level and stats with a fusion button, and the tech choices while the tower waits for
## one (targeting lives in the stats popup).
func _make_muzzle_button(game: Node, index: int) -> Control:
	var muzzle: Dictionary = game.stage_run.loadout.build.muzzles[index]
	var color := TowerSystem.muzzle_color(muzzle, game.stage_run.tower_cfg(), game.stage_run.cfg.abilities)
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var title: String = muzzle.name if muzzle.has("name") else "총구%d %s" % [index + 1, CardText.ability_tags(muzzle, game.stage_run.cfg)]
	var debug_width := DEBUG_LEVEL_BUTTON_SIZE.x + 6 if OS.is_debug_build() else 0.0
	label.custom_minimum_size = Vector2(MUZZLE_LABEL_WIDTH - FUSE_BUTTON_SIZE.x - 6 - debug_width, 0)
	label.text = "%d. %s%s %s" % [index + 1, title, _level_text(game, muzzle), _tower_stats_text(game, index, muzzle)]
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(label)
	if muzzle.has("level"):
		head.add_child(_make_fuse_button(game, index))
		if OS.is_debug_build():
			head.add_child(_make_debug_level_button(game, muzzle, index))
	block.add_child(head)
	if game.stage_run.needs_tech(index):
		block.add_child(_make_tech_choices(muzzle, index))
	return block


## " Lv2 (1/3)", " Lv3 산탄 (3/6)", " Lv5 MAX"; empty for muzzles without fusion state.
func _level_text(game: Node, muzzle: Dictionary) -> String:
	if not muzzle.has("level"):
		return ""
	var levels: Array = game.stage_run.cfg.slot.fusion.xp_levels
	var level := int(muzzle.level)
	var tech := " " + str(muzzle.techs[muzzle.tech].name) if str(muzzle.tech) != "" else ""
	var progress := "MAX" if level >= TowerFusion.max_level(levels) else "(%d/%d)" % [int(muzzle.xp), int(levels[level - 1])]
	return " Lv%d%s %s" % [level, tech, progress]


## "융합" picks this tower as material; then the other towers' button fuses into them ("여기로").
func _make_fuse_button(game: Node, index: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = FUSE_BUTTON_SIZE
	button.focus_mode = FOCUS_NONE
	button.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
	if _fuse_from < 0:
		button.text = "융합"
		button.tooltip_text = "이 타워를 재료로 다른 타워에 합친다"
		button.disabled = game.stage_run.tower_count() < 2
		button.pressed.connect(func(): _fuse_from = index)
	elif _fuse_from == index:
		button.text = "취소"
		button.pressed.connect(func(): _fuse_from = -1)
	else:
		var from := _fuse_from
		button.text = "여기로"
		button.tooltip_text = "%d번 타워를 이 타워에 합친다" % (from + 1)
		button.disabled = not TowerFusion.can_fuse(game.stage_run.loadout.build, from, index, game.stage_run.cfg.slot.fusion)
		button.pressed.connect(func():
			_fuse_from = -1
			fuse_requested.emit(from, index))
	return button


func _make_debug_level_button(game: Node, muzzle: Dictionary, index: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = DEBUG_LEVEL_BUTTON_SIZE
	button.focus_mode = FOCUS_NONE
	button.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
	button.text = "Lv+"
	button.tooltip_text = "[디버그] 재료 없이 레벨 +1"
	button.disabled = int(muzzle.level) >= TowerFusion.max_level(game.stage_run.cfg.slot.fusion.xp_levels)
	button.pressed.connect(func(): debug_level_requested.emit(index))
	return button


## Tech buttons (2 per row); techs that are not ready yet are shown disabled.
func _make_tech_choices(muzzle: Dictionary, index: int) -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 2)
	for tech in muzzle.techs:
		var info: Dictionary = muzzle.techs[tech]
		var is_ready := bool(info.get("ready", true))
		var button := Button.new()
		button.custom_minimum_size = AXIS_BUTTON_SIZE
		button.focus_mode = FOCUS_NONE
		button.add_theme_font_size_override("font_size", MUZZLE_FONT_SIZE)
		button.text = str(info.name) if is_ready else "%s (준비 중)" % info.name
		button.tooltip_text = str(info.desc)
		button.disabled = not is_ready
		button.pressed.connect(func(): tech_requested.emit(index, tech))
		grid.add_child(button)
	return grid


func _tower_stats_text(game: Node, index: int, muzzle: Dictionary) -> String:
	match str(muzzle.get("attack", "shot")):
		"none":
			return "초당 골드 %.1f" % float(muzzle.get("gold_per_sec", 0.0))
		"pull":
			return "당김 %d%% · 간격 %.2fs" % [roundi(float(muzzle.pull) * 100.0), TowerBuild.muzzle_stats(game.stage_run.loadout.build, index, game.stage_run.tower_cfg(), game.stage_run.cfg.abilities).interval]
	var text := CardText.muzzle_stats_text(game.stage_run.loadout.build, index, game.stage_run.cfg)
	var stats := TowerBuild.muzzle_stats(game.stage_run.loadout.build, index, game.stage_run.tower_cfg(), game.stage_run.cfg.abilities)
	if int(stats.shots) > 1:
		text += " · %d발" % int(stats.shots)
	if int(stats.pierce) > 0:
		text += " · 관통 %d" % int(stats.pierce)
	if "homing" in muzzle.abilities:
		return text + " · 사거리 무제한"
	return text + " · 사거리 %d" % TowerBuild.muzzle_stats(game.stage_run.loadout.build, index, game.stage_run.tower_cfg(), game.stage_run.cfg.abilities).range


func _make_label(at: Vector2, size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.add_theme_font_size_override("font_size", size)
	add_child(label)
	return label


func _make_pause_overlay() -> Control:
	var overlay := ColorRect.new()  # covers only the world: the slot column stays usable while paused
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.set_anchors_preset(PRESET_FULL_RECT)
	overlay.offset_left = SlotPanel.WIDTH
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var label := Label.new()
	label.text = "일시정지 — 슬롯·타워 설정은 가능\nP / Space / Esc 로 재개"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	center.add_child(label)
	overlay.hide()
	add_child(overlay)
	return overlay
