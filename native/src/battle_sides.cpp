#include "battle_ring.hpp"
#include "battle_structures.hpp"
#include "native_siege_session.h"

namespace blackday {
using siege_shadow::vec;
using Vec = godot::Vector2;
using M = BattleMachine;

namespace {
bool whole(double v, double lo, double hi) { return v >= lo && v <= hi && v == std::floor(v); }
// Squads and engines that go round the castle keep this far off its outermost masonry, out of
// most of its archers' reach.
constexpr double BERTH = 330;
constexpr double SALLY_BERTH = 90;
// Past the end of the eastern curtain one can get to the side field
// without crossing that curtain. Do not treat the whole eastern field as a corner.
int east_corner(const siege_shadow::Map &map, Vec point, double body) {
	if (point.x < map.x || !map.past_front(point.y,body)) return 0;
	return point.y < map.y_middle() ? -1 : 1;
}
// An open gate or a fallen module of the side wall that this field lies before.
bool sally_breach(const siege_shadow::Map &map, godot::Vector2 beside, double body) {
	const int side = map.beside(beside);
	const int field = side ? side : east_corner(map,beside,body);
	if (!field) return BD_NO;
	const auto &row = field < 0 ? map.top : map.bottom;
	return std::any_of(row.begin(),row.end(),[&](const auto &s) { return s.open && s.gap(map.opening) > body; });
}
// An open gate or a breach of the front wall, wide enough for that body.
bool front_way(const siege_shadow::Map &map, double body) {
	return std::any_of(map.front.begin(),map.front.end(),[&](const auto &s) {
		const auto band = s.band(map.opening);
		return s.open && double(band.y) - band.x > 2 * body;
	});
}
bool back_way(const siege_shadow::Map &map, double body) {
	return std::any_of(map.back.begin(),map.back.end(),[&](const auto &s) { return s.open && s.gap(map.opening) > body; });
}
// A side passage must be wide enough, have standing ground on both sides and
// a clear perpendicular corridor. A lowered grate is already encoded as !open.
struct SidePassage {
	int side;
	Vec inner, outer, road;
};

std::optional<SidePassage> side_passage(const siege_shadow::Map &map, Vec from, Vec goal, double body, int field = 0) {
	std::optional<SidePassage> best;
	double score = siege_shadow::inf;
	for (int side : {-1,1}) for (const auto &door : side < 0 ? map.top : map.bottom) {
		if ((field && field != side) || !door.open || door.gap(map.opening) <= body) continue;
		const auto inner = vec(door.middle(),door.line - side*(map.half + door.deep + body + 4));
		const auto outer = vec(door.middle(),door.line + side*(map.half + body + 4));
		if (!map.available(inner,body) || !map.available(outer,body) ||
				map.first_contact(inner,outer,body) < 1) continue;
		const auto road = vec(door.middle(),map.road(side));
		const bool entering = from.x >= map.x || curtain::outside(map,from);
		const auto cost = entering ? siege_shadow::dist(from,outer) + siege_shadow::dist(inner,goal) :
				siege_shadow::dist(from,inner) + siege_shadow::dist(outer,goal);
		if (cost < score) {
			score = cost;
			best = SidePassage{side,inner,outer,road};
		}
	}
	return best;
}

// The four roads are derived from the actual ring, swollen modules,
// bastions and nearby turret grounds. A corner may be wider than the
// straight curtain on a particular fortress; finish the perpendicular
// leg before turning along its other face. Distant field works still
// use Map::detour rather than expanding this rectangle indefinitely.
struct PerimeterRoad {
	double west, east, north, south;
};

PerimeterRoad perimeter_road(const siege_shadow::Map &map, double body) {
	double west = map.rear-map.half, east = map.x+map.half;
	double north = map.north-map.half, south = map.south+map.half;
	const auto include = [&](const godot::Rect2 &box) {
		west = std::min(west,double(box.position.x));
		east = std::max(east,double(box.get_end().x));
		north = std::min(north,double(box.position.y));
		south = std::max(south,double(box.get_end().y));
	};
	for (const auto &box : map.ring) include(box);
	for (const auto &box : map.bastions) include(box);
	const auto edge = siege_shadow::rect(west,north,east-west,south-north).grow(real_t(SALLY_BERTH));
	for (const auto &box : map.solids) if (edge.intersects(box)) include(box);
	const auto margin = std::max(30.0,body+8);
	return {
		std::max(west-SALLY_BERTH,double(map.bounds.position.x)+margin),
		std::min(east+SALLY_BERTH,double(map.bounds.get_end().x)-margin),
		std::max(std::min(north-SALLY_BERTH,map.road(-1)-body-8),double(map.bounds.position.y)+margin),
		std::min(std::max(south+SALLY_BERTH,map.road(1)+body+8),double(map.bounds.get_end().y)-margin)
	};
}

enum class RoadFace { NORTH, EAST, SOUTH, WEST, NONE };

RoadFace road_face(const siege_shadow::Map &map, Vec at) {
	if (at.x >= map.x) return RoadFace::EAST;
	if (at.x < map.rear) return RoadFace::WEST;
	const int field = map.beside(at);
	return field < 0 ? RoadFace::NORTH : field > 0 ? RoadFace::SOUTH : RoadFace::NONE;
}

bool clear_leg(const siege_shadow::Map &map, Vec from, Vec goal, double body) {
	return map.available(goal,body) && map.step(from,goal,body).is_equal_approx(goal) &&
			map.detour(from,goal,body).is_equal_approx(goal);
}

// Once a returning squad reaches a fallen rear module, cross that actual
// opening before reconsidering another one. Map::goal's legacy rear scoring
// can change its mind when the first entry becomes an exit, or keep offering
// the entry of a swollen module because it is far from the nominal rear.
std::optional<Vec> rear_breach_exit(const siege_shadow::Map &map, Vec from, Vec goal, double body) {
	const auto pad = map.half + body + 4;
	if (from.x >= map.rear + pad || goal.x <= map.rear || map.beside(from)) return std::nullopt;
	if (from.x >= map.rear && clear_leg(map,from,goal,body)) return std::nullopt;
	for (const auto &gap : map.back) {
		if (!gap.open || gap.standing || !gap.admits(map.opening,from.y,0)) continue;
		const auto inside = vec(gap.line + gap.deep + pad,gap.middle());
		if (from.x < gap.line - pad - 6 || from.x >= inside.x - 2 || goal.x < inside.x) continue;
		if (clear_leg(map,from,inside,body)) return inside;
	}
	return std::nullopt;
}

// The taut corner chooser may alternate between two different corners
// of a swollen inner curtain after a squad rallies close to it. When the
// chosen door cannot be approached directly, first align along a clear
// tangent on the courtyard side. Retreat to the actual deepest intervening
// module if necessary; every leg is still subject to the normal collision.
std::optional<Vec> inner_side_approach(const siege_shadow::Map &map, const SidePassage &door, Vec from, double body) {
	if (clear_leg(map,from,door.inner,body)) return std::nullopt;
	auto aligned = vec(door.inner.x,from.y);
	if (clear_leg(map,from,aligned,body) && clear_leg(map,aligned,door.inner,body)) return aligned;
	const double left = std::min(double(from.x),double(door.inner.x))-body;
	const double right = std::max(double(from.x),double(door.inner.x))+body;
	double safe_y = from.y;
	for (const auto &part : door.side < 0 ? map.top : map.bottom) {
		if (part.hi < left || part.lo > right) continue;
		const auto edge = part.line - door.side*(map.half + part.deep + body + 8);
		safe_y = door.side < 0 ? std::max(safe_y,edge) : std::min(safe_y,edge);
	}
	const auto retreat = vec(from.x,safe_y);
	aligned = vec(door.inner.x,safe_y);
	if (siege_shadow::dist(from,retreat) > 1 && clear_leg(map,from,retreat,body) &&
			clear_leg(map,retreat,aligned,body) && clear_leg(map,aligned,door.inner,body)) return retreat;
	return std::nullopt;
}

// Outside-to-outside travel is independent of whether another gate opens
// during the walk. On the same field keep the old direct way when clear;
// otherwise use a bounded number of perpendicular road legs. The existing
// world geometry still clamps every actual step and detours round works.
std::optional<Vec> perimeter_way(const siege_shadow::Map &map, Vec from, Vec goal, double body) {
	using Face = RoadFace;
	const auto here = road_face(map,from), there = road_face(map,goal);
	if (here == Face::NONE || there == Face::NONE) return std::nullopt;
	if (here == there && clear_leg(map,from,goal,body)) return std::nullopt;
	const auto road = perimeter_road(map,body);
	auto turn = there;
	// Preserve the established western detour between the two side fields.
	// Across east/west, use the nearer of the two end roads.
	if ((here == Face::NORTH && there == Face::SOUTH) || (here == Face::SOUTH && there == Face::NORTH))
		turn = Face::WEST;
	else if ((here == Face::EAST && there == Face::WEST) || (here == Face::WEST && there == Face::EAST))
		turn = from.y < map.y_middle() ? Face::NORTH : Face::SOUTH;
	constexpr double REACHED = 2;
	if (here == Face::NORTH || here == Face::SOUTH) {
		const int normal = here == Face::NORTH ? -1 : 1;
		const double road_y = normal < 0 ? road.north : road.south;
		if ((from.y-road_y)*normal < -REACHED) return vec(from.x,road_y);
		if (here == there)
			return std::abs(goal.x-from.x) > REACHED ? vec(goal.x,road_y) : goal;
		return vec(turn == Face::WEST ? road.west : road.east,road_y);
	}
	const int normal = here == Face::WEST ? -1 : 1;
	const double road_x = normal < 0 ? road.west : road.east;
	if (here == there) {
		if ((from.x-road_x)*normal < -REACHED) return vec(road_x,from.y);
		return std::abs(goal.y-from.y) > REACHED ? vec(road_x,goal.y) : goal;
	}
	const int bend = turn == Face::NORTH ? -1 : 1;
	const double road_y = bend < 0 ? road.north : road.south;
	// Once on the end road, its entire horizontal leg is free of the
	// castle. Do not demand the old west/east x again after every step
	// towards the new field: that would oscillate at the corner.
	if ((from.y-road_y)*bend >= -REACHED)
		return vec(turn == there ? goal.x : (normal < 0 ? road.east : road.west),road_y);
	if ((from.x-road_x)*normal < -REACHED) return vec(road_x,from.y);
	return vec(road_x,road_y);
}

bool abroad(const siege_shadow::Map &map, Vec p) {
	return p.x >= map.x || curtain::outside(map,p);
}

// Clear the side doorway along its normal before making a turn along the
// outside. This also covers the instant when the anchor is already classified
// as outside but some members are still following in the aperture.
std::optional<Vec> clear_side_door(const siege_shadow::Map &map, Vec from, Vec goal, double body) {
	for (int side : {-1,1}) for (const auto &door : side < 0 ? map.top : map.bottom) {
		if (!door.open || !door.admits(map.opening,from.x,body)) continue;
		const auto distance = (from.y - door.line) * side;
		const auto clear = map.half + body + 24;
		if (distance < 0 || distance >= clear - 2) continue;
		// A final position in the same field close to the wall does not need a
		// longer detour; only a march round the corner or down the curtain.
		if (map.beside(goal) == side && ((goal.y - door.line)*side < clear || std::abs(goal.x - from.x) < 90)) continue;
		return vec(door.middle(),door.line + side*clear);
	}
	return std::nullopt;
}

// The front gate nearest to that height of the field, for those who wait before a shut one.
double gate_height(const siege_shadow::Map &map, double y) {
	double best = siege_shadow::inf, at = y;
	for (const auto &s : map.front)
		if (s.gate && s.standing && std::abs(s.middle() - y) < best) {
			best = std::abs(s.middle() - y);
			at = s.middle();
		}
	return at;
}
// For a homeward order with every entrance shut, pick the gate on the
// field where the squad actually stands, not a gate on the opposite side.
std::optional<Vec> return_post(const siege_shadow::Map &map, Vec from, Vec home, double body) {
	const auto pad = map.half + body + 24;
	if (from.x >= map.x)
		return vec(map.x + pad,gate_height(map,home.y));
	const int side = map.beside(from);
	const auto &row = side < 0 ? map.top : side > 0 ? map.bottom : map.back;
	std::optional<Vec> best;
	double score = siege_shadow::inf;
	for (const auto &door : row) {
		if (!door.gate || !door.standing) continue;
		const auto point = side ? vec(door.middle(),door.line + side*pad) : vec(door.line - pad,door.middle());
		const auto cost = siege_shadow::dist(from,point);
		if (cost < score && map.available(point,body)) {
			score = cost;
			best = point;
		}
	}
	return best;
}
constexpr double RALLY = 160;
constexpr double FAR_SIDE = 60; // the price of the way round the castle
constexpr double CONTACT = 40; // a man this near the masonry is at the wall
} // namespace

// [first wave, every so many, the director's period, ticks an order stands, share of the
// present price another side must beat, changes per column, catapults and rams per column, the
// percent of the foot soldiers that wait for the ram, ticks they wait at most, squads each of two
// columns must afford for both walls to be attacked at once (0: never)].
bool NativeSiegeSession::side_fronts(int64_t generation, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || c.defense.raid || c.defense.sides.enabled) return BD_NO;
	return c.configure_sides(data);
}

