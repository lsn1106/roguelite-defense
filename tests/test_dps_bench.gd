extends RefCounted
## DPS bench (DpsBench): fixed enemy layouts, towers at a given level/tech, hp removed per second.

const BENCH_PATH := "res://data/dps_bench.json"
const SECONDS := 10.0

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_bench_file()
	_test_build()
	_test_layout()
	_test_measure()
	_test_report()
	_test_store()
	_test_fingerprint()
	_test_economy()
	_test_stage_flow()
	_test_stage_enemies()
	_test_combo_reference()
	_test_meta_report()


func _bench() -> Dictionary:
	return DpsBench.load_bench(BENCH_PATH)


func _scenario(id: String) -> Dictionary:
	return _bench().scenarios.filter(func(s): return s.id == id)[0]


func _test_bench_file() -> void:
	var bench := _bench()
	var ids: Array = bench.scenarios.map(func(s): return s.id)
	t.check(ids == ["scattered", "packed"], "the bench has the scattered and packed layouts")
	t.check(bench.scenarios.all(func(s): return s.has("name") and s.has("desc") and not s.rows.is_empty()), "every layout is named, described and places enemies")


func _test_build() -> void:
	var cfg: Dictionary = t.load_config()
	var build := DpsBench.build(cfg, [{"kind": "gun", "level": 4, "tech": "sniper"}, {"kind": "missile", "level": 2}])
	t.check(build.muzzles.size() == 2, "one muzzle per listed tower")
	t.check(build.muzzles[0].kind == "gun" and int(build.muzzles[0].level) == 4 and build.muzzles[0].tech == "sniper", "towers take their level and tech")
	t.check(build.muzzles[0].prefer == ["elite", "big"] and build.muzzles[1].tech == "", "techs apply their settings; no tech stays plain")
	t.check(build.muzzles[0].targeting == str(cfg.slot.towers.gun.techs.sniper.get("targeting", cfg.slot.towers.gun.targeting)) and build.muzzles[1].targeting == str(cfg.slot.towers.missile.targeting), "towers aim with their own default strategy unless told")
	var closest := DpsBench.build(cfg, [{"kind": "gun", "level": 1, "targeting": "closest"}])
	t.check(closest.muzzles[0].targeting == "closest", "a tower spec can set its targeting")
	var preferring := DpsBench.build(cfg, [{"kind": "gun", "level": 5, "tech": "buckshot", "prefer": ["elite", "big"]}])
	t.check(preferring.muzzles[0].prefer == ["elite", "big"], "and its preferred types")
	t.check(DpsBench.spec("gun:buckshot@elite>big", 5) == {"kind": "gun", "level": 5, "tech": "buckshot", "prefer": ["elite", "big"]} and DpsBench.spec("missile:tractor", 5) == {"kind": "missile", "level": 5, "tech": "tractor"}, "combo members read as kind:tech[@type>type]")
	t.check(DpsBench.spec("slower:sticky:3", 5) == {"kind": "slower", "level": 3, "tech": "sticky"} and DpsBench.spec("gun:sniper:4@elite", 5).level == 4, "a member may name its level (kind:tech:level), else it is at the given one")


## Layout shapes: "spread" fills the orbit band with enemies as far apart as possible; "blobs" packs them
## into round blobs evenly spaced on one track. Layout enemies stand still.
func _test_layout() -> void:
	var cfg: Dictionary = t.load_config()
	var spread := DpsBench.layout(cfg, {"rows": [{"shape": "spread", "count": 40, "tracks": [0.45, 1.0]}]}, false, 1)
	t.check(spread.size() == 40, "a spread row places its count")
	var tracks: Array = range(spread.size()).map(func(i): return spread.enemy_at(i).track)
	t.check(tracks.min() >= 0.45 - 0.001 and tracks.max() <= 1.0 + 0.001 and tracks.max() - tracks.min() > 0.3, "spread enemies use many tracks across the band")
	t.check(_min_gap(spread) > spread.enemy_at(0).radius * 4.0, "spread enemies keep their distance (got %.1f)" % _min_gap(spread))
	t.check(_positions(DpsBench.layout(cfg, {"rows": [{"shape": "spread", "count": 40, "tracks": [0.45, 1.0]}]}, false, 1)) == _positions(spread), "the spread is deterministic")
	var blobs := DpsBench.layout(cfg, {"rows": [{"shape": "blobs", "count": 50, "blobs": 5, "track": 0.75}]}, false, 1)
	t.check(blobs.size() == 50, "a blobs row places its count")
	var spans := _blob_spans(blobs, 5)
	t.check(spans.max() < blobs.enemy_at(0).radius * 6.0, "each blob is a tight round clump (spans %s)" % [spans])
	for i in 50:
		blobs.step(0.1)
	t.check(_blob_spans(blobs, 5).max() < spans.max() * 1.1, "layout enemies stand still, so blobs keep their shape (spans %s)" % [_blob_spans(blobs, 5)])
	var first := blobs.enemy_at(0)
	t.check(first.type == "normal" and is_equal_approx(first.hp, float(cfg.enemies.normal.hp)), "rows default to normal enemies with their config hp")
	var big := DpsBench.layout(cfg, {"rows": [{"shape": "spread", "count": 3, "tracks": [0.5, 1.0], "type": "big"}]}, false, 1).enemy_at(0)
	t.check(big.type == "big" and is_equal_approx(big.hp, float(cfg.enemies.big.hp)), "a row's type sets the enemy kind and its hp")
	t.check(DpsBench.layout(cfg, {"rows": [{"shape": "spread", "count": 3, "tracks": [0.5, 1.0]}]}, true, 1).enemy_at(0).hp > 1.0e6, "endless layouts never die")


func _positions(swarm: EnemySwarm) -> Array:
	return range(swarm.size()).map(func(i): return swarm.enemy_at(i).position)


