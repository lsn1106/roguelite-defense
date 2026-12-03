class_name StageRun
extends RefCounted
## One stage attempt, independent of the scene. Segments spawn the stage's waves; the stage is cleared
## once the last segment has passed and every enemy is dead, and lost when the orbit overflows or when
## enemies remain the last segment's `clear_seconds` after it has spawned everything (time limit). Each
## segment spawns for its `spawn_seconds`, then waits its `clear_seconds` before the next one starts.
## The hero attacks around the cursor (unless `hero.enabled` is false); gold from kills (and mines) pays for slot machine spins, and every
## winning line adds a tower (SlotMachine). Over `slot.max_towers` towers the slot locks but the towers keep
## fighting. Kills harvest gold and shards (RunHarvest). With `cards_enabled`, level-ups pause for a
## card pick (CardFlow).
##
## Drive it with step(dt, cursor) once per frame, then drain take_events():
##   {type: "effect", effect}    visual ring/line for the view
##   {type: "flash", text}       short message
##   {type: "spin", grid, wins}  slot machine result (grid: 9 symbols; wins: [{line, symbol}])
##   {type: "offer"} / {type: "muzzle_choice"} / {type: "pick_closed"}   card pick UI
##   {type: "segment", segment}  the next segment has just started, nothing of it played yet (the game pauses)
##   {type: "ended", summary}    run over; summary = {result, reason, stage, segment, cleared, shards, first_kills, run_time, level, log_path}
##                               reason: "clear", "overflow" or "timeout"

const HEAL_COLOR := Color(0.4, 1.0, 0.6)

var cfg: Dictionary
var orbit: Orbit
var stage_index: int
var plan: Array[Dictionary] = []
var segment := 0
var segment_time := 0.0
var run_time := 0.0
var result := ""  # "" while running, then "win" or "lose"
var end_reason := ""  # "clear", "overflow", "timeout" or "forfeit" once over
var loadout: Dictionary  # CardPool loadout {build, hero, picks, tower_ready}
var progress: Dictionary = XpTrack.initial()
var swarm: EnemySwarm
var towers := TowerSystem.new()
var harvest: RunHarvest
var cards := CardFlow.new()
var last_spin: Dictionary = {}  # {grid, wins} of the latest spin (after nudges); {} before the first
var nudge_bank := 0  # banked nudges: slot.nudges_start, + slot.nudges_per_segment each time a segment ends
var _spin_nudges := 0  # nudges still allowed on the last spin (slot.nudges_per_spin after each spin)

var _rng := RandomNumberGenerator.new()
var _slot_rng := RandomNumberGenerator.new()  # separate stream: spinning never shifts the waves
var _spawn_queue: Array[Dictionary] = []
var _cursor_cooldown := 0.0
var _segment_kills := 0
var _pick_started_ms := 0
var _logger: RunLogger
var _events: Array[Dictionary] = []
var _segment_cleared := false  # the clear bonus of the current segment has been paid
var _sweep_time := -1.0  # seconds since the last segment spawned everything; -1 before that
var _next_tower_id := 0  # every granted tower gets its own id (tower tallies follow it through fusion)


## `config` is the final run config (성도 overlay already applied). `logger` is optional (simulations skip it).
## `claimed` = the shard firsts earlier runs already got (MetaState.claimed); none by default.
func _init(config: Dictionary, stage: int, run_seed: int, logger: RunLogger = null, claimed := {}) -> void:
	cfg = config
	stage_index = stage
	_rng.seed = run_seed
	_slot_rng.seed = run_seed + 1
	orbit = Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	_check_stage(stage_info())
	plan = WavePlanner.plan(WavePlanner.stage_enemies(cfg.enemies, stage_info()), stage_info().segments, stage_info().spawners)
	loadout = CardPool.new_run(cfg)
	_grant_towers(stage_info().get("start_towers", cfg.slot.get("start_towers", [])))
	swarm = EnemySwarm.new(orbit, cfg.orbit, cfg.regen)
	harvest = RunHarvest.new(cfg, stage_info(), run_seed + 2, claimed)
	nudge_bank = int(cfg.slot.nudges_start)
	towers.orbit = orbit
	towers.rng.seed = run_seed + 3
	_logger = logger
	if _logger != null:
		_logger.begin(run_seed)
	_start_segment(0)