bool NativeSiegeSession::Core::configure_sides(const F &data) {
	if (data.size() != 11 || !map.west || map.top.empty() || !whole(data[0],1,20) || !whole(data[1],1,20) ||
			!whole(data[2],1,1000) || !whole(data[3],0,10000) || !(data[4] > 0 && data[4] <= 1) || !whole(data[5],0,10) ||
			!whole(data[6],0,2) || !whole(data[7],0,2) || !whole(data[8],0,100) || !whole(data[9],0,10000) ||
			!whole(data[10],0,12)) return BD_NO;
	defense.sides = {true,int64_t(data[0]),int64_t(data[1]),int64_t(data[2]),int64_t(data[3]),int64_t(data[5]),
			int64_t(data[6]),int64_t(data[7]),data[4],int64_t(data[8]),int64_t(data[9]),int64_t(data[10]),{}};
	map.sides = true;
	return true;
}

Vec NativeSiegeSession::Core::hold_point(Vec from) const {
	return curtain::across(curtain::facing(map,from)) ? keep : vec(line,from.y);
}

// Between the northern and the southern field a column marches round the western corners,
// clear of the walls. Once on its own side it goes straight to its goal.
Vec NativeSiegeSession::Core::flank_way(Vec from, int wall, Vec goal) const {
	const auto side = curtain::Run(wall);
	if (curtain::facing(map,from) == side) return goal;
	const auto yard = map.yard();
	double west = map.rear - map.half;
	for (const auto &box : map.bastions) west = std::min(west,double(box.position.x));
	west = std::max(west - BERTH,double(map.bounds.position.x) + 30);
	const double north = yard.position.y - BERTH, south = double(yard.get_end().y) + BERTH;
	const double rim = side == curtain::NORTH ? north : south;
	if (side == curtain::NORTH ? from.y <= rim + 16 : from.y >= rim - 16)
		return vec(std::max(double(goal.x),map.rear + map.half + 20),rim);
	if (from.x <= west + 16) return vec(west,rim);
	return vec(west,from.y < map.y_middle() ? north : south);
}