func _min_gap(swarm: EnemySwarm) -> float:
	var best := INF
	for i in swarm.size():
		for j in range(i + 1, swarm.size()):
			best = minf(best, swarm.enemy_at(i).position.distance_to(swarm.enemy_at(j).position))
	return best


## Widest member distance from its blob's centroid, per blob (members come blob by blob).
func _blob_spans(swarm: EnemySwarm, count: int) -> Array:
	var per := swarm.size() / count
	var spans: Array = []
	for k in count:
		var center := Vector2.ZERO
		for i in per:
			center += swarm.enemy_at(k * per + i).position / per
		var span := 0.0
		for i in per:
			span = maxf(span, swarm.enemy_at(k * per + i).position.distance_to(center))
		spans.append(span)
	return spans


func _test_measure() -> void:
	var cfg: Dictionary = t.load_config()
	var scattered := _scenario("scattered")
	var gun := [{"kind": "gun", "level": 1}]
	var endless := DpsBench.measure(cfg, gun, scattered, true, SECONDS)
	var stats := TowerBuild.muzzle_stats(DpsBench.build(cfg, gun), 0, cfg.towers.gun, cfg.abilities)
	t.check(endless > 0.0 and endless <= stats.damage / stats.interval + 0.01, "a single-target gun deals at most damage / interval (got %.1f)" % endless)
	t.check(DpsBench.measure(cfg, gun, scattered, true, SECONDS) == endless, "the bench is deterministic")
	var sniper := [{"kind": "gun", "level": 5, "tech": "sniper"}]
	t.check(DpsBench.measure(cfg, sniper, scattered, false, SECONDS) < DpsBench.measure(cfg, sniper, scattered, true, SECONDS), "against real-hp enemies a heavy hit loses its overkill")
	var cluster := [{"kind": "missile", "level": 3, "tech": "cluster"}]
	var plain := [{"kind": "missile", "level": 3}]
	var packed := _scenario("packed")
	t.check(DpsBench.measure(cfg, cluster, packed, false, SECONDS) > DpsBench.measure(cfg, plain, packed, false, SECONDS) * 1.2, "against a real-hp crowd cluster missiles beat plain ones")
	var pair := DpsBench.measure(cfg, gun + plain, scattered, true, SECONDS)
	t.check(pair > endless, "a combo measures its towers together")


func _report_data() -> Dictionary:
	var scenarios := [{"id": "a", "name": "흩어짐", "desc": "d"}, {"id": "b", "name": "무리", "desc": "d"}]
	var values := {"a": {"endless": 50.0, "base": 20.0}, "b": {"endless": 10.0, "base": 5.0}}
	var double := {"a": {"endless": 100.0, "base": 40.0}, "b": {"endless": 20.0, "base": 10.0}}
	return {
		"enemy_names": {"elite": "엘리트", "big": "대형"},
		"scenarios": scenarios,
		"kinds": [
			{"id": "gun", "name": "총", "ranges": {"": "중거리", "sniper": "원거리"}, "strategies": {"": {"targeting": "closest", "prefer": []}, "sniper": {"targeting": "strongest", "prefer": ["elite", "big"]}}, "concepts": {"": {"hit": "single", "role": "dealer"}, "sniper": {"hit": "multi", "role": "dealer"}, "buckshot": {"hit": "multi", "role": "dealer"}, "sniper/after": {"hit": "area", "role": "support"}}, "rows": [
				_row("총", 1, "", values), _row("총", 2, "", values), _row("산탄", 3, "buckshot", values),
				_row("저격", 5, "sniper", values), _row("후속", 6, "sniper/after", values), _row("저격", 3, "sniper", values)]},
			{"id": "missile", "name": "미사일", "concepts": {"": {"hit": "single", "role": "dealer"}}, "rows": [_row("미사일", 1, "", double)]},
		],
		"combos": [
			{"label": "저격 + 집속탄", "members": ["gun:sniper", "missile:cluster"], "values": values, "singles": {"a": {"endless": 25.0, "base": 40.0}, "b": {"endless": 10.0, "base": 5.0}}},
			{"label": "산탄 + 집속탄", "members": ["gun:buckshot", "missile:cluster"], "values": values, "singles": {"a": {"endless": 25.0, "base": 10.0}, "b": {"endless": 5.0, "base": 2.5}}},
			{"label": "산탄 + 견인탄", "members": ["gun:buckshot", "missile:tractor"], "values": values, "singles": {"a": {"endless": 25.0, "base": 40.0}, "b": {"endless": 5.0, "base": 10.0}}},
		],
		"stages": [{"number": 1, "name": "1. 외곽 궤도", "cap": 20,
			"demand": [{"segment": 1, "count": 60, "big": 0, "dps": 7.0, "spawn": 30.0, "clear": 10.0}, {"segment": 2, "count": 86, "big": 0, "dps": 10.0, "spawn": 90.0, "clear": 90.0}]}],
	}


func _row(name: String, level: int, path: String, values: Dictionary) -> Dictionary:
	var spec := {"damage": 4.0 * level, "interval": 0.4, "range": 260.0, "pierce": level, "shots": 1, "spread": 0.0, "bullet_radius": 2.0, "splash_radius": 0.0, "speed_mult": 1.0, "patch_blast_mult": 1.0 if path == "buckshot" else 0.0,
		"patch_slow_pct": 99.0 if path == "buckshot" else 0.0, "patch_seconds": 15.0 if path == "buckshot" else 0.0, "patch_lines": 2 if path == "buckshot" else 0,
		"pierce_bonus": 2 if path == "sniper" else 0, "hold_seconds": 4.0 if path == "sniper" else 0.0}
	if path == "buckshot" and level == 3:
		spec.damage = 0.0
	return {"label": "%s Lv%d" % [name, level], "group": name, "level": level, "path": path, "values": values, "spec": spec}


