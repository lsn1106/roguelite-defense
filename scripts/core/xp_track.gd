class_name XpTrack
extends RefCounted
## Kill XP -> level-ups. Each level-up grants one pending card pick.
## Progress is an immutable Dictionary {level, xp, pending}.


static func initial() -> Dictionary:
	return {"level": 0, "xp": 0, "pending": 0}


static func xp_to_next(level: int, xp_cfg: Dictionary) -> int:
	return int(xp_cfg.base) + int(xp_cfg.growth) * level


static func gain(progress: Dictionary, amount: int, xp_cfg: Dictionary) -> Dictionary:
	var level: int = progress.level
	var xp: int = progress.xp + amount
	var pending: int = progress.pending
	while xp >= xp_to_next(level, xp_cfg):
		xp -= xp_to_next(level, xp_cfg)
		level += 1
		pending += 1
	return {"level": level, "xp": xp, "pending": pending}


static func consume_pick(progress: Dictionary) -> Dictionary:
	assert(progress.pending > 0, "no pending pick to consume")
	return progress.merged({"pending": progress.pending - 1}, true)


static func ratio(progress: Dictionary, xp_cfg: Dictionary) -> float:
	return float(progress.xp) / float(xp_to_next(progress.level, xp_cfg))