## Starts segment `index` right away (tools that replay one segment).
func jump_to_segment(index: int) -> void:
	_start_segment(index)


func stage_info() -> Dictionary:
	return cfg.stages[stage_index]


func tower_cfg() -> Dictionary:
	return cfg.towers[loadout.build.type]


func is_over() -> bool:
	return result != ""


## True once the last segment's time is up: the stage now only waits for the remaining enemies.
func is_final_sweep() -> bool:
	return segment == plan.size() - 1 and segment_time >= segment_seconds()


## Seconds left to clear the stage once the last segment has spawned everything; INF before that.
func sweep_time_left() -> float:
	if _sweep_time < 0.0:
		return INF
	return maxf(0.0, _sweep_limit() - _sweep_time)


## Size of the orbit enemies from `spawner` ride, relative to the base orbit (stage `tracks`).
func spawner_track(spawner: String) -> float:
	var stage := stage_info()
	return float(stage.tracks[stage.spawners[spawner].track])


## Track scales the current segment's spawners use, smallest first, without duplicates.
func active_tracks() -> Array[float]:
	var scales: Array[float] = []
	for spawner in stage_info().segments[segment].spawns:
		var scale := spawner_track(spawner)
		if not scale in scales:
			scales.append(scale)
	scales.sort()
	return scales


func segment_time_left() -> float:
	return maxf(0.0, segment_seconds() - segment_time)


## Length of the current segment: its spawn and clear seconds; the last one ends with its spawns (its clear
## seconds are the stage's time limit, sweep_time_left).
func segment_seconds() -> float:
	var spawn := WavePlanner.spawn_seconds(stage_info(), segment)
	return spawn if segment == plan.size() - 1 else spawn + WavePlanner.clear_seconds(stage_info(), segment)


func next_segment_preview() -> Dictionary:
	return WavePlanner.merged(plan[segment + 1]) if segment + 1 < plan.size() else {}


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
	harvest.earn(_mine_income() * dt)
	for at in swarm.step(dt):
		_add_effect({"kind": "ring", "at": at, "radius": float(cfg.regen.radius), "color": HEAL_COLOR})
	if loadout.tower_ready:
		towers.update(dt, loadout.build, tower_cfg(), swarm, cfg.abilities, _add_effect)
	_hero_attack(dt, cursor)
	_remove_dead()
	_pay_segment_clear()
	if swarm.size() >= int(cfg.orbit_cap):
		_end(false, "overflow")
		return
	if segment == plan.size() - 1 and _spawn_queue.is_empty():
		_sweep_time = 0.0 if _sweep_time < 0.0 else _sweep_time + dt
	if _end_segment_if_due():
		return
	if _sweep_time >= _sweep_limit():
		_log_segment_end()
		_end(false, "timeout")
		return
	if cfg.cards_enabled and progress.pending > 0:
		_begin_pick()


## Pays the segment bonus the first time the segment has spawned everything and the orbit is empty.
func _pay_segment_clear() -> void:
	if _segment_cleared or not _spawn_queue.is_empty() or not swarm.is_empty():
		return
	_segment_cleared = true
	harvest.on_segment_clear()
	_flash("구간 정리! 골드 +%d" % int(cfg.gold.segment_bonus))


## True once the segment has spawned everything and the orbit is empty: the rest of its time can be skipped.
func can_skip() -> bool:
	return not is_over() and not cards.is_open() and _spawn_queue.is_empty() and swarm.is_empty()


## Skips the rest of the segment: starts the next one, or clears the stage on the last.
func skip() -> bool:
	if not can_skip():
		return false
	segment_time = maxf(segment_time, segment_seconds())
	_end_segment_if_due()
	return true


## Ends the current segment and starts the next; every segment passed banks nudges.
func _next_segment() -> void:
	nudge_bank += int(cfg.slot.nudges_per_segment)
	_start_segment(segment + 1)
	_events.append({"type": "segment", "segment": segment})