func _test_report() -> void:
	var data := _report_data()
	var files := [DpsReport.tower_file("gun"), DpsReport.tower_file("missile"), DpsReport.stage_file(1)]
	t.check(files == ["dps_gun.html", "dps_missile.html", "dps_stage1.html"], "one page per tower kind and per stage")
	var gun := DpsReport.tower_html(data, data.kinds[0])
	t.check(gun.begins_with("<!doctype html>") and "<title>" in gun, "a report page is a standalone html page")
	t.check("<h2>DPS</h2>" in gun and not "초당 깎은 체력" in gun and not "hide-endless" in gun, "a tower page heads its DPS table, without the long note or the ∞ toggle")
	t.check("title=\"d\"" in gun and "ⓘ" in gun, "layouts are described by hovering their column header")
	var pic_data := data.merged({"scenarios": [data.scenarios[0].merged({"pic": "layout_a.svg"}, true), data.scenarios[1]]}, true)
	t.check("<img src=\"layout_a.svg\"" in DpsReport.tower_html(pic_data, pic_data.kinds[0]), "a layout with a picture shows it when its header is hovered")
	var svg := DpsReport.layout_svg([[10.0, 0.0, 8.0], [-50.0, 20.0, 8.0]], 300.0, 160.0, 150.0, [0.45, 1.0])
	t.check(svg.begins_with("<svg") and svg.count("<circle") == 2 + 2 and svg.count("<ellipse") == 2, "the layout picture draws each enemy, the base and gun range, and the band's edges")
	var missile := DpsReport.tower_html(data, data.kinds[1])
	t.check("총 Lv1" in gun and "저격 Lv5" in gun and not "미사일 Lv1" in gun and "미사일 Lv1" in missile, "a tower page lists only its kind")
	var gun_dps := gun.substr(0, gun.find("<h2>제원</h2>"))
	var missile_dps := missile.substr(0, missile.find("<h2>제원</h2>"))
	t.check(not "--a:0.70" in gun_dps and "--a:0.70" in missile_dps, "heat colors share one scale across tower pages, so pages compare")
	var stage := DpsReport.stage_html(data, data.stages[0])
	t.check(not "chart-layout" in stage, "the stage chart needs no layout pick")
	var with_enemies := DpsReport.stage_html(data, data.stages[0].merged({"enemies": [
		{"name": "일반", "hp": 10.0, "speed": 80.0, "radius": 8.0, "appears": "1구간부터", "last": 5800, "bounty": "", "desc": "기준치"},
		{"name": "엘리트", "hp": 600.0, "speed": 55.0, "radius": 12.0, "appears": "6·9·10구간", "last": 1, "bounty": "골드 5 · 별가루 5", "desc": "매우 튼튼함"}]}, true))
	t.check("<h2>등장 적</h2>" in with_enemies and ">엘리트<" in with_enemies and ">600<" in with_enemies and ">6·9·10구간<" in with_enemies and ">골드 5 · 별가루 5<" in with_enemies, "a stage page lists its enemies' specs")
	t.check(stage.begins_with("<!doctype html>") and "1. 외곽 궤도" in stage and "<svg" in stage, "a stage page charts its segment demand against the combos")
	t.check("90초" in stage and "궤도 상한" in stage, "it explains the demand")
	t.check("<th>스폰</th><th>정리</th>" in stage and "<td>1</td><td>30</td><td>10</td>" in stage, "the demand table shows each segment's spawn and clear seconds")
	t.check(not "의도 조합" in stage, "a stage with no checks shows no check tables")
	var checked := DpsReport.stage_html(data, data.stages[0].merged({"checks": {"slots": 2,
		"win": [{"label": "저격 + 집속탄", "values": {"rate": 1.0, "won": 1.0, "left": 0.0, "over": 0.0, "time": 120.0, "dps": 900.0}, "stale": false,
				"odds": {"seeds": 5.0, "wins": 3.0, "stale": false}},
			{"label": "산탄 + 견인탄", "values": {"rate": 0.97, "won": 0.0, "left": 35.0, "over": 0.0, "time": 150.0, "dps": 800.0}, "stale": true}],
		"lose": [{"label": "저격 ×2", "values": {"rate": 0.105, "won": 0.0, "left": 1000.0, "over": 1.0, "time": 22.0, "dps": 100.0}, "stale": false}]}}, true))
	var win_at := checked.find("<h2>성공 의도 조합</h2>")
	var lose_at := checked.find("<h2>실패 의도 조합</h2>")
	t.check(win_at > 0 and lose_at > win_at and "단일 타워 2개" in checked.substr(lose_at), "a stage page lists the combos meant to clear, then the ones meant to fail (each tower doubled)")
	t.check(">저격 ×2<" in checked and ">97.0%<" in checked and ">10.5%<" in checked and ">클리어<" in checked and ">실패<" in checked and ">포화<" in checked and ">35<" in checked, "each with its clear rate, result and enemies left")
	t.check(checked.count("class=\"miss\"") == 1 and checked.count("class=\"stale\"") == 1, "a result against its intent and stale rows are marked")
	t.check("<th>클리어 확률</th>" in checked and ">3/5 (60%)<" in checked, "a combo replayed over several seeds shows how often it cleared")
	t.check(checked.count("<td>—</td>") == 2, "the others show none: the odds are only kept when measured")
	var odds_csv := DpsStore.odds_csv([{"label": "저격 + 집속탄", "key": "win=a+b", "fp": "f1", "odds": {"seeds": 5, "wins": 3}}])
	var parsed := DpsStore.parse_odds(odds_csv)
	t.check(parsed.size() == 1 and parsed[0].key == "win=a+b" and parsed[0].fp == "f1" and int(parsed[0].odds.seeds) == 5 and int(parsed[0].odds.wins) == 3, "the odds keep in their own csv and read back")
	t.check("\"label\":\"저격 + 집속탄\"" in checked and "\"value\":900" in checked, "the chart draws the checked combos' replay dps")
	for page in [gun, missile, stage]:
		t.check(files.all(func(f): return "href=\"%s\"" % f in page) and page.count("aria-current=\"page\"") == 1, "every page has tabs to every page, the current one marked")
	t.check("ArrowRight" in gun, "arrow keys step between tabs")
	t.check(stage.count("class=\"tab-row\"") == 3 and "<span class=\"tab-label\">타워</span>" in stage and "<span class=\"tab-label\">스테이지</span>" in stage and "<span class=\"tab-label\">성도</span>" in stage, "tower, stage and 성도 tabs sit on separate labelled rows")
	t.check(["", "sniper", "sniper/after", "buckshot"].all(func(p): return "<button data-path=\"%s\"" % p in gun), "a tower page draws its tech tree, one node per tech path")
	t.check("총 Lv1–2" in gun and "저격 Lv3–5" in gun and "후속 Lv6" in gun, "tree nodes show their level range")
	var table := gun.substr(gun.find("<table"))
	var order := ["총 Lv1", "총 Lv2", "산탄 Lv3", "저격 Lv3", "저격 Lv5", "후속 Lv6"].map(func(label): return table.find(">%s<" % label))
	t.check(order.all(func(i): return i >= 0) and _ascending(order), "table rows follow the tree: branches in first-seen order, each by level with its sub-branches (got %s)" % [order])
	t.check("data-path=\"sniper/after\" data-depth=\"2\"" in table, "rows are indented by tech depth")
	var specs := gun.substr(gun.find("<h2>제원</h2>"))
	t.check(gun.find("<h2>제원</h2>") > 0 and ">피해<" in specs and ">관통<" in specs, "a tower page lists each row's stats (제원)")
	t.check(not ">폭발 반경<" in specs, "stats that are the same on every row are left out")
	t.check(">간격<" in specs and ">사거리<" in specs, "except damage, interval and range, always shown")
	t.check(">24.0<" in specs and "data-path=\"sniper/after\"" in specs, "stat rows follow the tree like the DPS rows")
	t.check(">연쇄 폭발 피해<" in specs and ">폭발의 ×1.00<" in specs and ">—<" in specs, "patch blast damage shows as a factor of the blast, — where there is none")
	t.check(specs.contains(">산탄 Lv3</th><td>—<"), "a tower that deals no damage shows — for it")
	t.check(">속도 감쇠<" in specs and ">99%<" in specs and ">켜짐 시간<" in specs and ">15.0초<" in specs and ">선 수<" in specs, "sticky rows show their slow, on time and line count")
	t.check(">견인 추가 관통<" in specs and ">+2<" in specs and ">견인 시간<" in specs and ">4.0초<" in specs, "tractor rows show the pierce and hold time they give caught bullets")
	t.check(">단일<" in gun and ">다중<" in gun and ">딜러<" in gun and ">서포터<" in gun, "tree nodes show each tech's hit type and role")
	var best := DpsReport.specialty(data.combos[1], data.scenarios)
	t.check(is_equal_approx(best.ratio, 2.0) and best.name == "흩어짐", "a combo's specialty is the layout where it beats its towers alone the most (real hp)")
	t.check(is_equal_approx(DpsReport.specialty(data.combos[0], data.scenarios).ratio, 1.0), "a combo that never beats its towers alone has no specialty")
	var combo_part := gun.substr(gun.find("<h2>조합</h2>"))
	var good := combo_part.find("상성 좋음")
	var even := combo_part.find("보통")
	var bad := combo_part.find("상성 나쁨")
	t.check(good >= 0 and good < combo_part.find("산탄 + 집속탄") and not "특화" in combo_part, "a combo that shines somewhere is good (no specialty hint text)")
	t.check(even >= 0 and even < combo_part.find("저격 + 집속탄") and combo_part.find("저격 + 집속탄") < bad, "a combo that only matches its towers alone is even, not bad")
	t.check(bad >= 0 and bad < combo_part.find("산탄 + 견인탄"), "only a combo weaker than its towers everywhere is bad")
	t.check(not "칸을 누르면" in gun and not "게임과 같은 계산" in gun and not "그 테크의 조합만" in gun, "tower pages drop the long notes")
	t.check(">가장 가까운<" in gun and ">최고 체력 · 엘리트>대형<" in gun and "chip strategy" in gun, "tree nodes show each tech's default targeting and preference, styled apart")
	t.check(not "<span>20</span>" in gun, "tree nodes carry no DPS number")
	t.check(">원거리<" in gun and ">중거리<" in gun, "tree nodes show each tech's reach class")
	t.check(DpsReport.reach_class(520.0, false, 260.0, 90.0) == "원거리" and DpsReport.reach_class(260.0, false, 260.0, 90.0) == "중거리", "beyond the gun's range is long reach; the gun's own is mid")
	t.check(DpsReport.reach_class(60.0, false, 260.0, 90.0) == "근거리" and DpsReport.reach_class(150.0, true, 260.0, 90.0) == "원거리", "inside the crusher's range is close; homing towers are long reach")
	t.check(DpsReport.reach_class(90.0, false, 260.0, 90.0) == "근거리", "the crusher's own range is close too")
	var noted := data.merged({"combos": data.combos.map(func(c): return c.merged({"synergy": "튄 불이 옮겨 붙음"}, true) if c.label.begins_with("산탄 + 집속탄") else c)}, true)
	var with_note := DpsReport.tower_html(noted, data.kinds[0])
	var note_part := with_note.substr(with_note.find("<h3>시너지</h3>"))
	t.check(with_note.find("<h3>시너지</h3>") > with_note.find("상성 나쁨") and "튄 불이 옮겨 붙음" in note_part and "산탄 + 집속탄" in note_part, "the combo section notes each combo's synergy after its tables")
	t.check(not "저격 + 집속탄" in note_part and not "<h3>시너지</h3>" in gun, "only combos with one, and none when no combo has one")
	t.check(not "처리율" in gun and not "스테이지 1 ⓘ" in gun, "tower pages show no stage replay")
	t.check("data-members=\"gun:sniper missile:cluster\"" in gun and "저격 + 집속탄" in missile, "each combo shows on the pages of both its towers, tagged by tech for the tree filter")
	var stale_kind: Dictionary = data.kinds[0].merged({"rows": [data.kinds[0].rows[0], data.kinds[0].rows[1].merged({"stale": true}, true)]}, true)
	t.check(DpsReport.tower_html(data, stale_kind).count("오래됨") == 1, "rows measured with an older config are marked stale")


