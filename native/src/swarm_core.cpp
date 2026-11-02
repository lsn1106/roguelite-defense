#include "swarm_core.h"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace {

enum class Mode { FIRST, LAST, STRONGEST, WEAKEST, FARTHEST, CLOSEST };

Mode parse_mode(const String &p_mode) {
	if (p_mode == "last") {
		return Mode::LAST;
	}
	if (p_mode == "strongest") {
		return Mode::STRONGEST;
	}
	if (p_mode == "weakest") {
		return Mode::WEAKEST;
	}
	if (p_mode == "farthest") {
		return Mode::FARTHEST;
	}
	if (p_mode == "closest") {
		return Mode::CLOSEST;
	}
	return Mode::FIRST;
}

// Higher wins.
double score(const EnemyData &p_enemy, Mode p_mode) {
	switch (p_mode) {
		case Mode::LAST:
			return -p_enemy.traveled;
		case Mode::STRONGEST:
			return p_enemy.hp;
		case Mode::WEAKEST:
			return -p_enemy.hp;
		case Mode::FARTHEST:
			return p_enemy.position.length();
		case Mode::CLOSEST:
			return -double(p_enemy.position.length());
		default:
			return p_enemy.traveled;
	}
}

// Same math as Geometry2D.get_closest_point_to_segment, so bullet hits match the old script.
Vector2 closest_point_to_segment(const Vector2 &p_point, const Vector2 &p_a, const Vector2 &p_b) {
	const Vector2 p = p_point - p_a;
	const Vector2 n = p_b - p_a;
	const real_t l2 = n.length_squared();
	if (l2 < 1e-20f) {
		return p_a;
	}
	const real_t d = n.dot(p) / l2;
	if (d <= 0.0f) {
		return p_a;
	}
	if (d >= 1.0f) {
		return p_b;
	}
	return p_a + n * d;
}

} // namespace

void SwarmCore::configure(Object *p_orbit, Object *p_motion, double p_regen_radius, double p_regen_ratio) {
	motion = MotionParams::from_objects(p_orbit, p_motion);
	regen_radius = p_regen_radius;
	regen_ratio = p_regen_ratio;
}

void SwarmCore::add(const Ref<Enemy> &p_enemy) {
	ERR_FAIL_COND_MSG(p_enemy.is_null(), "cannot add a null enemy");
	for (int64_t i = 0; i < int64_t(ids.size()); i++) {
		ERR_FAIL_COND_MSG(p_enemy->is_owned_by(this, ids[i]), "enemy is already in this swarm");
	}
	EnemyData data = p_enemy->data();
	data.type_index = intern_type(StringName(p_enemy->get_type()));
	const int64_t id = slot_of_id.size();
	slot_of_id.push_back(int32_t(members.size()));
	members.push_back(data);
	ids.push_back(id);
	handles.push_back(p_enemy->get_instance_id());
	p_enemy->attach(this, id);
	is_index_stale = true;
}

Ref<Enemy> SwarmCore::enemy_at(int64_t p_index) {
	ERR_FAIL_INDEX_V(p_index, int64_t(members.size()), Ref<Enemy>());
	return handle(int32_t(p_index));
}

TypedArray<Vector2> SwarmCore::step(double p_dt) {
	TypedArray<Vector2> pulses;
	for (EnemyData &enemy : members) {
		if (enemy.advance(p_dt, motion)) {
			pulses.append(enemy.position);
		}
	}
	grid.rebuild(members);
	is_index_stale = false;
	for (int64_t i = 0; i < pulses.size(); i++) {
		heal_pulses += 1;
		heal_pulse(pulses[i], regen_radius, regen_ratio);
	}
	return pulses;
}

TypedArray<Enemy> SwarmCore::in_circle(const Vector2 &p_center, double p_radius) {
	std::vector<int32_t> hits;
	collect_in_circle(p_center, p_radius, hits);
	TypedArray<Enemy> result;
	for (int32_t slot : hits) {
		result.append(handle(slot));
	}
	return result;
}

