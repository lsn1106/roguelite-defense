class_name DpsReport
extends RefCounted
## Renders DPS bench results (tools/dps_bench.gd) as linked pages with tabs (arrow keys step between them):
## an overview of layouts and combos (html), one page per tower kind (tower_html) and one per stage with its
## segment demand (stage_html). Rows come from the csvs in DpsStore; `stale` rows were measured with an older
## config. Heat colors share one scale across tower pages so they compare.
## data = {scenarios: [{id, name, desc}], kinds: [{id, name, rows: [{label, group, values, stale?}]}],
##         combos: [{label, values, singles, stale?}],
##         stages: [{number, name, cap, demand: [{segment, count, big, dps, spawn, clear}],
##                   checks?: {slots, win: [check row], lose: [check row]}}]};
## check row = {label, values: {rate, left, over, dps, won, time} (its stage replay), stale?};
## values / singles = {scenario id: {endless, base}}.

const MODES := ["endless", "base"]
const INDENT_PX := 18  # table indent per tech depth
const SHOWN_WIN_KINDS := [3, 6]  # winning kinds the stage page lists cumulative wins for
const PIC_SIZE := 320  # layout picture width (px)
const PIC_PAD := 10.0
## Stat columns of a tower page's 제원 table: [stat key (TowerBuild.muzzle_stats), header, format, "—" when 0?].
const SPEC_COLUMNS := [
	["damage", "피해", "%.1f", true], ["interval", "간격", "%.2f초"], ["range", "사거리", "%.0f"], ["pierce", "관통", "%.0f"],
	["shots", "발 수", "%.0f"], ["spread", "부채꼴", "%.0f°"], ["bullet_radius", "총알 반경", "%.1f"],
	["splash_radius", "폭발 반경", "%.1f"], ["speed_mult", "비행 속도", "×%.2f"], ["patch_blast_mult", "연쇄 폭발 피해", "폭발의 ×%.2f", true],
	["patch_slow_pct", "속도 감쇠", "%.0f%%", true], ["patch_seconds", "켜짐 시간", "%.1f초", true], ["patch_lines", "선 수", "%.0f", true],
	["pierce_bonus", "견인 추가 관통", "+%.0f", true], ["hold_seconds", "견인 시간", "%.1f초", true],
	["jitter", "흩어짐(+는 적 진행 방향)", "%+.0f°~%+.0f°"],
	["chains", "전이 횟수", "%.0f", true], ["chain_radius", "전이 거리", "%.0f", true], ["chain_decay_pct", "전이마다 감쇠", "−%.0f%%", true],
	["chill_reach", "냉기 적 전이 거리", "×%.1f", true],
	["tick_damage", "틱당 피해", "%.2f", true], ["tick_dps", "초당 피해", "%.1f", true], ["beam_width", "빔 폭", "%.0f", true], ["ramp_step_pct", "단계당 강화", "+%.0f%%", true], ["ramp_max", "최대 배율", "×%.1f", true],
	["ramp_seconds", "최대까지", "%.2f초", true], ["on_seconds", "켜짐", "%.0f초", true], ["rest_seconds", "쿨다운", "%.0f초", true], ["turn_radius", "회전 반경(표적 거리의 배)", "×%.2f", true],
	["cone_deg", "화염 각도", "%.0f°", true], ["burn_seconds", "화상 시간", "%.1f초", true], ["burn_dps", "화상 초당 피해", "%.1f", true],
	["blades", "칼날 수", "%.0f", true], ["blade_orbit", "칼날 길이", "%.0f", true], ["blade_width", "칼날 폭", "%.0f", true],
	["blade_turn", "칼날 회전", "%.0f°/초", true],
	["pull_pct", "끌어당김", "궤도 −%.1f%%", true], ["net_radius", "그물 반경", "%.0f", true], ["stop_seconds", "멈춤", "%.1f초", true],
	["hole_seconds", "블랙홀 시간", "%.0f초", true], ["hole_radius", "블랙홀 반경", "%.0f", true], ["hole_hold_pct", "붙잡힌 적 속도", "%.0f%%", true],
]
const SPEC_ALWAYS := ["damage", "interval", "range"]  # 제원 columns shown even when every row has the same value
const SYNERGY_BAND := 0.05  # ratios within ±5% of the towers alone read as neutral
const STALE_TAG := " <span class=\"stale\" title=\"측정 뒤 config가 바뀜. 이 그룹을 다시 측정할 것\">오래됨</span>"


static func tower_file(kind: String) -> String:
	return "dps_%s.html" % kind


static func stage_file(number: int) -> String:
	return "dps_stage%d.html" % number


## Picture of a layout: `enemies` [[x, y, radius]] around the base, the gun's `gun_range` and the edges of
## the orbit `band` [min, max] scale of the `a`×`b` orbit.
static func layout_svg(enemies: Array, a: float, b: float, gun_range: float, band: Array) -> String:
	var scale := (PIC_SIZE / 2.0 - PIC_PAD) / a
	var c := PIC_SIZE / 2.0
	var parts := ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\">" % [PIC_SIZE, roundi(c + b * scale + PIC_PAD), PIC_SIZE, roundi(c + b * scale + PIC_PAD)]]
	parts.append("<rect width=\"100%\" height=\"100%\" fill=\"#15181c\"/>")
	for edge in band:
		parts.append("<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"%.1f\" ry=\"%.1f\" fill=\"none\" stroke=\"#4a525c\" stroke-dasharray=\"4 4\"/>" % [c, c, a * float(edge) * scale, b * float(edge) * scale])
	parts.append("<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" fill=\"none\" stroke=\"#40b0a0\" stroke-opacity=\"0.7\"/>" % [c, c, gun_range * scale])
	parts.append("<circle cx=\"%.1f\" cy=\"%.1f\" r=\"4\" fill=\"#d0d0d8\"/>" % [c, c])
	for enemy in enemies:
		parts.append("<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" fill=\"#e05050\" fill-opacity=\"0.65\"/>" % [c + float(enemy[0]) * scale, c + float(enemy[1]) * scale, float(enemy[2]) * scale])
	parts.append("</svg>")
	return "\n".join(parts)


