#pragma once
// Spatial index for enemies around the orbit center: buckets by polar angle. A circle that does not
// contain the center only overlaps a narrow fan of sectors, so area queries (cursor, splash, heal pulse)
// scan those buckets instead of every enemy. Rebuild once per frame after enemies move.

#include <vector>

#include "enemy_data.h"

namespace godot {

class EnemyGrid {
public:
	static constexpr int SECTORS = 96;
	static constexpr double MARGIN = 24.0; // >= the largest enemy radius (elite big: 14 × 1.4)

	void rebuild(const std::vector<EnemyData> &p_enemies);
	// Slots of enemies that may lie within `radius` (+ their own radius) of `center`, in a stable order
	// (sector by sector, swarm order inside a sector; swarm order when everything is scanned).
	// Callers do the exact test.
	void candidates(const Vector2 &p_center, double p_radius, std::vector<int32_t> &r_out) const;

private:
	std::vector<std::vector<int32_t>> buckets = std::vector<std::vector<int32_t>>(SECTORS);
	int32_t count = 0;

	static int sector(const Vector2 &p_point);
};

} // namespace godot