## Moves on once the segment's time is up; returns true when that ended the stage (clear).
func _end_segment_if_due() -> bool:
	if segment_time < segment_seconds():
		return false
	if segment + 1 < plan.size():
		_log_segment_end()
		harvest.on_segment_pass(segment)
		_next_segment()
	elif _spawn_queue.is_empty() and swarm.is_empty():
		_log_segment_end()
		harvest.on_clear()
		_end(true, "clear")
		return true
	return false


## Fuses tower `from` into tower `into` (TowerFusion). Works while paused, like the slot machine.
func fuse(from: int, into: int) -> bool:
	var fusion: Dictionary = cfg.slot.fusion
	if is_over() or not TowerFusion.can_fuse(loadout.build, from, into, fusion):
		return false
	var build := TowerFusion.fuse(loadout.build, from, into, fusion)
	loadout = loadout.merged({"build": build}, true)
	var target: Dictionary = build.muzzles[TowerFusion.fused_index(from, into)]
	_flash("융합: %s Lv%d" % [target.name, int(target.level)])
	return true


## Debug: adds a tower of `kind` whatever the 성도 or the stage allows. False for an unknown kind.
func debug_add_tower(kind: String) -> bool:
	if is_over() or not cfg.slot.towers.has(kind):
		return false
	_grant_towers([kind])
	_flash("[디버그] %s 추가" % cfg.slot.towers[kind].name)
	return true


## Debug: raises tower `index` one level without material (the tech still has to be picked).
func debug_level_up(index: int) -> bool:
	if is_over() or index < 0 or index >= tower_count():
		return false
	var levels: Array = cfg.slot.fusion.xp_levels
	if int(loadout.build.muzzles[index].get("level", 1)) >= TowerFusion.max_level(levels):
		return false
	loadout = loadout.merged({"build": TowerFusion.level_up(loadout.build, index, cfg.slot.fusion)}, true)
	_flash("[디버그] %s Lv%d" % [loadout.build.muzzles[index].name, int(loadout.build.muzzles[index].level)])
	return true


## True while tower `index` has reached the tech level and waits for a tech pick.
func needs_tech(index: int) -> bool:
	return index >= 0 and index < tower_count() and TowerFusion.needs_tech(loadout.build.muzzles[index], cfg.slot.fusion)


func choose_tech(index: int, tech: String) -> bool:
	if is_over() or not needs_tech(index) or not TowerFusion.can_choose_tech(loadout.build.muzzles[index], tech, cfg.slot.fusion):
		return false
	var build := TowerFusion.with_tech(loadout.build, index, tech)
	loadout = loadout.merged({"build": build}, true)
	_flash("테크: %s" % build.muzzles[index].techs[tech].name)
	return true


## Towers this stage hands out (stage `towers`, default all) that the 성도 has unlocked. Others still fill
## reel cells but show as X.
func stage_towers() -> Array:
	var kinds: Array = stage_info().get("towers", cfg.slot.towers.keys())
	return kinds.filter(func(kind): return not bool(cfg.slot.towers[kind].get("locked", false)))


func spin_cost() -> int:
	return int(cfg.slot.cost)


func max_towers() -> int:
	return int(cfg.slot.max_towers)


## Per tower, in tower order: {damage (hp removed), kills, dps (damage per second since it was granted)}.
func tower_stats() -> Array:
	return loadout.build.muzzles.map(func(muzzle):
		var id := int(muzzle.get("id", -1))
		var damage := float(towers.damage_by_tower.get(id, 0.0))
		return {"damage": damage, "kills": int(towers.kills_by_tower.get(id, 0)),
			"dps": damage / maxf(1.0, run_time - float(muzzle.get("since", 0.0)))})


func tower_count() -> int:
	return loadout.build.muzzles.size()


## More towers than the limit: no more spins until fusion brings the count back down.
func is_slot_locked() -> bool:
	return tower_count() > max_towers()


func can_spin() -> bool:
	return not is_over() and not is_slot_locked() and harvest.gold >= spin_cost()


## Spins the slot machine if it is unlocked and affordable; every winning line adds a tower of its symbol.
## Returns whether it spun.
func spin() -> bool:
	if not can_spin() or not harvest.spend(spin_cost()):
		return false
	var grid := SlotMachine.spin(_reel_weights(), _slot_rng)
	_spin_nudges = int(cfg.slot.nudges_per_spin)
	_settle(grid)
	return true