// The garrison's way when it begins or ends before the front wall, or when only that wall has a
// way through: straight over the eastern field, by the open gate, or round a corner tower,
// clear of the walls. No value: the way lies wholly on the other sides (sally_way).
std::optional<Vec> NativeSiegeSession::Core::east_way(Vec from, Vec goal, double body) const {
	const bool east = from.x >= map.x, far = goal.x >= map.x;
	const int here = map.beside(from), there = map.beside(goal);
	const bool inside = !east && from.x >= map.rear && !here, home = !far && goal.x >= map.rear && !there;
	const bool front = front_way(map,body), back = map.west && back_way(map,body);
	if (inside && home) return goal;
	if (!east && !far) {
		if (!inside && !home) return std::nullopt;
		if (!front || ((here || there) && sally_breach(map,here ? from : goal,body))) return std::nullopt;
		// With both walls open, round the nearer end of the castle. Both places count: judged by
		// one of them alone the choice turned over halfway along the wall.
		if (back && (!(here || there) || double(from.x) + goal.x < map.x + map.rear)) return std::nullopt;
	}
	const double corner = map.x + map.half + SALLY_BERTH, strip = map.half + body + 4;
	const double north = map.road(-1), south = map.road(1);
	const int from_wing = east_corner(map,from,body), to_wing = east_corner(map,goal,body);
	const auto rim = [&](int side) { return side < 0 ? north : south; };
	const auto beyond = [&](int side) { return side < 0 ? from.y <= north + 8 : from.y >= south - 8; };
	const int nearer = from.y < map.y_middle() ? -1 : 1;
	if (inside && far) {
		// First get through that side wall, then take the existing road around the corner.
		if (!front && to_wing && sally_breach(map,goal,body))
			return vec((map.x + map.rear) * 0.5,rim(to_wing));
		return goal;
	}
	if (inside) return vec(corner,rim(there ? there : nearer));
	if (east) {
		// Level with the end of the wall: off its line before turning along it.
		const bool lip = from.x < map.x + strip && (from.y < map.north - strip || from.y > map.south + strip);
		if (far) {
			// Along the wall a squad keeps clear of the gate towers: out, along, and in again.
			const double rise = std::abs(double(goal.y) - from.y);
			const bool level = goal.y > map.north - strip && goal.y < map.south + strip;
			if ((lip && level) || (from.x < corner - 4 && rise > 200 && rise > std::abs(double(goal.x) - from.x)))
				return vec(corner,from.y);
			return goal.x < corner - 4 && rise > 200 ? vec(corner,goal.y) : goal;
		}
		if (home && front) return lip ? vec(corner,from.y) : goal;
		int side = there ? there : nearer;
		if (home) {
			if (from_wing && sally_breach(map,from,body)) side = from_wing;
			else if (sally_breach(map,vec((map.x + map.rear) * 0.5,north),body)) side = -1;
			else if (sally_breach(map,vec((map.x + map.rear) * 0.5,south),body)) side = 1;
			else if (!back) return vec(map.x + map.half + body + 24,gate_height(map,goal.y));
		}
		if (!beyond(side)) return vec(corner,rim(side));
		return there ? goal : vec(map.x - strip - 30,rim(side));
	}
	if (here) {
		// Clear the side arch before turning east. Until then the masonry needs an
		// exit point on the side field itself, not one beyond the end of the curtain.
		if (far && to_wing == here && !beyond(here))
			return vec(from.x,rim(here));
		return vec(corner,rim(here));
	}
	// From the western field round one of the far corners.
	double west = map.rear - map.half;
	for (const auto &box : map.bastions) west = std::min(west,double(box.position.x));
	west = std::max(west - SALLY_BERTH,double(map.bounds.position.x) + 30);
	return beyond(nearer) ? vec(corner,rim(nearer)) : vec(std::min(west,double(from.x)),rim(nearer));
}

