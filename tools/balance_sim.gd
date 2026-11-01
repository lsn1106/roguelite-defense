extends SceneTree
## Headless balance simulation: card strategies × cursor modes.
## Cursor "chase" snaps onto a chest if any, else the furthest-traveled enemy, every step (an idealized player);
## "early" chases only for the first EARLY_SEGMENTS segments; "none" never attacks.
## Usage: Godot --headless --path . --script res://tools/balance_sim.gd
## SIM_QUICK=1 runs only the chase cursor with fewer seeds, for fast tuning iterations.
## Each strategy also prints the mean orbit count at the end of every segment (lost runs count as the cap).

const SEEDS := 12
const QUICK_SEEDS := 6
const STEP := 0.1
const MAX_STEPS := 200000
const EARLY_SEGMENTS := 2
const OFFSCREEN := Vector2(99999, 99999)
const CURSOR_MODES := ["chase", "early", "none"]

var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	if root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		root.add_child(config_node)
	await process_frame
	var strategies := {
		"random": func(_hand: Array): return -1,
		"no_hero": func(hand: Array): return _prefer(hand, func(c): return not CardPool.is_hero_card(c)),
		"hero_first": func(hand: Array): return _prefer(hand, func(c): return CardPool.is_hero_card(c)),
		"ability_first": func(hand: Array): return _prefer(hand, func(c): return c.kind == "ability"),
		"tower_stat_first": func(hand: Array): return _prefer(hand, func(c): return c.kind == "upgrade" and not CardPool.is_hero_card(c)),
	}
	var is_quick := OS.get_environment("SIM_QUICK") == "1"
	var seeds := QUICK_SEEDS if is_quick else SEEDS
	for cursor_mode in (["chase"] if is_quick else CURSOR_MODES):
		print("--- cursor: %s" % cursor_mode)
		for name in strategies:
			_run_strategy(name, strategies[name], cursor_mode, seeds)
	quit()


## Index of a random card matching `predicate`, or -1 to fall back to a random card.
func _prefer(hand: Array, predicate: Callable) -> int:
	var matches := range(hand.size()).filter(func(i): return predicate.call(hand[i]))
	return matches[_rng.randi_range(0, matches.size() - 1)] if not matches.is_empty() else -1


func _run_strategy(name: String, choose: Callable, cursor_mode: String, seeds: int) -> void:
	var totals := {"wins": 0, "segments": 0, "level": 0, "peak": 0, "pulses": 0, "hero_cards": 0, "chest_cards": 0, "fired": 0, "hit": 0}
	var timeline: Array[float] = []
	for i in seeds:
		_rng.seed = i
		var game: Node = load("res://scenes/main.tscn").instantiate()
		game.process_mode = Node.PROCESS_MODE_DISABLED
		game.logging_enabled = false
		root.get_node("Config").data.seed = i + 1
		root.add_child(game)
		var result := _play(game, choose, cursor_mode)
		var counts: Array = result.timeline
		result.erase("timeline")
		for key in result:
			totals[key] += result[key]
		timeline.resize(counts.size())
		for s in counts.size():
			timeline[s] += float(counts[s]) / seeds
		game.free()
	print("%-17s win %2d/%d  seg %4.1f  lvl %4.1f  peak %5.1f  pulses %5.1f  hero picks %4.1f  chest cards %4.1f  bullet acc %3d%%" % [
		name, totals.wins, seeds, float(totals.segments) / seeds, float(totals.level) / seeds,
		float(totals.peak) / seeds, float(totals.pulses) / seeds, float(totals.hero_cards) / seeds,
		float(totals.chest_cards) / seeds, roundi(100.0 * totals.hit / maxf(1.0, totals.fired)),
	])
	print("    orbit by segment: " + " ".join(timeline.map(func(n): return "%3d" % roundi(n))))


func _play(game: Node, choose: Callable, cursor_mode: String) -> Dictionary:
	var peak := 0
	var hero_cards := 0
	var steps := 0
	var cap := int(game.cfg.orbit_cap)
	var timeline: Array = []
	timeline.resize(int(game.cfg.segment_count))
	timeline.fill(cap)
	while game.state != game.State.ENDED and steps < MAX_STEPS:
		steps += 1
		match game.state:
			game.State.PICKING:
				var hand: Array = game._offered
				var index: int = choose.call(hand)
				index = index if index >= 0 else _rng.randi_range(0, hand.size() - 1)
				hero_cards += 1 if CardPool.is_hero_card(hand[index]) else 0
				game.choose_card(index)
			game.State.PICKING_MUZZLE:
				var eligible: Array[int] = game.eligible_muzzles_for_pending()
				game.choose_muzzle(eligible[_rng.randi_range(0, eligible.size() - 1)])
			_:
				var is_cursor_off: bool = cursor_mode == "none" or (cursor_mode == "early" and game.segment >= EARLY_SEGMENTS)
				game.cursor_override = OFFSCREEN if is_cursor_off else _chase_target(game)
				game._step(STEP)
				peak = maxi(peak, game.enemies.size())
				timeline[mini(game.segment, timeline.size() - 1)] = game.enemies.size()
	var total_picks := 0
	for id in game.run.picks:
		total_picks += game.run.picks[id]
	return {
		"chest_cards": total_picks - game.progress.level,
		"wins": 1 if game.last_result == "win" else 0,
		"segments": game.segment + 1,
		"level": game.progress.level,
		"peak": peak,
		"pulses": game.heal_pulse_count,
		"hero_cards": hero_cards,
		"fired": game.towers.bullets_fired,
		"hit": game.towers.bullets_hit,
		"timeline": timeline,
	}


## Breaks chests first, otherwise follows the furthest-traveled enemy.
func _chase_target(game: Node) -> Vector2:
	if not game.chests.chests.is_empty():
		return game.chests.chests[0].position
	var target: Enemy = null
	for enemy: Enemy in game.enemies:
		if target == null or enemy.traveled > target.traveled:
			target = enemy
	return target.position if target != null else OFFSCREEN