int64_t SwarmCore::heal_pulse(const Vector2 &p_center, double p_radius, double p_ratio) {
	std::vector<int32_t> hits;
	collect_in_circle(p_center, p_radius, hits);
	int64_t healed = 0;
	for (int32_t slot : hits) {
		EnemyData &enemy = members[slot];
		if (enemy.is_dead() || enemy.hp >= enemy.max_hp) {
			continue;
		}
		enemy.heal(enemy.max_hp * p_ratio);
		healed += 1;
	}
	return healed;
}

Ref<Enemy> SwarmCore::best_target(double p_attack_range, const String &p_mode, const String &p_only_type) {
	const Mode mode = parse_mode(p_mode);
	int32_t only_type = -1;
	if (!p_only_type.is_empty()) {
		const auto found = std::find(types.begin(), types.end(), StringName(p_only_type));
		if (found == types.end()) {
			return Ref<Enemy>();
		}
		only_type = int32_t(found - types.begin());
	}
	int32_t best = -1;
	double best_score = -INFINITY;
	for (int32_t i = 0; i < int32_t(members.size()); i++) {
		const EnemyData &enemy = members[i];
		if (enemy.is_dead() || enemy.position.length() > p_attack_range) {
			continue;
		}
		if (only_type >= 0 && enemy.type_index != only_type) {
			continue;
		}
		const double value = score(enemy, mode);
		if (best < 0 || value > best_score) {
			best = i;
			best_score = value;
		}
	}
	return best < 0 ? Ref<Enemy>() : handle(best);
}

Ref<Enemy> SwarmCore::first_on_segment(const Vector2 &p_from, const Vector2 &p_to, double p_hit_radius) {
	int32_t best = -1;
	double best_distance = INFINITY;
	for (int32_t i = 0; i < int32_t(members.size()); i++) {
		const EnemyData &enemy = members[i];
		if (enemy.is_dead()) {
			continue;
		}
		const Vector2 closest = closest_point_to_segment(enemy.position, p_from, p_to);
		if (closest.distance_to(enemy.position) > enemy.radius + p_hit_radius) {
			continue;
		}
		const double along = p_from.distance_to(closest);
		if (along < best_distance) {
			best = i;
			best_distance = along;
		}
	}
	return best < 0 ? Ref<Enemy>() : handle(best);
}

TypedArray<Enemy> SwarmCore::take_dead() {
	TypedArray<Enemy> dead;
	const bool has_dead = std::any_of(members.begin(), members.end(), [](const EnemyData &p_enemy) { return p_enemy.hp <= 0.0; });
	if (!has_dead) { // most frames kill nothing
		return dead;
	}
	const Ref<SwarmCore> keep_alive(this); // detaching drops handles' references to this swarm
	size_t kept = 0;
	for (size_t i = 0; i < members.size(); i++) {
		if (members[i].hp <= 0.0) {
			Ref<Enemy> enemy = handle(int32_t(i));
			enemy->detach(members[i], types[members[i].type_index]);
			slot_of_id[ids[i]] = -1;
			dead.append(enemy);
			continue;
		}
		members[kept] = members[i];
		ids[kept] = ids[i];
		handles[kept] = handles[i];
		slot_of_id[ids[kept]] = int32_t(kept);
		kept++;
	}
	members.resize(kept);
	ids.resize(kept);
	handles.resize(kept);
	is_index_stale = true;
	return dead;
}

PackedFloat32Array SwarmCore::render_buffer(int64_t p_capacity) {
	ERR_FAIL_COND_V_MSG(p_capacity < int64_t(members.size()), PackedFloat32Array(), "render capacity is below the enemy count");
	render.resize(p_capacity * RENDER_STRIDE);
	float *out = render.ptrw();
	for (const EnemyData &enemy : members) {
		const float r = enemy.radius;
		int flags = 0;
		flags |= enemy.is_slowed() ? FLAG_SLOWED : 0;
		flags |= enemy.is_poisoned() ? FLAG_POISONED : 0;
		flags |= enemy.is_elite ? FLAG_ELITE : 0;
		const float values[RENDER_STRIDE] = {
			r, 0.0f, 0.0f, enemy.position.x,
			0.0f, r, 0.0f, enemy.position.y,
			enemy.color.r, enemy.color.g, enemy.color.b, enemy.color.a,
			float(CLAMP(enemy.hp / enemy.max_hp, 0.0, 1.0)), float(flags), float(enemy.heal_charge), 0.0f,
		};
		std::copy(values, values + RENDER_STRIDE, out);
		out += RENDER_STRIDE;
	}
	std::fill(out, render.ptrw() + render.size(), 0.0f);
	return render;
}