func _ascending(values: Array) -> bool:
	for i in range(1, values.size()):
		if values[i] <= values[i - 1]:
			return false
	return true


func _test_store() -> void:
	var scenarios: Array = _report_data().scenarios
	var rows := [{"label": "총 Lv1", "key": "gun:1:", "fp": "abc", "values": {"a": {"endless": 50.04, "base": 20.0}, "b": {"endless": 10.0, "base": 5.5}}}]
	var text := DpsStore.rows_csv(scenarios, rows)
	var lines := text.strip_edges().split("\n")
	t.check(lines[0] == "이름,key,fp,a ∞,a 기본,b ∞,b 기본" and lines[1] == "총 Lv1,gun:1:,abc,50.0,20.0,10.0,5.5", "a csv line per row: name, key, config fingerprint, values by layout and mode")
	var parsed := DpsStore.parse_rows(DpsStore.UTF8_BOM + text)
	t.check(parsed.size() == 1 and parsed[0].key == "gun:1:" and parsed[0].fp == "abc" and parsed[0].label == "총 Lv1", "rows read back with their key and fingerprint")
	t.check(is_equal_approx(float(parsed[0].values.a.endless), 50.0) and is_equal_approx(float(parsed[0].values.b.base), 5.5), "values read back by layout id and mode")
	t.check(DpsStore.parse_rows("").is_empty(), "an empty file has no rows")
	var demand := DpsStore.demand_csv([{"segment": 1, "count": 60, "big": 0, "dps": 7.04, "spawn": 30.0, "clear": 10.0}])
	t.check(demand.strip_edges() == "구간,스폰,정리,적 수,대형,요구 DPS\n1,30,10,60,0,7.0", "segment demand has its own csv")
	t.check(DpsStore.file("gun") == "dps_gun.csv" and DpsStore.file("stage1") == "dps_stage1.csv", "one csv per tower kind, combos and stage")


