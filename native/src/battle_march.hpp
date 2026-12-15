#pragma once

#include "battle_siege.hpp"

namespace blackday {

// The owner diverts carried ladders and validates topology before admission.
class BattleMarch {
	using M = BattleMachine;
	using Vec = godot::Vector2;
	BattleSiege &siege;
	BattleState &w;
	const siege_shadow::Map &map;

	BattleSection *section(int64_t id) {
		for (auto &s : w.sections) if (s.key.id == id) return &s;
		return nullptr;
	}

	static double gap(Vec a, Vec b) {
		const auto d = b - a;
		return std::sqrt(d.x * d.x + d.y * d.y);
	}

	bool standing(const BattleTower &t) {
		auto *s = section(t.section);
		return t.hp > 0 && !t.masked && s && (t.on_field || !s->captured);
	}

	bool western(const BattleSection &s) const { return map.west && !s.front && !s.horizontal; }

	bool same_front(const M &m, const BattleTower &t) {
		if (!map.west) return true;
		const auto *s = section(m.target_section);
		const auto *lane = section(t.section);
		// Ring turrets on the horizontal walls use their facing, not lane.
		const bool west = t.on_field ? (t.outward.x < 0) : (lane && western(*lane));
		return s && western(*s) == west;
	}

	BattleSection *lane_at(const BattleSection &s, double y) {
		const bool rear = western(s);
		BattleSection *last = nullptr;
		for (auto &lane : w.sections) {
			if (rear ? !western(lane) : !lane.front) continue;
			last = &lane;
			if (y < lane.center.y + (rear || map.front.empty() ? map.span : map.front.front().hi-map.front.front().lo)*0.5) break;
		}
		return last;
	}

	const BattleTower *choose(M &m, int64_t lane) {
		const bool player = w.combat.player_team == 1;
		const double reach = m.reach * w.siege_rules.engine_aim_reach;
		double best = std::numeric_limits<double>::infinity();
		const BattleTower *picked = nullptr;
		for (const auto &t : w.towers) {
			if (!standing(t)) continue;
			if (!player && !same_front(m,t)) continue;
			if (player) {
				if (t.section == lane) return &t;
				continue;
			}
			const auto distance = gap(m.position, t.position);
			if (distance > reach) continue;
			if (m.aim == t.key) return &t;
			double score = distance + double(t.hp) / double(std::max<int64_t>(1, t.max_hp)) * 300;
			if (t.base_damage <= 0) score += 160;
			else if (t.reach >= distance) {
				const auto offset = m.position - t.position;
				if (!t.sector || distance < 1 ||
						(offset / float(distance)).dot(t.facing) >= t.arc_cos) score -= 260;
			}
			if (score < best) {
				best = score;
				picked = &t;
			}
		}
		if (!player) m.aim = picked ? picked->key : BattleKey{};
		return picked;
	}

	Vec goal(const M &m, const BattleSection &s) const {
		if (map.west && !s.front && !s.horizontal) {
			const auto end = s.center.x-float(map.half+m.reach);
			return Vec(std::max(map.bounds.position.x+18.0f,end),s.center.y);
		}
		return s.center + Vec(float(map.half + m.reach), 0);
	}

	bool relocate(M &m, BattleSection &s) {
		if (m.aim_moves < w.siege_rules.engine_aim_moves) {
			const BattleTower *target = nullptr;
			double nearest = std::numeric_limits<double>::infinity();
			for (const auto &t : w.towers) {
				if (!standing(t) || !same_front(m,t)) continue;
				const auto distance = gap(m.position, t.position);
				if (distance < nearest) {
					nearest = distance;
					target = &t;
				}
			}
			const auto *lane = !target ? nullptr : (target->on_field ? lane_at(s,target->position.y) : section(target->section));
			if (lane && lane->key.id != s.key.id && lane->hp > 0) {
				m.target_section = lane->key.id;
				m.goal = goal(m, *section(m.target_section));
				++m.aim_moves;
				m.phase = M::APPROACH;
				return true;
			}
		}
		if (gap(m.position, m.goal) <= 4) return false;
		m.phase = M::APPROACH;
		return true;
	}

