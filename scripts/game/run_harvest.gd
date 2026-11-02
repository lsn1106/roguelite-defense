class_name RunHarvest
extends RefCounted
## 수확 tally for one stage run: shards (meta currency, banked when the run ends) and gold (spent
## in-run on installs). Holds every reward rule: kills, chests, stage clear, cursor bonus.

var shards := 0.0
var gold := 0.0
var kills := 0

var _shards_cfg: Dictionary
var _gold_per_xp: float
var _reward_mult: float
var _chest_shards: float
var _clear_bonus: float


## `cfg` = the run config (shards, gold, chest sections); `stage` = the stage being played.
func _init(cfg: Dictionary, stage: Dictionary) -> void:
	_shards_cfg = cfg.shards
	_gold_per_xp = float(cfg.gold.per_xp)
	_reward_mult = float(stage.reward_mult)
	_chest_shards = float(cfg.chest.shards)
	_clear_bonus = float(stage.clear_bonus)
	gold = float(cfg.gold.start)


## Shards for one kill. Cursor kills pay a bonus so the hero attack stays worth using.
func shards_for_kill(xp: int, by_cursor: bool) -> float:
	var bonus := 1.0 + float(_shards_cfg.cursor_bonus) if by_cursor else 1.0
	return float(xp) * float(_shards_cfg.per_xp) * float(_shards_cfg.gain_mult) * bonus * _reward_mult


func on_kill(enemy: Enemy) -> void:
	kills += 1
	shards += shards_for_kill(enemy.xp, enemy.killed_by_cursor)
	gold += float(enemy.xp) * _gold_per_xp


## Returns the shards the chest paid.
func on_chest() -> float:
	var reward := _chest_shards * _reward_mult * float(_shards_cfg.gain_mult)
	shards += reward
	return reward


func on_clear() -> void:
	shards += _clear_bonus


## Spends gold if there is enough; returns whether it did.
func spend(amount: float) -> bool:
	if gold < amount:
		return false
	gold -= amount
	return true