// The garrison's way to the field north or south of the castle and back: the open gate of that
// wall or a breach in it, which the map finds itself. Past the eastern corner the line of the
// front wall goes on, so when that wall is shut a squad leaves by an open western gate and
// rides round the corner tower.
Vec NativeSiegeSession::Core::sally_way(Vec from, Vec goal, double body) const {
	const bool away = abroad(map,from), out = abroad(map,goal);
	if (!out) if (const auto exit = rear_breach_exit(map,from,goal,body)) return *exit;
	if (out && away) {
		if (map.beside(from))
			if (const auto clear = clear_side_door(map,from,goal,body)) return *clear;
		if (const auto exterior_leg = perimeter_way(map,from,goal,body)) return *exterior_leg;
	}
	if (away && !out) {
		const int field = map.beside(from);
		if (field) {
			const auto own = side_passage(map,from,goal,body,field);
			// From a corner it is not enough just to be classified as on
			// the correct side. First approach the real door, and only then
			// turn towards the courtyard. Keep trying a nearby usable door
			// even if an enemy opens another wall during the approach.
			if (own && !clear_leg(map,from,own->inner,body) && !clear_leg(map,from,own->outer,body))
				return perimeter_way(map,from,own->road,body).value_or(own->road);
		}
	}
	if (away != out && !front_way(map,body) && !back_way(map,body)) {
		const auto open = side_passage(map,from,goal,body);
		const auto field = away ? from : goal;
		if (!open && away) {
			if (const auto post = return_post(map,from,goal,body)) return *post;
		}
		if (open) {
			if (!away && !clear_leg(map,from,goal,body))
				if (const auto approach = inner_side_approach(map,*open,from,body)) return *approach;
			if (!away && !sally_breach(map,field,body)) return open->road;
			// On another exterior field, approach the selected side road
			// first. At an eastern corner, merely sharing its height with
			// the desired field is not yet a safe approach to the aperture.
			if (away && (!map.beside(from) || !sally_breach(map,field,body)))
				return perimeter_way(map,from,open->road,body).value_or(open->road);
		}
	}
	if (const auto way = east_way(from,goal,body)) return *way;
	const int here = map.beside(from), there = map.beside(goal);
	const bool inside = from.x >= map.rear && !here, home = goal.x >= map.rear && !there;
	if (here ? here == there : (inside && !there)) return goal;
	if ((inside || home) && (here || there) && sally_breach(map,here ? from : goal,body)) return goal;
	double west = map.rear - map.half;
	for (const auto &box : map.bastions) west = std::min(west,double(box.position.x));
	west = std::max(west - SALLY_BERTH,double(map.bounds.position.x) + 30);
	const double north = map.road(-1), south = map.road(1);
	// The way through the western wall that costs the least between a place and that height of
	// the field; a closed gate only when nothing is open.
	const auto passage = [&](double y) {
		const siege_shadow::Segment *door = nullptr;
		double best = siege_shadow::inf;
		for (const auto &s : map.back) {
			if (!s.gate && s.standing) continue;
			// A fallen module in the corner leads into the masonry of the side wall.
			const double pad = map.half + body + 4;
			const auto in = siege_shadow::vec(s.line + pad,s.middle()), outside_anchor = siege_shadow::vec(s.line - pad,s.middle());
			if (s.open && (!map.available(in,body) || !map.available(outside_anchor,body) || map.first_contact(in,outside_anchor,body) < 1)) continue;
			const double cost = std::abs(s.middle() - y) + siege_shadow::dist(from,siege_shadow::vec(s.line,s.middle())) +
					(s.open ? 0 : 1e6);
			if (cost < best) { best = cost; door = &s; }
		}
		return door;
	};
	if (inside) {
		// With every way shut it waits behind the gate of that very wall.
		if (std::none_of(map.back.begin(),map.back.end(),[](const auto &s) { return s.open; }))
			for (const auto &s : there < 0 ? map.top : map.bottom)
				if (s.gate && s.standing)
					return siege_shadow::vec(s.middle(),s.line - there*(map.half + s.deep + body + 24));
		// Out of the open gate, or to wait behind the nearest one until it opens.
		const auto *door = passage(there < 0 ? map.north : map.south);
		if (!door) return goal;
		return siege_shadow::vec(door->line + (door->open ? -1 : 1)*(map.half + body + 24),door->middle());
	}
	// Round the corner tower first: the straight way on would run into it.
	const auto beyond = [&](Vec p) { return p.y < map.north ? -1 : p.y > map.south ? 1 : 0; };
	const int corner = beyond(from);
	if (!here && corner && corner != there && (there || corner != beyond(goal)) && from.x > west + 16)
		return siege_shadow::vec(west,from.y);
	if (!here && !there) {
		// Home: line up with a gate first, its opening is hardly wider than a rider. A breach is
		// wide enough for the map's own way.
		const auto *door = home ? passage(goal.y) : nullptr;
		if (!door || !door->open || !door->gate || !door->standing || from.x >= door->line - map.half - body || std::abs(from.y - door->middle()) <= 4)
			return goal;
		return siege_shadow::vec(door->line - map.half - body - 18,door->middle());
	}
	const double rim = (there ? there : here) < 0 ? north : south;
	if (here) {
		// Out to the corner; from the other field first to this one's.
		const double own = here < 0 ? north : south;
		return siege_shadow::vec(west,own);
	}
	if (there < 0 ? from.y > rim + 16 : from.y < rim - 16) return siege_shadow::vec(west,rim);
	return goal;
}