func _test_fingerprint() -> void:
	var cfg: Dictionary = t.load_config()
	var bench := _bench()
	var gun := DpsStore.fingerprint(cfg, bench, ["gun"])
	var renamed: Dictionary = cfg.slot.towers.duplicate(true)
	renamed.gun.desc = "다른 설명"
	renamed.gun.techs.sniper.name = "다른 이름"
	t.check(DpsStore.fingerprint(cfg.merged({"slot": cfg.slot.merged({"towers": renamed}, true)}, true), bench, ["gun"]) == gun, "names, descriptions and colors are not part of the fingerprint")
	t.check(gun == DpsStore.fingerprint(cfg, bench, ["gun"]) and gun != DpsStore.fingerprint(cfg, bench, ["missile"]), "a fingerprint is stable and differs per tower kind")
	var towers: Dictionary = cfg.slot.towers.duplicate(true)
	towers.missile.weight = float(towers.missile.weight) + 1.0
	var tweaked := cfg.merged({"slot": cfg.slot.merged({"towers": towers}, true)}, true)
	t.check(DpsStore.fingerprint(tweaked, bench, ["gun"]) == gun, "changing another tower leaves a kind's fingerprint alone")
	t.check(DpsStore.fingerprint(tweaked, bench, ["missile"]) != DpsStore.fingerprint(cfg, bench, ["missile"]), "changing a tower changes its fingerprint")
	var enemies: Dictionary = cfg.enemies.duplicate(true)
	enemies.normal.hp = float(enemies.normal.hp) + 1.0
	t.check(DpsStore.fingerprint(cfg.merged({"enemies": enemies}, true), bench, ["gun"]) != gun, "shared inputs (enemies, layouts, abilities) change every fingerprint")


