#pragma once

#include "battle_fire.hpp"

namespace blackday {

// Owns reusable scratch only. The authoritative ordered salvo queue, event stream
// and single PCG stream live in the same BattleState as melee and regular missiles.
class BattleSiege {
	friend class BattleMarch;
	void turret_fell(int64_t lane) { structures.notice(BattleNotice::TOWER_FELL, lane); }
	void dust(int64_t lane) { structures.notice(BattleNotice::DUST, lane); }
	using Vec = godot::Vector2;
	using Shot = BattleSalvo;
	using Tower = BattleTower;
	using Machine = BattleMachine;
	BattleFire &fire;
	BattleStructures &structures;
	BattleEvents &e;
	BattleState &w;
	std::vector<Shot> flying;

	static Vec closest(Vec at, Vec from, Vec to) {
		const Vec line = to - from;
		const float square = float(BattleEvents::dot(line, line));
		if (square < 1e-10f) return from;
		const float t = float(BattleEvents::dot(at - from, line)) / square;
		if (t <= 0) return from;
		if (t >= 1) return to;
		return from + line * t;
	}

	int64_t against(int64_t value, double pierce, const std::vector<BattleDefinition::Bonus> &bonuses,
			const BattleActor &u) const {
		const auto tags = e.def(u).tags;
		double up = 1, down = 1;
		for (const auto &bonus : bonuses) {
			if (!(tags & bonus.mask)) continue;
			up = std::max(up, bonus.factor);
			down = std::min(down, bonus.factor);
		}
		const double mult = up > 1 ? up : down;
		if (pierce < 1 || mult != 1) {
			value = e.positive(e.rounded(double(value) * mult - double(u.armor) * (1 - pierce)));
		}
		return value;
	}

	int64_t damage(const Shot &shot, const BattleActor &u) {
		const auto tags = e.def(u).tags;
		int64_t value = against(shot.damage, shot.pierce, shot.bonus_vs, u);
		if (shot.effect == Shot::FROST && u.slow_until > w.tick) {
			value = e.rounded(double(value) * w.siege_rules.frost_shatter);
		}
		if (shot.arrow && (tags & (e.ARMORED | e.SHIELD)) && w.combat.arrow_ward_factor < 1) {
			const double exact = double(value) * w.combat.arrow_ward_factor;
			const double whole = std::floor(exact);
			value = e.positive(int64_t(whole) + (e.fraction() < exact - whole));
		}
		if (!shot.team && (tags & e.CAVALRY)) {
			value = e.positive(e.rounded(double(value) * w.combat.cavalry_missile_factor));
		}
		return value;
	}

	void units(const Shot &shot, const siege_shadow::Map &map) {
		for (auto &u : w.actors) {
			if (u.team == shot.team || !u.alive) continue;
			auto at = shot.point;
			if (shot.skewer) at = closest(u.position, shot.skewer_from, shot.point);
			else if (shot.kind == Shot::RICOCHET) at = closest(u.position, shot.origin, shot.point);
			if (e.length(u.position - at) > shot.radius + u.radius) continue;
			if (shot.kind == Shot::RICOCHET && (u.z > 0 || map.blocked(shot.origin, u.position, 0))) continue;
			if (shot.kind == Shot::AREA && !shot.lob &&
					map.blocked(shot.origin, u.position, shot.team ? 0 : map.height)) continue;
			auto &squad = *e.squad(u);
			if (w.combat.morale) {
				const auto shock = shot.bounces || shot.lob || shot.radius > 30 ? 13 : shot.shock;
				if (shock > 0) squad.shock = std::min<int64_t>(55, squad.shock + shock);
			}
			e.hurt(u, squad, damage(shot, u), shot.origin, 0);
			if (shot.effect == Shot::FROST) e.slow(u, w.siege_rules.frost_slow, w.siege_rules.frost_ticks);
			else if (shot.effect == Shot::TAR) e.slow(u, 0.6, 40);
		}
	}

