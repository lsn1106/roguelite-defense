class_name EnemySwarm
extends RefCounted
## The enemies on the orbit: movement (with regen heal pulses), area and target queries, and removal
## of the dead. Owns the spatial index (EnemyGrid) and keeps it current, so queries always see
## up-to-date positions without callers re-indexing.

var enemies: Array[Enemy] = []  # callers read it (drawing, HUD); change it only through this module
var heal_pulses := 0  # pulses emitted so far

var _orbit: Orbit
var _motion: EnemyMotion
var _regen_radius := 0.0
var _regen_ratio := 0.0
var _grid := EnemyGrid.new()
var _is_index_stale := true


## `motion_cfg` = config.orbit (shrink + jitter), `regen_cfg` = config.regen; {} disables each.
func _init(orbit: Orbit, motion_cfg := {}, regen_cfg := {}) -> void:
	_orbit = orbit
	_motion = EnemyMotion.from_config(motion_cfg, regen_cfg)
	_regen_radius = float(regen_cfg.get("radius", 0.0))
	_regen_ratio = float(regen_cfg.get("ratio", 0.0))


func add(enemy: Enemy) -> void:
	enemies.append(enemy)
	_is_index_stale = true


func size() -> int:
	return enemies.size()


func is_empty() -> bool:
	return enemies.is_empty()


## Moves every enemy, then resolves this frame's regen heal pulses. Returns the pulse centers.
func step(dt: float) -> Array[Vector2]:
	var pulses: Array[Vector2] = []
	for enemy in enemies:
		if enemy.advance(dt, _orbit, _motion):
			pulses.append(enemy.position)
	_reindex()
	for at in pulses:
		heal_pulses += 1
		heal_pulse(at, _regen_radius, _regen_ratio)
	return pulses


## Enemies whose body overlaps the circle (dead ones included; callers decide).
func in_circle(center: Vector2, radius: float) -> Array[Enemy]:
	if _is_index_stale:
		_reindex()
	var hits: Array[Enemy] = []
	for enemy: Enemy in _grid.candidates(center, radius):
		if enemy.position.distance_to(center) <= radius + enemy.radius:
			hits.append(enemy)
	return hits


## Heals every living, damaged enemy in the circle by `ratio` of its max hp. Returns how many.
func heal_pulse(center: Vector2, radius: float, ratio: float) -> int:
	var healed := 0
	for enemy in in_circle(center, radius):
		if enemy.is_dead() or enemy.hp >= enemy.max_hp:
			continue
		enemy.heal(enemy.max_hp * ratio)
		healed += 1
	return healed


## Picks a living enemy within `attack_range` of the center, ranked by the targeting `mode` (see Targeting).
## When `prefer_type` names an enemy type present in range, only that type is considered;
## otherwise every enemy in range is, so the muzzle never idles.
func pick_target(attack_range: float, mode := Targeting.DEFAULT_MODE, prefer_type := TowerBuild.ANY_TYPE) -> Enemy:
	if prefer_type != TowerBuild.ANY_TYPE:
		var preferred := _best(attack_range, mode, prefer_type)
		if preferred != null:
			return preferred
	return _best(attack_range, mode, TowerBuild.ANY_TYPE)


## Removes the dead and returns them (in orbit order) for rewards.
func take_dead() -> Array[Enemy]:
	var dead: Array[Enemy] = []
	for enemy in enemies:  # most frames kill nothing: scan before rebuilding the array
		if enemy.hp <= 0.0:
			dead.append(enemy)
	if dead.is_empty():
		return dead
	var alive: Array[Enemy] = []
	for enemy in enemies:
		if enemy.hp > 0.0:
			alive.append(enemy)
	enemies = alive
	_is_index_stale = true
	return dead


func _best(attack_range: float, mode: String, only_type: String) -> Enemy:
	var best: Enemy = null
	var best_score := -INF
	for enemy in enemies:
		if enemy.is_dead() or enemy.position.length() > attack_range:
			continue
		if only_type != TowerBuild.ANY_TYPE and enemy.type != only_type:
			continue
		var score := Targeting.score(enemy, mode)
		if best == null or score > best_score:
			best = enemy
			best_score = score
	return best


func _reindex() -> void:
	_grid.rebuild(enemies)
	_is_index_stale = false
