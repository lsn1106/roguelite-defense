extends Node2D
## Run loop: segments spawn waves over time; kills grant XP; each level-up pauses for a card pick.
## The opening segments are hero-only; the hero's tower installs at `tower_install_segment`.
## Muzzles unlock at fixed levels; elites drop chests that the hero's attack breaks for free cards.
## Ends on orbit overflow (lose) or after the last segment (win).

enum State { PLAYING, PICKING, PICKING_MUZZLE, PAUSED, ENDED }

const WorldView := preload("res://scripts/game/world_view.gd")
const CardPicker := preload("res://scripts/ui/card_picker.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const SPEED_KEYS := {KEY_Q: 1.0, KEY_W: 2.0, KEY_E: 4.0}
const PAUSE_KEYS := [KEY_P, KEY_SPACE, KEY_ESCAPE]
const EFFECT_TTL := 0.15
const HEAL_COLOR := Color(0.4, 1.0, 0.6)

var cfg: Dictionary = {}
var orbit: Orbit
var state := State.ENDED
var plan: Array[Dictionary] = []
var segment := 0
var segment_time := 0.0
var run_time := 0.0
var progress: Dictionary = XpTrack.initial()
var run: Dictionary = {}  # CardPool loadout {build, hero, picks}
var towers := TowerSystem.new()
var chests := ChestField.new()
var enemies: Array[Enemy] = []
var effects: Array[Dictionary] = []
var show_coverage := true
var last_result := ""
var heal_pulse_count := 0
var logging_enabled := true  # simulations disable run logs
var cursor_override = null  # Vector2 to replace the mouse (simulations/tests)

var _rng := RandomNumberGenerator.new()
var _spawn_queue: Array[Dictionary] = []
var _cursor_cooldown := 0.0
var _segment_kills := 0
var _offered: Array[Dictionary] = []
var _pending_card: Dictionary = {}
var _pick_started_ms := 0
var _logger := RunLogger.new()
var _world: Node2D
var _picker: Control
var _hud: Control


func _ready() -> void:
	_world = WorldView.new()
	_world.game = self
	add_child(_world)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Hud.new()
	layer.add_child(_hud)
	_hud.targeting_cycle_requested.connect(cycle_targeting)
	_hud.prefer_cycle_requested.connect(cycle_prefer)
	_picker = CardPicker.new()
	layer.add_child(_picker)
	_picker.card_chosen.connect(choose_card)
	_picker.muzzle_chosen.connect(choose_muzzle)
	_picker.hide()
	_world.position = get_viewport_rect().size / 2.0
	start_run()


func start_run() -> void:
	if _logger.is_active:
		_logger.finish("abandoned", segment, run_time, run)
	cfg = Config.data
	if cfg.is_empty():
		_hud.show_end("config.json 로드 실패 — 콘솔 확인")
		return
	var run_seed := int(cfg.seed) if int(cfg.seed) != 0 else randi()
	_rng.seed = run_seed
	orbit = Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	plan = WavePlanner.plan(cfg.enemies, cfg.waves, int(cfg.segment_count), run_seed)
	run_time = 0.0
	progress = XpTrack.initial()
	run = CardPool.new_run(cfg)
	towers = TowerSystem.new()
	chests = ChestField.new()
	enemies = []
	effects = []
	last_result = ""
	heal_pulse_count = 0
	if logging_enabled:
		_logger.begin(run_seed)
	_picker.hide()
	_hud.hide_end()
	_hud.show_pause(false)
	_start_segment(0)
	state = State.PLAYING


func tower_cfg() -> Dictionary:
	return cfg.towers[run.build.type]


## Seconds until the tower installs, 0 once it is in place.
func tower_install_time_left() -> float:
	if run.tower_ready:
		return 0.0
	return (int(cfg.tower_install_segment) - segment) * float(cfg.segment_seconds) - segment_time


func segment_time_left() -> float:
	return maxf(0.0, float(cfg.segment_seconds) - segment_time)


func next_segment_preview() -> Dictionary:
	return plan[segment + 1] if segment + 1 < plan.size() else {}


func next_segment_elites() -> int:
	return WavePlanner.elite_count(segment + 1, cfg.elite) if segment + 1 < plan.size() else 0


func cursor_position() -> Vector2:
	return cursor_override if cursor_override != null else _world.get_local_mouse_position()


## Cycles a muzzle's targeting mode forward (direction 1) or backward (-1).
func cycle_targeting(muzzle_index: int, direction: int) -> void:
	if muzzle_index < 0 or muzzle_index >= run.build.muzzles.size():
		return
	var current: String = run.build.muzzles[muzzle_index].targeting
	var mode := Targeting.next(current) if direction >= 0 else Targeting.previous(current)
	run = run.merged({"build": TowerBuild.with_targeting(run.build, muzzle_index, mode)}, true)
	_logger.log_targeting(segment, run_time, muzzle_index, "mode", mode)


## ANY_TYPE followed by every enemy type, in config order.
func prefer_options() -> Array:
	return [TowerBuild.ANY_TYPE] + cfg.enemies.keys()


## Cycles a muzzle's preferred enemy type forward (direction 1) or backward (-1).
func cycle_prefer(muzzle_index: int, direction: int) -> void:
	if muzzle_index < 0 or muzzle_index >= run.build.muzzles.size():
		return
	var options := prefer_options()
	var current := options.find(run.build.muzzles[muzzle_index].prefer)
	var next: String = options[posmod(current + (1 if direction >= 0 else -1), options.size())]
	run = run.merged({"build": TowerBuild.with_prefer(run.build, muzzle_index, next)}, true)
	_logger.log_targeting(segment, run_time, muzzle_index, "prefer", next)


func toggle_pause() -> void:
	if state == State.PLAYING:
		state = State.PAUSED
	elif state == State.PAUSED:
		state = State.PLAYING
	_hud.show_pause(state == State.PAUSED)


func choose_card(index: int) -> void:
	if state != State.PICKING or index < 0 or index >= _offered.size():
		return
	var card := _offered[index]
	if card.kind != "ability":
		_apply_card(card, -1)
		return
	var eligible := TowerBuild.eligible_muzzles(run.build, card.key, cfg.muzzle)
	if eligible.is_empty():
		push_error("choose_card: no muzzle can take %s" % card.key)
		return
	if eligible.size() == 1:
		_apply_card(card, eligible[0])
		return
	_pending_card = card
	_picker.show_muzzle_choice(CardText.muzzle_options(run.build, card.key, cfg), cfg.abilities[card.key].name)
	state = State.PICKING_MUZZLE


func choose_muzzle(index: int) -> void:
	if state != State.PICKING_MUZZLE or not (index in eligible_muzzles_for_pending()):
		return
	_apply_card(_pending_card, index)


func eligible_muzzles_for_pending() -> Array[int]:
	if _pending_card.is_empty():
		return []
	return TowerBuild.eligible_muzzles(run.build, _pending_card.key, cfg.muzzle)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == State.PLAYING:
		toggle_pause()


func _start_segment(index: int) -> void:
	segment = index
	segment_time = 0.0
	if not run.tower_ready and segment >= int(cfg.tower_install_segment):
		run = CardPool.with_tower_ready(run)
		_hud.flash("타워 설치! (총구 %d개)" % run.build.muzzles.size())
	_segment_kills = 0
	var window := float(cfg.segment_seconds) * float(cfg.spawn_window_ratio)
	_spawn_queue = WavePlanner.spawn_schedule(plan[segment], window, _rng, WavePlanner.elite_count(segment, cfg.elite))


func _begin_pick() -> void:
	var hand := CardPool.deal(run, cfg, int(cfg.card_choices), _rng)
	if hand.is_empty():  # every card maxed: drop the pending pick
		progress = XpTrack.consume_pick(progress)
		return
	_present_offer(hand)


func _present_offer(hand: Array) -> void:
	_offered.assign(hand)
	var cards := _offered.map(func(card): return CardText.card(card, run, cfg, orbit))
	var title := "레벨 %d — 카드 선택" % progress.level
	if progress.pending > 1:
		title += " (남은 선택 %d)" % progress.pending
	var preview := CardText.preview_block(next_segment_preview(), next_segment_elites(), segment_time_left(), cfg.enemies)
	_picker.show_offer(cards, title, preview)
	_pick_started_ms = Time.get_ticks_msec()
	state = State.PICKING


func _apply_card(card: Dictionary, muzzle_index: int) -> void:
	run = CardPool.apply(run, card, cfg, muzzle_index)
	_pending_card = {}
	if progress.pending > 0:
		progress = XpTrack.consume_pick(progress)
	var offered_ids := _offered.map(func(c): return CardPool.id(c))
	_logger.log_pick(segment, offered_ids, CardPool.id(card), muzzle_index, next_segment_preview(), Time.get_ticks_msec() - _pick_started_ms)
	_picker.hide()
	state = State.PLAYING
	if progress.pending > 0:
		_begin_pick()


## Adds muzzles until the count matches the current level's unlocks.
func _sync_muzzles() -> void:
	var target := Progression.muzzle_count(progress.level, cfg.muzzle.unlock_levels)
	if run.build.muzzles.size() >= target:
		return
	var build: Dictionary = run.build
	while build.muzzles.size() < target:
		build = TowerBuild.with_muzzle(build, cfg.muzzle)
	run = run.merged({"build": build}, true)
	if run.tower_ready:
		_hud.flash("총구 추가! (총 %d개)" % build.muzzles.size())


func _open_chest(chest: Chest) -> void:
	var grant := CardPool.grant_random(run, cfg, chest.reward_count, _rng)
	run = grant.run
	var names: Array = grant.cards.map(func(card): return CardPool.card_cfg(card, cfg).name)
	_hud.flash("보물상자: " + ", ".join(names) if not names.is_empty() else "보물상자: 받을 수 있는 카드 없음")
	_logger.log_chest(segment, run_time, grant.cards.map(func(c): return CardPool.id(c)))
	_add_effect({"kind": "ring", "at": chest.position, "radius": chest.radius * 2.5, "color": Color.html(cfg.chest.color)})


func _process(delta: float) -> void:
	_update_effects(delta)
	_step(delta)
	_world.queue_redraw()
	_hud.refresh(self)


func _step(dt: float) -> void:
	if state != State.PLAYING:
		return
	segment_time += dt
	run_time += dt
	_spawn_due()
	_move_enemies(dt)
	if run.tower_ready:
		towers.update(dt, run.build, tower_cfg(), enemies, cfg.abilities, _add_effect)
	_update_cursor(dt)
	chests.update(dt)
	_remove_dead()
	if enemies.size() >= int(cfg.orbit_cap):
		_end_run(false)
		return
	if segment_time >= float(cfg.segment_seconds):
		_logger.log_segment_end(segment, enemies.size(), _segment_kills, heal_pulse_count)
		if segment + 1 >= plan.size():
			_end_run(true)
			return
		_start_segment(segment + 1)
	if progress.pending > 0:
		_begin_pick()


func _move_enemies(dt: float) -> void:
	var radius := float(cfg.regen.radius)
	for enemy in enemies:
		if not enemy.step(dt, orbit, cfg.regen):
			continue
		heal_pulse_count += 1
		Combat.heal_pulse(enemies, enemy.position, radius, float(cfg.regen.ratio))
		_add_effect({"kind": "ring", "at": enemy.position, "radius": radius, "color": HEAL_COLOR})


func _spawn_due() -> void:
	while not _spawn_queue.is_empty() and _spawn_queue[0].time <= segment_time:
		var entry: Dictionary = _spawn_queue.pop_front()
		var elite_cfg: Dictionary = cfg.elite if entry.elite else {}
		enemies.append(Enemy.new(entry.type, cfg.enemies[entry.type], orbit, elite_cfg))


func _update_cursor(dt: float) -> void:
	_cursor_cooldown -= dt
	if _cursor_cooldown > 0.0:
		return
	var hero: Dictionary = run.hero
	_cursor_cooldown = hero.interval
	var center := cursor_position()
	var hits := Combat.in_circle(enemies, center, hero.radius)
	for enemy in hits:
		enemy.take_damage(hero.damage)
	for chest in chests.hit(center, hero.radius, hero.damage):
		_open_chest(chest)
	if not hits.is_empty():
		_add_effect({"kind": "ring", "at": center, "radius": hero.radius, "color": Color.WHITE})


func _remove_dead() -> void:
	var alive: Array[Enemy] = []
	var gained := 0
	for enemy in enemies:
		if not enemy.is_dead():
			alive.append(enemy)
			continue
		_segment_kills += 1
		gained += enemy.xp
		if enemy.is_elite:
			var cards := CardPool.roll_reward_count(cfg.chest.reward_weights, _rng)
			chests.spawn(enemy.position * float(cfg.chest.offset), cfg.chest, cards)
	enemies = alive
	if gained > 0:
		progress = XpTrack.gain(progress, gained, cfg.xp)
		_sync_muzzles()


func _add_effect(effect: Dictionary) -> void:
	effects.append(effect.merged({"ttl": EFFECT_TTL}))


func _update_effects(delta: float) -> void:
	if state == State.PAUSED:
		return
	var next: Array[Dictionary] = []
	for effect in effects:
		var ttl: float = effect.ttl - delta
		if ttl > 0.0:
			next.append(effect.merged({"ttl": ttl}, true))
	effects = next


func _end_run(won: bool) -> void:
	state = State.ENDED
	last_result = "win" if won else "lose"
	_picker.hide()
	_hud.show_pause(false)
	var path := _logger.finish(last_result, segment, run_time, run)
	var headline := "승리!" if won else "패배 — 궤도 포화 (구간 %d/%d)" % [segment + 1, plan.size()]
	_hud.show_end("%s\n%.0f초 생존 · 레벨 %d\n\nR: 다시 시작\n로그: %s" % [headline, run_time, progress.level, path])


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: Key = event.keycode
	if key in PAUSE_KEYS:
		toggle_pause()
	elif SPEED_KEYS.has(key):
		Engine.time_scale = SPEED_KEYS[key]
	elif key == KEY_D:
		show_coverage = not show_coverage
	elif key == KEY_R:
		start_run()
	elif key == KEY_F5:
		if Config.reload():
			start_run()
		else:
			_hud.flash("config.json 로드 실패")
	elif key >= KEY_1 and key <= KEY_9:
		_on_number_key(key - KEY_1)


func _on_number_key(index: int) -> void:
	if state == State.PICKING:
		choose_card(index)
	elif state == State.PICKING_MUZZLE:
		choose_muzzle(index)
