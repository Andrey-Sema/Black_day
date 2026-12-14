#pragma once

#include "battle_fire.hpp"

namespace blackday {

// Owns reusable scratch only. The authoritative ordered salvo queue, event stream
// and single PCG stream live in the same BattleState as melee and regular missiles.
class BattleSiege {
	using Vec = godot::Vector2;
	using Shot = BattleSalvo;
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

	int64_t damage(const Shot &shot, const BattleActor &u) {
		const auto tags = e.def(u).tags;
		double up = 1, down = 1;
		for (const auto &bonus : shot.bonus_vs) {
			if (!(tags & bonus.mask)) continue;
			up = std::max(up, bonus.factor);
			down = std::min(down, bonus.factor);
		}
		const double mult = up > 1 ? up : down;
		int64_t value = shot.damage;
		if (shot.pierce < 1 || mult != 1) {
			value = e.positive(e.rounded(double(value) * mult - double(u.armor) * (1 - shot.pierce)));
		}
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
				// Field works require the obstacle-destruction callback before another order.
				if (tower.on_field || !anchor) return false;
				if (anchor->captured) break;
				if (structures.hit_tower(tower.key, shot.damage) != e.APPLIED) return false;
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

public:
	explicit BattleSiege(BattleFire &owner)
			: fire(owner), structures(owner.structures), e(owner.events), w(owner.w) {}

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
