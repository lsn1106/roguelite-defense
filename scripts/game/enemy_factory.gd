class_name EnemyFactory
extends RefCounted
## Builds enemies from config. An Enemy (native/src/enemy.h) is a handle: it holds its own data until
## added to an EnemySwarm, then refers to the swarm's array slot.


## A non-empty `elite_cfg` makes this an elite: same type, scaled stats (see config.elite).
## `hp_scale` multiplies max hp (the stage's hp_mult).
static func create(type_id: String, cfg: Dictionary, orbit: Orbit, elite_cfg := {}, hp_scale := 1.0) -> Enemy:
	var enemy := Enemy.new()
	enemy.type = type_id
	enemy.is_elite = not elite_cfg.is_empty()
	enemy.max_hp = float(cfg.hp) * float(elite_cfg.get("hp_mult", 1.0)) * hp_scale
	enemy.hp = enemy.max_hp
	enemy.speed = float(cfg.speed) * float(elite_cfg.get("speed_mult", 1.0))
	enemy.radius = float(cfg.radius) * float(elite_cfg.get("radius_mult", 1.0))
	enemy.color = Color.html(cfg.color)
	enemy.has_regen = bool(cfg.get("regen", false))
	enemy.xp = int(cfg.get("xp", 1)) * int(elite_cfg.get("xp_mult", 1))
	enemy.position = orbit.point_at(enemy.t)
	return enemy
