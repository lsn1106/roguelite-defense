class_name Enemy
extends RefCounted
## Runtime enemy on the orbit. Mutable by design: updated every frame by the game loop.

var type: String
var max_hp: float
var hp: float
var speed: float
var radius: float
var color: Color
var has_regen: bool
var xp: int
var is_elite := false
var killed_by_cursor := false  # set when the hero's attack lands the killing blow
var t := 0.0
var traveled := 0.0
var since_hit := 0.0
var heal_charge := 0.0  # 0..1 progress toward the next heal pulse; stays 0 for non-regen enemies
var position := Vector2.ZERO
var velocity := Vector2.ZERO  # from the last step; used by leading shots
var orbit_scale := 1.0  # radial scale of this enemy's orbit; shrinks toward the center as hp drops
var lane := 0.0  # fixed radial offset (px) so enemies do not ride one exact line
var wobble_phase := 0.0
var age := 0.0
var slow_left := 0.0
var slow_factor := 1.0
var poison_left := 0.0
var poison_dps := 0.0


## A non-empty `elite_cfg` makes this an elite: same type, scaled stats (see config.elite).
## `hp_scale` multiplies max hp (the stage's hp_mult).
func _init(type_id: String, cfg: Dictionary, orbit: Orbit, elite_cfg := {}, hp_scale := 1.0) -> void:
	type = type_id
	is_elite = not elite_cfg.is_empty()
	max_hp = float(cfg.hp) * float(elite_cfg.get("hp_mult", 1.0)) * hp_scale
	hp = max_hp
	speed = float(cfg.speed) * float(elite_cfg.get("speed_mult", 1.0))
	radius = float(cfg.radius) * float(elite_cfg.get("radius_mult", 1.0))
	color = Color.html(cfg.color)
	has_regen = bool(cfg.get("regen", false))
	xp = int(cfg.get("xp", 1)) * int(elite_cfg.get("xp_mult", 1))
	position = orbit.point_at(t)


## Moves along the orbit. Returns true when a regen enemy emits a heal pulse:
## it stays unhit for `regen_cfg.cooldown` seconds; any hit restarts the cooldown.
## Poison ticks count as hits, so they keep a regen enemy from pulsing.
## `motion_cfg` (config.orbit) shrinks the orbit with lost hp and adds lane/wobble jitter; {} disables both.
func step(dt: float, orbit: Orbit, regen_cfg: Dictionary, motion_cfg := {}) -> bool:
	return advance(dt, orbit, EnemyMotion.from_config(motion_cfg, regen_cfg))


## Hot-path version of step: the game builds `motion` once per run and calls this every frame.
## Orbit math (Orbit.advance + Orbit.point_at) is inlined here: this runs for every enemy every frame.
func advance(dt: float, orbit: Orbit, motion: EnemyMotion) -> bool:
	var distance := speed * dt * (slow_factor if slow_left > 0.0 else 1.0)
	slow_left = maxf(0.0, slow_left - dt)
	var dx := orbit.a * sin(t)
	var dy := orbit.b * cos(t)
	t = fmod(t + distance / sqrt(dx * dx + dy * dy), TAU)
	traveled += distance
	age += dt
	var previous := position
	var x := orbit.a * cos(t)
	var y := orbit.b * sin(t)
	if motion.is_shaped:
		var target := motion.min_scale + (1.0 - motion.min_scale) * clampf(hp / max_hp, 0.0, 1.0)
		orbit_scale = move_toward(orbit_scale, target, motion.shrink_speed * dt)
		var length := sqrt(x * x + y * y)
		var radial := orbit_scale + (lane + motion.wobble * sin(wobble_phase + age * motion.wobble_speed)) / length
		x *= radial
		y *= radial
	position = Vector2(x, y)
	velocity = (position - previous) / dt if dt > 0.0 else Vector2.ZERO
	if poison_left > 0.0:
		take_damage(poison_dps * minf(dt, poison_left))
		poison_left = maxf(0.0, poison_left - dt)
	since_hit += dt
	if not has_regen:
		return false
	heal_charge = minf(1.0, since_hit / motion.regen_cooldown)
	if heal_charge < 1.0:
		return false
	since_hit = 0.0
	heal_charge = 0.0
	return true


func apply_slow(duration: float, factor: float) -> void:
	slow_factor = minf(factor, slow_factor) if is_slowed() else factor
	slow_left = maxf(slow_left, duration)


## Refreshes duration; keeps the stronger poison.
func apply_poison(duration: float, dps: float) -> void:
	poison_dps = maxf(dps, poison_dps) if is_poisoned() else dps
	poison_left = maxf(poison_left, duration)


func is_slowed() -> bool:
	return slow_left > 0.0


func is_poisoned() -> bool:
	return poison_left > 0.0


func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)


func take_damage(amount: float) -> void:
	hp -= amount
	since_hit = 0.0
	heal_charge = 0.0


func is_dead() -> bool:
	return hp <= 0.0
