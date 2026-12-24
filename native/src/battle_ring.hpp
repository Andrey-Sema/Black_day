#pragma once
#include "battle_state.hpp"
#include "siege_geometry.hpp"

namespace blackday::curtain {
using siege_shadow::Map;
using siege_shadow::Segment;
using siege_shadow::V;
using siege_shadow::Rect;
using siege_shadow::vec;
using siege_shadow::rect;

// SiegeFortress.segment: front, north, west, south, each in authored order.
// Every wall the defenders built is a run of its own, from FIELD on.
enum Run : int { EAST, NORTH, WEST, SOUTH, FIELD };
inline Run run(const Map &map, size_t i) {
	const auto ring = map.pieces();
	if (i >= ring) return Run(FIELD + int((i - ring) / 2));
	if (i < map.front.size()) return EAST;
	i -= map.front.size();
	if (i < map.top.size()) return NORTH;
	return i - map.top.size() < map.back.size() ? WEST : SOUTH;
}

inline Segment &segment(Map &map, size_t i) {
	for (auto *row : {&map.front, &map.top, &map.back}) {
		if (i < row->size()) return (*row)[i];
		i -= row->size();
	}
	return map.bottom[i];
}

inline const std::vector<Segment> &row(const Map &map, Run side) {
	switch (side) {
		case NORTH: return map.top;
		case WEST: return map.back;
		case SOUTH: return map.bottom;
		default: return map.front;
	}
}
// The index of a wall's first module among all sections.
inline size_t base(const Map &map, Run side) {
	switch (side) {
		case NORTH: return map.front.size();
		case WEST: return map.front.size() + map.top.size();
		case SOUTH: return map.front.size() + map.top.size() + map.back.size();
		default: return 0;
	}
}

inline V outward(const Map &map, Run side) {
	if (side >= FIELD) return map.field[size_t(side - FIELD) * 2].outward;
	switch (side) {
		case EAST: return V(1, 0);
		case NORTH: return V(0, -1);
		case WEST: return V(-1, 0);
		case SOUTH: return V(0, 1);
		default: break;
	}
	return V();
}

// The wall a lane's column comes at; a squad without a lane belongs to the front.
inline Run lane_run(const Map &map, int64_t lane) { return lane >= 0 ? run(map, size_t(lane)) : EAST; }
inline bool across(Run side) { return side == NORTH || side == SOUTH; }
// How far out along the normal of that wall a point lies.
inline double depth(Run side, V p) {
	switch (side) {
		case WEST: return -double(p.x);
		case NORTH: return -double(p.y);
		case SOUTH: return p.y;
		default: return p.x;
	}
}
// The wall that a body outside the castle stands before.
inline Run facing(const Map &map, V p) {
	if (map.west && p.x < map.rear) return WEST;
	const int beside = map.sides ? map.beside(p) : 0;
	return beside < 0 ? NORTH : beside > 0 ? SOUTH : EAST;
}

inline bool outside(const Map &map, V p) {
	return map.west && map.outside(p);
}

// The eastern gate corridor accepts an outside endpoint aligned to its real
// open aperture. No breach, other ring side or closed-gate waiting is inferred.
inline bool east_crossing(const Map &map, V from, V to, double radius) {
	if (outside(map,from) || outside(map,to) || !map.bounds.has_point(to)) return false;
	const bool leaving = from.x < map.x && to.x >= map.x+map.half+radius+4;
	const bool entering = from.x >= map.x+map.half+radius && to.x <= map.x-map.half-radius-4;
	if (!leaving && !entering) return false;
	const double y = leaving ? to.y : from.y;
	// Through an open gate or a breach (a fallen section is open across its whole band).
	const auto &gate = map.at(y);
	return (gate.gate || !gate.standing) && gate.admits(map.opening,y,radius) &&
			!map.detour(from,map.goal(from,to,radius),radius).is_equal_approx(from);
}

// An eastward assault order can wait inside the actual gate; unlike
// a Move, it does not require the passage to be open at intake.
inline bool east_advance(const Map &map, V from, V to, double radius) {
	if (outside(map,from) || outside(map,to) || !map.bounds.has_point(to) ||
			from.x >= map.x || to.x < map.x+map.half+radius+4) return false;
	const auto &gate = map.at(to.y);
	const auto band = gate.band(map.opening);
	return gate.gate && gate.standing && to.y >= band.x+radius && to.y <= band.y-radius;
}

inline bool west_crossing(const Map &map, V from, V to, double radius) {
	if (!map.west || map.back.empty() || !map.bounds.has_point(to) ||
			from.x >= map.x || to.x >= map.x || (from.x >= map.rear && outside(map,from)) ||
			(to.x >= map.rear && outside(map,to))) return false;
	const bool leaving = from.x >= map.rear && to.x <= map.rear-map.half-radius-4;
	const bool entering = from.x <= map.rear-map.half-radius && to.x >= map.rear+map.half+radius+4;
	if (!leaving && !entering) return false;
	const double y = leaving ? to.y : from.y;
	const auto row = size_t(siege_shadow::clip(std::floor((y-map.back.front().lo)/map.span),0,double(map.back.size()-1)));
	const auto &gate = map.back[row];
	const auto room = gate.gap(map.opening)-radius;
	return gate.gate && gate.standing && gate.open && room > 0 &&
			std::abs(y-gate.middle()) <= room &&
			!map.detour(from,map.goal(from,to,radius),radius).is_equal_approx(from);
}

inline bool gate_crossing(const Map &map, V from, V to, double radius) {
	return east_crossing(map,from,to,radius) || west_crossing(map,from,to,radius);
}

// A garrison's deck and half the thickness of its walk; the ground a body of the given
// clearance climbs from and lands on, always on the castle's side of the wall.
inline double deck(const Map &map, int64_t section) {
	return size_t(section) < map.pieces() ? map.height : map.field_height;
}
inline double half(const Map &map, int64_t section) {
	return size_t(section) < map.pieces() ? map.half : map.field_half;
}
inline V inner_foot(const Map &map, const BattleSection &s, double clearance) {
	const auto side = run(map, size_t(s.key.id));
	auto point = s.center - outward(map, side) * real_t(half(map, s.key.id) + s.deep + clearance);
	if (side == WEST) point.x = real_t(map.rear + map.half + clearance);
	if (side >= FIELD || map.top.empty()) return point;
	// SiegeFortress.foot: at a corner of the castle, clear of the wall that meets this one.
	point.x = real_t(siege_shadow::clip(point.x, map.rear + map.half + clearance, map.x - map.half - clearance));
	const auto &high = map.side_at(point.x, true), &low = map.side_at(point.x, false);
	const auto ground = vec(high.line + map.half + high.deep, low.line - map.half - low.deep);
	point.y = real_t(siege_shadow::clip(point.y, ground.x + clearance, ground.y - clearance));
	return point;
}
// Posted before the castle a squad is seen and counted like one on open ground.
inline bool on_ring(const Map &map, int64_t section) {
	return section >= 0 && size_t(section) < map.pieces();
}

// A tower of the castle takes the whole walk of this module: nobody can be posted there.
constexpr double CLOSED = -999;
inline bool bare(const Map &map, size_t id) {
	// Its corner towers stand on the ends of the front wall (SiegeFortress.reshape).
	if (id < map.front.size()) return !map.seats.empty() && (id == 0 || id + 1 == map.front.size());
	return id < map.pieces() && !map.seats.empty() &&
			map.seats[(id - map.front.size()) * 4] == CLOSED;
}
// The tower stands at the parapet, the garrison, if any, behind it: no ladder reaches the walk
// (CastleShape.behind_a_tower).
inline bool closed(const Map &map, size_t id) {
	if (id < map.front.size() || id >= map.pieces() || map.seats.empty()) return false;
	const size_t first = (id - map.front.size()) * 4;
	for (size_t i = first; i < first + 4; ++i) if (map.seats[i] >= 0) return false;
	return true;
}

inline Rect area(const Map &map, const BattleSection &s) {
	const double lo = s.band.x, length = double(s.band.y) - lo;
	if (s.horizontal) return rect(lo, s.center.y - map.half - (s.center.y > map.y_middle() ? s.deep : 0),
			length, 2 * map.half + s.deep);
	return rect(s.center.x - map.half, lo, 2 * map.half + s.deep, length);
}

inline V slot(const Map &map, const BattleSection &s, int index) {
	const auto side = run(map, size_t(s.key.id));
	const double along = s.band.x + (double(s.band.y) - s.band.x) * (0.25 + 0.5 * (index % 2));
	const double offset = half(map, s.key.id) * (0.5 - index / 2);
	if (side == EAST) return vec(map.x + offset, along);
	if (side < FIELD && !map.seats.empty()) {
		// Four a module, px outside the line of its run; then as many, px along the module.
		const size_t place = (size_t(s.key.id) - map.front.size()) * 4 + size_t(index);
		const double out = map.seats[place];
		const double along_wall = s.band.x + map.seats[map.seats.size() / 2 + place];
		if (side == WEST) return vec(map.rear - out, along_wall);
		return vec(along_wall, side == NORTH ? map.north - out : map.south + out);
	}
	const auto tangent = s.horizontal ? V(1, 0) : V(0, 1);
	return s.center + tangent * real_t(along - (double(s.band.x) + s.band.y) * 0.5) + outward(map, side) * real_t(offset);
}

inline bool corner_overlap(const Map &map, const BattleSection &a, const BattleSection &b) {
	if (run(map, size_t(a.key.id)) == run(map, size_t(b.key.id))) return false;
	for (int i = 0; i < 4; ++i)
		for (int j = 0; j < 4; ++j)
			if (slot(map, a, i).distance_squared_to(slot(map, b, j)) < 30 * 30) return true;
	return false;
}
} // namespace blackday::curtain
