class_name CardFlow
extends RefCounted
## In-stage card pick: a hand is offered, the player picks one, and an ability card then asks which
## muzzle gets it. Works on the run loadout (CardPool) and returns the updated loadout.
## Off in this version (`cards_enabled`), kept so it can be switched back on.

var offered: Array[Dictionary] = []
var pending: Dictionary = {}  # ability card waiting for a muzzle choice


func is_open() -> bool:
	return not offered.is_empty()


func needs_muzzle() -> bool:
	return not pending.is_empty()


func open(hand: Array) -> void:
	offered.assign(hand)
	pending = {}


func close() -> void:
	offered = []
	pending = {}


## Muzzles that can take the pending ability card.
func eligible_muzzles(loadout: Dictionary, cfg: Dictionary) -> Array[int]:
	if pending.is_empty():
		return []
	return TowerBuild.eligible_muzzles(loadout.build, pending.key, cfg.muzzle)


## Picks offered card `index`. Returns {loadout, card, muzzle} once the card is applied, or {} when the
## pick is invalid or still waits for a muzzle choice (an ability card with several eligible muzzles).
func choose(index: int, loadout: Dictionary, cfg: Dictionary) -> Dictionary:
	if not is_open() or needs_muzzle() or index < 0 or index >= offered.size():
		return {}
	var card := offered[index]
	if card.kind != "ability":
		return _applied(card, -1, loadout, cfg)
	var eligible := TowerBuild.eligible_muzzles(loadout.build, card.key, cfg.muzzle)
	if eligible.is_empty():
		push_error("CardFlow: no muzzle can take %s" % card.key)
		return {}
	if eligible.size() == 1:
		return _applied(card, eligible[0], loadout, cfg)
	pending = card
	return {}


## Assigns the pending ability card to `muzzle`. Same result shape as choose().
func choose_muzzle(muzzle: int, loadout: Dictionary, cfg: Dictionary) -> Dictionary:
	if not (muzzle in eligible_muzzles(loadout, cfg)):
		return {}
	return _applied(pending, muzzle, loadout, cfg)


func _applied(card: Dictionary, muzzle: int, loadout: Dictionary, cfg: Dictionary) -> Dictionary:
	var result := {"loadout": CardPool.apply(loadout, card, cfg, muzzle), "card": card, "muzzle": muzzle, "offered": offered.duplicate()}
	close()
	return result
