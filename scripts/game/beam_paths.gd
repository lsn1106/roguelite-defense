class_name BeamPaths
extends RefCounted
## Geometry for the beam laser: the paths from a pose (point + heading) to a pose that never turn tighter than
## a radius. Each is a word of three pieces, L (turn one way), R (the other) or S (straight): arc-line-arc or
## arc-arc-arc, so it bends at no more than two joints. Piece lengths are in units of the radius (radians for
## arcs). A path can also take whole extra turns as loops laid into its line.

const SNAP := 0.000001  # an arc this close to a whole turn is no turn at all


## Every path from `from` facing `heading` to `to` facing `arrive` with turns no tighter than `radius`:
## {word: [piece lengths]}. Words with no such path are left out.
static func words(from: Vector2, heading: float, to: Vector2, arrive: float, radius: float) -> Dictionary:
	var span := to - from
	var d := span.length() / radius
	var al := _turn(heading - span.angle())
	var be := _turn(arrive - span.angle())
	var sa := sin(al)
	var sb := sin(be)
	var ca := cos(al)
	var cb := cos(be)
	var cab := cos(al - be)
	var found := {}
	var sq := 2.0 + d * d - 2.0 * cab + 2.0 * d * (sa - sb)
	if sq >= 0.0:
		var tmp := atan2(cb - ca, d + sa - sb)
		found["LSL"] = [_turn(-al + tmp), sqrt(sq), _turn(be - tmp)]
	sq = 2.0 + d * d - 2.0 * cab + 2.0 * d * (sb - sa)
	if sq >= 0.0:
		var tmp := atan2(ca - cb, d - sa + sb)
		found["RSR"] = [_turn(al - tmp), sqrt(sq), _turn(-be + tmp)]
	sq = -2.0 + d * d + 2.0 * cab + 2.0 * d * (sa + sb)
	if sq >= 0.0:
		var p := sqrt(sq)
		var tmp := atan2(-ca - cb, d + sa + sb) - atan2(-2.0, p)
		found["LSR"] = [_turn(-al + tmp), p, _turn(-be + tmp)]
	sq = d * d - 2.0 + 2.0 * cab - 2.0 * d * (sa + sb)
	if sq >= 0.0:
		var p := sqrt(sq)
		var tmp := atan2(ca + cb, d - sa - sb) - atan2(2.0, p)
		found["RSL"] = [_turn(al - tmp), p, _turn(be - tmp)]
	var c := (6.0 - d * d + 2.0 * cab + 2.0 * d * (sa - sb)) / 8.0
	if absf(c) <= 1.0:
		var p := _turn(TAU - acos(c))
		var first := _turn(al - atan2(ca - cb, d - sa + sb) + p / 2.0)
		found["RLR"] = [first, p, _turn(al - be - first + p)]
	c = (6.0 - d * d + 2.0 * cab + 2.0 * d * (sb - sa)) / 8.0
	if absf(c) <= 1.0:
		var p := _turn(TAU - acos(c))
		var first := _turn(-al - atan2(ca - cb, d + sa - sb) + p / 2.0)
		found["LRL"] = [first, p, _turn(be - al - first + p)]
	return found


## The word in `found` with the shortest path, or "" when there is none.
static func shortest(found: Dictionary) -> String:
	var best := ""
	for word: String in found:
		if best == "" or length(found[word]) < length(found[best]):
			best = word
	return best


## A path's length in radii.
static func length(pieces: Array) -> float:
	return float(pieces[0]) + float(pieces[1]) + float(pieces[2])


## Points about every `step` px along `word` with piece lengths `pieces` from `from` facing `heading`.
static func word_points(from: Vector2, heading: float, word: String, pieces: Array, radius: float, step: float) -> Array:
	var points: Array = [from]
	var at := from
	var facing := heading
	for i in 3:
		var span: float = float(pieces[i]) * radius
		var count := maxi(1, ceili(span / step))
		var piece := span / count
		for k in count:
			if word[i] == "S":
				at += Vector2.from_angle(facing) * piece
			else:
				var way := 1.0 if word[i] == "L" else -1.0
				var turn := way * piece / radius
				at += way * radius * Vector2(sin(facing + turn) - sin(facing), cos(facing) - cos(facing + turn))
				facing += turn
			points.append(at)
	return points


## Like word_points, with `loops` whole extra turns (signed: + turns like L) laid into the line `at` of the
## way along it. Each loop has radius `loop_radius` and rolls forward `roll` px, so it crosses itself instead
## of tracing a circle; a word with no line gets no loops.
static func looped_points(from: Vector2, heading: float, word: String, pieces: Array, radius: float, step: float,
		loops: int, loop_radius: float, roll: float, at: float) -> Array:
	var line := float(pieces[1]) * radius if word[1] == "S" else 0.0
	if loops == 0 or line <= 0.0:
		return word_points(from, heading, word, pieces, radius, step)
	var count := absi(loops)
	var shift := minf(roll, line / count)
	var before := (line - count * shift) * at
	var points := word_points(from, heading, word[0] + "SS", [pieces[0], before / radius, 0.0], radius, step)
	var facing := heading + (float(pieces[0]) if word[0] == "L" else -float(pieces[0]))
	var ahead := Vector2.from_angle(facing)
	var way := signf(loops)
	var inward := ahead.orthogonal() * -way  # toward the side the loop turns to
	for j in count:
		var start: Vector2 = points[-1]
		var center := start + inward * loop_radius
		var steps := ceili(TAU * loop_radius / step)
		for i in range(1, steps + 1):
			var f := float(i) / steps
			points.append(center + ahead * shift * f + (-inward * loop_radius).rotated(way * TAU * f))
	var rest := word_points(points[-1], facing, "S" + word[2] + "S", [(line - count * shift - before) / radius, pieces[2], 0.0], radius, step)
	return points + rest.slice(1)


## `angle` as a turn in [0, TAU), with a hair short of a whole turn counted as none.
static func _turn(angle: float) -> float:
	var turn := fposmod(angle, TAU)
	return 0.0 if turn > TAU - SNAP else turn
