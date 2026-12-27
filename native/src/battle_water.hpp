#pragma once
#include "siege_geometry.hpp"
#include <array>

namespace blackday {

// FrontWater (immutable during combat), including inclusive bank edges and
// the exact authored order of overlapping banks. No path cache or RNG.
class BattleWater {
	using Vec = godot::Vector2;
	using Rect = godot::Rect2;
	static constexpr double clearance = 0.25;
	static constexpr int maximum = 8;
	static constexpr int capacity = maximum * 4 + 2;
	std::array<Rect, maximum> areas{};
	int count = 0;
	Rect field;
	Rect band; // the field before the castle's front, without the room beside its walls
	double parameters[15]{};
	double wall = 0, gate_y = 0;

	bool inside(Vec p) const {
		return p.x >= field.position.x && p.x <= field.get_end().x &&
				p.y >= field.position.y && p.y <= field.get_end().y;
	}
	bool wet(Vec p, double r) const {
		for (int i = 0; i < count; ++i) {
			const auto bank = areas[i].grow(real_t(r));
			if (p.x >= bank.position.x && p.x <= bank.get_end().x &&
					p.y >= bank.position.y && p.y <= bank.get_end().y) return true;
		}
		return false;
	}
	double entry(Vec a, Vec b, double r) const {
		const auto padding = siege_shadow::vec(r, r);
		const auto low = a.min(b) - padding, high = a.max(b) + padding;
		double nearest = siege_shadow::inf;
		for (int i = 0; i < count; ++i) {
			const auto &box = areas[i];
			if (high.x < box.position.x || low.x > box.get_end().x ||
					high.y < box.position.y || low.y > box.get_end().y) continue;
			const auto t = siege_shadow::Map::entry(box.grow(real_t(r)), a, b);
			if (t >= 0) nearest = std::min(nearest, t);
		}
		return nearest == siege_shadow::inf ? -1.0 : nearest;
	}

public:
	// Same decoder for a Godot packed array and the native fixture's
	// read-only packet; the standalone oracle does not need an engine.
	template<class Packet>
	bool initialize(const Packet &data, int64_t begin, const siege_shadow::Map &map) {
		field = map.bounds;
		band = map.band;
		wall = map.x;
		if (data.size() == begin) return true;
		const int64_t extra = data.size() - begin - 15;
		if (extra < 0 || extra % 4 || extra > maximum * 4) return false;
		for (int i = 0; i < 15; ++i) parameters[i] = data[begin + i];
		for (int i = 0; i < 3; ++i)
			if (parameters[i] < 0 || std::floor(parameters[i]) != parameters[i]) return false;
		if (parameters[0] > 3 || parameters[1] > 3 || size_t(parameters[2]) >= map.front.size()) return false;
		for (int i = 3; i < 15; ++i) if (parameters[i] <= 0) return false;
		for (int i : {3, 4, 5, 7, 10, 14}) if (parameters[i] > 10) return false;
		if (!map.front[size_t(parameters[2])].gate) return false;
		gate_y = map.front[size_t(parameters[2])].middle();
		for (int64_t at = begin + 15; at < data.size(); at += 4) {
			const auto box = siege_shadow::rect(data[at], data[at + 1], data[at + 2], data[at + 3]);
			if (!box.has_area() || !inside(box.position) || !inside(box.get_end())) return false;
			areas[count++] = box;
		}
		return true;
	}

	bool river() const { return parameters[1] == 2; }
	bool palisade_pass() const { return parameters[0] == 1 && parameters[1] == 3 && count == 0; }
	bool palisade_plain() const { return parameters[0] == 0 && parameters[1] == 3 && count == 0; }
	bool hill_pass() const { return parameters[0] == 1 && parameters[1] == 1 && count == 0; }
	bool palisade_ford() const { return parameters[0] == 2 && parameters[1] == 3 && count == 2; }
	bool palisade_port() const { return parameters[0] == 3 && parameters[1] == 3 && count == 1; }
	// The palisade is a strip of slow ground with a gap at the primary
	// gate. Neither the far/near faces nor the edge of the gap slow units.
	bool in_palisade(Vec p) const {
		return parameters[1] == 3 && std::abs(p.y - gate_y) > parameters[11] &&
				std::abs((p.x - wall) - parameters[12]) < parameters[13];
	}
	bool plain_port() const { return parameters[0] == 3 && parameters[1] == 0 && count == 1; }
	bool plain_ford() const { return parameters[0] == 2 && parameters[1] == 0 && count == 2; }
	bool braided_ford() const { return river() && parameters[0] == 2 && count == 4; }
	bool coastal_river() const { return river() && parameters[0] == 3 && count == 3; }
	int64_t primary_gate() const { return int64_t(parameters[2]); }
	bool active() const { return count > 0; }
	double speed(Vec p) const {
		// Battlefront.speed = terrain * layout, separate from the formation speed.
		const double dy = std::abs(double(p.y) - double(band.get_center().y));
		double terrain = 1.0;
		if (parameters[0] == 1 && p.x > 1120 && dy > 180) terrain = parameters[3];
		if (parameters[0] == 2 && std::abs(double(p.x) - 1300) < 83 && dy > 80) terrain = parameters[4];
		if (parameters[0] == 3 && p.x > 1150 && p.y > band.position.y + band.size.y * 0.73) terrain = parameters[5];
		const double x = p.x - wall;
		const bool away = std::abs(p.y - gate_y) > parameters[11];
		if (parameters[1] == 1 && x > 40 && x < parameters[6]) return terrain * parameters[7];
		if (parameters[1] == 2 && x > parameters[8] && x < parameters[9] && away) return terrain * parameters[10];
		if (in_palisade(p))
			return terrain * parameters[14];
		return terrain;
	}

