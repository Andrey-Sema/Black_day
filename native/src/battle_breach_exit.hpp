#pragma once

#include "siege_geometry.hpp"

namespace blackday {
// A ruined front module can open onto a standing turret. If an anchor is
// already in its throat, the normal horizontal clear-out can press it against
// that turret indefinitely. Use the reachable side of the same opening only.
inline godot::Vector2 around_breach_turret(const siege_shadow::Map &map, godot::Vector2 from,
		godot::Vector2 to, double radius) {
	if (from.x < map.x || from.x >= map.x + map.half + radius + 4 ||
			to.x < map.x + map.half + radius + 4) return to;
	const auto &part = map.at(from.y);
	if (part.standing || !part.open || part.gate || !part.admits(map.opening,from.y,radius)) return to;
	const auto clear = [&](godot::Vector2 a, godot::Vector2 b) {
		return map.available(b,radius) && map.step(a,b,radius).is_equal_approx(b) &&
				std::none_of(map.solids.begin(),map.solids.end(),[&](godot::Rect2 solid) {
					return map.entry(solid.grow(real_t(radius)),a,b) >= 0;
				});
	};
	double best = siege_shadow::inf;
	auto via = to;
	for (auto solid : map.solids) {
		const auto box = solid.grow(real_t(radius));
		if (from.x < box.position.x - 6 || from.x >= box.get_end().x || box.has_point(from) ||
				map.entry(box,from,to) < 0 || std::find(map.walls.begin(),map.walls.end(),solid) != map.walls.end()) continue;
		for (double y : {double(box.position.y) - 0.1, double(box.get_end().y) + 0.1}) {
			const auto turn = siege_shadow::vec(from.x,y);
			const auto finish = siege_shadow::vec(to.x,y);
			const auto cost = std::abs(y - from.y);
			if (cost >= best || !part.admits(map.opening,y,radius) || !clear(from,turn) || !clear(turn,finish)) continue;
			via = cost <= 0.1 && clear(from,finish) ? finish : turn;
			best = cost;
		}
	}
	return via;
}

} // namespace blackday