	void bounce(const Shot &shot) {
		const auto delta = shot.point - shot.origin;
		const auto length = float(e.length(delta));
		if (length == 0) return;
		if (shot.section.id >= 0) {
			auto *s = e.lookup(w.sections, shot.section.id);
			if (!s || s->key != shot.section || (s->hp && !s->open_gate)) return;
		}
		auto end = shot.point + (delta / length) * 115.0f;
		end.x = std::clamp(end.x, w.combat.field_min.x, w.combat.field_max.x);
		end.y = std::clamp(end.y, w.combat.field_min.y, w.combat.field_max.y);
		auto &next = w.salvos.emplace_back();
		next.kind = Shot::RICOCHET;
		next.team = shot.team;
		next.origin = shot.point;
		next.point = end;
		next.start = w.tick;
		next.due = w.tick + 5;
		next.damage = e.positive(shot.damage / 2);
		next.radius = 19;
		next.pierce = shot.pierce;
		next.bonus_vs = shot.bonus_vs;
	}

	template <class DamageWall>
	bool masonry(const Shot &shot, DamageWall wall) {
		auto *s = e.lookup(w.sections, shot.section.id);
		if (!s || s->key != shot.section) return true;
		bool strike = false;
		if (shot.kind == Shot::TOWER) {
			for (auto &tower : w.towers) {
				if (tower.key != shot.target || !tower.hp || tower.masked) continue;
				auto *anchor = e.lookup(w.sections, tower.section);
				// Only authored ring turrets can enter the owner as field works.
				// Core refreshes their footprints after resolving all salvos.
				if (!anchor || (tower.on_field && tower.key.id > -200000)) return false;
				if (!tower.on_field && anchor->captured) break;
				// A guarded tower (the test mode) shrugs the shot off.
				if (structures.hit_tower(tower.key, shot.damage) == e.INVALID) return false;
				strike = true;
				break;
			}
		}
		if (!strike && !(shot.kind == Shot::TOWER && shot.target.id < 0)) {
			int64_t value = shot.damage;
			if (shot.team == 1 && fire.chance(w.siege_rules.crack_chance)) {
				value = e.rounded(double(value) * (1 + w.siege_rules.crack_share));
				structures.notice(BattleNotice::CRACK, s->key.id);
			}
			if (!wall(s->key, value)) return false;
		}
		return !(shot.bounces || shot.lob) || fire.ignite(shot.point, 50);
	}

	template <class DamageWall, class Screen>
	bool impact(const Shot &shot, const siege_shadow::Map &map, DamageWall wall, Screen screen) {
		if (shot.lob || shot.bounces) e.event(e.IMPACT).position = shot.point;
		if (shot.kind == Shot::WALL || shot.kind == Shot::TOWER) {
			if (!masonry(shot, wall)) return false;
		} else if (shot.kind == Shot::MACHINE) {
			if (map.blocked(shot.origin, shot.point, shot.elevation)) return true;
			auto *m = e.lookup(w.machines, shot.target.id);
			if (m && m->key == shot.target && m->phase < Machine::SPENT &&
					e.length(m->position - shot.point) <= std::max(shot.radius, 23.0)) {
				int64_t value = shot.damage;
				if (screen(*m)) value = int64_t(std::ceil(double(value) * 0.65));
				if (structures.hit_machine(m->key, value, shot.arrow) == e.INVALID) return false;
				if (shot.effect == Shot::FROST || shot.effect == Shot::TAR) m->slow_until = w.tick + 40;
			}
			if (shot.radius > 19) units(shot, map);
		} else {
			units(shot, map);
		}
		if ((shot.effect == Shot::FIRE || shot.effect == Shot::TAR) && !fire.ignite(shot.point, shot.radius)) return false;
		if (shot.bounces) bounce(shot);
		return true;
	}

	// The roster is in creation order. Equal threat never replaces the first
	// candidate. Idle tracking is a separate nearest-target rule, not the shot AI.
	struct Choice {
		BattleMachine *engine = nullptr;
		BattleActor *actor = nullptr;

		bool valid() const { return engine || actor; }
		Vec point() const { return engine ? engine->position : actor->position; }
	};

	static Vec clipped(Vec p, const BattleCombatRules &r) {
		p.x = std::clamp(p.x, r.field_min.x, r.field_max.x);
		p.y = std::clamp(p.y, r.field_min.y, r.field_max.y);
		return p;
	}