// Whether a squad of the garrison can get out to that side field, or in from it.
bool NativeSiegeSession::Core::sally_open(const siege_shadow::Map &geometry, Vec beside, double body) const {
	return sally_breach(geometry,beside,body) ||
			std::any_of(geometry.back.begin(),geometry.back.end(),[&](const auto &s) {
				return s.open && s.gap(geometry.opening) > body;
			});
}

// A march of the garrison that begins or ends outside the castle, on whichever side. Out in the
// field a squad goes where it is told; home it comes by any way in, and before shut gates it
// waits (awaits_gate). From the yard it needs a way out that is open now.
bool NativeSiegeSession::Core::sally_march(const siege_shadow::Map &geometry, Vec from, Vec to, double body) const {
	if (!defense.commanded || !geometry.available(to,body)) return BD_NO;
	const bool east = from.x >= geometry.x, far = to.x >= geometry.x;
	if (east && far) return true;
	if (!geometry.west || geometry.top.empty()) return BD_NO;
	const bool out = far || curtain::outside(geometry,to), away = east || curtain::outside(geometry,from);
	if (!out && !away) return BD_NO;
	// A squad in a breach of the western wall, or fighting right before one, holds it: it is not
	// on a sally, whose way round the castle keeps SALLY_BERTH from the wall.
	if (away && !out && !east && !geometry.beside(from)) for (const auto &s : geometry.back)
		if (!s.standing && from.x > s.line - geometry.half - SALLY_BERTH && from.y > s.lo - body && from.y < s.hi + body)
			return BD_NO;
	return away || front_way(geometry,body) || back_way(geometry,body) || sally_breach(geometry,to,body) ||
			side_passage(geometry,from,to,body).has_value();
}

