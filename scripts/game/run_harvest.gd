class_name RunHarvest
extends RefCounted
## 수확 tally for one stage run: shards (meta currency, banked when the run ends) and gold (spent
## in-run on spins). Kills share a per-segment budget: each kill drops gold / shards with a chance of
## budget / segment size, so a segment pays about the same however many enemies it has. Enemy types with a
## `bounty` ({gold, shards}) pay it on top. Clearing a segment and the stage clear pay fixed bonuses.
## Drops use their own seeded stream.

var shards := 0.0
var gold := 0.0
var kills := 0

var _gold_cfg: Dictionary
var _shards_cfg: Dictionary
var _reward_mult: float
var _enemies: Dictionary
var _clear_bonus: float
var _segment_size := 1
var _rng := RandomNumberGenerator.new()


## `cfg` = the run config (gold, shards, enemies sections); `stage` = the stage being played.
func _init(cfg: Dictionary, stage: Dictionary, rng_seed: int) -> void:
	_gold_cfg = cfg.gold
	_shards_cfg = cfg.shards
	_reward_mult = float(stage.reward_mult)
	_enemies = cfg.enemies
	_clear_bonus = float(stage.clear_bonus)
	_rng.seed = rng_seed
	gold = float(cfg.gold.start)


## Enemies in the segment being played: the kill budgets are spread over them.
func set_segment_size(size: int) -> void:
	_segment_size = maxi(1, size)


## Expected gold per kill (a value above 1 always drops its whole part).
func gold_chance() -> float:
	return float(_gold_cfg.kill_budget) / _segment_size


## Expected shards per kill. Cursor kills pay a bonus so the hero attack stays worth using.
func shard_chance(by_cursor: bool) -> float:
	var bonus := 1.0 + float(_shards_cfg.cursor_bonus) if by_cursor else 1.0
	return float(_shards_cfg.kill_budget) * float(_shards_cfg.gain_mult) * bonus * _reward_mult / _segment_size


func on_kill(enemy: Enemy) -> void:
	kills += 1
	gold += _drop(gold_chance())
	shards += _drop(shard_chance(enemy.killed_by_cursor))
	var bounty: Dictionary = _enemies.get(enemy.type, {}).get("bounty", {})
	gold += float(bounty.get("gold", 0.0))
	shards += float(bounty.get("shards", 0.0)) * float(_shards_cfg.gain_mult) * _reward_mult


func on_segment_clear() -> void:
	gold += float(_gold_cfg.segment_bonus)
	shards += float(_shards_cfg.segment_bonus) * _reward_mult


func on_clear() -> void:
	shards += _clear_bonus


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
