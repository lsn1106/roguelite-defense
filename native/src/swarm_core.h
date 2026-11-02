#pragma once
// The enemies on the orbit, stored as one contiguous array of plain EnemyData (no per-enemy objects):
// movement (with regen heal pulses), area/segment/target queries, removal of the dead, and the
// MultiMesh buffer. Owns the spatial index (EnemyGrid) and keeps it current.
// GDScript sees enemies through Enemy handles, made on demand and reused per enemy.
// scripts/game/enemy_swarm.gd extends this with the config constructor and the prefer-type rule.

#include <vector>

#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/typed_array.hpp>

#include "enemy.h"
#include "enemy_grid.h"

namespace godot {

class SwarmCore : public RefCounted {
	GDCLASS(SwarmCore, RefCounted)

public:
	static constexpr int RENDER_STRIDE = 16;
	static constexpr int FLAG_SLOWED = 1;
	static constexpr int FLAG_POISONED = 2;
	static constexpr int FLAG_ELITE = 4;

	// `orbit` = Orbit, `motion` = EnemyMotion.
	void configure(Object *p_orbit, Object *p_motion, double p_regen_radius, double p_regen_ratio);

	// Copies the enemy's current data into the swarm; the handle then refers to it here.
	void add(const Ref<Enemy> &p_enemy);
	int64_t size() const { return members.size(); }
	bool is_empty() const { return members.empty(); }
	Ref<Enemy> enemy_at(int64_t p_index); // in orbit (insertion) order
	// Moves every enemy, then resolves this frame's regen heal pulses. Returns the pulse centers.
	TypedArray<Vector2> step(double p_dt);
	// Enemies whose body overlaps the circle (dead ones included; callers decide).
	TypedArray<Enemy> in_circle(const Vector2 &p_center, double p_radius);
	// Heals every living, damaged enemy in the circle by `ratio` of its max hp. Returns how many.
	int64_t heal_pulse(const Vector2 &p_center, double p_radius, double p_ratio);
	// Best living enemy within `attack_range` of the center by targeting `mode` (see Targeting),
	// only of `only_type` unless it is empty. Null when none.
	Ref<Enemy> best_target(double p_attack_range, const String &p_mode, const String &p_only_type);
	// First living enemy (closest to `from`) whose body, grown by `hit_radius`, touches the segment.
	Ref<Enemy> first_on_segment(const Vector2 &p_from, const Vector2 &p_to, double p_hit_radius);
	// Removes the dead and returns their handles (in orbit order), detached with their final data.
	TypedArray<Enemy> take_dead();
	// MultiMesh buffer (TRANSFORM_2D + color + custom data, RENDER_STRIDE floats each) for `capacity`
	// instances; slots past the enemies are zero. Custom data: hp ratio, status flags, heal charge, 0.
	// Must match scripts/game/enemy_layer.gd and shaders/enemy.gdshader.
	PackedFloat32Array render_buffer(int64_t p_capacity);
	// How many enemies a query circle scans before the exact test (index efficiency, for tests).
	int64_t scan_count(const Vector2 &p_center, double p_radius);
	int64_t get_heal_pulses() const { return heal_pulses; }

	// For Enemy handles.
	EnemyData *find(int64_t p_id);
	int32_t intern_type(const StringName &p_type);
	const StringName &type_name(int32_t p_index) const { return types[p_index]; }

protected:
	static void _bind_methods();

private:
	std::vector<EnemyData> members;
	std::vector<int64_t> ids; // per slot
	std::vector<uint64_t> handles; // per slot: ObjectID of the handle given out, 0 if none
	std::vector<int32_t> slot_of_id; // by id; -1 once removed
	std::vector<StringName> types;
	int64_t heal_pulses = 0;
	MotionParams motion;
	double regen_radius = 0.0;
	double regen_ratio = 0.0;
	EnemyGrid grid;
	bool is_index_stale = true;
	std::vector<int32_t> scratch; // reused candidate buffer
	PackedFloat32Array render; // reused between frames

	Ref<Enemy> handle(int32_t p_slot);
	void ensure_index();
	void collect_in_circle(const Vector2 &p_center, double p_radius, std::vector<int32_t> &r_hits);
};

} // namespace godot
