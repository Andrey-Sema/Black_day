#pragma once

#include "battle_events.hpp"
#include "battle_formation.hpp"

namespace blackday {

// Operates on the same owner as BattleEvents. Future map updates must be synchronous:
// soldiers later in this pass see the new gap, fallen tower and landed defenders.
class BattleStructures {
	friend class BattleFire;
	friend class BattleSiege;
	using Vec = godot::Vector2;
	using Result = BattleEvents::Result;
	BattleEvents &events;
	BattleState &w;

	static bool has(const std::vector<int64_t> &ids, int64_t id) {
		return std::find(ids.begin(), ids.end(), id) != ids.end();
	}

	void notice(BattleNotice::Kind kind, int64_t section = -1) {
		++w.notice_count;
		if (w.publish) w.pending_notices.push_back({w.events.size(), {kind,section}});
		if (w.notices.size() >= 6) w.notices.erase(w.notices.begin());
		w.notices.push_back({kind, section});
	}

	static void clear_inset(BattleSection &s) {
		s.max_hp -= s.tower_bonus;
		s.hp = std::min(s.hp, s.max_hp);
		s.tower_bonus = 0;
	}

	Result stop() {
		w.aborted = true;
		return BattleEvents::INVALID;
	}

	static void damage_trap(BattleTrap &t, int64_t amount) {
		t.hp = std::max<int64_t>(0, t.hp - amount);
		if (t.hp == 0) t.heat_until = 0;
	}

public:
	explicit BattleStructures(BattleEvents &owner) : events(owner), w(owner.w) {}
	void wall_full(int64_t section) { notice(BattleNotice::NO_WALL_ROOM,section); }
	// Which word the fall of a tower gets: on a wall, raised in the field, or the castle's own.
	void tower_fell(const BattleTower &t) {
		notice(t.built ? BattleNotice::FIELD_TOWER_FELL : t.on_field ? BattleNotice::TURRET_FELL :
				BattleNotice::TOWER_FELL, t.section);
	}
	// BattleRoster's saboteurs; the number is the damage or the ticks of silence.
	void sabotaged(BattleTower *tower, int64_t damage, int64_t silence) {
		if (!tower) {
			notice(BattleNotice::CASTLE_BLASTED, damage);
		} else if (silence > 0) {
			tower->ready_at = std::max(tower->ready_at, w.tick + silence);
			notice(BattleNotice::TOWER_SILENCED, silence);
		} else {
			tower->hp = std::max<int64_t>(0, tower->hp - damage);
			if (!tower->hp && tower->inset) {
				auto *s = events.lookup(w.sections, tower->section);
				if (s) clear_inset(*s);
			}
			notice(BattleNotice::TOWER_BLASTED, damage);
		}
	}
	void field_wall_fell(int64_t section) { notice(BattleNotice::FIELD_WALL_FELL,section); }
	void field_rams(int64_t count) { notice(BattleNotice::FIELD_RAMS,count); }
	void side_assault(int64_t lane) { notice(BattleNotice::SIDE_ASSAULT,lane); }
	void side_turn(int64_t lane) { notice(BattleNotice::SIDE_TURN,lane); }
	void quarry_fires(int64_t count) { notice(BattleNotice::QUARRY_FIRES,count); }
	void mercenaries_left() { notice(BattleNotice::MERCENARIES_LEFT); }
	void shield_break(int64_t lane) { notice(BattleNotice::SHIELD_BREAK,lane); }
	void tunnel_detected(int64_t section) { notice(BattleNotice::TUNNEL,section); }
	void defender_rallied(int64_t id) { notice(BattleNotice::DEFENDER_RALLIED,id); }
	void raid_hire_refused(int64_t reason) { notice(BattleNotice::RAID_HIRE_REFUSED,reason); }
	void gate_occupied(int64_t section) { notice(BattleNotice::GATE_OCCUPIED,section); }
	void tar_ignited(int64_t section) { notice(BattleNotice::IGNITED,section); }
	void dead_rising(int64_t squad = -1) { notice(BattleNotice::RAISED,squad); }
	void engine_fire(int64_t look) { notice(BattleNotice::ENGINE_FIRE,look); }
	void countermined(int64_t section) { notice(BattleNotice::COUNTERMINE,section); }

