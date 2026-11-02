class_name Orbit
extends RefCounted
## Elliptical enemy orbit centered at the origin. Pure geometry, no state beyond shape.

const COVERAGE_SAMPLES := 180

var a: float
var b: float


func _init(semi_major: float, semi_minor: float) -> void:
	assert(semi_major > semi_minor and semi_minor > 0.0, "orbit requires a > b > 0")
	a = semi_major
	b = semi_minor


func point_at(t: float) -> Vector2:
	return Vector2(a * cos(t), b * sin(t))


## Returns the new parameter after moving `distance` pixels along the orbit.
func advance(t: float, distance: float) -> float:
	var dx := a * sin(t)
	var dy := b * cos(t)
	var speed_factor := sqrt(dx * dx + dy * dy)
	return fmod(t + distance / speed_factor, TAU)


func perimeter() -> float:
	var total := 0.0
	for i in COVERAGE_SAMPLES:
		total += point_at(TAU * i / COVERAGE_SAMPLES).distance_to(point_at(TAU * (i + 1) / COVERAGE_SAMPLES))
	return total


## Fraction of orbit arc length within `radius` of the center.
func coverage_ratio(radius: float) -> float:
	var covered := 0.0
	var total := 0.0
	for i in COVERAGE_SAMPLES:
		var p0 := point_at(TAU * i / COVERAGE_SAMPLES)
		var p1 := point_at(TAU * (i + 1) / COVERAGE_SAMPLES)
		var length := p0.distance_to(p1)
		total += length
		if p0.lerp(p1, 0.5).length() <= radius:
			covered += length
	return covered / total


## Polylines of the orbit portions within `radius` of the center.
func covered_arcs(radius: float) -> Array[PackedVector2Array]:
	var arcs: Array[PackedVector2Array] = []
	var current := PackedVector2Array()
	for i in COVERAGE_SAMPLES + 1:
		var p := point_at(TAU * i / COVERAGE_SAMPLES)
		if p.length() <= radius:
			current.append(p)
			continue
		if current.size() >= 2:
			arcs.append(current)
		current = PackedVector2Array()
	if current.size() >= 2:
		arcs.append(current)
	return arcs
