class_name Targeting
extends RefCounted
## Tower targeting modes. Higher score wins; distances are measured from the base (origin).
## Scores (native/src/swarm_core.cpp): first = traveled, last = -traveled, strongest/weakest = ±hp,
## farthest/closest = ±distance. random = any one in range, evenly (EnemySwarm.pick_target).

const MODES: Array[String] = ["first", "last", "strongest", "weakest", "farthest", "closest", "random"]
const LABELS := {
	"first": "선두",
	"last": "후미",
	"strongest": "최고 체력",
	"weakest": "최저 체력",
	"farthest": "가장 먼",
	"closest": "가장 가까운",
	"random": "무작위",
}
const DEFAULT_MODE := "first"


## The score `mode` ranks `enemy` by (higher wins), as the native swarm ranks them; not for "random".
static func score(enemy: Enemy, mode: String) -> float:
	match mode:
		"last":
			return -enemy.traveled
		"strongest":
			return enemy.hp
		"weakest":
			return -enemy.hp
		"farthest":
			return enemy.position.length()
		"closest":
			return -enemy.position.length()
	return enemy.traveled


static func is_valid(mode: String) -> bool:
	return mode in MODES


static func label(mode: String) -> String:
	return LABELS.get(mode, mode)


static func next(mode: String) -> String:
	return _offset(mode, 1)


static func previous(mode: String) -> String:
	return _offset(mode, -1)


static func _offset(mode: String, step: int) -> String:
	var index := MODES.find(mode)
	assert(index >= 0, "unknown targeting mode: %s" % mode)
	return MODES[posmod(index + step, MODES.size())]
