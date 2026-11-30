class_name TowerSystem
extends RefCounted
## Fires every muzzle of the hero tower and advances its shots. Delivery depends on the muzzle:
## plain muzzles fire straight bullets (can miss; `shots` of them fanned over `spread` degrees, each piercing
## `pierce` enemies and scattered up to the tower's `jitter_deg`), "laser" hits instantly, "homing" fires missiles.
## Slot towers may set `attack`: "melee" hits every enemy within range of the base, "pull" drags its
## target's orbit inward (no damage, down to `floor`), "none" never fires (e.g. the gold mine).
## Missiles with "tractor" circle their target (`circle_radius`, `circle_seconds`) and hold the bullets within
## their `radius`: held bullets turn toward that target, fly without spending distance for up to
## `hold_seconds` and gain the missile's pierce bonus once (see Bullet.pull).
## Bullets with "ride" turn onto the orbit at their first hit (see Bullet.ride_on). "sticky" throws a patch
## onto its target's spot that slows every enemy inside while it lasts (`zones`); "frost" hits every enemy
## in a close cone toward the target, with bonus damage on the ones already slowed.
## Visual events are reported through `on_effect(effect: Dictionary)`. Hits are tallied per tower `id`
## (`damage_by_tower`: hp removed, overkill not counted; `kills_by_tower`).

var cooldowns: Array[float] = []
var projectiles: Array[Projectile] = []
var bullets: Array[Bullet] = []
var zones: Array = []  # sticky lines {direction, points, radius, left, on, factor, blast_mult} (see sticky_line)
const STICKY_DIRECTIONS: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]  # east, west, north, south
const ZONE_SLOW_SECONDS := 0.2  # slow refreshed every step inside a patch; lingers this long after leaving

var bullets_fired := 0
var bullets_hit := 0
var damage_by_tower := {}  # tower id -> hp removed
var kills_by_tower := {}  # tower id -> enemies killed
var rng := RandomNumberGenerator.new()  # bullet scatter (`jitter_deg`); seeded by the run
var orbit: Orbit = null  # base orbit for riding bullets ("ride" ability); none ride without it


static func muzzle_color(muzzle: Dictionary, tower_cfg: Dictionary, abilities_cfg: Dictionary) -> Color:
	if muzzle.has("color"):
		return Color.html(muzzle.color)
	if muzzle.abilities.is_empty():
		return Color.html(tower_cfg.color)
	return Color.html(abilities_cfg[muzzle.abilities[0]].color)


