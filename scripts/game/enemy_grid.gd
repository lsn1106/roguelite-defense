class_name EnemyGrid
extends RefCounted
## Spatial index for enemies around the orbit center: buckets by polar angle. A circle that does not
## contain the center only overlaps a narrow fan of sectors, so area queries (cursor, splash, heal pulse)
## scan those buckets instead of every enemy. Rebuild once per frame after enemies move.

const SECTORS := 96
const MARGIN := 24.0  # >= the largest enemy radius (elite big: 14 × 1.4)

var _buckets: Array = []  # SECTORS × Array[Enemy]
var _all: Array[Enemy] = []


func _init() -> void:
	_buckets.resize(SECTORS)
	for i in SECTORS:
		_buckets[i] = []


func rebuild(enemies: Array[Enemy]) -> void:
	_all = enemies
	for bucket in _buckets:
		bucket.clear()
	for enemy in enemies:
		_buckets[_sector(enemy.position)].append(enemy)


## Enemies that may lie within `radius` (+ their own radius) of `center`; callers do the exact test.
func candidates(center: Vector2, radius: float) -> Array:
	var distance := center.length()
	var reach := radius + MARGIN
	if distance <= reach:
		return _all
	var half_angle := asin(reach / distance)
	var span := int(ceil(half_angle / (TAU / SECTORS))) + 1
	if span * 2 + 1 >= SECTORS:
		return _all
	var middle := _sector(center)
	var result: Array = []
	for offset in range(-span, span + 1):
		result.append_array(_buckets[posmod(middle + offset, SECTORS)])
	return result


func _sector(point: Vector2) -> int:
	return posmod(int(floor((atan2(point.y, point.x) + PI) / TAU * SECTORS)), SECTORS)
