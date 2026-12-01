class_name EconomyForecast
extends RefCounted
## Expected income of a stage played to the end, from config (the same rules RunHarvest pays by):
## a segment killed off pays its gold kill budget, the clear bonus and each enemy type's gold `bounty`;
## a first playthrough pays the shard firsts. Slot wins per
## spin and per nudge are estimated with the real SlotMachine (seeded). Ignores the tower cap (a locked slot
## waits for a fusion before it spins again).


## Gold of one segment whose enemies (`counts`: {type: n}) all die and which is cleared.
static func segment_gold(cfg: Dictionary, counts: Dictionary) -> float:
	return float(cfg.gold.kill_budget) + float(cfg.gold.segment_bonus) + _bounty(cfg, counts, "gold")


## Shards per segment of a first playthrough (`planned` = WavePlanner.plan): the segment's own shards (none
## on the last, which pays the clear bonus instead) and the first kill of each type it brings first.
static func first_run_shards(cfg: Dictionary, stage: Dictionary, planned: Array) -> Array:
	var seen := {}
	var result: Array = []
	for i in planned.size():
		var is_last := i == planned.size() - 1
		var shards := float(stage.clear_bonus) if is_last else float(stage.segments[i].get("shards", 0.0))
		for type in WavePlanner.merged(planned[i]):
			if not seen.has(type):
				seen[type] = true
				shards += float(cfg.enemies.get(type, {}).get("first_kill_shards", 0.0))
		result.append(shards)
	return result


## Mean towers won per spin (`spin`, exact) and per nudge right after it (`nudge`, on the column that pays
## most on average over the new top symbol; a nudge re-judges the lines through its column), when only `towers` can win
## (the other kinds still fill the reels). For the nudge, grids are sampled from the real SlotMachine (seeded).
static func spin_odds(cfg: Dictionary, towers: Array, samples: int, rng_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var weights := SlotMachine.reel_weights(cfg.slot, towers)
	var total := 0.0
	for weight in weights.values():
		total += float(weight)
	var nudges := 0.0
	for i in samples:
		var grid := SlotMachine.spin(weights, rng)
		var best := 0.0
		for column in 3:
			var expected := 0.0
			for symbol in weights:
				expected += float(weights[symbol]) / total * SlotMachine.nudge_wins(SlotMachine.nudged(grid, column, symbol), column, cfg.slot.joker, towers).size()
			best = maxf(best, expected)
		nudges += best
	return {"spin": spin_wins(weights, cfg.slot.joker, towers), "nudge": nudges / samples}


## Exact mean towers per spin: every line pays a tower when its 3 cells are that tower or jokers (not all
## jokers), and one of every tower when all 3 are jokers; cells are independent draws of `weights`.
static func spin_wins(weights: Dictionary, joker: String, towers: Array) -> float:
	var total := 0.0
	for weight in weights.values():
		total += float(weight)
	var wild := float(weights.get(joker, 0.0)) / total
	var per_line := towers.size() * pow(wild, 3)
	for tower in towers:
		per_line += pow(float(weights.get(tower, 0.0)) / total + wild, 3) - pow(wild, 3)
	return SlotMachine.LINES.size() * per_line


## The kinds that can win when 1, 2, … of the reel's tower kinds pay (config order; the rest show as X):
## the reels themselves stay as configured.
static func winning_sets(cfg: Dictionary) -> Array:
	var weighted: Array = cfg.slot.towers.keys().filter(func(kind): return float(cfg.slot.towers[kind].weight) > 0.0)
	return range(1, weighted.size() + 1).map(func(n): return weighted.slice(0, n))


## Nudges used per segment: one per spin at most, from a bank that starts at `start` and grows by
## `per_segment` each time a segment ends.
static func nudges_used(spins: Array, start: int, per_segment: int) -> Array:
	var bank := start
	var used: Array = []
	for count in spins:
		var spent := mini(bank, int(count))
		used.append(spent)
		bank += per_segment - spent
	return used


static func _bounty(cfg: Dictionary, counts: Dictionary, currency: String) -> float:
	var total := 0.0
	for type in counts:
		total += int(counts[type]) * float(cfg.enemies.get(type, {}).get("bounty", {}).get(currency, 0.0))
	return total