## "원거리" beyond the gun's range (or homing, which ignores range), "근거리" up to the crusher's, else "중거리".
static func reach_class(reach: float, is_homing: bool, gun_range: float, crusher_range: float) -> String:
	if is_homing or reach > gun_range:
		return "원거리"
	return "근거리" if reach <= crusher_range else "중거리"


## What a combo is compared with, per scenario (the `singles` of a combo row): a pair of dealers with the
## better of each dealer doubled (the other use of the second slot), any pair with a support with its towers
## alone, summed. members = [{name, role, alone: row, double: row or {}}]; {} while a double is unmeasured.
## Stage columns get {dps, rates, rate_names} (clear rates do not add up, so each is listed).
static func combo_reference(members: Array, scenarios: Array) -> Dictionary:
	var dealers := members.all(func(m): return m.role == "dealer")
	if dealers and members.any(func(m): return m.double.is_empty()):
		return {}
	var parts: Array = members.map(func(m): return m.double if dealers else m.alone)
	var pick := func(values: Array) -> float: return values.max() if dealers else values.reduce(func(sum, v): return sum + v, 0.0)
	var reference := {}
	for scenario in scenarios:
		var of := func(mode: String) -> Array: return parts.map(func(p): return float(p.values.get(scenario.id, {}).get(mode, 0.0)))
		reference[scenario.id] = {"endless": pick.call(of.call("endless")), "base": pick.call(of.call("base"))}
	return reference


## Where a combo beats its towers measured alone the most: {ratio, name}, by real-hp DPS. Combos are built to shine somewhere, so the best case, not the average, tells
## whether they fit.
static func specialty(combo: Dictionary, scenarios: Array) -> Dictionary:
	var best := {"ratio": 0.0, "name": ""}
	for scenario in scenarios:
		var alone := float(combo.get("singles", {}).get(scenario.id, {}).get("base", 0.0))
		var ratio := float(combo.values.get(scenario.id, {}).get("base", 0.0)) / alone if alone > 0.0 else 0.0
		if ratio > best.ratio:
			best = {"ratio": ratio, "name": scenario.name}
	return best


static func tower_html(data: Dictionary, kind: Dictionary) -> String:
	var all_rows: Array = data.kinds.reduce(func(rows, k): return rows + k.rows, [])
	var root := _tree(kind.rows)
	return page(data, tower_file(kind.id), "%s · DPS" % kind.name, "\n".join([
		"<h1>%s</h1>" % kind.name,
		"<div class=\"tree\" data-kind=\"%s\"><ul>%s</ul></div>" % [kind.id, _tree_html(root, kind.get("concepts", {}), kind.get("strategies", {}), data.get("enemy_names", {}), kind.get("ranges", {}))],
		"<h2>DPS</h2>",
		_table(data.scenarios, _tree_rows(root), false, _peaks(data.scenarios, all_rows), data.get("hp_label", "기본")),
		"<h2>제원</h2>",
		_spec_table(_tree_rows(root)),
		_combo_section(data, kind),
	]), "", _TREE_JS)


## The combos with one of this kind's techs, split by synergy (the combo over its towers alone).
static func _combo_section(data: Dictionary, kind: Dictionary) -> String:
	var mine: Array = data.combos.filter(func(c): return c.get("members", []).any(func(m): return m.begins_with(kind.id + ":")))
	if mine.is_empty():
		return ""
	var best := func(c): return float(specialty(c, data.scenarios).ratio)
	mine.sort_custom(func(x, y): return best.call(x) > best.call(y))
	var peaks := _peaks(data.scenarios, data.combos)
	var groups := [
		["상성 좋음", mine.filter(func(c): return best.call(c) >= 1.0 + SYNERGY_BAND)],
		["보통", mine.filter(func(c): return best.call(c) > 1.0 - SYNERGY_BAND and best.call(c) < 1.0 + SYNERGY_BAND)],
		["상성 나쁨", mine.filter(func(c): return best.call(c) <= 1.0 - SYNERGY_BAND)],
	]
	var parts := ["<h2>조합</h2><p class=\"note\">최고 레벨 테크끼리 함께 쏜 값. 괄호: 비교 기준 대비(딜러끼리는 각 딜러 ×2 중 나은 쪽, 서포터가 끼면 각자 따로 쏜 합). 어느 배치에서든 %d%% 이상이면 좋은 조합, 모든 배치에서 %d%% 이하면 나쁜 조합.</p>" % [roundi((1.0 + SYNERGY_BAND) * 100.0), roundi((1.0 - SYNERGY_BAND) * 100.0)]]
	for group in groups:
		if group[1].is_empty():
			continue
		parts.append("<h3>%s</h3>" % group[0])
		parts.append(_table(data.scenarios, group[1], true, peaks, data.get("hp_label", "기본")))
	var noted := mine.filter(func(c): return str(c.get("synergy", "")) != "")
	if not noted.is_empty():
		parts.append("<h3>시너지</h3><ul class=\"note\">%s</ul>" % "".join(noted.map(func(c): return "<li><b>%s</b> %s</li>" % [c.label, c.synergy])))
	return "\n".join(parts)


