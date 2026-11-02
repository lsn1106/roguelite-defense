#include "enemy_data.h"

#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/math.hpp>

using namespace godot;

MotionParams MotionParams::from_objects(Object *p_orbit, Object *p_motion) {
	MotionParams params;
	ERR_FAIL_NULL_V_MSG(p_orbit, params, "orbit is required");
	params.orbit_a = p_orbit->get("a");
	params.orbit_b = p_orbit->get("b");
	if (p_motion == nullptr) {
		return params;
	}
	params.is_shaped = p_motion->get("is_shaped");
	params.min_scale = p_motion->get("min_scale");
	params.shrink_speed = p_motion->get("shrink_speed");
	params.wobble = p_motion->get("wobble");
	params.wobble_speed = p_motion->get("wobble_speed");
	params.regen_cooldown = p_motion->get("regen_cooldown");
	return params;
}

bool EnemyData::advance(double p_dt, const MotionParams &p_motion) {
	const double distance = speed * p_dt * (slow_left > 0.0 ? slow_factor : 1.0);
	slow_left = MAX(0.0, slow_left - p_dt);
	const double dx = p_motion.orbit_a * std::sin(t);
	const double dy = p_motion.orbit_b * std::cos(t);
	t = std::fmod(t + distance / std::sqrt(dx * dx + dy * dy), Math_TAU);
	traveled += distance;
	age += p_dt;
	const Vector2 previous = position;
	double x = p_motion.orbit_a * std::cos(t);
	double y = p_motion.orbit_b * std::sin(t);
	if (p_motion.is_shaped) {
		const double target = p_motion.min_scale + (1.0 - p_motion.min_scale) * CLAMP(hp / max_hp, 0.0, 1.0);
		orbit_scale = Math::move_toward(orbit_scale, target, p_motion.shrink_speed * p_dt);
		const double length = std::sqrt(x * x + y * y);
		const double radial = orbit_scale + (lane + p_motion.wobble * std::sin(wobble_phase + age * p_motion.wobble_speed)) / length;
		x *= radial;
		y *= radial;
	}
	position = Vector2(x, y);
	velocity = p_dt > 0.0 ? (position - previous) / real_t(p_dt) : Vector2();
	if (poison_left > 0.0) {
		take_damage(poison_dps * MIN(p_dt, poison_left));
		poison_left = MAX(0.0, poison_left - p_dt);
	}
	since_hit += p_dt;
	if (!has_regen) {
		return false;
	}
	heal_charge = MIN(1.0, since_hit / p_motion.regen_cooldown);
	if (heal_charge < 1.0) {
		return false;
	}
	since_hit = 0.0;
	heal_charge = 0.0;
	return true;
}

void EnemyData::apply_slow(double p_duration, double p_factor) {
	slow_factor = is_slowed() ? MIN(p_factor, slow_factor) : p_factor;
	slow_left = MAX(slow_left, p_duration);
}

void EnemyData::apply_poison(double p_duration, double p_dps) {
	poison_dps = is_poisoned() ? MAX(p_dps, poison_dps) : p_dps;
	poison_left = MAX(poison_left, p_duration);
}

void EnemyData::heal(double p_amount) {
	hp = MIN(max_hp, hp + p_amount);
}

void EnemyData::take_damage(double p_amount) {
	hp -= p_amount;
	since_hit = 0.0;
	heal_charge = 0.0;
}
