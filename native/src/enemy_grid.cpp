#include "enemy_grid.h"

#include <cmath>
#include <numeric>

#include <godot_cpp/core/math.hpp>

using namespace godot;

namespace {

int64_t posmod(int64_t p_x, int64_t p_y) {
	const int64_t value = p_x % p_y;
	return value < 0 ? value + p_y : value;
}

} // namespace

void EnemyGrid::rebuild(const std::vector<EnemyData> &p_enemies) {
	count = int32_t(p_enemies.size());
	for (std::vector<int32_t> &bucket : buckets) {
		bucket.clear();
	}
	for (int32_t i = 0; i < count; i++) {
		buckets[sector(p_enemies[i].position)].push_back(i);
	}
}

void EnemyGrid::candidates(const Vector2 &p_center, double p_radius, std::vector<int32_t> &r_out) const {
	r_out.clear();
	const double distance = p_center.length();
	const double reach = p_radius + MARGIN;
	if (distance <= reach) {
		r_out.resize(count);
		std::iota(r_out.begin(), r_out.end(), 0);
		return;
	}
	const double half_angle = std::asin(reach / distance);
	const int span = int(std::ceil(half_angle / (Math_TAU / SECTORS))) + 1;
	if (span * 2 + 1 >= SECTORS) {
		r_out.resize(count);
		std::iota(r_out.begin(), r_out.end(), 0);
		return;
	}
	const int middle = sector(p_center);
	for (int offset = -span; offset <= span; offset++) {
		const std::vector<int32_t> &bucket = buckets[posmod(middle + offset, SECTORS)];
		r_out.insert(r_out.end(), bucket.begin(), bucket.end());
	}
}

int EnemyGrid::sector(const Vector2 &p_point) {
	const double angle = std::atan2(double(p_point.y), double(p_point.x));
	return int(posmod(int64_t(std::floor((angle + Math_PI) / Math_TAU * SECTORS)), SECTORS));
}
