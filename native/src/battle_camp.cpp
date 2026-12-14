#include "native_siege_session.h"

namespace blackday {
using siege_shadow::vec;
using Vec = godot::Vector2;
using Rect = godot::Rect2;
using Machine = BattleMachine;

bool NativeSiegeSession::Core::configure_camp(const double *p) {
	auto &c = camp_works;
	for (int i = 0; i < 16; ++i) {
		const double max = i == 15 ? 4294967295.0 : 1000000.0;
		if (!(p[i] >= 0 && p[i] <= max && p[i] == std::floor(p[i]))) return false;
	}
	for (size_t i = 0; i < Camp::COUNT; ++i) {
		if (p[i] < 1) return false;
		c.price[i] = int64_t(p[i]);
	}
	if (p[4] < 1 || p[5] < 1 || p[7] < 1 || p[8] > 10000 || p[14] >= Camp::COUNT) return false;
	c.size = vec(p[4], p[5]);
	c.gap = p[6];
	c.hp = int64_t(p[7]);
	c.radius = p[8];
	c.heal = int64_t(p[9]);
	c.repair = int64_t(p[10]);
	c.delivery = int64_t(p[11]);
	c.cap = int64_t(p[12]);
	c.shipment = int64_t(p[13]);
	c.preferred = int64_t(p[14]);
	c.look = int64_t(p[15]);
	for (const auto &m : w.machines) c.max_hp.push_back(m.hp);
	return true;
}

const BattleMachine *NativeSiegeSession::Core::building(size_t kind) const {
	const auto id = camp_works.ids[kind];
	if (!id) return nullptr;
	const auto &m = w.machines[size_t(id - 1)];
	return m.phase < Machine::SPENT ? &m : nullptr;
}

bool NativeSiegeSession::Core::can_build(int64_t kind, Vec point) {
	const auto &c = camp_works;
	if (kind < 0 || kind >= Camp::COUNT || c.ids[kind] || c.price[kind] > expedition.gold - expedition.spent ||
			(kind == Camp::WAREHOUSE && w.supplies < 0)) return false;
	const auto half = c.size * real_t(0.5);
	const Rect site(point - half, c.size);
	if (!expedition.camp.encloses(site)) return false;
	const auto area = site.grow(real_t(c.gap));
	for (const auto &m : w.machines) {
		if (m.phase < Machine::SPENT && area.intersects(Rect(m.position - half, c.size))) return false;
	}
	for (const auto j : bodies.query(point, area.size.length() * 0.5 + max_body_radius)) {
		const auto &a = w.actors[j];
		if (a.alive && a.z == 0 && area.grow(real_t(a.radius)).has_point(a.position)) return false;
	}
	return true;
}

// ExpeditionFront.restore_camp: the earlier day already paid for these
// buildings. Keep original HP, keep the original placement order and
// validate placements before exposing the new owner.
bool NativeSiegeSession::Core::restore_camp(const double *sites, size_t count) {
	const auto &c = camp_works;
	for (size_t i = 0; i < count; ++i) {
		const double *p = sites + 4 * i;
		if (!(p[0] >= 0 && p[0] < Camp::COUNT && p[0] == std::floor(p[0]) &&
				std::abs(p[1]) <= 100000 && std::abs(p[2]) <= 100000 &&
				p[3] >= 1 && p[3] <= double(c.hp) && p[3] == std::floor(p[3]))) return false;
		const int last = int(p[0]);
		if (c.ids[last]) return false;
		if (last == Camp::WAREHOUSE && w.supplies < 0) return false;
		const Vec point = vec(p[1], p[2]);
		const Vec half = c.size * real_t(0.5);
		const Rect box(point - half, c.size);
		if (!expedition.camp.encloses(box)) return false;
		for (int n = 0; n < Camp::COUNT; ++n) {
			const auto *m = building(size_t(n));
			if (m && box.grow(real_t(c.gap)).intersects(Rect(m->position - half, c.size))) return false;
		}
		build(size_t(last), point, true);
		w.machines.back().hp = int64_t(p[3]);
	}
	return true;
}

void NativeSiegeSession::Core::build(size_t kind, Vec point, bool prepaid) {
	auto &c = camp_works;
	auto &m = w.machines.emplace_back();
	const auto lane = (double(point.y) - map.bounds.position.y) / map.bounds.size.y * double(map.front.size());
	m.key = {int64_t(w.machines.size()), w.generation};
	m.target_section = std::clamp(int64_t(std::floor(lane)), int64_t(0), int64_t(map.front.size()) - 1);
	m.position = point;
	m.action = Machine::CAMP;
	m.hp = c.hp;
	m.look = c.look;
	m.wood = true;
	c.ids[kind] = m.key.id;
	c.max_hp.push_back(m.hp);
	if (kind == Camp::WAREHOUSE) c.stock = c.shipment;
	if (prepaid) return;
	c.spent += c.price[kind];
	expedition.spent += c.price[kind];
}

bool NativeSiegeSession::Core::covers(Vec point, double body_radius) const {
	const auto &c = camp_works;
	for (size_t kind = 0; kind < Camp::COUNT; ++kind) {
		const auto *m = building(kind);
		if (m && Rect(m->position - c.size * real_t(0.5), c.size).grow(real_t(body_radius)).has_point(point)) return true;
	}
	return false;
}

// Called after siege impacts, not before them: a building lost this tick
// must no longer heal, repair or supply anyone in this pulse.
void NativeSiegeSession::Core::support_camp() {
	auto &c = camp_works;
	if (w.tick % expedition.pulse != 0) return;
	const auto limit = c.radius * c.radius;
	if (const auto *clinic = building(Camp::INFIRMARY)) {
		for (const auto j : bodies.query(clinic->position, c.radius)) {
			auto &a = w.actors[j];
			if (a.team == 1 && a.alive && a.z == 0 && !a.engaged_ticks &&
					a.position.distance_squared_to(clinic->position) <= limit) a.hp = std::min(a.max_hp, a.hp + c.heal);
		}
	}
	if (const auto *shop = building(Camp::WORKSHOP)) {
		for (auto &m : w.machines) {
			if (m.action != Machine::CAMP && m.phase < Machine::ACCESS && !m.ordered &&
					m.position.distance_squared_to(shop->position) <= limit) {
				m.hp = std::min(c.max_hp[size_t(m.key.id - 1)], m.hp + c.repair);
			}
		}
	}
	if (c.stock > 0 && building(Camp::WAREHOUSE)) {
		const auto give = std::min({c.stock, c.delivery, c.cap - w.supplies});
		if (give > 0) { w.supplies += give; c.stock -= give; }
	}
}
} // namespace blackday
