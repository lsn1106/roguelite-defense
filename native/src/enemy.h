#pragma once
// Handle to one enemy for GDScript. While the enemy is in a swarm, the handle reads and writes the
// swarm's array slot (the swarm hands out one handle per enemy, so `==` works). Before it is added and
// after it is removed (take_dead), the handle holds its own copy of the data.
// Create one with EnemyFactory.create (scripts/game/enemy_factory.gd).

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include "enemy_data.h"

namespace godot {

class SwarmCore;

// A data field exposed as a property: set_/get_ go to wherever the data currently lives.
#define ENEMY_PROPERTY(m_type, m_name) \
	void set_##m_name(m_type p_value) { data().m_name = p_value; } \
	m_type get_##m_name() const { return data().m_name; }

class Enemy : public RefCounted {
	GDCLASS(Enemy, RefCounted)

public:
	EnemyData &data();
	const EnemyData &data() const;
	bool is_owned_by(const SwarmCore *p_swarm, int64_t p_id) const { return owner.ptr() == p_swarm && id == p_id; }
	bool is_attached() const { return owner.is_valid(); }
	const StringName &own_type() const { return type; }
	void attach(SwarmCore *p_swarm, int64_t p_id);
	void detach(const EnemyData &p_data, const StringName &p_type);

	void set_type(const String &p_type);
	String get_type() const;
	ENEMY_PROPERTY(double, max_hp)
	ENEMY_PROPERTY(double, hp)
	ENEMY_PROPERTY(double, speed)
	ENEMY_PROPERTY(double, radius)
	ENEMY_PROPERTY(Color, color)
	ENEMY_PROPERTY(bool, has_regen)
	ENEMY_PROPERTY(int64_t, xp)
	ENEMY_PROPERTY(bool, is_elite)
	ENEMY_PROPERTY(bool, killed_by_cursor)
	ENEMY_PROPERTY(double, t)
	ENEMY_PROPERTY(double, traveled)
	ENEMY_PROPERTY(double, since_hit)
	ENEMY_PROPERTY(double, heal_charge)
	ENEMY_PROPERTY(Vector2, position)
	ENEMY_PROPERTY(Vector2, velocity)
	ENEMY_PROPERTY(double, orbit_scale)
	ENEMY_PROPERTY(double, lane)
	ENEMY_PROPERTY(double, wobble_phase)
	ENEMY_PROPERTY(double, age)
	ENEMY_PROPERTY(double, slow_left)
	ENEMY_PROPERTY(double, slow_factor)
	ENEMY_PROPERTY(double, poison_left)
	ENEMY_PROPERTY(double, poison_dps)

	bool advance(double p_dt, Object *p_orbit, Object *p_motion);
	void apply_slow(double p_duration, double p_factor) { data().apply_slow(p_duration, p_factor); }
	void apply_poison(double p_duration, double p_dps) { data().apply_poison(p_duration, p_dps); }
	bool is_slowed() const { return data().is_slowed(); }
	bool is_poisoned() const { return data().is_poisoned(); }
	void heal(double p_amount) { data().heal(p_amount); }
	void take_damage(double p_amount) { data().take_damage(p_amount); }
	bool is_dead() const { return data().is_dead(); }

protected:
	static void _bind_methods();

private:
	EnemyData own; // used while detached
	StringName type; // used while detached
	Ref<SwarmCore> owner; // set while attached
	int64_t id = -1;
};

} // namespace godot
