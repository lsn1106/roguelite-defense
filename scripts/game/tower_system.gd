class_name TowerSystem
extends RefCounted
## Fires every muzzle of the hero tower and advances its shots. Delivery depends on the muzzle:
## plain muzzles fire straight bullets (can miss; `shots` of them fanned over `spread` degrees, each piercing
## `pierce` enemies and scattered by their `jitter`, see TowerBuild.muzzle_stats), "laser" hits instantly, "homing" fires missiles.
## Slot towers may set `attack`: "melee" hits every enemy within range of the base, "pull" drags its
## target's orbit inward (no damage, down to `floor`), "none" never fires (e.g. the gold mine).
## Missiles with "tractor" circle their target (`circle_radius`, `circle_seconds`) and hold the bullets within
## their `radius`: held bullets turn toward that target, fly without spending distance for up to
## `hold_seconds` and gain the missile's pierce bonus once (see Bullet.pull).
## Bullets with "ride" turn onto the orbit at their first hit (see Bullet.ride_on). "sticky" throws a patch
## onto its target's spot that slows every enemy inside while it lasts (`zones`); "frost" hits every enemy
## in a close cone toward the target, with bonus damage on the ones already slowed, and chills them
## (`chilled`, only frost does). "flame" keeps a cone toward its target lit, hitting it every tick and setting
## what it hits burning ("burn" = the poison status), on and resting like the beam (TowerFlame).
## Lasers with "chain" (tesla) jump `chains` times to the nearest enemy within the chain `radius`, one jump
## every `hop_seconds`, keeping its level's `chain_decay` of the damage each jump; chilled enemies take a
## jump without decay from `chill_radius_mult` × as far, and a jump from a burning enemy sets the next one
## burning. "beam" stays on while an enemy is in range: a path from an
## emitter circling the base to its target that holds its shape and switches at once (BeamArc), hitting every
## enemy on it each `tick`; when the target changes its end is there at once. It
## holds its target until that one dies or leaves and grows by `ramp` (up to `max_stacks`) while it stays on
## one target. After `active_seconds` on it finishes its target, then goes off for `cooldown_seconds`, losing
## its charge. While its
## target is inside a black hole, every enemy inside that hole takes its hits too.
## `attack` "blades" spins `blades` blades reaching `blade_orbit` out from the base, cutting what they touch; "pull"
## with a `net_radius` pulls the enemies around its target too and stops them; "hole" drops a black hole
## toward its target, at most the hole's `range` out, that holds and draws in the enemies around it.
## Visual events are reported through `on_effect(effect: Dictionary)`. Hits are tallied per tower `id`
## (`damage_by_tower`: hp removed, overkill not counted; `kills_by_tower`).

var cooldowns: Array[float] = []
var projectiles: Array[Projectile] = []
var bullets: Array[Bullet] = []
var zones: Array = []  # sticky lines {direction, points, radius, left, on, factor, blast_mult} (see sticky_line)
const STICKY_DIRECTIONS: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]  # east, west, north, south
const ZONE_SLOW_SECONDS := 0.2  # slow refreshed every step inside a patch; lingers this long after leaving

var chilled := {}  # enemy -> seconds left (frost only; see chill)
var holes: Array = []  # black holes {center, radius, left, source: muzzle index}
var hole_catch := {}  # enemy -> the orbit scale it rode before a black hole caught it
var returning := {}  # enemy -> orbit scale it drifts back to after leaving every black hole
var spins := {}  # muzzle index -> blade angle (radians)
var blade_contacts := {}  # muzzle index -> per blade, the enemies it touched last frame ({enemy: true})
var blade_spots: Array[Vector2] = []  # where the blade tips are now (drawn by the overlay)
var chains: Array = []  # tesla chains with jumps still to land (see TowerSpecials.chain / update_chains)
var beam_focus := {}  # muzzle index -> {target, stacks}
var rests := {}  # muzzle index -> seconds left before its beam or flame may come back on
var flames: Array = []  # flames on now (see TowerFlame); drawn by the overlay as cones
var beams: Array = []  # beams on now (see TowerSpecials.fire_beam / update_beams); `path` is drawn by the overlay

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
	_rest(dt)
	TowerSpecials.update_chains(self, dt, swarm, abilities_cfg, on_effect)
	TowerSpecials.update_beams(self, dt, swarm, abilities_cfg, on_effect)
	TowerFlame.update(self, dt, swarm, abilities_cfg, on_effect)
	blade_spots = []
	for i in build.muzzles.size():
		cooldowns[i] = maxf(0.0, cooldowns[i] - dt)
		var stats := TowerBuild.muzzle_stats(build, i, tower_cfg, abilities_cfg)
		if int(stats.blades) > 0:
			spins[i] = fposmod(float(spins.get(i, 0.0)) + deg_to_rad(float(abilities_cfg.blades.spin_deg)) * dt, TAU)
			blade_spots.append_array(_blade_points(float(spins[i]), stats))
		if cooldowns[i] <= 0.0:
			_fire(i, build.muzzles[i], stats, tower_cfg, swarm, abilities_cfg, on_effect)
	_update_projectiles(dt, swarm, abilities_cfg, on_effect)
	_update_bullets(dt, swarm, abilities_cfg, on_effect)
	_update_zones(dt, swarm)
	_update_holes(dt, swarm, abilities_cfg)
	_update_chill(dt)