int64_t SwarmCore::scan_count(const Vector2 &p_center, double p_radius) {
	ensure_index();
	grid.candidates(p_center, p_radius, scratch);
	return scratch.size();
}

EnemyData *SwarmCore::find(int64_t p_id) {
	if (p_id < 0 || p_id >= int64_t(slot_of_id.size())) {
		return nullptr;
	}
	const int32_t slot = slot_of_id[p_id];
	return slot < 0 ? nullptr : &members[slot];
}

int32_t SwarmCore::intern_type(const StringName &p_type) {
	const auto found = std::find(types.begin(), types.end(), p_type);
	if (found != types.end()) {
		return int32_t(found - types.begin());
	}
	types.push_back(p_type);
	return int32_t(types.size() - 1);
}

Ref<Enemy> SwarmCore::handle(int32_t p_slot) {
	if (handles[p_slot] != 0) {
		Enemy *existing = Object::cast_to<Enemy>(ObjectDB::get_instance(handles[p_slot]));
		if (existing != nullptr && existing->is_owned_by(this, ids[p_slot])) {
			return Ref<Enemy>(existing);
		}
	}
	Ref<Enemy> enemy;
	enemy.instantiate();
	enemy->attach(this, ids[p_slot]);
	handles[p_slot] = enemy->get_instance_id();
	return enemy;
}

void SwarmCore::ensure_index() {
	if (is_index_stale) {
		grid.rebuild(members);
		is_index_stale = false;
	}
}

void SwarmCore::collect_in_circle(const Vector2 &p_center, double p_radius, std::vector<int32_t> &r_hits) {
	ensure_index();
	grid.candidates(p_center, p_radius, scratch);
	for (int32_t slot : scratch) {
		const EnemyData &enemy = members[slot];
		if (enemy.position.distance_to(p_center) <= p_radius + enemy.radius) {
			r_hits.push_back(slot);
		}
	}
}

void SwarmCore::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "orbit", "motion", "regen_radius", "regen_ratio"), &SwarmCore::configure);
	ClassDB::bind_method(D_METHOD("add", "enemy"), &SwarmCore::add);
	ClassDB::bind_method(D_METHOD("size"), &SwarmCore::size);
	ClassDB::bind_method(D_METHOD("is_empty"), &SwarmCore::is_empty);
	ClassDB::bind_method(D_METHOD("enemy_at", "index"), &SwarmCore::enemy_at);
	ClassDB::bind_method(D_METHOD("step", "dt"), &SwarmCore::step);
	ClassDB::bind_method(D_METHOD("in_circle", "center", "radius"), &SwarmCore::in_circle);
	ClassDB::bind_method(D_METHOD("heal_pulse", "center", "radius", "ratio"), &SwarmCore::heal_pulse);
	ClassDB::bind_method(D_METHOD("best_target", "attack_range", "mode", "only_type"), &SwarmCore::best_target);
	ClassDB::bind_method(D_METHOD("first_on_segment", "from", "to", "hit_radius"), &SwarmCore::first_on_segment);
	ClassDB::bind_method(D_METHOD("take_dead"), &SwarmCore::take_dead);
	ClassDB::bind_method(D_METHOD("render_buffer", "capacity"), &SwarmCore::render_buffer);
	ClassDB::bind_method(D_METHOD("scan_count", "center", "radius"), &SwarmCore::scan_count);
	ClassDB::bind_method(D_METHOD("get_heal_pulses"), &SwarmCore::get_heal_pulses);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "heal_pulses"), "", "get_heal_pulses");
}
