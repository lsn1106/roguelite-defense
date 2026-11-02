class_name StageRun
extends RefCounted
## One stage attempt, independent of the scene. Segments spawn the stage's waves; the stage is cleared
## once the last segment has passed and every enemy is dead, and lost when the orbit overflows.
## The hero attacks around the cursor; gold from kills installs the tower and its muzzles; kills and
## chests harvest shards (RunHarvest). With `cards_enabled`, level-ups pause for a card pick (CardFlow).
##
## Drive it with step(dt, cursor) once per frame, then drain take_events():
##   {type: "effect", effect}    visual ring/line for the view
##   {type: "flash", text}       short message
##   {type: "offer"} / {type: "muzzle_choice"} / {type: "pick_closed"}   card pick UI
##   {type: "ended", summary}    run over; summary = {result, stage, segment, cleared, shards, run_time, level, log_path}

const HEAL_COLOR := Color(0.4, 1.0, 0.6)

var cfg: Dictionary
var orbit: Orbit
var stage_index: int
var plan: Array[Dictionary] = []
var segment := 0
var segment_time := 0.0
var run_time := 0.0
var result := ""  # "" while running, then "win" or "lose"
var loadout: Dictionary  # CardPool loadout {build, hero, picks, tower_ready}
var progress: Dictionary = XpTrack.initial()
var swarm: EnemySwarm
var towers := TowerSystem.new()
var chests := ChestField.new()
var harvest: RunHarvest
var cards := CardFlow.new()

var _rng := RandomNumberGenerator.new()
var _spawn_queue: Array[Dictionary] = []
var _cursor_cooldown := 0.0
var _segment_kills := 0
var _pick_started_ms := 0
var _logger: RunLogger
var _events: Array[Dictionary] = []


## `config` is the final run config (성도 overlay already applied). `logger` is optional (simulations skip it).
func _init(config: Dictionary, stage: int, run_seed: int, logger: RunLogger = null) -> void:
	cfg = config
	stage_index = stage
	_rng.seed = run_seed
	orbit = Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	plan = WavePlanner.plan(WavePlanner.stage_enemies(cfg.enemies, stage_info()), stage_info().counts, run_seed)
	loadout = CardPool.new_run(cfg)
	swarm = EnemySwarm.new(orbit, cfg.orbit, cfg.regen)
	harvest = RunHarvest.new(cfg, stage_info())
	_logger = logger
	if _logger != null:
		_logger.begin(run_seed)
	_start_segment(0)


func stage_info() -> Dictionary:
	return cfg.stages[stage_index]


func tower_cfg() -> Dictionary:
	return cfg.towers[loadout.build.type]


func is_over() -> bool:
	return result != ""


## True once the last segment's time is up: the stage now only waits for the remaining enemies.
func is_final_sweep() -> bool:
	return segment == plan.size() - 1 and segment_time >= float(cfg.segment_seconds)


func segment_time_left() -> float:
	return maxf(0.0, float(cfg.segment_seconds) - segment_time)


func next_segment_preview() -> Dictionary:
	return plan[segment + 1] if segment + 1 < plan.size() else {}


func next_segment_elites() -> int:
	return int(stage_info().elites[segment + 1]) if segment + 1 < plan.size() else 0


func take_events() -> Array[Dictionary]:
	var drained := _events
	_events = []
	return drained


## Advances one frame with the hero attacking around `cursor`. No-op while a card pick is open or after the end.
func step(dt: float, cursor: Vector2) -> void:
	if is_over() or cards.is_open():
		return
	segment_time += dt
	run_time += dt
	_spawn_due()
	for at in swarm.step(dt):
		_add_effect({"kind": "ring", "at": at, "radius": float(cfg.regen.radius), "color": HEAL_COLOR})
	if loadout.tower_ready:
		towers.update(dt, loadout.build, tower_cfg(), swarm, cfg.abilities, _add_effect)
	_hero_attack(dt, cursor)
	chests.update(dt)
	_remove_dead()
	if swarm.size() >= int(cfg.orbit_cap):
		_end(false)
		return
	if segment_time >= float(cfg.segment_seconds):
		if segment + 1 < plan.size():
			_log_segment_end()
			_start_segment(segment + 1)
		elif _spawn_queue.is_empty() and swarm.is_empty():
			_log_segment_end()
			harvest.on_clear()
			_end(true)
			return
	if cfg.cards_enabled and progress.pending > 0:
		_begin_pick()


