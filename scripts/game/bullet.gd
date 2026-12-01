class_name Bullet
extends RefCounted
## Straight-line shot from a plain muzzle. Flies toward where its target was when fired and hits
## the first living enemy on its path, which may not be the one it was aimed at. With `pierce` it passes
## through that many enemies and stops at the next. Expires after `max_distance` from its origin.
## A riding bullet (`ride_on`) turns onto the orbit at its first pierced hit and flies along it against the
## enemy flow (decreasing t), for up to `max_angle` × the hit's orbit size (outer orbits ride longer).
## `pull` (tractor) turns a flying, not riding, bullet, lets it fly a while without spending distance and,
## the first time, adds pierce.

const HIT_RADIUS := 2.0
const RIDE_CHUNK := 20.0  # px per swept chord while riding, so chords hug the curve

var position: Vector2
var direction: Vector2
var damage: float
var abilities: Array
var speed: float
var distance_left: float
var color: Color
var is_done := false
var is_riding := false
var pierce_left := 0
var source := -1  # id of the tower that fired it (-1: untracked)
var hit_radius := HIT_RADIUS  # how far beside its path the bullet still hits
var _held := 0.0  # seconds held by tractor missiles so far
var _is_free := false  # held this step: travel spends no distance
var _held_speed_mult := 1.0  # speed factor of this held step
var _is_caught := false  # ever held by a tractor missile (its pierce bonus is given once)
var _passed: Array[Enemy] = []  # enemies already pierced; held, so their swarm handles stay the same objects
var _orbit: Orbit = null
var _ride_angle := 0.0
var _ride_hit_radius := HIT_RADIUS
var _ride_t := 0.0
var _ride_scale := 1.0
var _ride_left := 0.0


## Where to aim from the origin: `lead` 0 aims at the target's current position, 1 at where it will
## be when a bullet of `flight_speed` arrives (assuming constant velocity).
static func aim_point(target_position: Vector2, target_velocity: Vector2, flight_speed: float, lead: float) -> Vector2:
	var flight_time := target_position.length() / flight_speed
	return target_position + target_velocity * flight_time * lead


## `aim` turned by a random angle in [`min_deg`, `max_deg`]; positive turns toward `velocity` (the target's
## motion), or counter-clockwise when it stands still.
static func scattered(aim: Vector2, velocity: Vector2, min_deg: float, max_deg: float, rng: RandomNumberGenerator) -> Vector2:
	if min_deg == 0.0 and max_deg == 0.0:
		return aim
	var toward := -1.0 if aim.cross(velocity) < 0.0 else 1.0
	return aim.rotated(deg_to_rad(rng.randf_range(min_deg, max_deg)) * toward)


func _init(origin: Vector2, aim: Vector2, hit_damage: float, muzzle_abilities: Array, flight_speed: float, max_distance: float, draw_color: Color, pierce := 0) -> void:
	position = origin
	direction = (aim - origin).normalized()
	damage = hit_damage
	abilities = muzzle_abilities
	speed = flight_speed
	distance_left = max_distance
	color = draw_color
	pierce_left = pierce


func from_tower(tower_id: int) -> Bullet:
	source = tower_id
	return self


func with_hit_radius(radius: float) -> Bullet:
	hit_radius = radius
	return self


## Makes this bullet ride `orbit` after its first pierced hit (`max_angle` radians on the base orbit).
func ride_on(orbit: Orbit, max_angle: float, hit_radius: float) -> Bullet:
	_orbit = orbit
	_ride_angle = max_angle
	_ride_hit_radius = hit_radius
	return self


## Held by a tractor missile for this step: turns toward `point` by at most `max_turn` radians and, while
## the bullet has been held less than `hold_limit` seconds in all, flies the step without spending distance.
## The first hold adds `pierce_bonus` to its pierce; a held step flies at `speed_mult` × its speed.
func pull(point: Vector2, max_turn: float, dt: float, hold_limit: float, pierce_bonus := 0, speed_mult := 1.0) -> void:
	if is_riding:
		return
	if not _is_caught:
		_is_caught = true
		pierce_left += pierce_bonus
	if point != position:
		direction = direction.rotated(clampf(direction.angle_to(point - position), -max_turn, max_turn))
	if _held < hold_limit:
		_held += dt
		_is_free = true
		_held_speed_mult = speed_mult


## Advances one step. Returns the enemies hit along the swept path, closest first (empty if none).
func step(dt: float, swarm: EnemySwarm) -> Array[Enemy]:
	if is_riding:
		return _ride(dt, swarm)
	var is_free := _is_free
	_is_free = false
	var travel := speed * _held_speed_mult * dt if is_free else minf(speed * dt, distance_left)
	var to := position + direction * travel
	var hits := _sweep(position, to, swarm, hit_radius)
	if is_done or is_riding:
		return hits
	position = to
	if not is_free:
		distance_left -= travel
	is_done = distance_left <= 0.0
	return hits


func _ride(dt: float, swarm: EnemySwarm) -> Array[Enemy]:
	var hits: Array[Enemy] = []
	var travel := speed * dt
	while travel > 0.0 and not is_done:
		var piece := minf(travel, RIDE_CHUNK)
		travel -= piece
		var tangent := Vector2(_orbit.a * sin(_ride_t), _orbit.b * cos(_ride_t)).length() * _ride_scale
		var turn := minf(piece / tangent, _ride_left)
		_ride_t -= turn
		_ride_left -= turn
		var to := _orbit.point_at(_ride_t) * _ride_scale
		hits.append_array(_sweep(position, to, swarm, _ride_hit_radius))
		if is_done:
			break
		direction = (to - position).normalized()
		position = to
		is_done = _ride_left <= 0.0
	return hits


## Hits along from→to, skipping pierced enemies. Stops the bullet (is_done) at the hit that exhausts
## its pierce; a rider-to-be turns onto the orbit (is_riding) at its first pierced hit.
func _sweep(from: Vector2, to: Vector2, swarm: EnemySwarm, hit_radius: float) -> Array[Enemy]:
	var hits: Array[Enemy] = []
	var heading := (to - from).normalized()
	var length := from.distance_to(to)
	var cursor := from
	while true:
		var hit := swarm.first_on_segment(cursor, to, hit_radius)
		if hit == null:
			break
		var at := Geometry2D.get_closest_point_to_segment(hit.position, cursor, to)
		if not hit in _passed:
			hits.append(hit)
			if pierce_left <= 0:
				position = at
				is_done = true
				return hits
			pierce_left -= 1
			_passed.append(hit)
			if _orbit != null and not is_riding:
				_start_ride(hit)
				return hits
		cursor = at + heading * (hit.radius + hit_radius)  # continue past the pierced enemy
		if (cursor - from).dot(heading) >= length:
			break
	return hits


## Rides the center line of the hit enemy's orbit (its track × pull, without its lane offset), so
## `hit_radius` covers every lane of that orbit.
func _start_ride(hit: Enemy) -> void:
	_ride_scale = hit.track * hit.orbit_scale
	_ride_t = hit.t
	_ride_left = _ride_angle * _ride_scale
	position = hit.position
	is_riding = true
