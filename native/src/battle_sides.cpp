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
			const auto in = siege_shadow::vec(s.line + pad,s.middle()), out = siege_shadow::vec(s.line - pad,s.middle());
			if (s.open && (!map.available(in,body) || !map.available(out,body) || map.first_contact(in,out,body) < 1)) continue;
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
	return away || front_way(geometry,body) || back_way(geometry,body) || sally_breach(geometry,to,body);
}

// Whether that squad, told to come home from the eastern field, stands before the shut gate with
// no other way in: it keeps its order until somebody opens.
bool NativeSiegeSession::Core::awaits_gate(size_t i) const {
	const auto &s = w.squads[i];
	const auto &o = orders[i];
	if (!defense.commanded || !map.sides || s.team != 0 || s.anchor.x < map.x || o.destination.x >= map.x ||
			curtain::outside(map,o.destination)) return BD_NO;
	const double body = w.actors[size_t(s.members.front().id-1)].radius;
	const auto post = vec(map.x + map.half + body + 24,gate_height(map,o.destination.y));
	if (s.anchor.distance_squared_to(post) > 40 * 40 || front_way(map,body) || back_way(map,body)) return BD_NO;
	const double middle = (map.x + map.rear) * 0.5;
	const auto yard = map.yard();
	return !sally_breach(map,vec(middle,yard.position.y - SALLY_BERTH),body) &&
			!sally_breach(map,vec(middle,double(yard.get_end().y) + SALLY_BERTH),body);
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