## Gold price of the next install (tower first, then muzzles), or -1 when nothing more is unlocked.
func install_cost() -> int:
	return TowerBuild.install_cost(loadout.build, cfg.muzzle)


## Installs the tower or its next muzzle if it is unlocked and affordable. Returns whether it did.
func install_next() -> bool:
	var cost := install_cost()
	if is_over() or cost < 0 or not harvest.spend(cost):
		return false
	var build := TowerBuild.with_muzzle(loadout.build, cfg.muzzle)
	loadout = loadout.merged({"build": build, "tower_ready": true}, true)
	_flash("타워 설치!" if build.muzzles.size() == 1 else "총구 %d 설치!" % build.muzzles.size())
	return true


## ANY_TYPE followed by the stage's enemy types.
func prefer_options() -> Array:
	return [TowerBuild.ANY_TYPE] + stage_info().enemies


## Cycles a muzzle's targeting mode forward (direction 1) or backward (-1).
func cycle_targeting(muzzle_index: int, direction: int) -> void:
	if muzzle_index < 0 or muzzle_index >= loadout.build.muzzles.size():
		return
	var current: String = loadout.build.muzzles[muzzle_index].targeting
	var mode := Targeting.next(current) if direction >= 0 else Targeting.previous(current)
	loadout = loadout.merged({"build": TowerBuild.with_targeting(loadout.build, muzzle_index, mode)}, true)
	_log("log_targeting", [segment, run_time, muzzle_index, "mode", mode])


## Cycles a muzzle's preferred enemy type forward (direction 1) or backward (-1).
func cycle_prefer(muzzle_index: int, direction: int) -> void:
	if muzzle_index < 0 or muzzle_index >= loadout.build.muzzles.size():
		return
	var options := prefer_options()
	var current := options.find(loadout.build.muzzles[muzzle_index].prefer)
	var next: String = options[posmod(current + (1 if direction >= 0 else -1), options.size())]
	loadout = loadout.merged({"build": TowerBuild.with_prefer(loadout.build, muzzle_index, next)}, true)
	_log("log_targeting", [segment, run_time, muzzle_index, "prefer", next])


func choose_card(index: int) -> void:
	var picked := cards.choose(index, loadout, cfg)
	if picked.is_empty():
		if cards.needs_muzzle():
			_events.append({"type": "muzzle_choice"})
		return
	_apply_pick(picked)


func choose_muzzle(index: int) -> void:
	var picked := cards.choose_muzzle(index, loadout, cfg)
	if not picked.is_empty():
		_apply_pick(picked)


## Ends a run that is still going (restart): closes its log without a result screen.
func abandon() -> void:
	if not is_over() and _logger != null and _logger.is_active:
		_logger.finish("abandoned", segment, run_time, loadout)


func summary(log_path := "") -> Dictionary:
	return {"result": result, "stage": stage_index, "segment": segment + 1, "cleared": result == "win",
		"shards": harvest.shards, "run_time": run_time, "level": progress.level, "log_path": log_path}


## Test seam: offers `hand` as if a level-up had happened.
func offer_cards(hand: Array) -> void:
	cards.open(hand)
	_pick_started_ms = Time.get_ticks_msec()
	_events.append({"type": "offer"})


func _start_segment(index: int) -> void:
	segment = index
	segment_time = 0.0
	_segment_kills = 0
	var window := float(cfg.segment_seconds) * float(cfg.spawn_window_ratio)
	_spawn_queue = WavePlanner.spawn_schedule(plan[segment], window, _rng, int(stage_info().elites[segment]))


func _spawn_due() -> void:
	var lane_limit := float(cfg.orbit.lane)
	while not _spawn_queue.is_empty() and _spawn_queue[0].time <= segment_time:
		var entry: Dictionary = _spawn_queue.pop_front()
		var elite_cfg: Dictionary = cfg.elite if entry.elite else {}
		var enemy := EnemyFactory.create(entry.type, cfg.enemies[entry.type], orbit, elite_cfg, float(stage_info().hp_mult))
		enemy.lane = _rng.randf_range(-lane_limit, lane_limit)
		enemy.wobble_phase = _rng.randf_range(0.0, TAU)
		swarm.add(enemy)