// Preserve a homeward order before any closed gate until an entrance opens.
bool NativeSiegeSession::Core::awaits_gate(size_t i) const {
	const auto &s = w.squads[i];
	const auto &o = orders[i];
	if (!defense.commanded || !map.sides || s.team != 0 || !abroad(map,s.anchor) ||
			abroad(map,o.destination)) return BD_NO;
	const double body = w.actors[size_t(s.members.front().id-1)].radius;
	if (front_way(map,body) || back_way(map,body) ||
			side_passage(map,s.anchor,o.destination,body)) return BD_NO;
	const auto post = return_post(map,s.anchor,o.destination,body);
	return post && s.anchor.distance_squared_to(*post) <= 40 * 40;
}

// Whether a squad of a side column stands back for the column's ram instead of waiting under the
// wall. The first squads of the column go on with the ladder and guard the ram; the others are
// free as soon as the ram is lost, stuck or has broken its module, a ladder stands (move_column
// looks for an entrance first), or the column's patience is over.
bool NativeSiegeSession::Core::awaits_ram(size_t index) const {
	const auto &rule = defense.sides;
	const auto &own = orders[index].wave;
	if (!rule.enabled || !rule.waiting || w.tick - own.arrived >= rule.patience) return BD_NO;
	const auto side = curtain::lane_run(map,own.lane);
	constexpr int64_t STUCK = 6 * 20;
	if (std::none_of(w.machines.begin(),w.machines.end(),[&](const auto &m) {
			return m.action == M::RAM && m.hp > 0 && m.phase < M::SPENT && curtain::lane_run(map,m.target_section) == side &&
					w.sections[size_t(m.target_section)].hp > 0 &&
					!(m.phase == M::APPROACH && m.moved_at && w.tick - m.moved_at > STUCK);
		})) return BD_NO;
	int64_t foot = 0, place = 0;
	for (size_t j = 0; j < w.squads.size(); ++j) {
		const auto &s = w.squads[j];
		if (s.team != 1 || s.members.empty() || s.routed || s.carried_engine > 0 || s.wall_section >= 0 ||
				orders[j].wave.lane != own.lane) continue;
		const auto tags = w.definitions[size_t(w.actors[size_t(s.members.front().id-1)].def_id)].tags;
		if (tags & (BattleEvents::RANGED | BattleEvents::CAVALRY | BattleEvents::FLYER)) continue;
		if (j == index) place = foot;
		++foot;
	}
	return place >= foot - foot * rule.waiting / 100;
}