## Expected income per segment and slot wins per spin, both from config.
func _test_economy() -> void:
	var cfg: Dictionary = t.load_config()
	var plain := EconomyForecast.segment_gold(cfg, {"normal": 50})
	t.check(is_equal_approx(plain, float(cfg.gold.kill_budget) + float(cfg.gold.segment_bonus)), "a cleared segment pays its kill budget and clear bonus")
	t.check(is_equal_approx(EconomyForecast.segment_gold(cfg, {"normal": 50, "elite": 2}), plain + 2.0 * float(cfg.enemies.elite.bounty.gold)), "elites add their gold bounty")
	var first_stage := {"clear_bonus": 50, "segments": [{"shards": 4}, {"shards": 6}, {"shards": 1}]}
	var firsts := EconomyForecast.first_run_shards(cfg, first_stage, [{"a": {"normal": 9}}, {"a": {"normal": 9, "elite": 1}}, {"a": {"elite": 1}}])
	t.check(firsts == [4.0 + float(cfg.enemies.normal.first_kill_shards), 6.0 + float(cfg.enemies.elite.first_kill_shards), 50.0], "a first playthrough pays each segment once, each type's first kill once and the clear; the last segment pays only the clear (got %s)" % [firsts])
	var only := cfg.merged({"slot": cfg.slot.merged({"joker_weight": 0.0, "towers": {"gun": cfg.slot.towers.gun.merged({"weight": 1.0}, true)}}, true)}, true)
	var full := EconomyForecast.spin_odds(only, ["gun"], 200, 1)
	t.check(is_equal_approx(full.spin, 8.0) and is_equal_approx(full.nudge, 6.0), "a grid of one winning symbol pays 8 per spin and 6 per nudge (the lines through the nudged column)")
	var open := EconomyForecast.spin_odds(cfg, ["gun", "missile"], 4000, 1)
	var locked := EconomyForecast.spin_odds(cfg, ["gun"], 4000, 1)
	t.check(open.spin > locked.spin and locked.spin > 0.0, "locked towers win nothing, so unlocking one raises the win rate (%.2f vs %.2f)" % [open.spin, locked.spin])
	t.check(locked.nudge > locked.spin, "a nudge on the best column re-judges the grid, so it pays more than a fresh spin")
	t.check(EconomyForecast.spin_odds(cfg, ["gun"], 4000, 1) == locked, "the estimate is seeded")
	var weights := SlotMachine.reel_weights(cfg.slot, ["gun"])
	var total: float = weights.values().reduce(func(sum, w): return sum + float(w), 0.0)
	var p := float(weights.gun) / total
	var pj := float(weights[cfg.slot.joker]) / total
	t.check(is_equal_approx(EconomyForecast.spin_odds(cfg, ["gun"], 1, 99).spin, 8.0 * (pow(p + pj, 3) - pow(pj, 3) + pow(pj, 3))), "wins per spin are exact (8 lines × chance each line pays), not sampled")
	var plan := EconomyForecast.nudges_used([3, 0, 5, 2], 1, 1)
	t.check(plan == [1, 0, 2, 1], "nudges: one per spin from a bank that starts at 1 and grows by 1 per passed segment (got %s)" % [plan])
	var stage := DpsReport.stage_html(_report_data(), _report_data().stages[0].merged({"economy": {"cost": 5, "start": 20, "odds": [{"kinds": 1, "spin": 2.0, "nudge": 3.0}, {"kinds": 3, "spin": 0.5, "nudge": 1.0}, {"kinds": 6, "spin": 0.4, "nudge": 0.9}],
		"rows": [{"segment": 1, "gold": 30.0, "spins": 10.0, "nudges": 1.0, "wins": [23.0, 6.0, 5.0], "shards": 15.0}]}}, true))
	t.check("구간별 골드·당첨" in stage and ">누적 스핀<" in stage and ">누적 당첨 3종<" in stage and ">누적 당첨 6종<" in stage and not ">누적 당첨 1종<" in stage and ">누적 별가루<" in stage, "a stage page lists gold and the running totals of spins, wins for 3 and 6 winning kinds, and shards")
	t.check(">6.0<" in stage and ">5.0<" in stage and not ">23.0<" in stage and ">10<" in stage, "with the spins and nudges counted")
	var sets := EconomyForecast.winning_sets(cfg)
	t.check(sets.size() == 6 and sets[0] == ["gun"] and sets[1] == ["gun", "missile"] and sets[5].size() == 6 and not "mine" in sets[5], "1..6 winning kinds, taken from the weighted reel kinds in config order")


## The stage column replays a stage's last segment through StageRun (no orbit cap) and reports the share
## of its spawned hp the towers removed.
func _test_stage_flow() -> void:
	var cfg: Dictionary = t.load_config()
	var stage: Dictionary = cfg.stages[0].merged({"segments": [{"spawn_seconds": 30, "clear_seconds": 10, "spawns": {"inner_e": 30}, "group": [3, 3]}, {"spawn_seconds": 90, "clear_seconds": 90, "spawns": {"inner_e": 60}, "group": [3, 3]}]}, true)
	var small := cfg.merged({"stages": [stage]}, true)
	var idle := DpsBench.measure_stage(small, [], 0, 1000)
	t.check(idle.rate == 0.0 and idle.left == 60 and not idle.over, "without towers nothing of the last segment dies (got %s)" % idle)
	var capped := DpsBench.measure_stage(small, [], 0, 10)
	t.check(capped.over and capped.left <= 10, "with the orbit cap reached the replay stops as an overflow (got %s)" % capped)
	var pair := [{"kind": "gun", "level": 5, "tech": "buckshot"}, {"kind": "missile", "level": 5, "tech": "cluster"}]
	var strong := DpsBench.measure_stage(small, pair, 0, 1000)
	var window := 90.0
	var sweep := 90.0
	t.check(strong.rate > 0.99 and strong.left == 0 and strong.won == 1, "strong towers clear the whole segment and win (got %s)" % strong)
	t.check(strong.time < window + sweep, "a win ends the replay early")
	t.check(idle.won == 0 and idle.time > sweep and idle.time <= window + sweep, "an unfinished replay runs until the last segment's clear seconds (counted from the last spawn) time out (got %s)" % idle)
	t.check(is_equal_approx(strong.dps * window, strong.rate * 60.0 * float(cfg.enemies.normal.hp)), "stage dps = hp removed over the spawn window")
	t.check(DpsBench.measure_stage(small, pair, 0, 1000) == strong, "the replay is seeded")
	var marked := DpsBench.measure_stage(small, [{"kind": "gun", "level": 1}], 0, 1000, [20.0, 60.0, 180.0])
	var snaps: Array = [marked.marks[20.0], marked.marks[60.0], marked.marks[180.0]]
	t.check(snaps.all(func(m): return m.has("rate") and m.has("left")), "a replay snapshots the clear rate at each sweep mark (got %s)" % [snaps])
	t.check(snaps[0].rate <= snaps[1].rate and snaps[1].rate <= snaps[2].rate and snaps[0].time < snaps[2].time, "later marks have cleared at least as much")
	var quick := DpsBench.measure_stage(small, pair, 0, 1000, [60.0, 180.0])
	t.check(quick.marks[60.0].won == 1 and quick.marks[180.0].won == 1, "marks after a win show the win")
	var columns := DpsStore.parse_rows(DpsStore.rows_csv([{"id": "a", "modes": ["endless", "base"]}, {"id": "stage1", "modes": ["rate", "left"]}],
		[{"label": "x", "key": "k", "fp": "f", "values": {"a": {"endless": 1.0, "base": 2.0}, "stage1": {"rate": 0.5, "left": 7.0}}}]))
	t.check(is_equal_approx(float(columns[0].values.stage1.rate), 0.5) and int(columns[0].values.stage1.left) == 7, "stage columns store the clear rate and the enemies left")
	var marks := DpsStore.parse_rows(DpsStore.rows_csv([{"id": "s", "modes": ["rate", "m60"]}], [{"label": "x", "key": "k", "fp": "f", "values": {"s": {"rate": 0.456, "m60": 0.123}}}]))
	t.check(is_equal_approx(float(marks[0].values.s.m60), 0.123), "clear rates at earlier marks keep three decimals")
	var data := _report_data()
	data.hp_label = "10"
	var gun := DpsReport.tower_html(data, data.kinds[0])
	t.check("<th>10</th>" in gun and not "<th>기본</th>" in gun, "real-hp columns are headed by the weakest enemy's hp")