	static bool covers(const Tower &t, Vec diff) {
		using E = BattleEvents;
		if (t.rotating) return t.on_field || E::dot(diff, t.outward) >= 0;
		return !t.sector || E::dot(diff, diff) < 1 ||
				E::dot(diff / float(E::length(diff)), t.facing) >= t.arc_cos;
	}

	void turn(Tower &t, Vec offset) {
		if (e.dot(offset, offset) < 1) return;
		const float angle = std::atan2(t.outward.x * offset.y - t.outward.y * offset.x, float(e.dot(t.outward, offset)));
		t.aim = (e.rounded(double(angle) * 57.29577951308232) + 180) % 360 - 180;
		const float theta = std::atan2(t.outward.y, t.outward.x) + float(double(t.aim) * 0.017453292519943295);
		t.facing = Vec(std::cos(theta), std::sin(theta));
	}

	int crowd(const BattleActor &u, double radius) const {
		int count = 0;
		for (const auto &other : w.actors) {
			if (&u == &other || !other.team || !other.alive || u.z != other.z) continue;
			const auto d = other.position - u.position;
			if (e.dot(d, d) <= radius * radius && ++count >= 8) break;
		}
		return count;
	}

	Choice choose(const Tower &t, const siege_shadow::Map &map, double reach, bool nearest) {
		Choice choice;
		double best = nearest ? std::numeric_limits<double>::infinity() : 0;
		for (auto &m : w.machines) {
			if (m.action == Machine::CAMP || m.phase >= Machine::SPENT ||
					(m.bearers >= 0 && m.phase == Machine::APPROACH)) continue;
			const bool marked = m.marked_until > w.tick;
			const double cap = marked ? reach + 85 : reach;
			const auto delta = m.position - t.position;
			if (!covers(t, delta)) continue;
			if (nearest) {
				const double gap = e.dot(delta, delta);
				if (gap <= cap * cap && gap < best) {
					best = gap;
					choice.engine = &m;
				}
				continue;
			}
			const double distance = e.length(delta);
			if (distance > cap) continue;
			double threat = m.phase == Machine::WORK || m.phase == Machine::ACCESS ? 4 : 1.5;
			if (marked) threat += 1;
			if (t.mode == Tower::RAPID) threat *= m.cover * m.cover;
			const auto score = threat * t.engine_bonus / (1 + distance / reach);
			if (score > best) {
				best = score;
				choice.engine = &m;
			}
		}
		const bool crowds = t.splash > 0 || t.mode == Tower::SPLASH || t.mode == Tower::TAR ||
				t.mode == Tower::FROST || t.mode == Tower::FIRE || t.mode == Tower::SKEWER;
		for (auto &u : w.actors) {
			if (!u.team || !u.alive) continue;
			const auto diff = u.position - t.position;
			const double gap = e.dot(diff, diff);
			if (gap > reach * reach || !covers(t, diff)) continue;
			if (nearest) {
				if (gap < best || (gap == best && choice.actor && u.key.id < choice.actor->key.id)) {
					best = gap;
					choice = {nullptr, &u};
				}
				continue;
			}
			double threat = 1;
			if (u.z > 0) threat += 2;
			else if (std::abs(double(u.position.x) - map.x) <= 90 || (map.west && !map.back.empty() &&
					// SiegeRing.rear_line_at: a bastion stands out of the curtain.
					std::abs(double(u.position.x) - map.back[size_t(siege_shadow::clip(std::floor((u.position.y-map.back.front().lo)/map.span),
							0,double(map.back.size()-1)))].line) <= 90)) threat += 1.5;
			const auto tags = e.def(u).tags;
			if (tags & e.VITAL) threat += 2;
			if (tags & (e.LEADER | e.DRILL)) threat += 1;
			if (e.squad(u)->routed) threat *= 0.25;
			double score = threat / (1 + std::sqrt(gap) / reach);
			if (t.base_damage > 0) {
				const auto dealt = against(t.base_damage, t.pierce, t.bonus_vs, u);
				score *= std::clamp(double(dealt) / double(t.base_damage), 0.25, 1.6);
			}
			if (score * (crowds ? 5 : 1) <= best) continue;
			if (crowds) score *= 1 + 0.5 * crowd(u, std::max(t.splash, 40.0));
			if (score > best) {
				best = score;
				choice = {nullptr, &u};
			}
		}
		return choice;
	}

