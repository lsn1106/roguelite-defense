class_name EnemyFactory
extends RefCounted
## Builds enemies from config. An Enemy (native/src/enemy.h) is a handle: it holds its own data until
## added to an EnemySwarm, then refers to the swarm's array slot.


## `hp_scale` multiplies max hp (the stage's hp_mult).
static func create(type_id: String, cfg: Dictionary, orbit: Orbit, hp_scale := 1.0) -> Enemy:
	var enemy := Enemy.new()
	enemy.type = type_id
	enemy.max_hp = float(cfg.hp) * hp_scale
	enemy.hp = enemy.max_hp
	enemy.speed = float(cfg.speed)
	enemy.radius = float(cfg.radius)
	enemy.color = Color.html(cfg.color)
	enemy.has_regen = bool(cfg.get("regen", false))
	enemy.xp = int(cfg.get("xp", 1))
	enemy.position = orbit.point_at(enemy.t)
	return enemy
