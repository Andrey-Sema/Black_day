#include "battle_events.hpp"

namespace blackday {

// Match Combat._blocked_projectile: a wall opening is sampled at the crossing,
// not cached at launch. Godot vectors round to real_t; the time is a double.
bool BattleEvents::blocked(const BattleProjectile &p, const siege_shadow::Map &map,
		bool army_balance, godot::Vector2 &point) const {
	if (w.definitions[p.def_id].tags & FLYER) return false;
	const bool ground = army_balance && p.origin_height == 0 && p.target_height == 0;
	const double launch = double(p.launch_tick);
	const double duration = double(p.arrive_tick - p.launch_tick);
	const auto progress = [&](double tick) {
		return std::clamp((tick - launch) / duration, 0.0, 1.0);
	};
	const auto at = [&](double tick) {
		return p.origin.lerp(p.target, real_t(progress(tick)));
	};
	const auto high = [&](double tick) {
		if (ground) return false;
		const double t = progress(tick);
		const double start = 30.0 + p.origin_height;
		return start + (p.target_height - start) * t + p.arc_height * 4.0 * t * (1.0 - t) >= map.height;
	};
	const double begin = double(w.tick - 1), end = double(w.tick);
	if (w.tick > p.launch_tick && ((ground && !map.walls.empty()) || !map.back.empty())) {
		const auto a = at(begin), b = at(end);
		if (ground) {
			double earliest = 1;
			for (const auto &box : map.walls) {
				const double t = siege_shadow::Map::entry(box, a, b);
				if (t >= 0) earliest = std::min(earliest, t);
			}
			if (earliest < 1) {
				point = at(begin + earliest);
				return true;
			}
		}
		const auto t = map.first_contact(a, b, 0);
		if (t < 1 && !high(begin + t)) {
			point = at(begin + t);
			return true;
		}
	}
	if (siege_shadow::side(p.origin.x, map.x) == siege_shadow::side(p.target.x, map.x)) return false;
	const auto ratio = (map.x - p.origin.x) / (double(p.target.x) - p.origin.x);
	const double crossing = launch + duration * ratio;
	if (crossing <= begin || crossing > end || high(crossing)) return false;
	const double y = siege_shadow::y_at(p.origin, p.target, map.x);
	if (map.at(y).admits(map.opening, y, 0)) return false;
	point = at(crossing);
	return true;
}

} // namespace blackday