static func _spec_table(rows: Array) -> String:
	var specced := rows.filter(func(r): return r.has("spec"))
	if specced.is_empty():
		return ""
	var columns := SPEC_COLUMNS.filter(func(col): return col[0] in SPEC_ALWAYS or specced.any(func(r): return r.spec.get(col[0]) != specced[0].spec.get(col[0])))
	var head := "<tr><th>타워</th>" + "".join(columns.map(func(col): return "<th>%s</th>" % col[1])) + "</tr>"
	var body := ""
	for row in specced:
		body += "<tr%s><th%s>%s</th>" % [_tree_attrs(row), _indent(row), row.label]
		for col in columns:
			body += "<td>%s</td>" % spec_text(col, row.spec.get(col[0], 0.0))
		body += "</tr>"
	return "<div class=\"wrap\"><table class=\"plain num\"><thead>%s</thead><tbody>%s</tbody></table></div>" % [head, body]


## Tech details for the 제원 table, worked out from muzzle `stats` (TowerBuild.muzzle_stats) and the
## settings of its `abilities`: chain reach and decay, a beam's damage per tick and per second (before it grows)
## and how fast and how far it grows, burn, blades, pull and holes.
## A pull or a black hole (`attack`) deals no damage; a pull reaches anywhere, a hole reaches the hole's `range`
## and comes no sooner than its last one ends.
static func spec_details(stats: Dictionary, abilities: Array, abilities_cfg: Dictionary, attack := "shot") -> Dictionary:
	var details := {"pull_pct": float(stats.get("pull", 0.0)) * 100.0 if attack == "pull" else 0.0}
	if attack == "pull":
		details.merge({"damage": 0.0, "range": INF})
	if attack == "hole":
		details.merge({"damage": 0.0, "range": float(abilities_cfg.hole.range), "interval": maxf(float(stats.interval), float(stats.hole_seconds))})
	if int(stats.get("chains", 0)) > 0:
		var chain: Dictionary = abilities_cfg.chain
		details.merge({"chain_radius": float(chain.radius), "chain_decay_pct": (1.0 - float(stats.get("chain_decay", 1.0))) * 100.0, "chill_reach": float(chain.chill_radius_mult)})
	if "beam" in abilities:
		var beam: Dictionary = abilities_cfg.beam
		details.merge({"tick_damage": float(stats.damage) * float(beam.tick) / float(stats.interval), "tick_dps": float(stats.damage) / float(stats.interval),
			"beam_width": float(beam.width), "ramp_step_pct": float(beam.ramp) * 100.0,
			"ramp_max": 1.0 + float(beam.ramp) * float(beam.max_stacks), "ramp_seconds": float(stats.interval) * float(beam.max_stacks),
			"on_seconds": float(beam.active_seconds), "rest_seconds": float(beam.cooldown_seconds),
			"turn_radius": float(beam.turn_radius)})
	if "flame" in abilities:
		var flame: Dictionary = abilities_cfg.flame
		details.merge({"cone_deg": float(stats.get("cone_deg", 0.0)), "tick_damage": float(stats.damage) * float(flame.tick) / float(stats.interval),
			"tick_dps": float(stats.damage) / float(stats.interval), "on_seconds": float(flame.active_seconds), "rest_seconds": float(flame.cooldown_seconds)})
	if "burn" in abilities:
		details.merge({"burn_seconds": float(abilities_cfg.burn.duration), "burn_dps": float(abilities_cfg.burn.dps)})
	if int(stats.get("blades", 0)) > 0:
		var blades: Dictionary = abilities_cfg.blades
		details.merge({"blade_width": float(blades.blade_radius) * 2.0, "blade_turn": absf(float(blades.spin_deg))})
	if float(stats.get("net_radius", 0.0)) > 0.0:
		details.stop_seconds = float(abilities_cfg.net.stop_seconds)
	if float(stats.get("hole_seconds", 0.0)) > 0.0:
		details.merge({"hole_radius": float(abilities_cfg.hole.radius), "hole_hold_pct": float(abilities_cfg.hole.hold_factor) * 100.0})
	return details


## One 제원 cell: `col` = a SPEC_COLUMNS entry; ranges ([min, max]) fill both slots of its format.
static func spec_text(col: Array, value: Variant) -> String:
	if typeof(value) == TYPE_ARRAY:
		return col[2] % value
	if is_inf(float(value)):
		return "전체"
	return "—" if col.size() > 3 and float(value) == 0.0 else col[2] % float(value)


static func _depth(row: Dictionary) -> int:
	return 0 if row.path == "" else row.path.count("/") + 1


static func _tree_attrs(row: Dictionary) -> String:
	return " data-path=\"%s\" data-depth=\"%d\"" % [row.path, _depth(row)] if row.has("path") else ""


static func _indent(row: Dictionary) -> String:
	return " style=\"padding-left:%dpx\"" % (10 + INDENT_PX * _depth(row)) if row.has("path") else ""


