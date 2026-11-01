class_name Seeded
extends RefCounted
## Deterministic helpers driven by an explicit RandomNumberGenerator.


## Returns a shuffled copy (Fisher-Yates); the input is left untouched.
static func shuffled(items: Array, rng: RandomNumberGenerator) -> Array:
	var copy := items.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = copy[i]
		copy[i] = copy[j]
		copy[j] = tmp
	return copy
