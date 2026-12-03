extends RefCounted
## BeamArc: the beam laser's shape (arc-line-arc paths from an emitter circling the base, loops from winding,
## held shapes that switch at once).

var t: SceneTree
var cfg: Dictionary
var beam: Dictionary
const REACH := 360.0


func run(runner: SceneTree) -> void:
	t = runner
	cfg = t.load_config()
	beam = cfg.abilities.beam
	_test_paths_reach_their_end()
	_test_emitter_circles()
	_test_starts_on_target()
	_test_holds_then_switches()
	_test_loops_from_winding()
	_test_stays_in_bounds()
	_test_retarget_bends_at_once()


## Every arc-line-arc or arc-arc-arc path leaves its start along its heading and ends exactly on its end.
func _test_paths_reach_their_end() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ends := true
	var leaves := true
	var count := 0
	for i in 300:
		var from := Vector2(rng.randf_range(-300, 300), rng.randf_range(-300, 300))
		var to := Vector2(rng.randf_range(-300, 300), rng.randf_range(-300, 300))
		var heading := rng.randf_range(-PI, PI)
		var radius := rng.randf_range(20.0, 150.0)
		var all := BeamPaths.words(from, heading, to, rng.randf_range(-PI, PI), radius)
		for word: String in all:
			var path := BeamPaths.word_points(from, heading, word, all[word], radius, 4.0)
			ends = ends and path[-1].distance_to(to) < 0.01
			leaves = leaves and path[0] == from and absf(angle_difference((path[1] - path[0]).angle(), heading)) < 0.2
			count += 1
	t.check(count > 300, "most poses have several paths (%d)" % count)
	t.check(ends, "every path ends on its end point")
	t.check(leaves, "and leaves its start along its heading")


## The beam leaves an emitter that circles the base slowly on a small orbit, heading the way it goes round.
func _test_emitter_circles() -> void:
	var target := Vector2(200, 100)
	var arc := BeamArc.start(target, beam, REACH)
	var radius := float(beam.emitter_radius)
	var seconds := float(beam.emitter_seconds)
	var on_orbit := true
	var along := true
	var angles: Array = []
	for k in ceili(seconds / 0.02):
		arc = BeamArc.advance(arc, target, beam, REACH, 0.02)
		var emitter: Vector2 = arc.path[0]
		on_orbit = on_orbit and is_equal_approx(emitter.length(), radius)
		along = along and (arc.path[1] - emitter).normalized().dot(emitter.normalized().orthogonal()) > 0.98
		angles.append(emitter.angle())
	t.check(on_orbit, "the emitter stays on its small orbit around the base")
	t.check(along, "and the beam leaves it the way it goes round")
	var turned := 0.0
	for k in angles.size() - 1:
		turned += angle_difference(angles[k], angles[k + 1])
	t.check(absf(turned + TAU) < 0.2, "going once round counterclockwise on screen in its orbit time (%.2f)" % turned)


## A new beam ends on its target, with no loop; the same steps always give the same beam.
func _test_starts_on_target() -> void:
	var target := Vector2(200, 100)
	var arc := BeamArc.start(target, beam, REACH)
	t.check(arc.path[-1] == target and not _crosses_itself(arc.path), "a new beam ends on its target, unlooped")
	var again := BeamArc.start(target, beam, REACH)
	for k in 100:
		var spot := target + Vector2(k, -k)
		arc = BeamArc.advance(arc, spot, beam, REACH, 0.02)
		again = BeamArc.advance(again, spot, beam, REACH, 0.02)
	t.check(arc.path == again.path, "the beam is drawn the same for the same steps")


## While its target drifts a little the beam keeps its shape and changes little each frame; now and then it
## switches to another shape at once, in one frame.
func _test_holds_then_switches() -> void:
	var arc := BeamArc.start(Vector2(250, 0), beam, REACH)
	var small := 0
	var jumps := 0
	var ends := true
	for k in 600:
		var target := Vector2.from_angle(k * 0.006) * 250.0
		var next := BeamArc.advance(arc, target, beam, REACH, 1.0 / 60.0)
		ends = ends and next.path[-1].is_equal_approx(target) and next.path[0].length() <= float(beam.emitter_radius) + 0.01
		var change := _change(arc.path, next.path)
		if change < 6.0:
			small += 1
		elif change > 40.0:
			jumps += 1
		arc = next
	t.check(ends, "the beam always runs from the emitter to its target")
	t.check(small > 500, "most frames it barely changes (%d of 600)" % small)
	t.check(jumps >= 1, "but it switches shape at once now and then (%d)" % jumps)


## A target that keeps crossing the beam winds it up: past a point the beam takes a loop between the base
## and the target, crossing itself, while it still ends on the target.
func _test_loops_from_winding() -> void:
	var arc := BeamArc.start(Vector2(250, 0), beam, REACH)
	var looped := false
	var swing := 0.0
	for k in 600:
		var target := Vector2.from_angle(k * 0.006) * 250.0
		arc = BeamArc.advance(arc, target, beam, REACH, 1.0 / 60.0)
		looped = looped or _crosses_itself(arc.path)
		swing = maxf(swing, _off_line(arc.path, target))
	t.check(looped, "it loops over itself")
	t.check(swing > 250.0 * 0.3, "and swings far off the line (%.0f)" % swing)


## The beam never strays past `bound` x its reach from the base: there it straightens out at once.
func _test_stays_in_bounds() -> void:
	var arc := BeamArc.start(Vector2(300, 0), beam, REACH)
	var inside := true
	for k in 900:
		var target := Vector2.from_angle(k * 0.01) * 300.0
		arc = BeamArc.advance(arc, target, beam, REACH, 1.0 / 60.0)
		inside = inside and arc.path.all(func(p): return p.length() <= REACH * float(beam.bound) + 0.5)
	t.check(inside, "the beam stays inside its bound")


## On a new target the beam ends on it at once, in a fresh shape with no loop.
func _test_retarget_bends_at_once() -> void:
	var arc := BeamArc.start(Vector2(250, 0), beam, REACH)
	for k in 300:
		arc = BeamArc.advance(arc, Vector2.from_angle(k * 0.006) * 250.0, beam, REACH, 1.0 / 60.0)
	var next := Vector2(-100, 250)
	arc = BeamArc.advance(BeamArc.retarget(arc, next), next, beam, REACH, 1.0 / 60.0)
	t.check(arc.path[-1] == next, "the end is on the new target at once")
	t.check(not _crosses_itself(arc.path), "in a fresh shape with no loop")


## How far the polyline `points` strays from the line through its first point and `target`.
func _off_line(points: Array, target: Vector2) -> float:
	var from: Vector2 = points[0]
	var side := (target - from).normalized().orthogonal()
	var most := 0.0
	for p: Vector2 in points:
		most = maxf(most, absf((p - from).dot(side)))
	return most


## Mean distance between two polylines sampled at the same fractions of their point lists.
func _change(a: Array, b: Array) -> float:
	var total := 0.0
	var samples := 40
	for k in samples + 1:
		total += _at(a, float(k) / samples).distance_to(_at(b, float(k) / samples))
	return total / (samples + 1)


func _at(points: Array, f: float) -> Vector2:
	var x := f * (points.size() - 1)
	var i := mini(floori(x), points.size() - 2)
	return points[i].lerp(points[i + 1], x - i)


func _crosses_itself(points: Array) -> bool:
	for i in points.size() - 1:
		for j in range(i + 2, points.size() - 1):
			if Geometry2D.segment_intersects_segment(points[i], points[i + 1], points[j], points[j + 1]) != null:
				return true
	return false