## One stage: what its segment demand means, a chart against the combos' DPS and the table.
static func stage_html(data: Dictionary, stage: Dictionary) -> String:
	var explain := [
		"<h2>구간 요구 DPS란</h2><ul class=\"explain\">",
		"<li><b>요구 DPS</b> = 그 구간에 스폰되는 적 체력 합 ÷ 그 구간 스폰 시간(표의 스폰 열, 구간마다 다르다). 스폰이 끝나면 정리 시간이 지나고 다음 구간이 시작된다.</li>",
		"<li>타워가 이만큼 깎으면 적이 나오는 속도만큼 처리해 궤도에 쌓이지 않는다. 모자라면 적이 쌓이고, 궤도 상한(기본 %d, 성도로 늘림)에 닿으면 실패.</li>" % int(stage.cap),
		"<li>구간마다 정리 시간 동안 쌓인 적을 처리할 수 있어서, 조금 모자라도 버틸 수 있다. 마지막 구간의 정리 시간 %d초는 스테이지 시간 제한이다(그때까지 다 못 잡으면 실패).</li>" % roundi(float(stage.demand.back().clear)),
		"<li>가로선은 아래 두 표의 조합 중 마지막 구간 재생에서 가장 센 4개의 DPS(깎은 체력 ÷ 스폰 시간). 곡선이 가로선 위로 올라가는 구간부터 그 조합은 쌓이기 시작한다.</li></ul>",
	]
	return page(data, stage_file(int(stage.number)), "%s · 요구 DPS" % stage.name, "\n".join([
		"<h1>%s · 구간 요구 DPS</h1>" % stage.name,
		"<svg id=\"chart\" viewBox=\"0 0 720 320\" role=\"img\" aria-label=\"구간 요구 DPS\"></svg>",
		_demand_table(stage.demand),
		_checks_section(stage.get("checks", {})),
		_enemy_table(stage.get("enemies", [])),
		_spawn_section(stage.get("spawns", []), data.get("enemy_names", {})),
		_economy_section(stage.get("economy", {})),
		"\n".join(explain),
	]), "const DATA = %s;" % JSON.stringify(_chart_data(stage.get("checks", {}), stage.demand)), _CHART_JS)


static func page(data: Dictionary, file: String, title: String, body: String, data_js: String, js: String) -> String:
	return "<!doctype html>\n<html lang=\"ko\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<title>%s</title><style>%s</style></head><body><main>\n%s\n%s\n</main><script>%s\n%s\n%s</script></body></html>\n" % [title, _css(), _tabs(data, file), body, data_js, _TABS_JS, js]


## Rows of tabs: towers (each kind), stages and the 성도; the page in `current` is marked.
static func _tabs(data: Dictionary, current: String) -> String:
	var towers: Array = data.kinds.map(func(k): return {"file": tower_file(k.id), "name": k.name})
	var stages: Array = data.stages.map(func(st): return {"file": stage_file(int(st.number)), "name": st.name})
	var meta := [{"file": MetaReport.FILE, "name": "성도"}]
	return "<nav class=\"tabs\">%s%s%s</nav>" % [_tab_row("타워", towers, current, "<span class=\"hint\">← → 로 이동</span>"), _tab_row("스테이지", stages, current, ""), _tab_row("성도", meta, current, "")]


static func _tab_row(label: String, tabs: Array, current: String, tail: String) -> String:
	var links := tabs.map(func(tab): return "<a href=\"%s\"%s>%s</a>" % [tab.file, " aria-current=\"page\"" if tab.file == current else "", tab.name])
	return "<div class=\"tab-row\"><span class=\"tab-label\">%s</span>%s%s</div>" % [label, "".join(links), tail]


## Tech tree of `rows` by path: nested {path, name, rows (by level), children (first-seen order)}.
static func _tree(rows: Array) -> Dictionary:
	var nodes := {}
	var order: Array = []
	for row in rows:
		var path := str(row.get("path", ""))
		var parts: Array = [] if path == "" else Array(path.split("/"))
		for depth in range(parts.size() + 1):
			var at := "/".join(parts.slice(0, depth))
			if not nodes.has(at):
				nodes[at] = {"path": at, "name": parts[depth - 1] if depth > 0 else "", "rows": [], "children": []}
				order.append(at)
		nodes[path].name = row.group
		nodes[path].rows.append(row)
	for at in order:
		nodes[at].rows.sort_custom(func(x, y): return int(x.level) < int(y.level))
		if at != "":
			nodes[at.get_base_dir() if "/" in at else ""].children.append(nodes[at])
	return nodes[""]


## Rows depth first: a node's levels, then each branch in turn.
static func _tree_rows(node: Dictionary) -> Array:
	return node.children.reduce(func(rows, child): return rows + _tree_rows(child), node.rows.duplicate())


const HIT_NAMES := {"single": "단일", "multi": "다중", "area": "범위", "none": "타격 없음"}
const ROLE_NAMES := {"dealer": "딜러", "support": "서포터"}


