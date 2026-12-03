class_name BeamArc
extends RefCounted
## The beam laser's shape. The beam leaves an emitter that circles the base slowly on a small orbit
## (`emitter_radius`, once round per `emitter_seconds`, counterclockwise on screen), heading the way the
## emitter goes round, and reaches the target along an arrival heading, on the shortest path that turns no
## tighter than `turn_radius` x the distance (at least `min_radius` px) (BeamPaths).
## - The arrival heading is remembered: the emitter and the target moving across the beam wind it by `wind`
##   deg per px, so the beam swings into arcs, S shapes and hooks. Winding is counted whole, against `aim` (the
##   way from the emitter to the target, unwrapped as it turns): past `loop_after` deg the beam takes a loop in its line (`max_loops` at most, `loop_size` x the turning radius, rolling
##   `loop_roll` x its own radius, `loop_at` of the way along the line).
## - The beam keeps its word (which way each arc turns), so its shape holds and changes little, until that
##   word is `keep_slack` longer than the shortest; then it switches to the shortest at once.
## - A path over `max_length` x the distance, or straying past `bound` x the reach from the base, drops the
##   arrival heading to the straight line at once.
## arc = {spin, emitter, facing, aim, arrive, word, target, path}: `target` is where the target was last frame.


## The beam of an emitter at the start of its orbit, lying straight on `target`.
static func start(target: Vector2, beam_cfg: Dictionary, reach: float) -> Dictionary:
	var emitter := Vector2.RIGHT * float(beam_cfg.emitter_radius)
	var aim := (target - emitter).angle()
	return _shaped({"spin": 0.0, "emitter": emitter, "facing": _heading(0.0), "aim": aim, "arrive": aim, "word": "", "target": target}, beam_cfg, reach)


## `arc` one step on: the emitter moves round, the arrival heading winds, the shape holds or switches.
static func advance(arc: Dictionary, target: Vector2, beam_cfg: Dictionary, reach: float, dt: float) -> Dictionary:
	var spin: float = arc.spin - TAU * dt / float(beam_cfg.emitter_seconds)
	var emitter := Vector2.from_angle(spin) * float(beam_cfg.emitter_radius)
	var aim: float = arc.aim + angle_difference(arc.aim, (target - emitter).angle())
	var moved: Vector2 = (emitter - arc.emitter) - (target - arc.target)
	var arrive: float = arc.arrive + deg_to_rad(float(beam_cfg.wind)) * Vector2.from_angle(aim).cross(moved)
	return _shaped(arc.merged({"spin": spin, "emitter": emitter, "facing": _heading(spin), "aim": aim, "arrive": arrive, "target": target}, true), beam_cfg, reach)


## `arc` on a new target: it arrives straight on it, unwound, so it ends there at once in a fresh shape.
static func retarget(arc: Dictionary, target: Vector2) -> Dictionary:
	var aim: float = arc.aim + angle_difference(arc.aim, (target - arc.emitter).angle())
	return arc.merged({"aim": aim, "arrive": aim, "word": "", "target": target}, true)


## `arc` with its arrival heading kept in bounds, its word kept or switched, and its path drawn.
static func _shaped(arc: Dictionary, beam_cfg: Dictionary, reach: float) -> Dictionary:
	var emitter: Vector2 = arc.emitter
	var target: Vector2 = arc.target
	var distance := emitter.distance_to(target)
	if distance < 1.0:
		return arc.merged({"path": [emitter, target]}, true)
	var straight: float = arc.aim
	var most := (int(beam_cfg.max_loops) + 0.5) * TAU  # more winding than the loops allowed is dropped
	var shape := arc.merged({"arrive": clampf(arc.arrive, straight - most, straight + most)}, true)
	var radius := maxf(float(beam_cfg.min_radius), float(beam_cfg.turn_radius) * distance)
	var longest := float(beam_cfg.max_length) * distance / radius
	var found := BeamPaths.words(emitter, arc.facing, target, shape.arrive, radius)
	var best := BeamPaths.shortest(found)
	if best == "" or BeamPaths.length(found[best]) > longest:
		shape = shape.merged({"arrive": straight}, true)
		found = BeamPaths.words(emitter, arc.facing, target, straight, radius)
		best = BeamPaths.shortest(found)
	var word: String = shape.word
	var kept: bool = found.has(word) and BeamPaths.length(found[word]) <= minf(BeamPaths.length(found[best]) * (1.0 + float(beam_cfg.keep_slack)), longest)
	shape = shape.merged({"word": word if kept else best}, true)
	var path := _draw(shape, found[shape.word], straight, radius, beam_cfg)
	var bound := reach * float(beam_cfg.bound)
	if path.any(func(p): return p.length() > bound):
		found = BeamPaths.words(emitter, arc.facing, target, straight, radius)
		shape = shape.merged({"arrive": straight, "word": BeamPaths.shortest(found)}, true)
		path = _draw(shape, found[shape.word], straight, radius, beam_cfg)
	return shape.merged({"path": path}, true)


static func _draw(shape: Dictionary, pieces: Array, straight: float, radius: float, beam_cfg: Dictionary) -> Array:
	var loop_radius := radius * float(beam_cfg.loop_size)
	var points := BeamPaths.looped_points(shape.emitter, shape.facing, shape.word, pieces, radius, float(beam_cfg.path_step),
		_loops(shape.arrive - straight, beam_cfg), loop_radius, loop_radius * float(beam_cfg.loop_roll), float(beam_cfg.loop_at))
	return points.slice(0, -1) + [shape.target]  # exactly on the target, past float drift


## Loops for an arrival heading wound `wound` past the straight line: one once past `loop_after` deg, one more
## per further whole turn, up to `max_loops`; signed the way it was wound.
static func _loops(wound: float, beam_cfg: Dictionary) -> int:
	var count := floori((absf(wound) - deg_to_rad(float(beam_cfg.loop_after))) / TAU) + 1
	return int(signf(wound)) * clampi(count, 0, int(beam_cfg.max_loops))


## The emitter's heading at `spin` round its orbit: the way it goes round.
static func _heading(spin: float) -> float:
	return spin - PI / 2.0