## Nudges usable on the last spin right now: what the spin still allows, capped by the bank.
func nudges_usable() -> int:
	return mini(_spin_nudges, nudge_bank) if last_spin.has("grid") and not is_over() else 0


## A nudge belongs to its spin, so it works even when that spin's wins locked the slot.
func can_nudge() -> bool:
	return nudges_usable() > 0


## Moves one column (0..2) of the last spin down a cell and judges the lines through that column again
## (SlotMachine.nudge_wins): each winning one pays its tower. Spends one banked nudge. Returns whether it nudged.
func nudge(column: int) -> bool:
	if not can_nudge() or column < 0 or column > 2:
		return false
	nudge_bank -= 1
	_spin_nudges -= 1
	_settle(SlotMachine.nudge(last_spin.grid, column, _reel_weights(), _slot_rng), column)
	return true


## Any type ([]) followed by each of the stage's enemy types alone.
func prefer_options() -> Array:
	return [[]] + stage_info().enemies.map(func(type): return [type])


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
	var next: Array = options[posmod(current + (1 if direction >= 0 else -1), options.size())]
	loadout = loadout.merged({"build": TowerBuild.with_prefer(loadout.build, muzzle_index, next)}, true)
	_log("log_targeting", [segment, run_time, muzzle_index, "prefer", ",".join(next)])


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


## Gives up: the run ends as a loss with what it has gathered so far.
func forfeit() -> void:
	if not is_over():
		_end(false, "forfeit")


func summary(log_path := "") -> Dictionary:
	return {"result": result, "reason": end_reason, "stage": stage_index, "segment": segment + 1, "cleared": result == "win",
		"shards": harvest.shards, "first_kills": harvest.first_kills.duplicate(), "run_time": run_time, "level": progress.level, "log_path": log_path}


## Test seam: offers `hand` as if a level-up had happened.
func offer_cards(hand: Array) -> void:
	cards.open(hand)
	_pick_started_ms = Time.get_ticks_msec()
	_events.append({"type": "offer"})


func _start_segment(index: int) -> void:
	segment = index
	harvest.on_segment_reach(index)
	segment_time = 0.0
	_segment_cleared = false
	harvest.set_segment_size(WavePlanner.merged(plan[index]).values().reduce(func(a, n): return a + int(n), 0))
	_segment_kills = 0
	var window := WavePlanner.spawn_seconds(stage_info(), segment)
	var group: Dictionary = cfg.get("spawn_group", {})
	_spawn_queue = []
	for spawner in plan[segment]:
		var sizes := WavePlanner.group_range(stage_info(), segment, spawner, group)
		var schedule := WavePlanner.spawn_schedule(plan[segment][spawner], window, _rng,
			int(sizes[0]), float(group.get("interval", 0.0)), int(sizes[1]))
		for entry in schedule:
			entry.spawner = spawner
		_spawn_queue.append_array(schedule)
	if plan[segment].size() > 1:
		_spawn_queue.assign(_by_time(_spawn_queue))


func _spawn_due() -> void:
	var lane_limit := float(cfg.orbit.lane)
	while not _spawn_queue.is_empty() and _spawn_queue[0].time <= segment_time:
		var entry: Dictionary = _spawn_queue.pop_front()
		var enemy := EnemyFactory.create(entry.type, cfg.enemies[entry.type], orbit, float(stage_info().hp_mult))
		enemy.lane = _rng.randf_range(-lane_limit, lane_limit)
		enemy.wobble_phase = _rng.randf_range(0.0, TAU)
		var spawner: Dictionary = stage_info().spawners[entry.spawner]
		enemy.track = spawner_track(entry.spawner)
		enemy.t = deg_to_rad(float(spawner.angle))
		enemy.position = orbit.point_at(enemy.t) * enemy.track
		swarm.add(enemy)


## Spawn entries ordered by time; entries with the same time keep their order.
static func _by_time(entries: Array[Dictionary]) -> Array[Dictionary]:
	var indexed: Array = []
	for i in entries.size():
		indexed.append([entries[i], i])
	indexed.sort_custom(func(x, y): return x[0].time < y[0].time or (x[0].time == y[0].time and x[1] < y[1]))
	var sorted: Array[Dictionary] = []
	for pair in indexed:
		sorted.append(pair[0])
	return sorted