static func _tree_html(node: Dictionary, concepts: Dictionary, strategies := {}, enemy_names := {}, ranges := {}) -> String:
	var levels: Array = node.rows.map(func(r): return int(r.level))
	var span := "" if levels.is_empty() else (" Lv%d" % levels.min() if levels.min() == levels.max() else " Lv%d–%d" % [levels.min(), levels.max()])
	var box := "<button data-path=\"%s\">%s%s</button>" % [node.path, node.name, span]
	var strategy: Dictionary = strategies.get(node.path, {})
	if not strategy.is_empty():
		var prefer := ">".join(strategy.get("prefer", []).map(func(type): return enemy_names.get(type, type)))
		box = box.replace("</button>", "<i class=\"chip strategy\">%s</i></button>" % (Targeting.label(strategy.targeting) + (" · " + prefer if prefer != "" else "")))
	if ranges.has(node.path):
		box = box.replace("</button>", "<i class=\"chip\">%s</i></button>" % ranges[node.path])
	var concept: Dictionary = concepts.get(node.path, {})
	if not concept.is_empty():
		box = box.replace("</button>", "<i class=\"chip\">%s</i><i class=\"chip\">%s</i></button>" % [HIT_NAMES.get(concept.hit, concept.hit), ROLE_NAMES.get(concept.role, concept.role)])
	var children := "" if node.children.is_empty() else "<ul>%s</ul>" % "".join(node.children.map(func(c): return _tree_html(c, concepts, strategies, enemy_names, ranges)))
	return "<li>%s%s</li>" % [box, children]


static func _shown(scenario: Dictionary) -> Array:
	return scenario.get("modes", MODES)


## DPS columns per layout (∞ and real hp, headed by `hp_label`).
static func _table(scenarios: Array, rows: Array, with_singles: bool, peaks: Dictionary, hp_label: String) -> String:
	var heads := {"endless": "<th class=\"endless\">∞</th>", "base": "<th>%s</th>" % hp_label}
	var top := "<tr><th rowspan=\"2\">타워</th>" + "".join(scenarios.map(func(s): return "<th colspan=\"%d\" class=\"group\" title=\"%s\">%s ⓘ%s</th>" % [_shown(s).size(), s.desc, s.name, "<span class=\"pic\"><img src=\"%s\" alt=\"\"></span>" % s.pic if s.has("pic") else ""])) + "</tr>"
	var sub := "<tr>" + "".join(scenarios.map(func(s): return "".join(_shown(s).map(func(mode): return heads[mode])))) + "</tr>"
	var body := ""
	var group := ""
	for row in rows:
		var first: bool = row.get("group", "") != group
		group = row.get("group", "")
		var members := " data-members=\"%s\"" % " ".join(row.members) if row.has("members") else ""
		body += "<tr%s%s%s><th%s>%s%s</th>" % [_tree_attrs(row), members, " class=\"first\"" if first else "", _indent(row), row.label, STALE_TAG if row.get("stale", false) else ""]
		for scenario in scenarios:
			var values: Dictionary = row.values.get(scenario.id, {})
			for mode in _shown(scenario):
				var value := float(values.get(mode, 0.0))
				var cell := "%d" % roundi(value)
				if with_singles:
					cell += _ratio(value, float(row.singles.get(scenario.id, {}).get(mode, 0.0)))
				body += "<td class=\"%s\" style=\"--a:%.2f\">%s</td>" % ["endless" if mode == "endless" else "", _alpha(value, peaks[scenario.id + mode]), cell]
		body += "</tr>"
	return "<div class=\"wrap\"><table class=\"heat\"><thead>%s%s</thead><tbody>%s</tbody></table></div>" % [top, sub, body]


static func _peaks(scenarios: Array, rows: Array) -> Dictionary:
	var peaks := {}
	for scenario in scenarios:
		for mode in _shown(scenario):
			peaks[scenario.id + mode] = rows.reduce(func(best, row): return maxf(best, float(row.values.get(scenario.id, {}).get(mode, 0.0))), 0.0)
	return peaks


static func _alpha(value: float, peak: float) -> float:
	return 0.0 if peak <= 0.0 else 0.06 + 0.64 * sqrt(value / peak)


static func _ratio(value: float, singles: float) -> String:
	if singles <= 0.0:
		return ""
	var ratio := value / singles
	var tone := "up" if ratio > 1.0 + SYNERGY_BAND else "down" if ratio < 1.0 - SYNERGY_BAND else "even"
	return " <span class=\"%s\">(%d%%)</span>" % [tone, roundi(ratio * 100.0)]


## Expected gold per segment and running totals of spins, wins and shards (EconomyForecast), with how
## they are counted. Rows hold the running totals already.
static func _economy_section(economy: Dictionary) -> String:
	if economy.is_empty():
		return ""
	var shown: Array = range(economy.odds.size()).filter(func(i): return int(economy.odds[i].kinds) in SHOWN_WIN_KINDS)
	var odds: Array = shown.map(func(i): return economy.odds[i])
	var head := "<tr><th>구간</th><th>골드</th><th>누적 스핀</th>" + "".join(odds.map(func(o): return "<th>누적 당첨 %d종</th>" % int(o.kinds))) + "<th>누적 별가루</th></tr>"
	var rows: Array = economy.rows.map(func(r): return "<tr><td>%d</td><td>%.0f</td><td>%d</td>%s<td>%.0f</td></tr>" % [
		r.segment, r.gold, roundi(r.spins), "".join(shown.map(func(i): return "<td>%.1f</td>" % r.wins[i])), r.shards])
	var rates := ", ".join(odds.map(func(o): return "%d종 %.2f · %.2f" % [int(o.kinds), float(o.spin), float(o.nudge)]))
	return "\n".join([
		"<h2>구간별 골드·당첨</h2>",
		"<div class=\"wrap\"><table class=\"plain num\"><thead>%s</thead><tbody>%s</tbody></table></div>" % [head, "".join(rows)],
		"<ul class=\"explain\">",
		"<li><b>골드</b> = 그 구간 적을 다 잡았을 때의 처치 예산 + 구간 정리 보너스 + 엘리트 같은 종류별 보상. 시작 골드 %d는 1구간 스핀에 들어간다(성도 강화 전).</li>" % int(economy.start),
		"<li><b>스핀</b> = 남은 골드까지 합쳐 ÷ 스핀 비용 %d. 남는 골드는 다음 구간으로 넘어간다.</li>" % int(economy.cost),
		"<li><b>당첨</b> = 얻는 타워 수. 릴(지금 config 그대로, 타워 %d종 + 조커)에서 N종만 당첨되고 나머지는 X일 때(N종은 config 순서로 앞에서부터, X 무게 합은 최대 max_x_weight), 스핀 × 스핀당 평균 + 넛지 × 넛지당 평균(%s). 넛지는 적립분이 있으면 스핀마다 1번, 그 스핀에서 평균이 가장 높은 열에 쓴다고 본다. 스핀당 평균은 줄마다 당첨 확률을 더한 정확한 값(8줄 × (타워마다 (p+조커)³ − 조커³ + 조커³ × 종류 수)), 넛지당 평균은 판을 여러 개 뽑아(슬롯머신 코드 그대로) 열마다 새 칸의 기댓값을 계산한 값(넛지한 열을 지나는 6줄만 판정). 타워 수 상한(슬롯 잠김)은 넣지 않았다.</li>" % [odds.size(), rates],
		"<li><b>별가루</b> = 처음 깰 때 받는 누적: 구간을 처음 넘긴 보상 + 적 종류별 첫 처치 보상. 마지막 구간은 구간 보상 대신 스테이지 클리어 보너스. 다시 하면 이미 받은 것은 안 준다.</li></ul>",
	])


