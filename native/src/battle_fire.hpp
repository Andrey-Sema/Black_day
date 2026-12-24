#pragma once

#include "battle_structures.hpp"

namespace blackday {

// SiegeHazards keeps a strict two-pass order: collect the sources while applying
// one pulse; only then spread fire. A newly lit neighbour never burns in this pulse.
class BattleFire {
	friend class BattleSiege;
	using Vec = godot::Vector2;
	BattleStructures &structures;
	BattleEvents &events;
	BattleState &w;
	std::vector<Vec> sources;

	double ward() const {
		for (const auto &tower : w.towers) {
			if (tower.mode != BattleTower::MAGIC || tower.hp <= 0 || tower.on_field) continue;
			const auto *s = events.lookup(w.sections, tower.section);
			if (s && !s->captured) return w.siege_rules.arcane_ward;
		}
		return 1;
	}

	bool chance(double base, double factor = 1) {
		const double odds = base > 0 ? base * ward() * factor : 0;
		return odds > 0 && events.fraction() < odds;
	}

public:
	explicit BattleFire(BattleStructures &owner)
			: structures(owner), events(owner.events), w(owner.w) {}

	// Misfortune.update runs once, before the first morale assessment.
	void omen(double base,int64_t shock) {
		if (w.tick != 1 || !chance(base)) return;
		for (auto &s : w.squads) {
			if (s.team != 0 || s.members.empty()) continue;
			const auto &first = w.actors[size_t(s.members.front().id - 1)];
			if (!(w.definitions[size_t(first.def_id)].tags & BattleEvents::UNDEAD)) s.shock += shock;
		}
	}

	bool ignite(Vec at, double radius) {
		if (!events.writable()) return false;
		const int64_t until = w.tick + w.combat.fire_ticks;
		for (auto &m : w.machines) {
			if (m.phase >= BattleMachine::SPENT || !m.wood || m.heat_until > w.tick) continue;
			if (events.length(m.position - at) > radius) continue;
			m.heat_until = until;
			structures.notice(BattleNotice::ENGINE_FIRE, m.look);
		}
		for (auto &t : w.traps) {
			if (!t.hp || !t.wood || t.heat_until > w.tick) continue;
			const auto d = t.position - at;
			if (t.field ? events.dot(d, d) > radius * radius : events.length(d) > radius) continue;
			t.heat_until = until;
			if (t.mode == BattleTrap::TAR) structures.notice(BattleNotice::IGNITED, t.section);
		}
		for (auto &tower : w.towers) {
			if (tower.on_field || !tower.hp || !tower.wood || tower.heat_until > w.tick) continue;
			if (events.length(tower.position - at) <= radius) tower.heat_until = until;
		}
		for (auto &s : w.sections) {
			if (s.flammable_gate && s.hp && s.heat_until <= w.tick && events.length(s.center - at) <= radius) {
				s.heat_until = until;
			}
		}
		if (w.powder_hp && w.powder_heat <= w.tick && events.length(w.powder_position - at) <= radius) {
			w.powder_heat = until;
			structures.notice(BattleNotice::STORE_FIRE);
		}
		return true;
	}

	bool blast(Vec at, double radius, int64_t amount) {
		if (!events.writable() || amount < 0) return false;
		for (auto &u : w.actors) {
			const auto d = u.position - at;
			if (events.dot(d, d) + u.z * u.z <= radius * radius) {
				events.hurt(u, *events.squad(u), amount, at, 0);
			}
		}
		return true;
	}

	// DamageWall must synchronise the map and the garrison before returning.
	template <class DamageWall>
	bool powder(int64_t amount, DamageWall wall) {
		if (!events.writable() || amount < 0) return false;
		if (w.powder_hp == 0) return true;
		w.powder_hp = std::max<int64_t>(0, w.powder_hp - amount);
		if (w.powder_hp > 0) return true;
		if (w.combat.player_team == 1) {
			w.defender_powder = 0;
		} else if (w.combat.rewards) {
			w.supplies = 0;
			w.warehouse_lost = true;
		} else if (w.supplies >= 0) {
			w.supplies = 0;
		}
		const auto at = w.powder_position;
		const auto radius = w.siege_rules.powder_reach;
		const auto damage = w.siege_rules.powder_damage;
		if (!blast(at, radius, damage)) return false;
		for (auto &m : w.machines) {
			if (events.length(m.position - at) <= radius) structures.hit_machine(m.key, damage, false);
		}
		for (auto &s : w.sections) {
			if (s.front && events.length(s.center - at) <= radius && !wall(s.key, damage)) {
				structures.stop();
				return false;
			}
		}
		if (!ignite(at, radius)) return false;
		structures.notice(BattleNotice::STORE_EXPLODED);
		return true;
	}

	template <class DamageWall>
	bool pulse(DamageWall wall) {
		if (!events.writable()) return false;
		if (w.tick % 20 != 0) return true;
		sources.clear();
		const int64_t damage = w.combat.fire_damage_tick;
		for (auto &m : w.machines) {
			if (m.phase >= BattleMachine::SPENT || m.heat_until <= w.tick) continue;
			sources.push_back(m.position);
			structures.hit_machine(m.key, damage, false);
		}
		for (auto &t : w.towers) {
			if (t.on_field || !t.hp || t.heat_until <= w.tick) continue;
			sources.push_back(t.position);
			t.hp = std::max<int64_t>(0, t.hp - damage);
			if (t.inset && !t.hp) {
				auto *s = events.lookup(w.sections, t.section);
				if (!s) {
					structures.stop();
					return false;
				}
				structures.clear_inset(*s);
			}
		}
		for (auto &t : w.traps) {
			if (t.hp && t.heat_until > w.tick) {
				sources.push_back(t.position);
				structures.damage_trap(t, damage);
			}
		}
		for (auto &s : w.sections) {
			if (!s.flammable_gate || !s.hp || s.heat_until <= w.tick) continue;
			sources.push_back(s.center);
			if (!wall(s.key, damage)) {
				structures.stop();
				return false;
			}
		}
		if (w.powder_hp && w.powder_heat > w.tick) {
			sources.push_back(w.powder_position);
			if (!powder(damage * 2, wall)) return false;
		}
		const auto &rules = w.siege_rules;
		if (w.powder_hp && w.powder_heat <= w.tick) {
			for (const auto &point : sources) {
				const double gap = events.length(point - w.powder_position);
				if (gap <= rules.fire_reach || gap > rules.spark_reach) continue;
				if (chance(rules.spark_chance, rules.warehouse_factor)) {
					w.powder_heat = w.tick + w.combat.fire_ticks;
					structures.notice(BattleNotice::STORE_SPARK);
				}
				break;
			}
		}
		for (auto point : sources) if (!ignite(point, rules.fire_reach)) return false;
		return true;
	}
};

} // namespace blackday