	// The owner supplies the already-resolved face (including attached rows),
	// normal ground formation and obstructions. Reserve the entire formation
	// before moving any index row. A failed relocation invalidates the tick.
	template <class Clear, class Relocate>
	bool dismount(BattleSquad &s, const BattleSection &primary, const siege_shadow::Map &map,
			formation::Landing &q, int64_t files, Vec right, double spacing, Clear clear, Relocate relocate, bool inside = false) {
		if (!events.writable() || files < 1 || s.wall_section != primary.key.id) return false;
		q.old_anchor = s.anchor;
		q.original_slots.clear();
		for (size_t i = 0; i < s.members.size(); ++i) {
			q.original_slots.push_back(formation::slot(s.anchor, s.facing, right, files, spacing, int64_t(i)));
		}
		Vec at = q.preferred;
		if ((s.team == 0 || inside) && !formation::landing(q, map, clear, at)) {
			const auto &held = s.wall_walk_path.empty() ? s.wall_modules : s.wall_walk_path;
			if (formation::holdable(primary, w.sections, held)) return true;
			at = q.preferred;
		}
		s.wall_section = -1;
		s.shared_wall_slots = false;
		s.wall_modules.clear();
		s.wall_walk_path.clear();
		s.wall_walk_target = -1;
		s.wall_walk_end = {};
		s.previous = s.anchor = at;
		for (size_t i = 0; i < s.members.size(); ++i) {
			auto *b = events.find_actor(s.members[i]);
			if (!b) return false;
			const auto slot = formation::slot(at, s.facing, right, files, spacing, int64_t(i));
			b->z = 0;
			b->target_id = -1;
			b->position = slot.clamp(w.combat.field_min, w.combat.field_max);
			if (!relocate(*b)) return false;
		}
		++w.occupancy_revision;
		return true;
	}

	// WallGarrison.drop_at_breach: whoever stands on a fallen section lands and is hurt.
	template <class Dismount>
	bool drop_garrison(BattleSection &s, Dismount dismount) {
		const auto id = s.key.id;
		for (auto &squad : w.squads) {
			bool hit = squad.wall_section == id || has(squad.wall_modules, id);
			if (!hit && !has(squad.wall_walk_path, id)) continue;
			if (!squad.wall_walk_path.empty()) {
				hit = false;
				for (auto member : squad.members) {
					auto *b = events.find_actor(member);
					if (!b) return false;
					const auto along = s.horizontal ? b->position.x : b->position.y;
					if (along >= s.band.x && along < s.band.y) hit = true;
				}
			}
			if (!dismount(w, squad, s)) return false;
			if (!hit) continue;
			for (auto member : squad.members) {
				auto *b = events.find_actor(member);
				if (!b) return false;
				events.hurt(*b, squad, events.positive(b->max_hp / 6), s.center, 0);
			}
		}
		return true;
	}

	// A callback failure after the passage changed poisons the tick. The caller
	// must discard the entire run or restore a checkpoint, never fall back in place.
	template <class Passage, class Dismount>
	Result damage_wall(BattleKey key, int64_t damage, Passage open, Dismount dismount, bool guarded = true) {
		auto *s = events.lookup(w.sections, key.id);
		if (!events.writable() || !s || s->key != key) return BattleEvents::INVALID;
		if (s->hp <= 0 || damage <= 0 || (w.combat.guarded && !w.combat.player_team)) return BattleEvents::IGNORED;
		if (guarded && w.combat.wall_guard > 0) {
			damage = events.positive(damage * (100 - w.combat.wall_guard) / 100);
		}
		s->hp = std::max<int64_t>(0, s->hp - damage);
		if (s->hp > 0) return BattleEvents::APPLIED;
		++w.passage_revision;
		s->captured = false;
		notice(BattleNotice::BREACH, key.id);
		if (!open(w, *s)) return stop();
		if (!drop_garrison(*s, dismount)) return stop();
		for (auto &tower : w.towers) {
			if (!tower.on_field && tower.section == key.id) tower.hp = 0;
		}
		clear_inset(*s);
		return BattleEvents::APPLIED;
	}

	// SimSquad.is_alive() counts membership until end-of-tick removal, not hp.
	Result capture() {
		if (!events.writable()) return BattleEvents::INVALID;
		for (auto &s : w.sections) s.occupation = 0;
		for (const auto &sq : w.squads) {
			if (sq.wall_section < 0 || sq.members.empty() || (sq.team != 0 && sq.team != 1)) continue;
			const auto mark = [&](int64_t id) {
				auto *s = events.lookup(w.sections, id);
				if (!s) return false;
				s->occupation |= uint8_t(1 << sq.team);
				return true;
			};
			if (sq.wall_modules.empty()) {
				if (!mark(sq.wall_section)) return stop();
			} else {
				for (auto id : sq.wall_modules) if (!mark(id)) return stop();
			}
		}
		for (auto &s : w.sections) {
			const auto mask = s.occupation;
			if (!s.hp || mask == 0 || mask == 3 || s.captured == (mask == 2)) continue;
			s.captured = mask == 2;
			notice(s.captured ? BattleNotice::CAPTURE : BattleNotice::RETAKE, s.key.id);
		}
		return BattleEvents::APPLIED;
	}

	Result hit_tower(BattleKey key, int64_t damage) {
		if (!events.writable() || damage < 0) return BattleEvents::INVALID;
		for (auto &tower : w.towers) {
			if (tower.key != key) continue;
			auto *s = events.lookup(w.sections, tower.section);
			if (!s) return BattleEvents::INVALID;
			if (tower.hp <= 0 || (!tower.on_field && s->captured) || (w.combat.guarded && !w.combat.player_team)) return BattleEvents::IGNORED;
			tower.struck_until = w.tick + w.combat.tower_repair_lock;
			tower.hp = std::max<int64_t>(0, tower.hp - damage);
			if (!tower.hp) {
				if (tower.inset) clear_inset(*s);
				tower_fell(tower);
			}
			return BattleEvents::APPLIED;
		}
		return BattleEvents::INVALID;
	}