## Fails fast on a stage whose spawners or segments point at undefined tracks or spawners.
static func _check_stage(stage: Dictionary) -> void:
	for id in stage.spawners:
		assert(stage.tracks.has(stage.spawners[id].track), "stage %s: spawner %s rides an undefined track" % [stage.name, id])
	for index in stage.segments.size():
		assert(stage.segments[index].has("spawn_seconds") and stage.segments[index].has("clear_seconds"), "stage %s: segment %d needs spawn_seconds and clear_seconds" % [stage.name, index + 1])
		for id in stage.segments[index].spawns:
			assert(stage.spawners.has(id), "stage %s: segment %d spawns from undefined spawner %s" % [stage.name, index + 1, id])


## Off when `hero.enabled` is false (this version: towers only).
func is_hero_enabled() -> bool:
	return bool(cfg.hero.get("enabled", true))


func _hero_attack(dt: float, center: Vector2) -> void:
	if not is_hero_enabled():
		return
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
	if not hits.is_empty():
		_add_effect({"kind": "ring", "at": center, "radius": hero.radius, "color": Color.WHITE})


func _remove_dead() -> void:
	var gained := 0
	for enemy in swarm.take_dead():
		_segment_kills += 1
		gained += enemy.xp
		harvest.on_kill(enemy)
	if gained > 0 and cfg.cards_enabled:
		progress = XpTrack.gain(progress, gained, cfg.xp)
		_sync_muzzles()


## Judges `grid`, hands out a tower for every win and shows the result.
## `nudged` = the column a nudge moved (only its lines are judged), -1 for a spin.
func _settle(grid: Array, nudged := -1) -> void:
	var slot: Dictionary = cfg.slot
	var wins := SlotMachine.winning_lines(grid, slot.joker, stage_towers()) if nudged < 0 else SlotMachine.nudge_wins(grid, nudged, slot.joker, stage_towers())
	_grant_towers(wins.map(func(w): return w.symbol))
	last_spin = {"grid": grid, "wins": wins}
	_events.append({"type": "spin", "grid": grid, "wins": wins})
	_flash("꽝" if wins.is_empty() else "당첨! " + ", ".join(wins.map(func(w): return slot.towers[w.symbol].name)))


func _reel_weights() -> Dictionary:
	return SlotMachine.reel_weights(cfg.slot, stage_towers())


func _grant_towers(kinds: Array) -> void:
	var build: Dictionary = loadout.build
	for kind in kinds:
		var tower_def := _tower_def(kind).merged({"id": _next_tower_id, "since": run_time}, true)
		_next_tower_id += 1
		build = TowerBuild.with_tower(build, kind, tower_def, cfg.muzzle)
	loadout = loadout.merged({"build": build, "tower_ready": not build.muzzles.is_empty()}, true)


func _tower_def(kind: String) -> Dictionary:
	var tower_def: Dictionary = cfg.slot.towers[kind]
	return tower_def.merged({"floor": float(cfg.orbit.pull_floor)}, true) if tower_def.get("attack", "") == "pull" else tower_def


func _mine_income() -> float:
	var income := 0.0
	for muzzle in loadout.build.muzzles:
		income += float(muzzle.get("gold_per_sec", 0.0))
	return income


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


func _end(won: bool, reason: String) -> void:
	result = "win" if won else "lose"
	end_reason = reason
	cards.close()
	var log_path := ""
	if _logger != null:
		log_path = _logger.finish(result, segment, run_time, loadout)
	_events.append({"type": "ended", "summary": summary(log_path)})


func _sweep_limit() -> float:
	return WavePlanner.clear_seconds(stage_info(), plan.size() - 1)


func _log_segment_end() -> void:
	_log("log_segment_end", [segment, swarm.size(), _segment_kills, swarm.heal_pulses])


func _log(method: String, args: Array) -> void:
	if _logger != null:
		_logger.callv(method, args)


func _flash(text: String) -> void:
	_events.append({"type": "flash", "text": text})


func _add_effect(effect: Dictionary) -> void:
	_events.append({"type": "effect", "effect": effect})