## The stage's enemy specs come from config: hp scaled by the stage, when each type appears, its bounty.
func _test_stage_enemies() -> void:
	var cfg: Dictionary = t.load_config()
	var rows := DpsBench.stage_enemies(cfg, 0)
	var names: Array = rows.map(func(r): return r.name)
	t.check(names == cfg.stages[0].enemies.map(func(type): return cfg.enemies[type].name), "one row per stage enemy, in stage order")
	var elite: Dictionary = rows[names.find(cfg.enemies.elite.name)]
	t.check(is_equal_approx(float(elite.hp), float(cfg.enemies.elite.hp) * float(cfg.stages[0].hp_mult)) and elite.appears == "5·8·9구간", "hp is scaled by the stage; fixed spawns list their segments (got %s)" % elite.appears)
	t.check(rows[names.find(cfg.enemies.big.name)].appears == "4구간부터" and elite.bounty != "", "drawn types appear from their unlock segment; bounties are shown")
	_test_stage_spawns(cfg)


## The stage page's spawn plan comes from the same config and planner the game spawns by.
func _test_stage_spawns(cfg: Dictionary) -> void:
	var stage: Dictionary = cfg.stages[0]
	var spawns := DpsBench.stage_spawns(cfg, 0)
	t.check(spawns.size() == stage.segments.size(), "one entry per segment")
	var planned := WavePlanner.plan(WavePlanner.stage_enemies(cfg.enemies, stage), stage.segments, stage.spawners)
	for i in spawns.size():
		var spawners: Array = spawns[i].map(func(r): return r.spawner)
		t.check(spawners == planned[i].keys(), "segment %d lists its spawners" % (i + 1))
		for row in spawns[i]:
			t.check(row.track == stage.spawners[row.spawner].track and row.enemies == planned[i][row.spawner] and row.group == WavePlanner.group_range(stage, i, row.spawner, cfg.spawn_group), "segment %d %s: track, enemies and group size as the game spawns them" % [i + 1, row.spawner])
	var data := _report_data().merged({"enemy_names": {"normal": "일반", "elite": "엘리트"}}, true)
	var html := DpsReport.stage_html(data, data.stages[0].merged({"spawns": [[{"spawner": "inner_e", "track": "inner", "count": 60, "group": [3, 3], "enemies": {"normal": 58, "elite": 2}}]]}, true))
	t.check("스폰 계획" in html and "<td>inner</td>" in html and "<td>3</td>" in html and "일반 58 · 엘리트 2" in html, "the stage page shows the spawn plan: track, group size and enemies per spawner")
	t.check(DpsReport.spec_text(["jitter", "흩어짐", "%+.0f°~%+.0f°"], [0.0, 4.0]) == "+0°~+4°", "range stats read as a range")
	var beam_stats := {"damage": 10.0, "interval": 0.3, "chains": 0, "pull": 0.0}
	var details := DpsReport.spec_details(beam_stats, ["beam"], cfg.abilities)
	var beam: Dictionary = cfg.abilities.beam
	t.check(is_equal_approx(details.ramp_seconds, 0.3 * float(beam.max_stacks)) and is_equal_approx(details.ramp_max, 1.0 + float(beam.ramp) * float(beam.max_stacks)), "the 제원 shows how fast and how far a beam grows")
	t.check(is_equal_approx(details.tick_damage, 10.0 * float(beam.tick) / 0.3) and is_equal_approx(details.tick_dps, 10.0 / 0.3), "and what it deals per tick and per second")
	t.check(is_equal_approx(details.on_seconds, float(beam.active_seconds)) and is_equal_approx(details.rest_seconds, float(beam.cooldown_seconds)), "and how long it stays on and rests")
	var flame: Dictionary = cfg.abilities.flame
	var fire := DpsReport.spec_details(beam_stats, ["flame", "burn"], cfg.abilities)
	t.check(is_equal_approx(fire.tick_damage, 10.0 * float(flame.tick) / 0.3) and is_equal_approx(fire.on_seconds, float(flame.active_seconds)) and is_equal_approx(fire.rest_seconds, float(flame.cooldown_seconds)), "flame shows its tick damage, on and rest times too")
	t.check(is_equal_approx(fire.burn_dps, float(cfg.abilities.burn.dps)) and is_equal_approx(fire.burn_seconds, float(cfg.abilities.burn.duration)), "and its burn")
	var tesla_stats := beam_stats.merged({"chains": 9, "chain_decay": 0.9}, true)
	t.check(is_equal_approx(DpsReport.spec_details(tesla_stats, ["laser"], cfg.abilities).chain_decay_pct, 10.0), "tesla shows its level's loss per jump")
	t.check(not DpsReport.spec_details(beam_stats, ["laser"], cfg.abilities).has("ramp_seconds"), "only for beams")
	var tesla := DpsReport.spec_details(beam_stats.merged({"chains": 4}, true), ["laser"], cfg.abilities)
	t.check(is_equal_approx(tesla.chain_radius, float(cfg.abilities.chain.radius)), "and a chain's reach")
	var hole_stats := {"damage": 4.0, "interval": 7.0, "range": 150.0, "pull": 0.4, "hole_seconds": 10.0}
	var hole := DpsReport.spec_details(hole_stats, [], cfg.abilities, "hole")
	t.check(hole.damage == 0.0 and hole.pull_pct == 0.0 and hole.range == float(cfg.abilities.hole.range) and hole.interval == 10.0, "a black hole deals nothing, reaches the hole's range and waits for its last hole")
	var pull := DpsReport.spec_details(hole_stats.merged({"hole_seconds": 0.0}, true), [], cfg.abilities, "pull")
	t.check(pull.damage == 0.0 and pull.range == INF and is_equal_approx(pull.pull_pct, 40.0), "a pull deals nothing and reaches anywhere")
	t.check(DpsReport.spec_text(["range", "사거리", "%.0f"], INF) == "전체", "a reach without limit reads as 전체")
	t.check(DpsReport.SPEC_COLUMNS.any(func(col): return col[0] == "on_seconds") and DpsReport.SPEC_COLUMNS.any(func(col): return col[0] == "rest_seconds"), "with columns for on and rest times")
	t.check(DpsReport.SPEC_COLUMNS.any(func(col): return col[0] == "ramp_seconds") and DpsReport.SPEC_COLUMNS.any(func(col): return col[0] == "hole_seconds"), "with columns for the tech details")
	t.check("4~7" in DpsReport.group_text([4, 7]) and DpsReport.group_text([3, 3]) == "3", "group sizes read as a range only when they vary")