static func _enemy_table(enemies: Array) -> String:
	if enemies.is_empty():
		return ""
	var rows := enemies.map(func(e): return "<tr><th>%s</th><td>%d</td><td>%d</td><td>%d</td><td>%s</td><td>%d</td><td>%s</td><td>%s</td></tr>" % [
		e.name, roundi(e.hp), roundi(e.speed), roundi(e.radius), e.appears, e.last, e.bounty if e.bounty != "" else "—", e.desc])
	return "<h2>등장 적</h2><div class=\"wrap\"><table class=\"plain num\"><thead><tr><th>적</th><th>체력</th><th>속도</th><th>크기</th><th>등장</th><th>마지막 구간 수</th><th>처치 보상</th><th>특징</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(rows)


## The combos meant to clear this stage and the ones meant to fail (each tower filling the stage's slots), as
## their last-segment replays ended; a result against its intent is marked.
static func _checks_section(checks: Dictionary) -> String:
	if checks.is_empty():
		return ""
	var slots := int(checks.slots)
	return "\n".join([
		"<h2>성공 의도 조합</h2><p class=\"note\">클리어해야 하는 조합(최고 레벨 기술). 마지막 구간을 재생한 결과, 처리율은 스폰된 체력 중 깎은 비율. 클리어 확률은 시드를 바꿔 여러 번 재생했을 때만 적는다.</p>",
		_check_table(checks.get("win", []), true),
		"<h2>실패 의도 조합</h2><p class=\"note\">단일 타워 %d개: 딜러 한 종류(최고 레벨 기술)만 슬롯 %d개에 둔 구성. 클리어하면 안 된다.</p>" % [slots, slots],
		_check_table(checks.get("lose", []), false),
	])


static func _check_table(rows: Array, meant_to_win: bool) -> String:
	var body := rows.map(func(r):
		var won := float(r.values.won) > 0.0
		var result := "클리어" if won else ("포화" if float(r.values.over) > 0.0 else "실패")
		var miss := " class=\"miss\" title=\"의도와 다름\"" if won != meant_to_win else ""
		return "<tr><th>%s%s</th><td>%.1f%%</td><td%s>%s</td><td>%d</td><td>%d초</td><td>%s</td></tr>" % [r.label, STALE_TAG if r.get("stale", false) else "", float(r.values.rate) * 100.0, miss, result, roundi(float(r.values.left)), roundi(float(r.values.time)), _odds_text(r.get("odds", {}))])
	return "<div class=\"wrap\"><table class=\"plain num\"><thead><tr><th>구성</th><th>처리율</th><th>결과</th><th>남은 적</th><th>시간</th><th>클리어 확률</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(body)


## "3/5 (60%)" for a check replayed over 5 seeds that cleared 3 times; "—" when it was not.
static func _odds_text(odds: Dictionary) -> String:
	if odds.is_empty():
		return "—"
	var seeds := int(odds.seeds)
	var wins := int(odds.wins)
	return "%d/%d (%d%%)%s" % [wins, seeds, roundi(100.0 * wins / seeds), STALE_TAG if odds.get("stale", false) else ""]


## Per segment, one row per spawner: its track, count, group size and enemies (as the game spawns them).
static func _spawn_section(spawns: Array, names: Dictionary) -> String:
	if spawns.is_empty():
		return ""
	var rows: Array = []
	for i in spawns.size():
		for k in spawns[i].size():
			var row: Dictionary = spawns[i][k]
			var types: Array = names.keys().filter(func(type): return row.enemies.has(type))  # config order
			types.append_array(row.enemies.keys().filter(func(type): return not names.has(type)))
			var enemies := " · ".join(types.map(func(type): return "%s %d" % [names.get(type, type), int(row.enemies[type])]))
			rows.append("<tr%s><td>%s</td><td>%s</td><td>%s</td><td>%d</td><td>%s</td><td>%s</td></tr>" % [
				" class=\"first\"" if k == 0 else "", str(i + 1) if k == 0 else "", row.spawner, row.track, int(row.count), group_text(row.group), enemies])
	return "\n".join([
		"<h2>스폰 계획</h2>",
		"<p class=\"note\">config 그대로 게임이 쓰는 스폰 계획. 적 수와 구성은 매 판 같고, 나오는 순서와 타이밍만 판마다 다르다. 묶음 = 한 번에 연달아 나오는 적 수.</p>",
		"<div class=\"wrap\"><table class=\"plain\"><thead><tr><th>구간</th><th>스포너</th><th>궤도</th><th>수</th><th>묶음</th><th>적</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(rows),
	])


