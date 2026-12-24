#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {
using E = BattleEvents;
using M = BattleMagic;

// Resolve known spell families once. A raw tag mask never crosses the ABI.
bool NativeSiegeSession::Core::configure_magic(const F &data) {
	const auto types = roster.size() - (map.west ? 1 : 0);
	if (data.size() != 27 + int64_t(types) * 4) return BD_NO;
	for (int64_t p = 0; p < data.size(); ++p) {
		if (!(data[p] >= 0 && data[p] <= 100000)) return BD_NO;
		if (p >= 7 && (p < 25 || p == 26 || (p > 26 && (p % 4 == 3 || p % 4 == 2))) && data[p] != std::floor(data[p])) return BD_NO;
	}
	auto &r = w.combat;
	r.ward_range = data[0];
	r.ward_damage_factor = data[1];
	r.frost_slow = data[2];
	r.fire_radius = data[3];
	r.mage_radius = data[4];
	spells.heal_range = data[5];
	spells.crowd_pull = data[6];
	r.frost_ticks = int64_t(data[7]);
	r.curse_ticks = int64_t(data[8]);
	r.curse_shock = int64_t(data[9]);
	r.curse_shock_cap = int64_t(data[10]);
	r.fire_damage = int64_t(data[11]);
	r.fire_warded = int64_t(data[12]);
	r.mage_damage = int64_t(data[13]);
	r.mage_warded = int64_t(data[14]);
	r.surge_shots = int64_t(data[15]);
	r.patriarch_volley = int64_t(data[16]);
	r.patriarch_splash_percent = int64_t(data[17]);
	spells.heal_amount = int64_t(data[18]);
	spells.heal_period = int64_t(data[19]);
	spells.heal_targets = int64_t(data[20]);
	spells.patriarch_period = int64_t(data[21]);
	spells.surge_min = int64_t(data[22]);
	spells.surge_max = int64_t(data[23]);
	spells.window = int64_t(data[24]);
	r.grenade_radius = data[25];
	r.grenade_damage = int64_t(data[26]);
	if (r.ward_damage_factor > 1 || r.frost_slow <= 0 || r.frost_slow > 1 ||
			r.surge_shots < 1 || r.surge_shots > 32 || r.patriarch_volley < 1 || r.patriarch_volley > 32 ||
			r.patriarch_splash_percent > 100 || spells.heal_targets < 1 || spells.heal_targets > 32 ||
			spells.heal_amount < 1 || spells.heal_period < 1 || spells.patriarch_period < 1 ||
			spells.surge_min > spells.surge_max || spells.crowd_pull > 10) return BD_NO;
	for (size_t i = 0; i < types; ++i) {
		auto &d = w.definitions[i];
		const auto offset = 27 + 4*int64_t(i);
		const auto kind = int64_t(data[offset]);
		const auto mult = data[offset+1];
		auto &stats = roster[i];
		stats.steadfast = kind == M::PATRIARCH || kind == M::FAITH || kind == M::ARROWS;
		stats.aura_range = data[offset+2];
		stats.aura_percent = int64_t(data[offset+3]);
		if (stats.aura_percent > 100 || (!stats.steadfast && (stats.aura_range || stats.aura_percent))) return BD_NO;
		spells.aura_range = std::max(spells.aura_range, stats.aura_range);
		if (mult < 1 || mult > 10) return BD_NO;
		if (mult > 1) d.bonus_vs.push_back({E::MAGE,mult});
		if (!kind) continue;
		if (!r.morale || !(d.tags & E::INFANTRY) || bool(d.tags & E::RANGED) == (kind == M::LIFE || kind == M::FAITH)) return BD_NO;
		spells.active = true;
		switch (kind) {
			case M::FIRE: d.tags |= E::MAGE | E::MAGIC_FIRE; break;
			case M::FROST: d.tags |= E::MAGE | E::MAGIC_FROST; break;
			case M::LIFE: d.tags |= E::MAGE; break;
			case M::CURSE: d.tags |= E::MAGE | E::MAGIC_CURSE; break;
			case M::PATRIARCH: d.tags |= E::MAGE | E::MAGIC_FIRE | E::PATRIARCH; break;
			case M::ARROWS: case M::FAITH: break;
			case M::HUNTER: d.tags |= E::HUNTER | E::SPECIALIST; break;
			default: return BD_NO;
		}
		if (d.tags & E::MAGE) d.tags |= E::VITAL;
	}
	for (auto &s : w.squads) {
		const auto tags = w.definitions[size_t(w.actors[size_t(s.members.front().id-1)].def_id)].tags;
		s.hunter = (tags & E::HUNTER) != 0;
		if ((tags & E::PATRIARCH) && s.members.size() != 1) return BD_NO;
	}
	return true;
}

// Arcana.surge -> Arcana.heal -> HolyOrders.patriarch_heal in squad order.
// No mana debit. A priest's heal instead consumes one full action; his
// cooldown loses its first tick later in UnitAI, not during this phase.
void NativeSiegeSession::Core::cast(size_t index) {
	auto &s = w.squads[index];
	if (!spells.active || s.members.empty() || s.routed) return;
	auto &first_actor = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(first_actor.def_id)];
	if (!(d.tags & E::MAGE)) return;
	const bool priest = (d.tags & E::PATRIARCH) != 0;
	if (!priest && w.tick >= s.surge_at) {
		if (s.surge_at) s.surge_until = w.tick + spells.window;
		const int64_t wait = E(w).surge_wait(spells.surge_min, spells.surge_max);
		s.surge_at = w.tick + std::max<int64_t>(1,wait);
	}
	if (s.support_ready > w.tick || (!priest && (d.tags & E::RANGED))) return;
	if (priest && (!first_actor.alive || first_actor.cooldown_ticks > 1)) return;
	const int64_t count = priest ? spells.heal_targets : (s.surge_until > w.tick ? w.combat.surge_shots : 1);
	std::vector<size_t> treated(size_t(std::max<int64_t>(count,0)));
	size_t done = 0;
	const auto &nearby = bodies.query(s.anchor,spells.heal_range + 1,int(s.team));
	for (int64_t n = 0; n < count; ++n) {
		size_t best = w.actors.size();
		for (auto j : nearby) {
			const auto &a = w.actors[j];
			if (!a.alive || a.team != s.team || a.hp >= a.max_hp || a.z != first_actor.z ||
					(w.definitions[size_t(a.def_id)].tags & E::UNDEAD) ||
					a.position.distance_squared_to(s.anchor) > spells.heal_range*spells.heal_range) continue;
			if (priest && std::find(treated.data(),treated.data()+done,j) != treated.data()+done) continue;
			if (best == w.actors.size()) { best = j; continue; }
			const auto &b = w.actors[best];
			const auto left = a.hp*b.max_hp, right = b.hp*a.max_hp;
			if (left < right || (left == right && a.key.id < b.key.id)) best = j;
		}
		if (best == w.actors.size()) break;
		treated[done++] = best;
		auto &b = w.actors[best];
		b.hp = std::min(b.max_hp,b.hp+spells.heal_amount);
		b.cursed_until = 0;
		if (b.hp*2 >= b.max_hp) b.withdrawing = false;
	}
	if (done == 0) return;
	s.support_ready = w.tick + (priest ? spells.patriarch_period : spells.heal_period);
	if (priest) first_actor.cooldown_ticks = d.attack_interval+1;
}
} // namespace blackday