	Vec dry(Vec p, double r) const {
		if (!wet(p, r)) return p;
		std::array<real_t, maximum * 2 + 1> xs{}, ys{};
		xs[0] = p.x;
		ys[0] = p.y;
		int n = 1;
		for (int i = 0; i < count; ++i) {
			const auto box = areas[i].grow(real_t(r + clearance));
			xs[n] = box.position.x;
			ys[n++] = box.position.y;
			xs[n] = box.get_end().x;
			ys[n++] = box.get_end().y;
		}
		auto best = p;
		double cost = siege_shadow::inf;
		for (int i = 0; i < n; ++i) {
			for (int j = 0; j < n; ++j) {
				const Vec next(xs[i], ys[j]);
				const double d = p.distance_squared_to(next);
				if (d >= cost || !inside(next) || wet(next, r)) continue;
				cost = d;
				best = next;
			}
		}
		return best;
	}

	bool blocked(Vec a, Vec b, double r) const { return count && entry(a, b, r) >= 0; }

	Vec step(Vec a, Vec b, double r) const {
		if (!count) return b;
		const auto start = dry(a, r);
		const double t = entry(start, b, r);
		if (t < 0) return b;
		const double distance = start.distance_to(b);
		return distance <= clearance ? start : start.lerp(b, real_t(std::max(0.0, t - clearance / distance)));
	}

	Vec goal(Vec a, Vec b, double r) const {
		if (!blocked(a, b, r)) return b;
		if (wet(a, r)) return dry(a, r);
		const auto end = dry(b, r);
		if (!blocked(a, end, r)) return end;
		// Dijkstra over the same visible corners; ties keep the earlier node.
		std::array<Vec, capacity> nodes{};
		nodes[0] = a;
		nodes[1] = end;
		int n = 2;
		for (int i = 0; i < count; ++i) {
			const auto bank = areas[i].grow(real_t(r + clearance * 4));
			const auto lo = bank.position, hi = bank.get_end();
			for (auto v : {lo, Vec(hi.x, lo.y), Vec(lo.x, hi.y), hi})
				if (inside(v) && !wet(v, r)) nodes[n++] = v;
		}
		std::array<int, capacity> first{};
		std::array<bool, capacity> seen{};
		std::array<double, capacity> distance;
		distance.fill(siege_shadow::inf);
		distance[0] = 0;
		for (int pass = 0; pass < n; ++pass) {
			int current = -1;
			double lowest = siege_shadow::inf;
			for (int i = 0; i < n; ++i) {
				if (!seen[i] && distance[i] < lowest) {
					lowest = distance[i];
					current = i;
				}
			}
			if (current < 0) break;
			if (current == 1) return nodes[first[1]];
			seen[current] = true;
			for (int i = 1; i < n; ++i) {
				if (seen[i]) continue;
				const double cost = lowest + nodes[current].distance_to(nodes[i]);
				if (cost >= distance[i] || blocked(nodes[current], nodes[i], r)) continue;
				distance[i] = cost;
				first[i] = current == 0 ? i : first[current];
			}
		}
		return a;
	}
};

// SquadAI._stalled counts elapsed decision ticks, not simulation calls.
// Progress around a bank only counts if that same corner hasn't already
// been approached from as close, so oscillating orders still time out.
struct BattleTravelProgress {
	using Vec = godot::Vector2;
	Vec waypoint;
	std::array<Vec, 8> corners{};
	std::array<double, 8> remaining{};
	size_t count = 0;
	double best = siege_shadow::inf;
	int64_t ticks = 0;

	bool stalled(Vec anchor, Vec previous, Vec goal, int64_t elapsed, bool engaged, int64_t patience = 135) {
		const double distance = anchor.distance_to(goal);
		if (distance < best - 6 || engaged) {
			best = std::min(distance, best);
			ticks = 0;
			count = 0;
			return false;
		}
		if (!waypoint.is_equal_approx(goal) && !waypoint.is_equal_approx(previous)) {
			size_t index = 0;
			while (index < count && corners[index] != waypoint) ++index;
			if (index == count && count < corners.size()) {
				corners[index] = waypoint;
				remaining[index] = previous.distance_to(waypoint);
				++count;
			}
			const double leg = anchor.distance_to(waypoint);
			if (index < count && leg <= remaining[index] - 6) {
				remaining[index] = leg;
				ticks = 0;
				return false;
			}
		}
		ticks += elapsed;
		return ticks >= patience;
	}
};

} // namespace blackday