## "3" for a fixed group size, "4~7" for a range.
static func group_text(group: Array) -> String:
	return str(int(group[0])) if int(group[0]) == int(group[1]) else "%d~%d" % [int(group[0]), int(group[1])]


static func _demand_table(demand: Array) -> String:
	var rows := demand.map(func(d): return "<tr><td>%d</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td></tr>" % [d.segment, roundi(float(d.spawn)), roundi(float(d.clear)), d.count, d.big, roundi(float(d.dps))])
	return "<div class=\"wrap\"><table class=\"plain num\"><thead><tr><th>구간</th><th>스폰</th><th>정리</th><th>적 수</th><th>대형</th><th>요구 DPS</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(rows)


## Demand per segment and each checked combo's DPS in this stage's last-segment replay.
static func _chart_data(checks: Dictionary, demand: Array) -> Dictionary:
	return {
		"demand": demand.map(func(d): return float(d.dps)),
		"combos": (checks.get("win", []) + checks.get("lose", [])).map(func(c): return {"label": c.label, "value": float(c.values.dps)}),
	}


static func _css() -> String:
	return """
:root { --bg:#ffffff; --fg:#1c1f23; --muted:#5f6670; --line:#dde1e6; --heat:40 150 130; --up:#1a7f37; --down:#c62828; --demand:#d9480f; }
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) { --bg:#15181c; --fg:#e6e8eb; --muted:#9aa3ad; --line:#2c3238; --heat:70 190 165; --up:#57d17a; --down:#ff7a7a; --demand:#ff8c42; } }
:root[data-theme="dark"] { --bg:#15181c; --fg:#e6e8eb; --muted:#9aa3ad; --line:#2c3238; --heat:70 190 165; --up:#57d17a; --down:#ff7a7a; --demand:#ff8c42; }
body { margin:0; background:var(--bg); color:var(--fg); font:14px/1.5 -apple-system, "Apple SD Gothic Neo", "Noto Sans KR", sans-serif; }
main { max-width:1100px; margin:0 auto; padding:24px 16px 48px; }
h1 { font-size:22px; margin:0 0 8px; } h2 { font-size:17px; margin:28px 0 8px; }
.note { color:var(--muted); margin:4px 0 10px; }
.wrap { overflow-x:auto; }
table { border-collapse:collapse; font-variant-numeric:tabular-nums; }
th, td { padding:5px 10px; border-bottom:1px solid var(--line); text-align:right; white-space:nowrap; }
th:first-child, table.plain td, table.plain:not(.num) th { text-align:left; }
table.num td { text-align:right; }
thead th { position:sticky; top:0; background:var(--bg); }
th.group { text-align:center; border-bottom:1px solid var(--muted); position:relative; }
.pic { display:none; position:fixed; top:16px; right:16px; z-index:5; border:1px solid var(--line); }  /* fixed: table wrappers scroll and would clip it */
.pic img { display:block; width:320px; }
th.group:hover .pic { display:block; }
tr.first > * { border-top:2px solid var(--line); }
table.heat td { background:rgb(var(--heat) / var(--a)); }
.up { color:var(--up); } .down { color:var(--down); } .even { color:var(--muted); }
.miss { color:var(--down); font-weight:600; }
.stale { font-size:11px; font-weight:600; color:var(--down); border:1px solid currentColor; border-radius:4px; padding:0 4px; margin-left:4px; }
nav.tabs { margin:0 0 16px; border-bottom:1px solid var(--line); }
.tab-row { display:flex; flex-wrap:wrap; align-items:center; gap:4px; }
.tab-row + .tab-row { border-top:1px dashed var(--line); }
.tab-label { width:56px; color:var(--muted); font-size:12px; }
nav.tabs a { padding:8px 14px; text-decoration:none; color:var(--muted); border-bottom:2px solid transparent; margin-bottom:-1px; }
nav.tabs a:hover { color:var(--fg); }
nav.tabs a[aria-current] { color:var(--fg); font-weight:600; border-bottom-color:var(--fg); }
nav.tabs .hint { margin-left:auto; color:var(--muted); font-size:12px; }
a { color:inherit; }
.tree { overflow-x:auto; margin:4px 0 12px; }
.tree ul { list-style:none; margin:0; padding:0; display:flex; flex-direction:column; }
.tree li { display:flex; align-items:center; position:relative; padding:3px 0; }
.tree li > ul { margin-left:28px; position:relative; }
.tree li > ul::before { content:""; position:absolute; left:-28px; top:50%; width:14px; border-top:1px solid var(--muted); }
.tree ul ul > li::before { content:""; position:absolute; left:-14px; top:50%; width:14px; border-top:1px solid var(--muted); }
.tree ul ul > li::after { content:""; position:absolute; left:-14px; top:0; bottom:0; border-left:1px solid var(--muted); }
.tree ul ul > li:first-child::after { top:50%; } .tree ul ul > li:last-child::after { bottom:50%; } .tree ul ul > li:only-child::after { display:none; }
.tree button { font:inherit; color:inherit; background:var(--bg); border:1px solid var(--line); border-radius:6px; padding:4px 10px; cursor:pointer; white-space:nowrap; }
.tree button span { color:var(--muted); margin-left:8px; font-variant-numeric:tabular-nums; }
.tree button.on { border-color:var(--fg); font-weight:600; }
.chip { font-style:normal; font-size:11px; margin-left:6px; padding:0 5px; border-radius:4px; border:1px solid var(--line); color:var(--muted); }
.chip.strategy { color:var(--demand); border-color:currentColor; }
h3 { font-size:15px; margin:18px 0 6px; }
.tree.filtered button:not(.lit) { opacity:.4; } ul.explain { padding-left:20px; color:var(--fg); } ul.explain li { margin:4px 0; }
svg { width:100%; max-width:720px; height:auto; display:block; margin:8px 0; }
svg.meta { max-width:none; } svg .meta-link { stroke:var(--muted); stroke-width:2; }
svg .meta-node rect { fill:var(--bg); stroke:var(--fg); stroke-width:1.5; } svg .meta-node.root rect { stroke:var(--up); stroke-width:2.5; }
svg .meta-node text.name { fill:var(--fg); font-size:12px; font-weight:600; }
svg text { fill:var(--muted); font-size:11px; } svg .axis { stroke:var(--line); } svg .demand { stroke:var(--demand); fill:none; stroke-width:2.5; }
"""