	Vec lead(const Machine &m, int64_t delay) const {
		if (m.phase != Machine::APPROACH) return m.position;
		const double pace = (m.slow_until > w.tick ? 0.55 : 1) * (m.march_speed * w.siege_rules.engine_pace);
		const auto travel = float(m.speed * pace * double(delay) / 20.0);
		const auto delta = m.goal - m.position;
		const float distance = float(e.length(delta));
		if (distance <= travel || distance < 0.00001f) return m.goal;
		return m.position + (delta / distance) * travel;
	}

	void lead_unit(Shot &p, const BattleActor &u, const Tower &t, int64_t delay) {
		int64_t chance = w.siege_rules.tower_miss * 100;
		if (e.dot(u.velocity, u.velocity) > 64) chance = chance * w.combat.moving_miss_percent / 100;
		Vec miss;
		if (e.bounded(10000) < chance) {
			const float angle = float(double(e.fraction()) * 6.28318530717958647692);
			miss = Vec(std::cos(angle), std::sin(angle)) * float(w.combat.miss_scatter);
		}
		p.point = clipped(u.position + u.velocity * float(double(delay) / 20.0) + miss, w.combat);
		if (t.mode == Tower::SKEWER) {
			p.skewer = true;
			p.skewer_from = p.point;
			const auto delta = p.point - p.origin;
			const float distance = float(e.length(delta));
			if (distance > 0) {
				p.point = clipped(p.point + (delta / distance) * float(w.siege_rules.skewer_length), w.combat);
			}
			p.radius = w.siege_rules.skewer_width;
		}
	}

public:
	explicit BattleSiege(BattleFire &owner)
			: fire(owner), structures(owner.structures), e(owner.events), w(owner.w) {}

	static bool focus_legal(const Tower &t, const Machine &m, const siege_shadow::Map &map, int64_t tick) {
		if (m.hp <= 0 || m.phase >= Machine::SPENT ||
				(m.bearers >= 0 && m.phase == Machine::APPROACH) ||
				(m.action != Machine::LOB && m.action != Machine::BOLT && m.action != Machine::BALL))
			return false;
		const auto delta = m.position - t.position;
		const double reach = t.reach * (1 + t.spotting_reach) + (m.marked_until > tick ? 85 : 0);
		return covers(t, delta) && BattleEvents::length(delta) <= reach &&
				!map.blocked(t.position, m.position, map.height);
	}