## Counts down resting muzzles; one whose rest is over may light its beam or flame again.
func _rest(dt: float) -> void:
	for index: int in rests.keys():
		var left: float = rests[index] - dt
		if left > 0.0:
			rests[index] = left
		else:
			rests.erase(index)


func chill(enemy: Enemy, seconds: float) -> void:
	chilled[enemy] = maxf(float(chilled.get(enemy, 0.0)), seconds)


func is_chilled(enemy: Enemy) -> bool:
	return float(chilled.get(enemy, 0.0)) > 0.0


func _update_chill(dt: float) -> void:
	var lasting := {}
	for enemy: Enemy in chilled:
		var left: float = chilled[enemy] - dt
		if left > 0.0 and not enemy.is_dead():
			lasting[enemy] = left
	chilled = lasting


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
		"blades":
			_blades(index, muzzle, stats, swarm, abilities_cfg, on_effect)
			return
		"hole":
			TowerSpecials.launch_hole(self, index, muzzle, stats, swarm, abilities_cfg)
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
	if "flame" in muzzle.abilities:
		TowerFlame.fire(self, index, target, muzzle, stats)
		return
		return
	if is_homing:
		var missile := Projectile.new(Vector2.ZERO, target, stats.damage, muzzle.abilities, float(abilities_cfg.homing.speed) * float(stats.speed_mult)).with_splash_radius(stats.splash_radius).from_tower(int(muzzle.get("id", -1)))
		if "tractor" in muzzle.abilities:
			missile = missile.circling(float(abilities_cfg.tractor.circle_radius), float(abilities_cfg.tractor.circle_seconds)).with_pierce_bonus(stats.pierce_bonus)
		projectiles.append(missile)
		return
	var color := muzzle_color(muzzle, tower_cfg, abilities_cfg)
	if "beam" in muzzle.abilities:
		TowerSpecials.fire_beam(self, index, target, muzzle, stats, abilities_cfg)
		return
	if "laser" in muzzle.abilities:
		on_effect.call({"kind": "line", "to": target.position, "color": color, "width": 2.0})
		_hit(swarm, target, stats.damage, muzzle.abilities, abilities_cfg, on_effect, int(muzzle.get("id", -1)))
		if int(stats.chains) > 0:
			TowerSpecials.chain(self, target, stats.damage, int(stats.chains), float(stats.chain_decay), muzzle, abilities_cfg)
		return
	var speed := float(tower_cfg.bullet_speed)
	var aim := Bullet.aim_point(target.position, target.velocity, speed, float(tower_cfg.aim_lead))
	var shots := int(stats.shots)
	for shot in shots:
		var fan := 0.0 if shots == 1 else deg_to_rad(float(stats.spread)) * (float(shot) / (shots - 1) - 0.5)
		var heading := Bullet.scattered(aim.rotated(fan), target.velocity, float(stats.jitter[0]), float(stats.jitter[1]), rng)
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
	var struck := _in_cone(swarm, target, stats.range, float(frost.cone_deg))
	var slowed: Array = struck.map(func(e): return e.is_slowed())
	for i in struck.size():
		var damage: float = stats.damage * (float(frost.slowed_bonus) if slowed[i] else 1.0)
		_hit(swarm, struck[i], damage, muzzle.abilities, abilities_cfg, func(_e): pass, int(muzzle.get("id", -1)))
		chill(struck[i], float(frost.get("chill_seconds", 0.0)))
	on_effect.call({"kind": "ring", "at": Vector2.ZERO, "radius": stats.range, "color": Color.html(frost.color)})


## Living enemies within `reach` of the base inside the `cone_deg` cone toward `target`.
func _in_cone(swarm: EnemySwarm, target: Enemy, reach: float, cone_deg: float) -> Array:
	var half := deg_to_rad(cone_deg) / 2.0
	var aim := target.position.angle()
	return swarm.in_circle(Vector2.ZERO, reach).filter(func(e): return not e.is_dead() and absf(angle_difference(aim, e.position.angle())) <= half)