## Arrow keys step through the current page's row of tabs.
const _TABS_JS := """
const CURRENT = document.querySelector('nav.tabs a[aria-current]');
const TABS = CURRENT ? [...CURRENT.parentElement.querySelectorAll('a')] : [];
document.addEventListener('keydown', (e) => {
  if (e.altKey || e.metaKey || e.ctrlKey || e.target.closest('input, select, textarea, button')) return;
  const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
  const next = TABS[TABS.indexOf(CURRENT) + step];
  if (step !== 0 && next) location.href = next.href;
});
"""

## Clicking a tree node keeps the rows of its ancestors, itself and its descendants; again shows all.
const _TREE_JS := """
const TREE = document.querySelector('.tree');
let picked = null;
const related = (row, p) => p === '' || row === '' || row === p || p.startsWith(row + '/') || row.startsWith(p + '/');
TREE.addEventListener('click', (e) => {
  const node = e.target.closest('button');
  if (!node) return;
  picked = picked === node.dataset.path ? null : node.dataset.path;
  TREE.classList.toggle('filtered', picked !== null);
  TREE.querySelectorAll('button').forEach((n) => {
    n.classList.toggle('on', n.dataset.path === picked);
    n.classList.toggle('lit', picked !== null && related(n.dataset.path, picked));
  });
  document.querySelectorAll('tr[data-path]').forEach((r) => { r.hidden = picked !== null && !related(r.dataset.path, picked); });
  const own = (m) => m.startsWith(TREE.dataset.kind + ':') && related(m.slice(TREE.dataset.kind.length + 1), picked);
  document.querySelectorAll('tr[data-members]').forEach((r) => { r.hidden = picked !== null && picked !== '' && !r.dataset.members.split(' ').some(own); });
});
"""

const _CHART_JS := """
const TOP_LINES = 4;  // strongest combos in the replay
const COLORS = ['#3b82f6', '#a855f7', '#10b981', '#eab308', '#ec4899'];
function draw() {
  const svg = document.getElementById('chart');
  const w = 720, h = 320, left = 48, right = 150, top = 12, bottom = 32;
  const lines = DATA.combos.slice().sort((a, b) => b.value - a.value).slice(0, TOP_LINES);
  const peak = Math.max(...DATA.demand, ...lines.map((l) => l.value)) * 1.2;
  const y = (v) => top + (h - top - bottom) * (1 - Math.log10(Math.max(v, 1)) / Math.log10(peak));
  const x = (i) => left + (w - left - right) * i / (DATA.demand.length - 1);
  let out = '';
  for (let p = 1; p <= peak; p *= 10) out += `<line class="axis" x1="${left}" x2="${w - right}" y1="${y(p)}" y2="${y(p)}"/><text x="${left - 6}" y="${y(p) + 4}" text-anchor="end">${p}</text>`;
  DATA.demand.forEach((_, i) => out += `<text x="${x(i)}" y="${h - 12}" text-anchor="middle">${i + 1}</text>`);
  out += `<polyline class="demand" points="${DATA.demand.map((v, i) => `${x(i)},${y(v)}`).join(' ')}"/>`;
  out += `<text x="${x(DATA.demand.length - 1) + 6}" y="${y(DATA.demand[DATA.demand.length - 1]) + 4}" style="fill:var(--demand)">요구</text>`;
  lines.forEach((l, i) => {
    const c = COLORS[i % COLORS.length];
    out += `<line x1="${left}" x2="${w - right}" y1="${y(l.value)}" y2="${y(l.value)}" stroke="${c}" stroke-width="2" stroke-dasharray="6 4"/>`;
    out += `<text x="${w - right + 6}" y="${y(l.value) + 4 + i * 2}" style="fill:${c}">${l.label.split(' (')[0]} ${Math.round(l.value)}</text>`;
  });
  svg.innerHTML = out;
}
draw();
"""