func _hero_attack(dt: float, center: Vector2) -> void:
	_cursor_cooldown -= dt
	if _cursor_cooldown > 0.0:
		return
	var hero: Dictionary = loadout.hero
	_cursor_cooldown = hero.interval
	var hits := swarm.in_circle(center, hero.radius)
	for enemy in hits:
		if enemy.is_dead():
			continue
		enemy.take_damage(hero.damage)
		enemy.killed_by_cursor = enemy.is_dead()
	for chest in chests.hit(center, hero.radius, hero.damage):
		_open_chest(chest)
	if not hits.is_empty():
		_add_effect({"kind": "ring", "at": center, "radius": hero.radius, "color": Color.WHITE})


func _remove_dead() -> void:
	var gained := 0
	for enemy in swarm.take_dead():
		_segment_kills += 1
		gained += enemy.xp
		harvest.on_kill(enemy)
		if enemy.is_elite:
			var cards_in_chest := CardPool.roll_reward_count(cfg.chest.reward_weights, _rng)
			var on_orbit := orbit.point_at(enemy.t)  # full-size orbit point: shrunken enemies still drop outside it
			chests.spawn(on_orbit * float(cfg.chest.offset), cfg.chest, cards_in_chest)
	if gained > 0 and cfg.cards_enabled:
		progress = XpTrack.gain(progress, gained, cfg.xp)
		_sync_muzzles()


func _open_chest(chest: Chest) -> void:
	_add_effect({"kind": "ring", "at": chest.position, "radius": chest.radius * 2.5, "color": Color.html(cfg.chest.color)})
	if not cfg.cards_enabled:
		_flash("보물상자: 별가루 +%d" % floori(harvest.on_chest()))
		_log("log_chest", [segment, run_time, []])
		return
	var grant := CardPool.grant_random(loadout, cfg, chest.reward_count, _rng)
	loadout = grant.run
	var names: Array = grant.cards.map(func(card): return CardPool.card_cfg(card, cfg).name)
	_flash("보물상자: " + ", ".join(names) if not names.is_empty() else "보물상자: 받을 수 있는 카드 없음")
	_log("log_chest", [segment, run_time, grant.cards.map(func(c): return CardPool.id(c))])


## Card mode: adds muzzles until the count matches the current level's unlocks.
func _sync_muzzles() -> void:
	var target := Progression.muzzle_count(progress.level, cfg.muzzle.unlock_levels)
	if loadout.build.muzzles.size() >= target:
		return
	var build: Dictionary = loadout.build
	while build.muzzles.size() < target:
		build = TowerBuild.with_muzzle(build, cfg.muzzle)
	loadout = loadout.merged({"build": build}, true)
	if loadout.tower_ready:
		_flash("총구 추가! (총 %d개)" % build.muzzles.size())


func _begin_pick() -> void:
	var hand := CardPool.deal(loadout, cfg, int(cfg.card_choices), _rng)
	if hand.is_empty():  # every card maxed: drop the pending pick
		progress = XpTrack.consume_pick(progress)
		return
	offer_cards(hand)


func _apply_pick(picked: Dictionary) -> void:
	loadout = picked.loadout
	if progress.pending > 0:
		progress = XpTrack.consume_pick(progress)
	var offered_ids: Array = picked.offered.map(func(c): return CardPool.id(c))
	_log("log_pick", [segment, offered_ids, CardPool.id(picked.card), picked.muzzle, next_segment_preview(), Time.get_ticks_msec() - _pick_started_ms])
	_events.append({"type": "pick_closed"})
	if cfg.cards_enabled and progress.pending > 0:
		_begin_pick()


func _end(won: bool) -> void:
	result = "win" if won else "lose"
	cards.close()
	var log_path := ""
	if _logger != null:
		log_path = _logger.finish(result, segment, run_time, loadout)
	_events.append({"type": "ended", "summary": summary(log_path)})


func _log_segment_end() -> void:
	_log("log_segment_end", [segment, swarm.size(), _segment_kills, swarm.heal_pulses])


func _log(method: String, args: Array) -> void:
	if _logger != null:
		_logger.callv(method, args)


func _flash(text: String) -> void:
	_events.append({"type": "flash", "text": text})


func _add_effect(effect: Dictionary) -> void:
	_events.append({"type": "effect", "effect": effect})