## Blade tips: `blades` of them evenly around the base at `blade_orbit`, turned by `angle`.
static func _blade_points(angle: float, stats: Dictionary) -> Array[Vector2]:
	var points: Array[Vector2] = []
	for k in int(stats.blades):
		points.append(Vector2(float(stats.blade_orbit), 0.0).rotated(angle + TAU * k / int(stats.blades)))
	return points


## Each blade cuts a living enemy once as it passes: when the enemy starts touching that blade (not again
## while it stays in contact). A blade reaches from the base out to `blade_orbit`, `blade_radius` to each side.
func _blades(index: int, muzzle: Dictionary, stats: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, _on_effect: Callable) -> void:
	var half_width := float(abilities_cfg.blades.blade_radius)
	var before: Array = blade_contacts.get(index, [])
	var now: Array = []
	var tips := _blade_points(float(spins.get(index, 0.0)), stats)
	for k in tips.size():
		var touching := {}
		for enemy: Enemy in TowerSpecials.on_line(swarm, tips[k].normalized(), tips[k].length(), half_width):
			touching[enemy] = true
			if k >= before.size() or not before[k].has(enemy):
				_hit(swarm, enemy, stats.damage, muzzle.abilities, abilities_cfg, func(_e): pass, int(muzzle.get("id", -1)))
		now.append(touching)
	blade_contacts[index] = now


## Holds and draws in the enemies inside each black hole; holes vanish after their time. An enemy no hole
## holds any more drifts back to the orbit scale it rode before it was caught, at the hole's `return_speed`.
func _update_holes(dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary) -> void:
	var lasting: Array = []
	var held := {}
	for hole: Dictionary in holes:
		for enemy: Enemy in swarm.in_circle(hole.center, float(hole.radius)):
			if not hole_catch.has(enemy) and not enemy.is_dead():
				hole_catch[enemy] = float(returning.get(enemy, enemy.orbit_scale))
				returning.erase(enemy)
		for enemy: Enemy in TowerSpecials.draw_in(hole, swarm, abilities_cfg.hole, dt, ZONE_SLOW_SECONDS, orbit):
			held[enemy] = true
		var left: float = hole.left - dt
		if left > 0.0:
			lasting.append(hole.merged({"left": left}, true))
	holes = lasting
	for enemy: Enemy in hole_catch.keys().filter(func(e): return not held.has(e)):
		returning[enemy] = hole_catch[enemy]
		hole_catch.erase(enemy)
	_update_returning(dt, float(abilities_cfg.get("hole", {}).get("return_speed", 0.0)))


func _update_returning(dt: float, speed: float) -> void:
	var still := {}
	for enemy: Enemy in returning:
		if enemy.is_dead():
			continue
		enemy.orbit_scale = move_toward(enemy.orbit_scale, float(returning[enemy]), speed * dt)
		if not is_equal_approx(enemy.orbit_scale, float(returning[enemy])):
			still[enemy] = returning[enemy]
	returning = still


## Lets TowerSpecials resolve a hit through the usual path (tally, splash, effects).
func hit(swarm: EnemySwarm, target: Enemy, damage: float, abilities: Array, abilities_cfg: Dictionary, on_effect: Callable, source := -1) -> void:
	_hit(swarm, target, damage, abilities, abilities_cfg, on_effect, source)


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


## Drags the target's orbit inward by `pull` (it drifts back as usual), never below `floor`; a target already
## at the floor is passed over for the best one above it. With a
## `net_radius` the enemies around the target come along and all of them stop for the net's `stop_seconds`.
func _pull(index: int, muzzle: Dictionary, stats: Dictionary, tower_cfg: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	var floor_scale := float(muzzle.get("floor", 0.0))
	var target := swarm.pick_target(INF, muzzle.targeting, muzzle.prefer, rng)
	if target != null and target.orbit_scale <= floor_scale:
		target = TowerSpecials.above_floor(swarm, floor_scale, muzzle.targeting, muzzle.prefer, rng)
	if target == null:
		return
	cooldowns[index] = stats.interval
	var caught: Array = [target]
	if float(stats.net_radius) > 0.0:
		caught += swarm.in_circle(target.position, stats.net_radius).filter(func(e): return e != target and not e.is_dead())
		on_effect.call({"kind": "ring", "at": target.position, "radius": stats.net_radius, "color": Color.html(abilities_cfg.net.color)})
	for enemy: Enemy in caught:
		enemy.orbit_scale = maxf(floor_scale, enemy.orbit_scale - float(stats.pull))
		if float(stats.net_radius) > 0.0:
			enemy.apply_slow(float(abilities_cfg.net.stop_seconds), 0.0)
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