// The siege director. It gives a side column its wall and its module. Until the column's ladder
// stands or its men are in a fight, it may send the whole of it to a weaker place: further along
// the same wall or round the castle to the other side.
void NativeSiegeSession::Core::direct_sides() {
	auto &rule = defense.sides;
	if (!rule.enabled || w.tick % rule.period) return;
	rule.manned.clear();
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		if (s.team != 0 || s.members.empty() || s.routed) continue;
		const auto post = s.wall_section >= 0 ? s.wall_section : orders[i].mount;
		if (post >= 0 && size_t(post) < w.sections.size()) rule.manned.push_back(post);
	}
	if (!rule.turns) return;
	std::vector<int64_t> lanes;
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		const auto lane = orders[i].wave.lane;
		if (s.team == 1 && !s.members.empty() && !s.routed && curtain::across(curtain::lane_run(map,lane)) &&
				std::find(lanes.begin(),lanes.end(),lane) == lanes.end()) lanes.push_back(lane);
	}
	for (const auto lane : lanes) {
		const auto side = curtain::lane_run(map,lane);
		std::vector<size_t> column;
		bool free = true;
		for (size_t i = 0; i < w.squads.size() && free; ++i) {
			const auto &s = w.squads[i];
			const auto &march = orders[i].wave;
			if (s.team != 1 || s.members.empty() || s.routed || march.lane != lane) continue;
			free = s.wall_section < 0 && march.turned < rule.turns && w.tick - march.ordered >= rule.hold &&
					curtain::facing(map,s.anchor) == side &&
					curtain::depth(side,s.anchor) > curtain::depth(side,w.sections[size_t(lane)].center) + map.half + CONTACT &&
					std::none_of(s.members.begin(),s.members.end(),[&](const auto &key) {
						return w.actors[size_t(key.id-1)].engaged_ticks > 0;
					});
			column.push_back(i);
		}
		for (const auto &m : w.machines)
			free &= m.hp <= 0 || m.target_section != lane || m.phase == M::APPROACH;
		if (!free || column.empty()) continue;
		// A catapult or a ram does not go round the castle: the column that brought it stays on
		// its side, though it may still choose another module there.
		const bool heavy = std::any_of(w.machines.begin(),w.machines.end(),[&](const auto &m) {
			return m.bearers < 0 && m.action != M::CAMP && m.hp > 0 && m.phase < M::SPENT &&
					curtain::lane_run(map,m.target_section) == side;
		});
		const auto other = side == curtain::NORTH ? curtain::SOUTH : curtain::NORTH;
		const auto now = DefensePlan::side_order(defense,w,map,side,lane);
		const auto along = DefensePlan::side_order(defense,w,map,side);
		const auto round = DefensePlan::side_order(defense,w,map,other);
		// Nor does one of a pair: the other wall has its own column.
		const bool twin = std::any_of(lanes.begin(),lanes.end(),[&](int64_t row) { return curtain::lane_run(map,row) == other; });
		const bool turn = !heavy && !twin && round.second + FAR_SIDE < along.second;
		const auto next = turn ? round : along;
		if (next.first < 0 || next.first == lane || now.first < 0 || next.second + (turn ? FAR_SIDE : 0) > now.second * rule.gain) continue;
		const auto &module = w.sections[size_t(next.first)];
		const double rally = module.center.y + curtain::outward(map,turn ? other : side).y * (map.half + RALLY);
		for (const auto i : column) {
			auto &march = orders[i].wave;
			march.lane = next.first;
			march.rally = rally;
			march.ordered = w.tick;
			++march.turned;
		}
		for (auto &m : w.machines) {
			if (m.target_section != lane || m.phase != M::APPROACH) continue;
			m.target_section = next.first;
			m.march_x = rally;
		}
		if (!turn) continue;
		BattleEvents events(w);
		BattleStructures(events).side_turn(next.first);
	}
}

} // namespace blackday
