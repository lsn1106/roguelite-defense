class_name RunHarvest
extends RefCounted
## 수확 tally for one stage run: gold (spent in-run on spins) and shards (meta currency, banked when the
## run ends). Kills share a per-segment gold budget: each kill drops gold with a chance of budget / segment
## size, so a segment pays about the same however many enemies it has; enemy types with a `bounty.gold` pay it
## on top, and emptying the orbit pays a gold bonus. Shards come only from firsts, each paid once ever:
## passing a segment (`segments[].shards`; the last one is not passed but cleared), the first kill of an enemy type (`first_kill_shards`) and the
## stage clear (`clear_bonus`). `claimed` (MetaState.claimed) is what earlier runs already got. While the stage
## is not cleared, entering the best segment reached so far pays its shards again (once a run), so a player
## stuck there still earns a little.
## Drops use their own seeded stream.

var shards := 0.0
var gold := 0.0
var kills := 0
var first_kills: Array = []  # enemy types first killed in this run

var _gold_cfg: Dictionary
var _enemies: Dictionary
var _stage: Dictionary
var _claimed: Dictionary
var _passed: Array = []  # segment indices paid in this run
var _repeated := false  # the best segment's repeat was paid in this run
var _segment_size := 1
var _rng := RandomNumberGenerator.new()


## `cfg` = the run config (gold and enemies sections); `stage` = the stage being played.
func _init(cfg: Dictionary, stage: Dictionary, rng_seed: int, claimed := {}) -> void:
	_gold_cfg = cfg.gold
	_enemies = cfg.enemies
	_stage = stage
	_claimed = {"segments": 0, "cleared": false, "first_kills": [], "best": 0}.merged(claimed, true)
	_rng.seed = rng_seed
	gold = float(cfg.gold.start)


## Enemies in the segment being played: the kill budget is spread over them.
func set_segment_size(size: int) -> void:
	_segment_size = maxi(1, size)


## Expected gold per kill (a value above 1 always drops its whole part).
func gold_chance() -> float:
	return float(_gold_cfg.kill_budget) / _segment_size


func on_kill(enemy: Enemy) -> void:
	kills += 1
	gold += _drop(gold_chance())
	var info: Dictionary = _enemies.get(enemy.type, {})
	gold += float(info.get("bounty", {}).get("gold", 0.0))
	if info.has("first_kill_shards") and not first_kills.has(enemy.type) and not _claimed.first_kills.has(enemy.type):
		first_kills.append(enemy.type)
		shards += float(info.first_kill_shards)


## The orbit emptied after the segment spawned everything.
func on_segment_clear() -> void:
	gold += float(_gold_cfg.segment_bonus)


## Segment `index` (0-based) starts: the best segment reached before (stage not cleared) pays a repeat.
func on_segment_reach(index: int) -> void:
	if _claimed.cleared or _repeated or index != int(_claimed.best) - 1 or index >= _stage.segments.size():
		return
	_repeated = true
	shards += float(_stage.segments[index].get("shards", 0.0))


## Segment `index` (0-based) is over and the run goes on to the next one.
func on_segment_pass(index: int) -> void:
	if index < int(_claimed.segments) or _passed.has(index) or index >= _stage.segments.size():
		return
	_passed.append(index)
	shards += float(_stage.segments[index].get("shards", 0.0))


func on_clear() -> void:
	if not _claimed.cleared:
		shards += float(_stage.clear_bonus)


## Adds gold from other sources than kills (e.g. gold mines).
func earn(amount: float) -> void:
	gold += amount


## Spends gold if there is enough; returns whether it did.
func spend(amount: float) -> bool:
	if gold < amount:
		return false
	gold -= amount
	return true


## The whole part of `expected`, plus one more with the chance of its fraction.
func _drop(expected: float) -> float:
	var whole := floorf(expected)
	return whole + (1.0 if _rng.randf() < expected - whole else 0.0)
