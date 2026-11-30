class_name CardPool
extends RefCounted
## Cards and the run loadout they modify.
## A card is {kind: "ability"|"upgrade", key: String}; upgrade keys start with "hero_" or "tower_".
## A run loadout is an immutable Dictionary {build: TowerBuild, hero: HeroBuild, picks: {card_id: count}, tower_ready: bool}.
## Without a tower (no muzzles) only hero cards are dealt.


static func new_run(cfg: Dictionary) -> Dictionary:
	return {
		"build": TowerBuild.create(str(cfg.hero.tower), cfg.muzzle),
		"hero": HeroBuild.create(cfg.hero),
		"picks": {},
		"tower_ready": int(cfg.muzzle.get("count", 1)) > 0,
	}


static func id(card: Dictionary) -> String:
	return "%s:%s" % [card.kind, card.key]


static func is_hero_card(card: Dictionary) -> bool:
	return card.kind == "upgrade" and str(card.key).begins_with("hero_")


static func card_cfg(card: Dictionary, cfg: Dictionary) -> Dictionary:
	return cfg.abilities[card.key] if card.kind == "ability" else cfg.upgrades[card.key]


static func max_picks(card: Dictionary, cfg: Dictionary) -> int:
	return int(card_cfg(card, cfg).max_picks)


static func picked(run: Dictionary, card: Dictionary) -> int:
	return int(run.picks.get(id(card), 0))


static func remaining(run: Dictionary, card: Dictionary, cfg: Dictionary) -> int:
	return maxi(0, max_picks(card, cfg) - picked(run, card))


static func all_cards(cfg: Dictionary) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for ability in cfg.abilities:
		cards.append({"kind": "ability", "key": ability})
	for key in cfg.upgrades:
		cards.append({"kind": "upgrade", "key": key})
	return cards


static func eligible(run: Dictionary, cfg: Dictionary) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for card in all_cards(cfg):
		if _is_eligible(run, card, cfg):
			cards.append(card)
	return cards


static func deal(run: Dictionary, cfg: Dictionary, count: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var hand: Array[Dictionary] = []
	for card in Seeded.shuffled(eligible(run, cfg), rng).slice(0, count):
		hand.append(card)
	return hand


## Returns the new run after applying `card`. Ability cards need `muzzle_index`.
static func apply(run: Dictionary, card: Dictionary, cfg: Dictionary, muzzle_index := -1) -> Dictionary:
	var picks: Dictionary = run.picks.merged({id(card): picked(run, card) + 1}, true)
	if card.kind == "ability":
		var build := TowerBuild.with_ability(run.build, muzzle_index, card.key, cfg.muzzle)
		return run.merged({"build": build, "picks": picks}, true)
	if is_hero_card(card):
		var hero := HeroBuild.with_upgrade(run.hero, card.key, cfg.upgrades[card.key])
		return run.merged({"hero": hero, "picks": picks}, true)
	var upgraded := TowerBuild.with_upgrade(run.build, card.key, cfg.upgrades[card.key])
	return run.merged({"build": upgraded, "picks": picks}, true)


static func _is_eligible(run: Dictionary, card: Dictionary, cfg: Dictionary) -> bool:
	if remaining(run, card, cfg) <= 0:
		return false
	if not run.tower_ready and not is_hero_card(card):
		return false
	if card.kind == "ability":
		if cfg.abilities[card.key].get("locked", false):
			return false
		return not TowerBuild.eligible_muzzles(run.build, card.key, cfg.muzzle).is_empty()
	return true
