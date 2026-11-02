#include "enemy.h"

#include <godot_cpp/core/class_db.hpp>

#include "swarm_core.h"

using namespace godot;

EnemyData &Enemy::data() {
	if (owner.is_valid()) {
		EnemyData *slot = owner->find(id);
		if (slot != nullptr) {
			return *slot;
		}
	}
	return own;
}

const EnemyData &Enemy::data() const {
	return const_cast<Enemy *>(this)->data();
}

void Enemy::attach(SwarmCore *p_swarm, int64_t p_id) {
	owner = Ref<SwarmCore>(p_swarm);
	id = p_id;
}

void Enemy::detach(const EnemyData &p_data, const StringName &p_type) {
	own = p_data;
	type = p_type;
	owner.unref();
	id = -1;
}

void Enemy::set_type(const String &p_type) {
	if (owner.is_valid()) {
		data().type_index = owner->intern_type(p_type);
		return;
	}
	type = p_type;
}

String Enemy::get_type() const {
	return owner.is_valid() ? String(owner->type_name(data().type_index)) : String(type);
}

bool Enemy::advance(double p_dt, Object *p_orbit, Object *p_motion) {
	return data().advance(p_dt, MotionParams::from_objects(p_orbit, p_motion));
}

#define BIND_PROPERTY(m_variant, m_name) \
	ClassDB::bind_method(D_METHOD("set_" #m_name, "value"), &Enemy::set_##m_name); \
	ClassDB::bind_method(D_METHOD("get_" #m_name), &Enemy::get_##m_name); \
	ADD_PROPERTY(PropertyInfo(Variant::m_variant, #m_name), "set_" #m_name, "get_" #m_name)

void Enemy::_bind_methods() {
	BIND_PROPERTY(STRING, type);
	BIND_PROPERTY(FLOAT, max_hp);
	BIND_PROPERTY(FLOAT, hp);
	BIND_PROPERTY(FLOAT, speed);
	BIND_PROPERTY(FLOAT, radius);
	BIND_PROPERTY(COLOR, color);
	BIND_PROPERTY(BOOL, has_regen);
	BIND_PROPERTY(INT, xp);
	BIND_PROPERTY(BOOL, is_elite);
	BIND_PROPERTY(BOOL, killed_by_cursor);
	BIND_PROPERTY(FLOAT, t);
	BIND_PROPERTY(FLOAT, traveled);
	BIND_PROPERTY(FLOAT, since_hit);
	BIND_PROPERTY(FLOAT, heal_charge);
	BIND_PROPERTY(VECTOR2, position);
	BIND_PROPERTY(VECTOR2, velocity);
	BIND_PROPERTY(FLOAT, orbit_scale);
	BIND_PROPERTY(FLOAT, lane);
	BIND_PROPERTY(FLOAT, wobble_phase);
	BIND_PROPERTY(FLOAT, age);
	BIND_PROPERTY(FLOAT, slow_left);
	BIND_PROPERTY(FLOAT, slow_factor);
	BIND_PROPERTY(FLOAT, poison_left);
	BIND_PROPERTY(FLOAT, poison_dps);

	ClassDB::bind_method(D_METHOD("advance", "dt", "orbit", "motion"), &Enemy::advance);
	ClassDB::bind_method(D_METHOD("apply_slow", "duration", "factor"), &Enemy::apply_slow);
	ClassDB::bind_method(D_METHOD("apply_poison", "duration", "dps"), &Enemy::apply_poison);
	ClassDB::bind_method(D_METHOD("is_slowed"), &Enemy::is_slowed);
	ClassDB::bind_method(D_METHOD("is_poisoned"), &Enemy::is_poisoned);
	ClassDB::bind_method(D_METHOD("heal", "amount"), &Enemy::heal);
	ClassDB::bind_method(D_METHOD("take_damage", "amount"), &Enemy::take_damage);
	ClassDB::bind_method(D_METHOD("is_dead"), &Enemy::is_dead);
}
