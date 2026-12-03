extends Node2D
## Scene adapter for one StageRun: mouse/keys in, world/HUD/card picker out. The rules live in StageRun;
## this node feeds it the cursor each frame, turns its events into effects and messages, and pauses it.
## `is_meta_run` = launched from the 성도 (Enter returns there, R/F5 are disabled so shards are never lost).

signal run_ended(summary: Dictionary)
signal exit_requested

const WorldView := preload("res://scripts/game/world_view.gd")
const CardPicker := preload("res://scripts/ui/card_picker.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const SlotPanel := preload("res://scripts/ui/slot_panel.gd")
const SPEED_KEYS := {KEY_Q: 1.0, KEY_W: 2.0, KEY_E: 4.0}
const PAUSE_KEYS := [KEY_P, KEY_SPACE, KEY_ESCAPE]
const SPIN_KEY := KEY_S
const SKIP_KEY := KEY_N
const STATS_KEY := KEY_T
const EXIT_KEYS := [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const DEBUG_SEGMENT_KEYS := {KEY_BRACKETLEFT: -1, KEY_BRACKETRIGHT: 1}  # debug builds: previous / next segment
const DEBUG_GOLD_KEY := KEY_G
const DEBUG_GOLD := 100.0
const DEBUG_KILL_KEY := KEY_K
const EFFECT_TTL := 0.15
const FORFEIT_CONFIRM_SECONDS := 3.0

var stage_run: StageRun
var is_meta_run := false
var stage_index := 0
var meta_tree: Dictionary = {}  # with `meta`, overlays purchased 성도 nodes onto the config
var meta: Dictionary = {}
var logging_enabled := true
var cursor_override = null  # Vector2 to replace the mouse (tests)
var is_paused := false
var show_coverage := true
var effects: Array[Dictionary] = []  # visual events from the run, aged out after EFFECT_TTL

var _logger := RunLogger.new()
var _world: Node2D
var _picker: Control
var _hud: Control
var _slot: Control
var _forfeit_armed_until := -1.0  # seconds (engine ticks) until which a second forfeit press confirms


func _ready() -> void:
	_world = WorldView.new()
	_world.game = self
	add_child(_world)
	var layer := CanvasLayer.new()
	add_child(layer)
	_slot = SlotPanel.new()
	layer.add_child(_slot)
	_slot.spin_requested.connect(spin)
	_slot.nudge_requested.connect(nudge)
	_hud = Hud.new()
	layer.add_child(_hud)
	_hud.targeting_cycle_requested.connect(func(i, direction): stage_run.cycle_targeting(i, direction))
	_hud.prefer_cycle_requested.connect(func(i, direction): stage_run.cycle_prefer(i, direction))
	_hud.fuse_requested.connect(fuse)
	_hud.tech_requested.connect(choose_tech)
	_hud.forfeit_requested.connect(request_forfeit)
	_hud.debug_tower_requested.connect(func(kind):
		stage_run.debug_add_tower(kind)
		_handle_events())
	_hud.debug_level_requested.connect(func(i):
		stage_run.debug_level_up(i)
		_handle_events())
	_picker = CardPicker.new()
	layer.add_child(_picker)
	_picker.card_chosen.connect(choose_card)
	_picker.muzzle_chosen.connect(choose_muzzle)
	_picker.hide()
	_world.position = get_viewport_rect().size / 2.0 + Vector2(SlotPanel.WIDTH / 2.0, 0.0)  # centered right of the slot column
	start_run()


func start_run() -> void:
	if Config.data.is_empty():
		_hud.show_end("config.json 로드 실패 — 콘솔 확인")
		return
	if stage_run != null:
		stage_run.abandon()
	var cfg: Dictionary = Config.data if meta_tree.is_empty() else MetaTree.apply(Config.data, meta_tree, meta)
	var run_seed := int(cfg.seed) if int(cfg.seed) != 0 else randi()
	var claimed := MetaState.claimed(meta, stage_index, cfg.stages[stage_index].segments.size()) if is_meta_run else {}
	stage_run = StageRun.new(cfg, stage_index, run_seed, _logger if logging_enabled else null, claimed)
	effects = []
	is_paused = false
	_picker.hide()
	_hud.hide_end()
	_hud.show_pause(false)


func cursor_position() -> Vector2:
	return cursor_override if cursor_override != null else _world.get_local_mouse_position()


func spin() -> void:
	stage_run.spin()
	_handle_events()


func fuse(from: int, into: int) -> void:
	stage_run.fuse(from, into)
	_handle_events()


func choose_tech(index: int, tech: String) -> void:
	stage_run.choose_tech(index, tech)
	_handle_events()


func skip() -> void:
	stage_run.skip()
	_handle_events()


func nudge(column: int) -> void:
	stage_run.nudge(column)
	_handle_events()


func choose_card(index: int) -> void:
	stage_run.choose_card(index)
	_handle_events()


func choose_muzzle(index: int) -> void:
	stage_run.choose_muzzle(index)
	_handle_events()


## Meta runs: gives up and returns to the 성도 (the harvest so far is banked like a loss). The first press
## only arms it; a second press within FORFEIT_CONFIRM_SECONDS confirms.
func request_forfeit() -> void:
	if not is_meta_run or stage_run.is_over():
		return
	if not is_forfeit_armed():
		_forfeit_armed_until = Time.get_ticks_msec() / 1000.0 + FORFEIT_CONFIRM_SECONDS
		return
	stage_run.forfeit()
	_handle_events()
	exit_requested.emit()


func is_forfeit_armed() -> bool:
	return Time.get_ticks_msec() / 1000.0 <= _forfeit_armed_until


func toggle_pause() -> void:
	if stage_run.is_over():
		return
	is_paused = not is_paused
	_hud.show_pause(is_paused)


func _process(delta: float) -> void:
	if not is_paused:
		_age_effects(delta)
		stage_run.step(delta, cursor_position())
	_handle_events()
	_world.refresh()
	_hud.refresh(self)
	_slot.refresh(stage_run)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and stage_run != null and not is_paused:
		toggle_pause()


func _handle_events() -> void:
	for event in stage_run.take_events():
		match event.type:
			"effect":
				effects.append(event.effect.merged({"ttl": EFFECT_TTL}))
			"flash":
				_hud.flash(event.text)
			"offer":
				_show_offer()
			"muzzle_choice":
				var key: String = stage_run.cards.pending.key
				_picker.show_muzzle_choice(CardText.muzzle_options(stage_run.loadout.build, key, stage_run.cfg), stage_run.cfg.abilities[key].name)
			"pick_closed":
				_picker.hide()
			"segment":
				if not is_paused:
					toggle_pause()
			"ended":
				_show_end(event.summary)
				run_ended.emit(event.summary)


func _show_offer() -> void:
	var r := stage_run
	var cards := r.cards.offered.map(func(card): return CardText.card(card, r.loadout, r.cfg, r.orbit))
	var title := "레벨 %d — 카드 선택" % r.progress.level
	if r.progress.pending > 1:
		title += " (남은 선택 %d)" % r.progress.pending
	var preview := CardText.preview_block(r.next_segment_preview(), r.segment_time_left(), r.cfg.enemies)
	_picker.show_offer(cards, title, preview)


func _show_end(summary: Dictionary) -> void:
	_picker.hide()
	_hud.show_pause(false)
	var r := stage_run
	if is_meta_run:
		var headline := "스테이지 클리어!" if summary.cleared else "%s — 실패" % _loss_cause(summary)
		_hud.show_end("%s\n%s · 구간 %d/%d · %.0f초\n별가루 +%d\n\nEnter: 성도로" % [
			headline, r.stage_info().name, summary.segment, r.plan.size(), summary.run_time, floori(summary.shards)])
		return
	var headline := "승리!" if summary.cleared else "패배 — %s (구간 %d/%d)" % [_loss_cause(summary), summary.segment, r.plan.size()]
	_hud.show_end("%s\n%.0f초 생존 · 레벨 %d\n\nR: 다시 시작\n로그: %s" % [headline, summary.run_time, summary.level, summary.log_path])


func _loss_cause(summary: Dictionary) -> String:
	return {"timeout": "시간 초과", "forfeit": "포기"}.get(summary.reason, "궤도 포화")


func _age_effects(delta: float) -> void:
	var next: Array[Dictionary] = []
	for effect in effects:
		var ttl: float = effect.ttl - delta
		if ttl > 0.0:
			next.append(effect.merged({"ttl": ttl}, true))
	effects = next


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: Key = event.keycode
	if stage_run.is_over() and is_meta_run:
		if key in EXIT_KEYS:
			get_viewport().set_input_as_handled()  # the 성도 screen also listens for Enter (launch)
			exit_requested.emit()
		return
	if key in PAUSE_KEYS:
		toggle_pause()
	elif key == SPIN_KEY:
		spin()
	elif key == SKIP_KEY:
		skip()
	elif SPEED_KEYS.has(key):
		Engine.time_scale = SPEED_KEYS[key]
	elif key == KEY_D:
		show_coverage = not show_coverage
	elif key == STATS_KEY:
		_hud.toggle_stats()
	elif key == KEY_R and not is_meta_run:
		start_run()
	elif key == KEY_F5 and not is_meta_run:
		if Config.reload():
			start_run()
		else:
			_hud.flash("config.json 로드 실패")
	elif key >= KEY_1 and key <= KEY_9:
		_on_number_key(key - KEY_1)
	elif OS.is_debug_build():
		_on_debug_key(key)


## Debug builds only: jump between segments, add gold, kill every enemy (they pay as usual kills).
func _on_debug_key(key: Key) -> void:
	if DEBUG_SEGMENT_KEYS.has(key):
		var index := clampi(stage_run.segment + int(DEBUG_SEGMENT_KEYS[key]), 0, stage_run.plan.size() - 1)
		stage_run.jump_to_segment(index)
		_hud.flash("[디버그] %d구간으로 이동" % (index + 1))
	elif key == DEBUG_GOLD_KEY:
		stage_run.harvest.gold += DEBUG_GOLD
		_hud.flash("[디버그] 골드 +%d" % int(DEBUG_GOLD))
	elif key == DEBUG_KILL_KEY:
		for i in stage_run.swarm.size():
			stage_run.swarm.enemy_at(i).take_damage(stage_run.swarm.enemy_at(i).hp)
		_hud.flash("[디버그] 적 전부 제거")


func _on_number_key(index: int) -> void:
	if stage_run.cards.needs_muzzle():
		choose_muzzle(index)
	elif stage_run.cards.is_open():
		choose_card(index)
	elif index < 3:
		nudge(index)
