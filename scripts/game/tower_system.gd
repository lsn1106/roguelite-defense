class_name TowerSystem
extends RefCounted
## Fires every muzzle of the hero tower and advances its shots. Delivery depends on the muzzle:
## plain muzzles fire straight bullets (can miss), "laser" hits instantly, "homing" fires missiles.
## Visual events are reported through `on_effect(effect: Dictionary)`.

var cooldowns: Array[float] = []
var projectiles: Array[Projectile] = []
var bullets: Array[Bullet] = []
var bullets_fired := 0
var bullets_hit := 0


static func muzzle_color(muzzle: Dictionary, tower_cfg: Dictionary, abilities_cfg: Dictionary) -> Color:
	if muzzle.abilities.is_empty():
		return Color.html(tower_cfg.color)
	return Color.html(abilities_cfg[muzzle.abilities[0]].color)


func update(dt: float, build: Dictionary, tower_cfg: Dictionary, enemies: Array[Enemy], abilities_cfg: Dictionary, on_effect: Callable) -> void:
	cooldowns.resize(build.muzzles.size())
	for i in build.muzzles.size():
		cooldowns[i] = maxf(0.0, cooldowns[i] - dt)
		if cooldowns[i] <= 0.0:
			var stats := TowerBuild.muzzle_stats(build, i, tower_cfg, abilities_cfg)
			_fire(i, build.muzzles[i], stats, tower_cfg, enemies, abilities_cfg, on_effect)
	_update_projectiles(dt, enemies, abilities_cfg, on_effect)
	_update_bullets(dt, enemies, abilities_cfg, on_effect)


func _fire(index: int, muzzle: Dictionary, stats: Dictionary, tower_cfg: Dictionary, enemies: Array[Enemy], abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var is_homing: bool = "homing" in muzzle.abilities
	var target := Combat.pick_target(enemies, INF if is_homing else stats.range, muzzle.targeting, muzzle.prefer)
	if target == null:
		return
	cooldowns[index] = stats.interval
	if is_homing:
		projectiles.append(Projectile.new(Vector2.ZERO, target, stats.damage, muzzle.abilities, float(abilities_cfg.homing.speed)))
		return
	var color := muzzle_color(muzzle, tower_cfg, abilities_cfg)
	if "laser" in muzzle.abilities:
		on_effect.call({"kind": "line", "to": target.position, "color": color, "width": 2.0})
		_hit(enemies, target, stats.damage, muzzle.abilities, abilities_cfg, on_effect)
		return
	var speed := float(tower_cfg.bullet_speed)
	var aim := Bullet.aim_point(target.position, target.velocity, speed, float(tower_cfg.aim_lead))
	bullets.append(Bullet.new(Vector2.ZERO, aim, stats.damage, muzzle.abilities, speed, stats.range, color))
	bullets_fired += 1


func _update_bullets(dt: float, enemies: Array[Enemy], abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var flying: Array[Bullet] = []
	for bullet in bullets:
		var hit := bullet.step(dt, enemies)
		if hit != null:
			bullets_hit += 1
			_hit(enemies, hit, bullet.damage, bullet.abilities, abilities_cfg, on_effect)
		if not bullet.is_done:
			flying.append(bullet)
	bullets = flying


func _update_projectiles(dt: float, enemies: Array[Enemy], abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var flying: Array[Projectile] = []
	for missile in projectiles:
		if not missile.step(dt):
			flying.append(missile)
		elif missile.has_hit:
			_hit(enemies, missile.target, missile.damage, missile.abilities, abilities_cfg, on_effect)
	projectiles = flying


func _hit(enemies: Array[Enemy], target: Enemy, damage: float, abilities: Array, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	Combat.apply_hit(enemies, target, damage, abilities, abilities_cfg)
	if "splash" in abilities:
		var splash: Dictionary = abilities_cfg.splash
		on_effect.call({"kind": "ring", "at": target.position, "radius": float(splash.radius), "color": Color.html(splash.color)})
