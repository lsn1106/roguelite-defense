class_name MetaState
extends RefCounted
## Persistent progress between runs, as an immutable Dictionary:
##   {version, shards, levels: {node_id: level}, runs, stage_clears: {"stage": n}, best_segment: {"stage": n}}
## Stage keys are strings so the state survives a JSON round trip.

const VERSION := 2


static func initial() -> Dictionary:
	return {"version": VERSION, "shards": 0, "levels": {}, "runs": 0, "stage_clears": {}, "best_segment": {}}


static func level(meta: Dictionary, node_id: String) -> int:
	return int(meta.levels.get(node_id, 0))


static func clears(meta: Dictionary, stage: int) -> int:
	return int(meta.stage_clears.get(str(stage), 0))


static func best_segment(meta: Dictionary, stage: int) -> int:
	return int(meta.best_segment.get(str(stage), 0))


## Stage 0 is always open; each cleared stage opens the next one.
static func unlocked_stages(meta: Dictionary, stage_count: int) -> int:
	var open := 1
	while open < stage_count and clears(meta, open - 1) > 0:
		open += 1
	return open


## Banks a finished run: summary {shards: float, stage: int, segment: int (1-based), cleared: bool}.
static func after_run(meta: Dictionary, summary: Dictionary) -> Dictionary:
	var key := str(int(summary.stage))
	return meta.merged({
		"shards": int(meta.shards) + floori(float(summary.shards)),
		"runs": int(meta.runs) + 1,
		"best_segment": meta.best_segment.merged({key: maxi(best_segment(meta, int(summary.stage)), int(summary.segment))}, true),
		"stage_clears": meta.stage_clears.merged({key: clears(meta, int(summary.stage)) + (1 if summary.cleared else 0)}, true),
	}, true)
