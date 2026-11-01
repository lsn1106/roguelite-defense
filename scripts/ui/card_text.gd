class_name CardText
extends RefCounted
## Builds the text shown on card choices and the next-segment preview.


const HERO_COLOR := Color(0.95, 0.95, 1.0)
const UPGRADE_COLOR := Color(0.6, 0.85, 1.0)


## Display data {title, color, body} for a CardPool card, with picked / max counts.
static func card(card: Dictionary, run: Dictionary, cfg: Dictionary, orbit: Orbit) -> Dictionary:
	var counts := "\n\n획득 %d / 최대 %d · 남은 %d" % [
		CardPool.picked(run, card), CardPool.max_picks(card, cfg), CardPool.remaining(run, card, cfg),
	]
	if card.kind == "ability":
		var ability: Dictionary = cfg.abilities[card.key]
		var targets := TowerBuild.eligible_muzzles(run.build, card.key, cfg.muzzle).map(func(i): return str(i + 1))
		return {
			"title": "능력: %s" % ability.name,
			"color": Color.html(ability.color),
			"body": "%s\n대가: %s\n붙일 수 있는 총구: %s%s" % [ability.desc, ability.tradeoff, ", ".join(targets), counts],
		}
	return {
		"title": cfg.upgrades[card.key].name,
		"color": HERO_COLOR if CardPool.is_hero_card(card) else UPGRADE_COLOR,
		"body": _upgrade_body(card.key, run.build, run.hero, cfg, orbit) + counts,
	}


## "타워 피해 +30% ×3" lines for every card picked so far, in config order.
static func picks_summary(run: Dictionary, cfg: Dictionary) -> String:
	var lines: Array[String] = []
	for card in CardPool.all_cards(cfg):
		var count := CardPool.picked(run, card)
		if count > 0:
			lines.append("%s ×%d" % [CardPool.card_cfg(card, cfg).name, count])
	return "\n".join(lines) if not lines.is_empty() else "없음"


## One option per muzzle for the muzzle-choice step.
static func muzzle_options(build: Dictionary, ability: String, cfg: Dictionary) -> Array:
	var eligible := TowerBuild.eligible_muzzles(build, ability, cfg.muzzle)
	var options := []
	for i in build.muzzles.size():
		var muzzle: Dictionary = build.muzzles[i]
		options.append({
			"title": "총구 %d" % (i + 1),
			"color": TowerSystem.muzzle_color(muzzle, cfg.towers[build.type], cfg.abilities),
			"body": "%s\n%s\n타겟: %s" % [
				ability_tags(muzzle, cfg), muzzle_stats_text(build, i, cfg), Targeting.label(muzzle.targeting),
			],
			"enabled": i in eligible,
		})
	return options


## "피해 16.2 · 간격 0.99s" for one muzzle after ability trade-offs.
static func muzzle_stats_text(build: Dictionary, index: int, cfg: Dictionary) -> String:
	var stats := TowerBuild.muzzle_stats(build, index, cfg.towers[build.type], cfg.abilities)
	return "피해 %.1f · 간격 %.2fs" % [stats.damage, stats.interval]


## "[독][폭발]" or "[능력 없음]".
static func ability_tags(muzzle: Dictionary, cfg: Dictionary) -> String:
	if muzzle.abilities.is_empty():
		return "[능력 없음]"
	return "".join(muzzle.abilities.map(func(a): return "[%s]" % cfg.abilities[a].name))


static func _upgrade_body(key: String, build: Dictionary, hero: Dictionary, cfg: Dictionary, orbit: Orbit) -> String:
	var upgrade_cfg: Dictionary = cfg.upgrades[key]
	if key.begins_with("hero_"):
		var next := HeroBuild.with_upgrade(hero, key, upgrade_cfg)
		match key:
			"hero_damage":
				return "영웅 피해 %.1f → %.1f" % [hero.damage, next.damage]
			"hero_radius":
				return "영웅 반경 %d → %d" % [hero.radius, next.radius]
			_:
				return "영웅 공격 주기 %.2fs → %.2fs" % [hero.interval, next.interval]
	var tower: Dictionary = cfg.towers[build.type]
	var now := TowerBuild.stats(build, tower)
	var after := TowerBuild.stats(TowerBuild.with_upgrade(build, key, upgrade_cfg), tower)
	match key:
		"tower_damage":
			return "총구당 피해 %.1f → %.1f" % [now.damage, after.damage]
		"tower_rate":
			return "공격 간격 %.2fs → %.2fs" % [now.interval, after.interval]
		_:
			return "사거리 %d → %d\n궤도 커버 %d%% → %d%%" % [
				now.range, after.range,
				roundi(orbit.coverage_ratio(now.range) * 100.0), roundi(orbit.coverage_ratio(after.range) * 100.0),
			]


## Multi-line preview for the card picker.
static func preview_block(composition: Dictionary, elites: int, seconds_until: float, enemies_cfg: Dictionary) -> String:
	if composition.is_empty():
		return "마지막 구간 — %.0f초 버티면 승리" % seconds_until
	var lines: Array[String] = ["다음 구간 (%.0f초 후)" % seconds_until]
	for type in composition:
		var enemy: Dictionary = enemies_cfg[type]
		lines.append("%s ×%d — %s" % [enemy.name, composition[type], enemy.desc])
	if elites > 0:
		lines.append("엘리트 ×%d — 처치 시 보물상자" % elites)
	return "\n".join(lines)


## One-line preview for the HUD.
static func preview_line(composition: Dictionary, elites: int, enemies_cfg: Dictionary) -> String:
	if composition.is_empty():
		return "다음: 없음 (마지막 구간)"
	var parts: Array[String] = []
	for type in composition:
		parts.append("%s×%d" % [enemies_cfg[type].name, composition[type]])
	if elites > 0:
		parts.append("엘리트×%d" % elites)
	return "다음: " + " ".join(parts)