## Combos are compared with the alternative use of the second slot: a dealer pair with each dealer doubled
## (the better of the two), a support pair with its towers alone, summed.
func _test_combo_reference() -> void:
	var scenarios := [{"id": "a", "modes": ["endless", "base"]}]
	var sniper := {"values": {"a": {"endless": 10.0, "base": 8.0}}}
	var cluster := {"values": {"a": {"endless": 30.0, "base": 6.0}}}
	var sniper2 := {"values": {"a": {"endless": 20.0, "base": 15.0}}}
	var cluster2 := {"values": {"a": {"endless": 50.0, "base": 11.0}}}
	var dealers := DpsReport.combo_reference([{"name": "저격", "role": "dealer", "alone": sniper, "double": sniper2}, {"name": "집속탄", "role": "dealer", "alone": cluster, "double": cluster2}], scenarios)
	t.check(dealers.a.base == 15.0 and dealers.a.endless == 50.0, "a dealer pair is compared with the better doubled dealer, per layout")
	var support := DpsReport.combo_reference([{"name": "저격", "role": "dealer", "alone": sniper, "double": sniper2}, {"name": "끈끈이", "role": "support", "alone": cluster, "double": {}}], scenarios)
	t.check(support.a.base == 14.0, "a pair with a support is compared with its towers alone, summed")
	t.check(DpsReport.combo_reference([{"name": "저격", "role": "dealer", "alone": sniper, "double": {}}, {"name": "집속탄", "role": "dealer", "alone": cluster, "double": cluster2}], scenarios).is_empty(), "no reference while a double is unmeasured")



## The 성도 page (view only): the node graph, each node's effect and cost, the total and what a full
## 성도 changes in the config.
func _test_meta_report() -> void:
	var tree := {"root": "root", "nodes": [
		{"id": "root", "name": "루트", "desc": "시작", "pos": [0, 0], "links": ["a"]},
		{"id": "a", "name": "시작 골드", "desc": "골드 증가", "cost": 10, "pos": [1, 0], "links": ["b"], "effect": {"op": "add", "paths": ["gold.start"], "value": 5}},
		{"id": "b", "name": "미사일 해금", "desc": "해금", "cost": 20, "pos": [2, 1], "links": [], "effect": {"op": "set", "paths": ["slot.towers.missile.locked"], "value": false}},
	]}
	var cfg := {"gold": {"start": 20}, "slot": {"towers": {"missile": {"locked": true}}}}
	var html := MetaReport.html(_report_data(), tree, cfg)
	t.check("<svg" in html and html.count("class=\"meta-node") == 3 and html.count("class=\"meta-link") == 2, "the page draws every node and link")
	t.check("<title>시작 골드" in html, "hovering a node shows its description")
	t.check("<td>골드 증가</td><td>10</td>" in html and "<td>해금</td><td>20</td>" in html, "the node table lists each node's cost")
	t.check("전부 사면 별가루 30" in html, "the page shows what the whole 성도 costs")
	t.check("gold.start" in html and "<td>20</td><td>25</td>" in html, "a full 성도's config changes are listed with before and after")
	t.check("href=\"%s\" aria-current" % MetaReport.FILE in html, "the page has its own tab")
	t.check("href=\"%s\"" % MetaReport.FILE in DpsReport.stage_html(_report_data(), _report_data().stages[0]), "other pages link to it")