	Result hit_machine(BattleKey key, int64_t damage, bool arrow) {
		auto *m = events.lookup(w.machines, key.id);
		if (!events.writable() || !m || m->key != key || damage < 0) return BattleEvents::INVALID;
		if (m->phase >= BattleMachine::SPENT ||
				(m->bearers >= 0 && m->phase == BattleMachine::APPROACH)) return BattleEvents::IGNORED;
		if (arrow) damage = events.positive(events.rounded(double(damage) * m->cover));
		m->hp = std::max<int64_t>(0, m->hp - damage);
		if (!m->hp) m->phase = BattleMachine::DESTROYED;
		return BattleEvents::APPLIED;
	}

	// Candidates arrive in grid order, not id order. Disarming precedes all damage.
	// The caller handles fire propagation on the map immediately when ignite is invoked.
	template <class Candidates, class Ignite>
	Result trigger(BattleTrap &t, const Candidates &nearby, bool winter, Ignite ignite) {
		if (!events.writable()) return BattleEvents::INVALID;
		if (!t.hp) return BattleEvents::IGNORED;
		const double reach = t.reach * t.reach;
		int64_t crowd = 0;
		for (auto index : nearby) {
			if (size_t(index) >= w.actors.size()) return stop();
			auto &b = w.actors[index];
			if (b.team != 1 || b.z > 0 || !b.alive) continue;
			const Vec offset = b.position - t.position;
			const double gap = events.dot(offset, offset);
			if (gap > reach) continue;
			const auto &d = events.def(b);
			const bool sapper = d.tags & BattleEvents::SAPPER;
			if (!sapper) ++crowd;
			if (b.cooldown_ticks > 0 || (d.tags & BattleEvents::FLYER) || b.withdrawing ||
					events.squad(b)->routed || b.engaged_ticks > 0) continue;
			if (!sapper && ((d.tags & BattleEvents::RANGED) || t.mode == BattleTrap::MOAT ||
					t.mode == BattleTrap::MINE || t.mode == BattleTrap::WARD)) continue;
			if (gap > (b.radius + d.reach) * (b.radius + d.reach)) continue;
			if (sapper && t.wood && t.heat_until <= w.tick) {
				t.heat_until = w.tick + w.combat.fire_ticks;
				if (t.mode == BattleTrap::TAR) notice(BattleNotice::IGNITED, t.section);
			}
			b.cooldown_ticks = d.attack_interval;
			damage_trap(t, events.positive(events.rounded(double(d.damage) * (sapper ? w.combat.sapper_factor : 1.0))));
			if (t.hp == 0) {
				notice(t.mode == BattleTrap::MOAT ? BattleNotice::FILLED : BattleNotice::DISARMED);
				return BattleEvents::APPLIED;
			}
		}
		if (t.mode == BattleTrap::WARD || (t.mode == BattleTrap::MOAT && winter)) return BattleEvents::APPLIED;
		if (t.mode == BattleTrap::MINE) {
			if (double(crowd) < w.combat.mine_crowd || w.tick < t.ready_at) return BattleEvents::APPLIED;
			if (w.supplies >= 0) {
				if (w.supplies < w.combat.mine_cost) return BattleEvents::APPLIED;
				w.supplies -= w.combat.mine_cost;
				w.powder_spent += w.combat.mine_cost;
			}
			damage_trap(t, t.hp);
			for (auto index : nearby) {
				auto &b = w.actors[index];
				if (!b.alive || (events.def(b).tags & BattleEvents::SAPPER)) continue;
				const Vec delta = b.position - t.position;
				if (events.dot(delta, delta) + b.z * b.z <= reach) {
					events.hurt(b, *events.squad(b), t.damage, t.position, 0);
				}
			}
			if (!ignite(w, t.position, t.reach)) return stop();
			notice(BattleNotice::EXPLODED, t.section);
			return BattleEvents::APPLIED;
		}
		bool triggered = false;
		for (auto index : nearby) {
			auto &b = w.actors[index];
			if (b.team != 1 || b.z > 0 || !b.alive || (events.def(b).tags & BattleEvents::SAPPER)) continue;
			const Vec delta = b.position - t.position;
			if (events.dot(delta, delta) > reach) continue;
			events.slow(b, t.speed, 40);
			if (w.tick < t.ready_at) continue;
			triggered = true;
			int64_t damage = t.damage;
			if (t.mode == BattleTrap::STAKES && (events.def(b).tags & BattleEvents::CAVALRY)) damage *= 2;
			if (t.heat_until > w.tick) damage += w.combat.fire_damage_tick;
			if (damage > 0) events.hurt(b, *events.squad(b), damage, t.position, 0);
		}
		if (triggered) t.ready_at = w.tick + t.period;
		if (t.speed < 0.8) {
			for (auto &m : w.machines) {
				const Vec delta = m.position - t.position;
				if (m.phase < BattleMachine::SPENT && events.dot(delta, delta) <= reach) m.slow_until = w.tick + 2;
			}
		}
		return BattleEvents::APPLIED;
	}
};

} // namespace blackday
