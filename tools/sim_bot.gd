class_name SimBot
extends RefCounted
## Shared simulation helpers: where an attentive player would put the cursor.

const OFFSCREEN := Vector2(99999, 99999)


## Breaks chests first, otherwise follows the furthest-traveled enemy of the StageRun.
static func chase_target(run: StageRun) -> Vector2:
	if not run.chests.chests.is_empty():
		return run.chests.chests[0].position
	var target: Enemy = null
	for enemy: Enemy in run.swarm.enemies:
		if target == null or enemy.traveled > target.traveled:
			target = enemy
	return target.position if target != null else OFFSCREEN


## Moves `from` toward `to` by at most `max_step` (a hand-driven cursor cannot teleport).
static func approach(from: Vector2, to: Vector2, max_step: float) -> Vector2:
	if to == OFFSCREEN:
		return from
	return from + (to - from).limit_length(max_step)