	// Unsupported support/ring emplacements are disallowed at bootstrap. Inputs:
	// live spotter values (zero when no longer covered), local weather misfire
	// chance (zero outside rain), and each moving engine's current siege goal.
	bool update_tower(Tower &t, const siege_shadow::Map &map, double misfire = 0) {
		if (!e.writable() || t.mode >= Tower::SUPPORT || t.period <= 0 ||
				t.reach <= 0 || w.siege_rules.tower_rate <= -100) return false;
		if (t.hp <= 0 || t.masked) {
			t.focus_engine = -1;
			return true;
		}
		if (!t.on_field) {
			const auto *s = e.lookup(w.sections, t.section);
			if (!s) return false;
			if (s->captured) {
				t.focus_engine = -1;
				return true;
			}
		}
		const auto &r = w.siege_rules;
		const double reach = t.reach * (1 + t.spotting_reach);
		auto &stock = w.combat.player_team == 1 ? w.defender_powder : w.supplies;
		Machine *focused = nullptr;
		if (t.focus_engine > 0) {
			auto *m = e.lookup(w.machines, t.focus_engine);
			if (m && focus_legal(t, *m, map, w.tick)) focused = m;
			else t.focus_engine = -1;
		}
		if (w.tick < t.ready_at || (t.powder && stock >= 0 && stock < t.powder)) {
			if (t.rotating && (w.tick + t.key.id) % 8 == 0) {
				const auto idle = focused ? Choice{focused, nullptr} : choose(t, map, reach, true);
				if (idle.valid()) turn(t, idle.point() - t.position);
			}
			return true;
		}
		const auto target = focused ? Choice{focused, nullptr} : choose(t, map, reach, false);
		if (!target.valid()) return true;
		if (focused) t.focus_engine = -1;
		const auto at = target.point();
		if (t.rotating) turn(t, at - t.position);
		t.ready_at = w.tick + e.positive(t.period * 100 / (100 + r.tower_rate));
		if (t.powder > 0 && fire.chance(misfire)) return true;
		if (t.gun && fire.chance(r.jam_chance)) {
			structures.notice(BattleNotice::JAM, t.section);
			return true;
		}
		if (t.powder > 0 && stock >= 0) {
			stock -= t.powder;
			if (w.combat.player_team == 0 && w.combat.rewards) w.powder_spent += t.powder;
		}
		const auto delay = std::max<int64_t>(2, int64_t(std::ceil(e.length(t.position - at) * 0.03)));
		const auto boosted = t.damage * (100 + r.tower_boost) / 100;
		auto &p = w.salvos.emplace_back();
		p.kind = target.engine ? Shot::MACHINE : Shot::AREA;
		p.origin = t.position;
		p.start = w.tick;
		p.due = w.tick + delay;
		p.damage = e.rounded(double(boosted) * (1 + t.spotting_power));
		p.elevation = map.height;
		p.radius = std::max(19.0, t.splash);
		p.bounces = t.mode == Tower::BALL;
		p.arrow = t.mode == Tower::RAPID;
		p.lob = t.mode == Tower::SPLASH || t.mode == Tower::TAR || t.mode == Tower::CATAPULT;
		if (t.mode == Tower::TAR) p.effect = Shot::TAR;
		else if (t.mode == Tower::FROST) p.effect = Shot::FROST;
		else if (t.mode == Tower::FIRE) p.effect = Shot::FIRE;
		p.look = t.look;
		if (t.sector) {
			const auto x = std::abs(t.facing.x) < 0.001 ? t.outward.x : t.facing.x;
			p.weapon_side = x < 0 ? -1 : 1;
		}
		p.pierce = t.pierce;
		p.bonus_vs = t.bonus_vs;
		p.shock = t.shock;
		if (target.engine) {
			p.target = target.engine->key;
			p.point = lead(*target.engine, delay);
			auto factor = t.mode == Tower::SKEWER || t.mode == Tower::CATAPULT ? t.engine_factor : t.engine_bonus;
			if (target.engine->action == Machine::RAM && factor > 1) factor = 1.0 + (factor - 1.0) * w.siege_rules.ram_bonus;
			p.damage = e.rounded(double(p.damage) * factor);
			if (t.splash > 0) p.radius = t.splash;
		} else {
			lead_unit(p, *target.actor, t, delay);
		}
		return true;
	}