	template <class DamageWall>
	bool cycle(M &m, DamageWall wall) {
		auto *s = section(m.target_section);
		if (!s || m.bearers >= 0 || (s->tower_bonus && m.action == M::ACCESS_WORK)) return false;
		const bool player = w.combat.player_team == 1;
		if (!s->hp && player) {
			m.ordered = false;
			m.phase = m.phase == M::ACCESS ? M::SPENT : M::APPROACH;
			return true;
		}
		if (!s->hp) {
			if (m.action == M::ACCESS_WORK || m.action == M::GATE_BLAST) {
				m.phase = M::SPENT;
				return true;
			}
			double nearest = std::numeric_limits<double>::infinity();
			const bool rear = western(*s);
			s = nullptr;
			for (auto &lane : w.sections) {
				const double cost = std::abs(double(m.position.y) - lane.center.y);
				if ((rear ? western(lane) : lane.front) && lane.hp > 0 && cost < nearest) {
					s = &lane;
					nearest = cost;
				}
			}
			if (!s) {
				m.phase = M::SPENT;
				return true;
			}
			m.target_section = s->key.id;
			m.phase = M::APPROACH;
		}
		if (m.phase == M::ACCESS) return true;
		const bool shooter = m.action == M::LOB || m.action == M::BALL || m.action == M::BOLT;
		m.goal = goal(m, *s);
		if (m.phase == M::APPROACH) {
			if (!player && shooter) {
				for (const auto &t : w.towers) {
					if (standing(t) && same_front(m,t) && gap(m.position, t.position) <= m.reach) {
						m.ready_at = std::max(m.ready_at, w.tick + m.period / 2);
						m.phase = M::WORK;
						return true;
					}
				}
			}
			const bool west = map.west && !s->front && !s->horizontal;
			if (west ? m.position.x >= m.march_x : m.position.x <= m.march_x) m.march_speed = 1;
			const double slow = (m.slow_until > w.tick ? 0.55 : 1.0) * (m.march_speed * w.siege_rules.engine_pace);
			m.position = m.position.move_toward(m.goal, float(m.speed * slow / 20.0));
			if (m.position.is_equal_approx(m.goal)) {
				m.phase = M::WORK;
				m.ready_at = w.tick + m.period;
				if (m.action == M::DIG) {
					siege.dust(s->key.id);
				}
			}
			return true;
		}
		if (w.tick < m.ready_at) return true;
		m.ready_at = w.tick + std::max<int64_t>(1, m.period * 100 / (100 + w.siege_rules.engine_rate));
		const auto *target = shooter ? choose(m, s->key.id) : nullptr;
		if (shooter && !target && !player && relocate(m, *s)) return true;
		return siege.work(m, *s, target, wall);
	}

public:
	explicit BattleMarch(BattleSiege &owner, const siege_shadow::Map &geometry)
			: siege(owner), w(owner.w), map(geometry) {}

	template <class DamageWall>
	bool advance(M &m, DamageWall wall) {
		if (w.aborted || w.mode == BattleState::Mode::PROPOSAL || w.siege_rules.engine_rate <= -100) return false;
		if (m.phase >= M::SPENT || m.action == M::CAMP) return true;
		if (w.combat.player_team == 1 && !m.ordered) {
			// SiegeWarfare.engine_lead reads the current section even before
			// the first order. Refresh geometry without advancing any timer.
			if (m.phase == M::APPROACH) {
				const auto *lane = section(m.target_section);
				if (!lane) return false;
				m.goal = goal(m, *lane);
			}
			return true;
		}
		const auto before = m.position;
		const auto phase = m.phase;
		if (!cycle(m, wall)) {
			w.aborted = true;
			return false;
		}
		if (m.phase != phase || m.phase != M::APPROACH || m.position.distance_squared_to(before) > 0.01) {
			m.moved_at = w.tick;
		}
		return true;
	}
};

} // namespace blackday