func update(dt: float, build: Dictionary, tower_cfg: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	cooldowns.resize(build.muzzles.size())
	for i in build.muzzles.size():
		cooldowns[i] = maxf(0.0, cooldowns[i] - dt)
		if cooldowns[i] <= 0.0:
			var stats := TowerBuild.muzzle_stats(build, i, tower_cfg, abilities_cfg)
			_fire(i, build.muzzles[i], stats, tower_cfg, swarm, abilities_cfg, on_effect)
	_update_projectiles(dt, swarm, abilities_cfg, on_effect)
	_update_bullets(dt, swarm, abilities_cfg, on_effect)
	_update_zones(dt, swarm)


func _fire(index: int, muzzle: Dictionary, stats: Dictionary, tower_cfg: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	match str(muzzle.get("attack", "shot")):
		"none":
			return
		"melee":
			_melee(index, muzzle, stats, tower_cfg, swarm, abilities_cfg, on_effect)
			return
		"pull":
			_pull(index, muzzle, stats, tower_cfg, swarm, abilities_cfg, on_effect)
			return
	if "sticky" in muzzle.abilities:
		cooldowns[index] = stats.interval
		var sticky: Dictionary = abilities_cfg.sticky
		for direction: Vector2 in STICKY_DIRECTIONS.slice(0, int(stats.patch_lines)):
			zones.append(sticky_line(direction, sticky, float(stats.patch_seconds), float(stats.patch_blast_mult)))
		return
	var is_homing: bool = "homing" in muzzle.abilities
	var target := swarm.pick_target(INF if is_homing or stats.any_range else stats.range, muzzle.targeting, muzzle.prefer, rng)
	if target == null:
		return
	cooldowns[index] = stats.interval
	if "frost" in muzzle.abilities:
		_frost(target, muzzle, stats, swarm, abilities_cfg, on_effect)
		return
	if is_homing:
		var missile := Projectile.new(Vector2.ZERO, target, stats.damage, muzzle.abilities, float(abilities_cfg.homing.speed) * float(stats.speed_mult)).with_splash_radius(stats.splash_radius).from_tower(int(muzzle.get("id", -1)))
		if "tractor" in muzzle.abilities:
			missile = missile.circling(float(abilities_cfg.tractor.circle_radius), float(abilities_cfg.tractor.circle_seconds)).with_pierce_bonus(stats.pierce_bonus)
		projectiles.append(missile)
		return
	var color := muzzle_color(muzzle, tower_cfg, abilities_cfg)
	if "laser" in muzzle.abilities:
		on_effect.call({"kind": "line", "to": target.position, "color": color, "width": 2.0})
		_hit(swarm, target, stats.damage, muzzle.abilities, abilities_cfg, on_effect, int(muzzle.get("id", -1)))
		return
	var speed := float(tower_cfg.bullet_speed)
	var aim := Bullet.aim_point(target.position, target.velocity, speed, float(tower_cfg.aim_lead))
	var shots := int(stats.shots)
	var jitter := deg_to_rad(float(tower_cfg.get("jitter_deg", 0.0)))
	for shot in shots:
		var fan := 0.0 if shots == 1 else deg_to_rad(float(stats.spread)) * (float(shot) / (shots - 1) - 0.5)
		var heading := aim.rotated(fan + (rng.randf_range(-jitter, jitter) if jitter > 0.0 else 0.0))
		var bullet := Bullet.new(Vector2.ZERO, heading, stats.damage, muzzle.abilities, speed, stats.range, color, int(stats.pierce)).with_hit_radius(stats.bullet_radius).from_tower(int(muzzle.get("id", -1)))
		if "ride" in muzzle.abilities and orbit != null:
			bullet.ride_on(orbit, deg_to_rad(float(abilities_cfg.ride.angle_deg)), float(abilities_cfg.ride.hit_radius))
		bullets.append(bullet)
	bullets_fired += shots


## Hits every living enemy within range of the base; waits (no cooldown) while none is there.
func _melee(index: int, muzzle: Dictionary, stats: Dictionary, tower_cfg: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var hits := swarm.in_circle(Vector2.ZERO, stats.range).filter(func(e): return not e.is_dead())
	if hits.is_empty():
		return
	cooldowns[index] = stats.interval
	for enemy: Enemy in hits:
		_hit(swarm, enemy, stats.damage, muzzle.abilities, abilities_cfg, func(_e): pass, int(muzzle.get("id", -1)))
	on_effect.call({"kind": "ring", "at": Vector2.ZERO, "radius": stats.range, "color": muzzle_color(muzzle, tower_cfg, abilities_cfg)})


## Hits every living enemy within range inside the cone toward `target`; slowed ones take `slowed_bonus`.
func _frost(target: Enemy, muzzle: Dictionary, stats: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var frost: Dictionary = abilities_cfg.frost
	var half := deg_to_rad(float(frost.cone_deg)) / 2.0
	var aim := target.position.angle()
	var struck := swarm.in_circle(Vector2.ZERO, stats.range).filter(func(e): return not e.is_dead() and absf(angle_difference(aim, e.position.angle())) <= half)
	var slowed: Array = struck.map(func(e): return e.is_slowed())
	for i in struck.size():
		var damage: float = stats.damage * (float(frost.slowed_bonus) if slowed[i] else 1.0)
		_hit(swarm, struck[i], damage, muzzle.abilities, abilities_cfg, func(_e): pass, int(muzzle.get("id", -1)))
	on_effect.call({"kind": "ring", "at": Vector2.ZERO, "radius": stats.range, "color": Color.html(frost.color)})


## A sticky line from the base along `direction`, on for `seconds`, whose blasts hit for `blast_mult` × the blast
## that sets them off: circles of the ability's `radius` every `radius` px out to its `length` (the line's
## half-width is the radius).
static func sticky_line(direction: Vector2, sticky_cfg: Dictionary, seconds: float, blast_mult: float) -> Dictionary:
	var radius := float(sticky_cfg.radius)
	var points: Array = []
	var along := radius
	while along <= float(sticky_cfg.length):
		points.append(direction * along)
		along += radius
	return {"direction": direction, "points": points, "radius": radius, "left": seconds, "on": seconds, "factor": float(sticky_cfg.factor), "blast_mult": blast_mult}


## Slows every enemy on each sticky line; lines go off after their time.
func _update_zones(dt: float, swarm: EnemySwarm) -> void:
	var lasting: Array = []
	for zone: Dictionary in zones:
		for point: Vector2 in zone.points:
			for enemy: Enemy in swarm.in_circle(point, zone.radius):
				enemy.apply_slow(ZONE_SLOW_SECONDS, zone.factor)
		var left: float = zone.left - dt
		if left > 0.0:
			lasting.append(zone.merged({"left": left}, true))
	zones = lasting


## Drags the target's orbit inward by `pull` (it drifts back as usual), never below `floor`.
func _pull(index: int, muzzle: Dictionary, stats: Dictionary, tower_cfg: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var floor_scale := float(muzzle.get("floor", 0.0))
	var target := swarm.pick_target(INF, muzzle.targeting, muzzle.prefer, rng)
	if target == null or target.orbit_scale <= floor_scale:
		return
	cooldowns[index] = stats.interval
	target.orbit_scale = maxf(floor_scale, target.orbit_scale - float(muzzle.pull))
	on_effect.call({"kind": "line", "to": target.position, "color": muzzle_color(muzzle, tower_cfg, abilities_cfg), "width": 3.0})


func _update_bullets(dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var flying: Array[Bullet] = []
	var tractor: Dictionary = abilities_cfg.get("tractor", {})
	var holders: Array = projectiles.filter(func(m): return "tractor" in m.abilities and not m.target.is_dead())
	for bullet in bullets:
		for missile: Projectile in holders:
			if missile.position.distance_to(bullet.position) <= float(tractor.radius):
				bullet.pull(missile.target.position, deg_to_rad(float(tractor.turn_deg)) * dt, dt, float(tractor.hold_seconds), missile.pierce_bonus, float(tractor.get("held_speed_mult", 1.0)))
				break
		for hit in bullet.step(dt, swarm):
			bullets_hit += 1
			_hit(swarm, hit, bullet.damage, bullet.abilities, abilities_cfg, on_effect, bullet.source)
		if not bullet.is_done:
			flying.append(bullet)
	bullets = flying


func _update_projectiles(dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var flying: Array[Projectile] = []
	for missile in projectiles:
		if not missile.step(dt, swarm, float(abilities_cfg.homing.get("retarget_radius", 0.0))):
			flying.append(missile)
		elif missile.has_hit:
			_hit(swarm, missile.target, missile.damage, missile.abilities, _with_splash_radius(abilities_cfg, missile.splash_radius), on_effect, missile.source)
	projectiles = flying


## `abilities_cfg` with the splash radius a missile fired with (unchanged when it has none).
func _with_splash_radius(abilities_cfg: Dictionary, radius: float) -> Dictionary:
	if radius <= 0.0 or not abilities_cfg.has("splash"):
		return abilities_cfg
	return abilities_cfg.merged({"splash": abilities_cfg.splash.merged({"radius": radius}, true)}, true)


## The part of each sticky line a splash blast of `radius` at `center` reaches blows up too: the line's
## `blast_mult` × `damage` to every enemy on that part, once each per blast (the strongest line counts where
## lines cross; a line blast sets off nothing more).
func _blast_patches(swarm: EnemySwarm, center: Vector2, radius: float, damage: float, source: int, sticky_cfg: Dictionary, on_effect: Callable) -> void:
	var struck := {}  # enemy -> line blast damage
	for zone: Dictionary in zones:
		var patch_damage := damage * float(zone.get("blast_mult", 0.0))
		if patch_damage <= 0.0:
			continue
		for point: Vector2 in zone.points.filter(func(p): return p.distance_to(center) <= zone.radius + radius):
			for enemy: Enemy in swarm.in_circle(point, zone.radius):
				if not enemy.is_dead():
					struck[enemy] = maxf(float(struck.get(enemy, 0.0)), patch_damage)
			on_effect.call({"kind": "ring", "at": point, "radius": float(zone.radius), "color": Color.html(sticky_cfg.color)})
	var hit: Array = struck.keys()
	var before: Array = hit.map(func(e): return e.hp)
	for enemy: Enemy in hit:
		enemy.take_damage(struck[enemy])
	_tally(source, hit, before)


func _hit(swarm: EnemySwarm, target: Enemy, damage: float, abilities: Array, abilities_cfg: Dictionary, on_effect: Callable, source := -1) -> void:
	var struck: Array = [target]
	if "splash" in abilities:
		struck = [target] + swarm.in_circle(target.position, float(abilities_cfg.splash.radius)).filter(func(e): return e != target)
	var before: Array = struck.map(func(e): return maxf(0.0, e.hp))
	Combat.apply_hit(swarm, target, damage, abilities, abilities_cfg)
	_tally(source, struck, before)
	if "splash" in abilities:
		var splash: Dictionary = abilities_cfg.splash
		_blast_patches(swarm, target.position, float(splash.radius), damage, source, abilities_cfg.get("sticky", {}), on_effect)
		on_effect.call({"kind": "ring", "at": target.position, "radius": float(splash.radius), "color": Color.html(splash.color)})


## Credits tower `source` with the hp `struck` lost since `before` and the ones that died.
func _tally(source: int, struck: Array, before: Array) -> void:
	var dealt := 0.0
	var killed := 0
	for i in struck.size():
		dealt += float(before[i]) - maxf(0.0, struck[i].hp)
		killed += 1 if float(before[i]) > 0.0 and struck[i].is_dead() else 0
	damage_by_tower[source] = float(damage_by_tower.get(source, 0.0)) + dealt
	kills_by_tower[source] = int(kills_by_tower.get(source, 0)) + killed