	// Upgraded health caps and broken/dismantled gates come from the current
	// owner. Ignoring either would let a regimental bonus revive a fallen work.
	template <class MaxHealth, class Blocked>
	bool support(Tower &t, double countermine, bool west_support, MaxHealth cap, Blocked blocked) {
		const auto &rules = w.siege_rules;
		if (!e.writable() || t.mode < Tower::WATCH || t.period <= 0 || rules.tower_rate <= -100) return false;
		if (t.hp <= 0 || t.masked || t.ready_at > w.tick) return true;
		if (!t.on_field) {
			auto *s = e.lookup(w.sections, t.section);
			if (!s) return false;
			if (s->captured) return true;
		}
		const double reach = t.reach * (1 + t.spotting_reach);
		const auto strength = e.rounded(double(t.damage * (100 + rules.tower_boost) / 100) * (1 + t.spotting_power));
		bool worked = false;
		if (t.mode == Tower::WATCH) {
			Machine *best = nullptr;
			double nearest = std::numeric_limits<double>::infinity();
			for (auto &m : w.machines) {
				if (m.action == Machine::CAMP || m.phase >= Machine::SPENT) continue;
				const auto delta = m.position - t.position;
				const auto gap = e.dot(delta, delta);
				const double distance = 2 * reach + (m.marked_until > w.tick ? 85 : 0);
				if (gap <= distance * distance && gap < nearest) {
					best = &m;
					nearest = gap;
				}
			}
			if (best) {
				best->marked_until = w.tick + 60;
				worked = true;
			}
		} else if (t.mode == Tower::HEAL) {
			for (auto &u : w.actors) {
				if (u.team || !u.alive || u.hp >= u.max_hp) continue;
				const auto d = u.position - t.position;
				if (e.dot(d, d) > reach * reach) continue;
				u.hp = std::min(u.max_hp, u.hp + strength);
				if (u.hp * 2 >= u.max_hp) u.withdrawing = false;
				worked = true;
			}
		} else if (t.mode == Tower::REPAIR) {
			for (auto &s : w.sections) {
				if (s.field || (!s.front && !west_support) || s.hp <= 0 || s.hp >= s.max_hp ||
						s.captured || s.heat_until > w.tick || blocked(s)) continue;
				if (e.length(s.center - t.position) > reach) continue;
				s.hp = std::min(s.max_hp, s.hp + strength);
				worked = worked || strength > 0;
			}
			for (auto &other : w.towers) {
				if (other.on_field || other.hp <= 0 || other.heat_until > w.tick || other.struck_until > w.tick) continue;
				if (west_support) {
					const auto *s = e.lookup(w.sections, other.section);
					if (!s || s->captured) continue;
				}
				const int64_t limit = cap(other);
				if (other.hp >= limit || e.length(other.position - t.position) > reach) continue;
				other.hp = std::min(limit, other.hp + strength);
				worked = true;
			}
			const auto amount = e.rounded(double(strength) * countermine);
			for (auto &m : w.machines) {
				if (m.action != Machine::DIG || m.phase != Machine::WORK || e.length(m.position - t.position) > reach) continue;
				structures.hit_machine(m.key, amount, false);
				worked = true;
				if (m.phase == Machine::DESTROYED) structures.notice(BattleNotice::COUNTERMINE);
			}
		}
		if (worked) t.ready_at = w.tick + e.positive(t.period * 100 / (100 + rules.tower_rate));
		return true;
	}

	// DamageWall publishes a breach immediately. Screen queries the commander's
	// *current* escort, not its state when the shot left the tower.
	template <class DamageWall, class Screen>
	bool resolve(const siege_shadow::Map &map, DamageWall wall, Screen screen) {
		if (!e.writable()) return false;
		flying.clear();
		flying.swap(w.salvos);
		for (auto &shot : flying) {
			if (shot.due > w.tick) w.salvos.push_back(std::move(shot));
			else if (!impact(shot, map, wall, screen)) {
				structures.stop();
				return false;
			}
		}
		flying.clear();
		return true;
	}

	// Called only after the movement/order phase has selected the target or decided
	// there is no tower and no relocation. Do not release a second shot in SimWorld.
	template <class DamageWall>
	bool work(BattleMachine &m, BattleSection &s, const BattleTower *target, DamageWall wall) {
		if (!e.writable() || m.phase >= Machine::SPENT || m.action == Machine::CAMP) return false;
		if (m.action == Machine::ACCESS_WORK) {
			m.phase = Machine::ACCESS;
			structures.notice(BattleNotice::DEPLOYED, s.key.id);
			return true;
		}
		++m.shots;
		if (m.action <= Machine::GATE_BLAST) {
			if (m.action != Machine::RAM) m.phase = Machine::SPENT;
			if (!wall(s.key, m.damage)) {
				structures.stop();
				return false;
			}
			if (m.action == Machine::RAM) return true;
			if (m.action != Machine::DIG) {
				fire.blast(s.center, 63.0, m.damage / 3);
				fire.ignite(s.center, 62.0);
			}
			structures.notice(BattleNotice::STRUCK, s.key.id);
			return true;
		}
		auto &shot = w.salvos.emplace_back();
		shot.kind = target ? Shot::TOWER : Shot::WALL;
		shot.team = 1;
		shot.origin = m.position;
		shot.point = target ? target->position : s.center;
		shot.start = w.tick;
		shot.due = w.tick + e.positive(m.flight);
		shot.damage = target ? m.tower_damage : m.damage;
		shot.section = s.key;
		if (target) shot.target = target->key;
		shot.bounces = m.action == Machine::BALL;
		shot.lob = m.action == Machine::LOB;
		shot.look = m.look;
		return true;
	}
};

} // namespace blackday
