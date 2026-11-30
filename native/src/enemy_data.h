#pragma once
// One enemy as plain data, and its per-frame rules (movement, status effects, damage). SwarmCore keeps
// these in a contiguous array; an Enemy handle exposes one to GDScript.
// Scalars are double and vectors float, like GDScript, so results match the old script bit for bit.

#include <cmath>
#include <cstdint>

#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>

namespace godot {

// Movement parameters (config.orbit / config.regen), read once per swarm.
struct MotionParams {
	double orbit_a = 0.0;
	double orbit_b = 0.0;
	bool is_shaped = false; // false = plain orbit: no pull recovery, no jitter
	double return_speed = 0.0; // orbit scale per second a pulled enemy drifts back out
	double wobble = 0.0;
	double wobble_speed = 0.0;
	double regen_cooldown = INFINITY;

	// `orbit` is an Orbit, `motion` an EnemyMotion (scripts); both are read through their properties.
	static MotionParams from_objects(Object *p_orbit, Object *p_motion);
};

struct EnemyData {
	int32_t type_index = -1; // into the owning swarm's type table
	double max_hp = 0.0;
	double hp = 0.0;
	double speed = 0.0;
	double radius = 0.0;
	Color color;
	bool has_regen = false;
	int64_t xp = 0;
	bool killed_by_cursor = false; // set when the hero's attack lands the killing blow
	double t = 0.0;
	double traveled = 0.0;
	double since_hit = 0.0;
	double heal_charge = 0.0; // 0..1 progress toward the next heal pulse; stays 0 for non-regen enemies
	Vector2 position;
	Vector2 velocity; // from the last step; used by leading shots
	double track = 1.0; // size of the orbit this enemy rides, relative to the base orbit (set at spawn)
	double orbit_scale = 1.0; // radial scale of the orbit; below 1 while pulled inward (drifts back)
	double lane = 0.0; // fixed radial offset (px) so enemies do not ride one exact line
	double wobble_phase = 0.0;
	double age = 0.0;
	double slow_left = 0.0;
	double slow_factor = 1.0;
	double poison_left = 0.0;
	double poison_dps = 0.0;

	// Moves along the orbit. Returns true when a regen enemy emits a heal pulse: it stays unhit for
	// regen_cooldown seconds; any hit (poison ticks included) restarts the cooldown.
	bool advance(double p_dt, const MotionParams &p_motion);
	void apply_slow(double p_duration, double p_factor);
	void apply_poison(double p_duration, double p_dps); // refreshes duration; keeps the stronger poison
	bool is_slowed() const { return slow_left > 0.0; }
	bool is_poisoned() const { return poison_left > 0.0; }
	void heal(double p_amount);
	void take_damage(double p_amount);
	bool is_dead() const { return hp <= 0.0; }
};

} // namespace godot
