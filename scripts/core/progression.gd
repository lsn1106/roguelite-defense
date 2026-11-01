class_name Progression
extends RefCounted
## Level-driven unlocks that are not cards: muzzles are granted at fixed levels.


static func muzzle_count(level: int, unlock_levels: Array) -> int:
	return 1 + unlock_levels.filter(func(at): return level >= int(at)).size()


## Next level that grants a muzzle, or -1 when all are unlocked.
static func next_muzzle_level(level: int, unlock_levels: Array) -> int:
	for at in unlock_levels:
		if int(at) > level:
			return int(at)
	return -1
