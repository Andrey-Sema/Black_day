// Shared by the isolated parity observer and the opt-in siege soldier kernel.
// Godot vectors round to float, GDScript scalar math uses double. Keep those boundaries.
#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <limits>
#include <vector>

namespace siege_shadow {
using V = godot::Vector2;
using Rect = godot::Rect2;
// GDScript evaluates the expression as double, then narrows once at the Godot API.
inline V vec(double x, double y) { return V(real_t(x), real_t(y)); }
inline Rect rect(double x, double y, double w, double h) {
	return Rect(real_t(x), real_t(y), real_t(w), real_t(h));
}
using Array = godot::PackedFloat64Array;
using std::abs;
using std::max;
using std::min;
constexpr double inf = std::numeric_limits<double>::infinity();
inline double clip(double x, double lo, double hi) { return x < lo ? lo : (x > hi ? hi : x); }
inline double dist(V p, V q) { return p.distance_to(q); }
inline double side(double x, double line) { return x < line ? -1.0 : 1.0; }
inline double y_at(V a, V b, double x) {
	const double dx = double(b.x) - a.x;
	if (abs(dx) < max(1e-5, 1e-5 * abs(double(b.x)))) return a.y;
	return a.y + (double(b.y) - a.y) * clip((x - a.x) / dx, 0, 1);
}

struct Segment {
	double lo, hi;
	bool standing, gate, open;
	double line; // the wall walk: x of a front or rear module, y of a side one
	double deep = 0; // how much deeper than the curtain the masonry reaches back into the castle
	double middle() const { return (lo + hi) * 0.5; }
	double gap(double opening) const {
		double half = (hi - lo) * 0.5;
		return gate && standing ? min(opening, half) : half;
	}
	V band(double opening) const {
		if (!gate || !standing) return vec(lo, hi);
		return vec(middle() - gap(opening), middle() + gap(opening));
	}
	bool admits(double opening, double y, double radius) const {
		V bounds = band(opening);
		return open && y >= bounds.x + radius && y <= bounds.y - radius;
	}
};

// Only enabled for verified castle turrets. Split their x extents around
// the courtyard, keeping a conservative margin for float-rounded edges.
struct TurretColumns {
	double left = -inf, inner_left = inf, inner_right = -inf, right = inf;
	void rebuild(const std::vector<Rect> &boxes, double middle) {
		left = inner_right = inf;
		right = inner_left = -inf;
		for (const auto &box : boxes) {
			const double lo = box.position.x - 2.0, hi = box.get_end().x + 2.0;
			left = min(left,lo);
			right = max(right,hi);
			if (lo < middle) inner_left = max(inner_left,hi);
			else inner_right = min(inner_right,lo);
		}
	}
	bool clear(double lo, double hi, double pad) const {
		return lo > right + pad || hi < left - pad ||
				(lo > inner_left + pad && hi < inner_right - pad);
	}
};

// A wall-walk module of a wall the defenders built before the castle. They follow the
// castle's own sections, two to a wall, and only the battle owner registers them.
struct FieldModule {
	V outward;
	bool across;
};

struct Map {
	double x, half, height, opening, rear, north, south, span, clearance, detour_margin;
	bool west;
	double field_height = 0, field_half = 0;
	std::vector<FieldModule> field;
	Rect bounds;
	// The band of the field the front wall closes; side walls may swell out of it.
	Rect band;
	bool swollen = false;
	// Somebody walks on the fields north and south of the castle: the attackers' side columns
	// (battle_sides.cpp) or the garrison through the gates of those walls.
	bool sides = false;
	std::vector<Segment> front, back, top, bottom;
	std::vector<Rect> ring, bastions, walls, solids, blocks;
	// The box round every GROUP neighbouring pieces of the ring (rebuild_ring).
	static constexpr size_t GROUP = 8;
	std::vector<Rect> ring_groups;
	// Where the garrison of the ring's modules stands: four places a module, px outside the
	// module's plain line (CastleShape.places). Empty: the plain curtain's two ranks.
	std::vector<double> seats;
	TurretColumns turrets;
	double y_middle() const { return (north + south) * 0.5; }
	bool load(const Array &data);
	void rebuild_ring();
	size_t pieces() const { return front.size() + top.size() + back.size() + bottom.size(); }
	const Segment &at(double y) const {
		double f = (y - band.position.y) / band.size.y;
		return front[size_t(clip(std::floor(f * double(front.size())), 0, double(front.size() - 1)))];
	}
	V walk(V a, V b, double r) const {
		const Segment *first = &at(a.y), *last = first;
		while (first != &front.front() && first[-1].standing)
			--first;
		while (last != &front.back() && last[1].standing)
			++last;
		double w = max(0.0, half - r);
		return vec(clip(b.x, x - w, x + w), clip(b.y, first->lo + r, last->hi - r));
	}
	// The line of the front wall ends at the castle's corners: past them the field is open.
	bool past_front(double y, double r) const {
		return sides && !back.empty() && (y < band.position.y - (half + r) || y > double(band.get_end().y) + half + r);
	}
	V front_step(V a, V b, double r) const {
		double inner = x - (half + r), outer = x + (half + r);
		bool inside = a.x <= inner, outside = a.x >= outer;
		if ((inside && b.x <= inner) || (outside && b.x >= outer)) return b;
		double edge = inside ? inner : outer;
		double y = a.y;
		if (inside || outside) y += (double(b.y) - a.y) * ((edge - a.x) / (double(b.x) - a.x));
		if (past_front(y, r) && past_front(b.y, r)) return b;
		const Segment &s = at(y);
		if (!s.admits(opening, y, r)) {
			if (!inside && !outside) return vec(x + side(a.x, x) * (half + r), a.y);
			return vec(edge, b.y);
		}
		V doorway = s.band(opening);
		return vec(b.x, clip(b.y, doorway.x + r, doorway.y - r));
	}
	V front_goal(V a, V b, double r) const {
		double edge = half + r + 4, dir = side(a.x, x);
		const Segment &current = at(a.y);
		if (abs(a.x - x) < half + r && current.gate && current.standing && current.admits(opening, a.y, r)) {
			if (abs(b.x - x) <= half + r && current.admits(opening, b.y, r)) return b;
			return vec(x + side(b.x, x) * edge, current.middle());
		}
		if (dir == side(b.x, x)) return b;
		double crossing = y_at(a, b, x);
		if (past_front(crossing, r) && (a.x >= x || outside(a)) && (b.x >= x || outside(b))) return b;
		const Segment &direct = at(crossing);
		if (direct.admits(opening, crossing, r)) {
			double offset = dir * (half + r);
			if (!direct.gate || !direct.standing ||
			    (direct.admits(opening, y_at(a, b, x + offset), r) &&
			     direct.admits(opening, y_at(a, b, x - offset), r)))
				return b;
		}
		bool use_back = west && side(a.x, rear) != side(b.x, rear);
		double best = inf;
		const Segment *nearest = nullptr;
		for (const auto &s : use_back ? back : front) {
			V doorway = s.band(opening);
			if (!s.open || (use_back ? s.gap(opening) <= r : double(doorway.y) - doorway.x <= 2 * r)) continue;
			V point = vec(s.line, s.middle());
			double cost = dist(a, point) + dist(point, b);
			if (cost < best) {
				best = cost;
				nearest = &s;
			}
		}
		if (!nearest) return vec(x + dir * (half + r), b.y);
		bool approach = abs(a.x - x) > edge + 6 || !nearest->admits(opening, a.y, r + 4);
		return vec(x + (approach ? dir : -dir) * edge, nearest->middle());
	}

	// Ring slabs are open at a tangent; field works intentionally use closed contact.
	double contact(V a, V b, Rect box) const {
		if (box.has_point(a)) return box.grow(real_t(-clearance)).has_point(b) ? 0 : 1;
		V d = b - a, end = box.get_end();
		double near = 0, far = 1;
		for (int i = 0; i < 2; ++i) {
			double v = d[i], p = a[i];
			if (abs(v) < 1e-5) {
				if (p <= box.position[i] || p >= end[i]) return 1;
				continue;
			}
			double first = (box.position[i] - p) / v, last = (end[i] - p) / v;
			near = max(near, min(first, last));
			far = min(far, max(first, last));
			if (near >= far) return 1;
		}
		return near;
	}
	double first_contact(V a, V b, double r) const {
		if (back.empty() || (min(a.x, b.x) > rear + (half + r) && min(a.y, b.y) > north + (half + r) &&
		                     max(a.y, b.y) < south - (half + r)))
			return 1;
		// Almost every query is one step of one soldier: skip the masonry it cannot come near.
		// Two pixels of slack leave every rounding decision to contact() itself.
		const double pad = abs(r) + clearance + 2;
		const double left = min(a.x, b.x) - pad, right = max(a.x, b.x) + pad;
		const double high = min(a.y, b.y) - pad, low = max(a.y, b.y) + pad;
		const auto far = [&](const Rect &box) {
			return box.position.x > right || box.position.y > low ||
					double(box.position.x) + box.size.x < left || double(box.position.y) + box.size.y < high;
		};
		double best = 1;
		for (size_t g = 0; g < ring_groups.size(); ++g) {
			if (far(ring_groups[g])) continue;
			for (size_t i = g * GROUP, end = min(ring.size(), i + GROUP); i < end; ++i)
				if (!far(ring[i])) best = min(best, contact(a, b, ring[i].grow(real_t(r))));
		}
		return best;
	}
	// Combat.ground_line_clear: a shot along the ground stops at masonry and at field walls.
	bool shot_blocked(V a, V b) const {
		if (blocked(a, b, 0)) return true;
		return std::any_of(walls.begin(), walls.end(), [&](const Rect &wall) {
			const double t = entry(wall, a, b);
			return t >= 0 && t < 1;
		});
	}
	bool blocked(V a, V b, double z) const {
		if (z >= height) return false;
		if (first_contact(a, b, 0) < 1) return true;
		if (side(a.x, x) == side(b.x, x)) return false;
		double y = y_at(a, b, x);
		return !at(y).admits(opening, y, 0);
	}
	V step(V a, V b, double r) const {
		b = front_step(a, b, r);
		double t = first_contact(a, b, r);
		if (t >= 1) return b;
		return a.lerp(b, real_t(max(0.0, t - clearance / max(clearance, dist(a, b)))));
	}
	// The side module over field x, and the ground between the side walls there.
	const Segment &side_at(double at_x, bool upper) const {
		const auto &row = upper ? top : bottom;
		return row[size_t(clip(std::floor((at_x - row.front().lo) / span), 0, double(row.size() - 1)))];
	}
	// SiegeRing.yard: the box round all the ground inside, the rooms of swollen walls included.
	Rect yard() const {
		double high = north, low = south;
		for (const auto &s : top) high = min(high, s.line + s.deep);
		for (const auto &s : bottom) low = max(low, s.line - s.deep);
		return rect(rear + half, high + half, x - rear - 2 * half, low - high - 2 * half);
	}
	// Whether a body stands on that ground (SiegeRing.holds).
	bool holds(V p, double r) const {
		for (double at_x : {double(p.x) - r, double(p.x), double(p.x) + r}) {
			const auto &high = side_at(at_x, true), &low = side_at(at_x, false);
			if (p.y - r < high.line + half + high.deep || p.y + r > low.line - half - low.deep) return false;
		}
		return p.x - r >= rear + half && p.x + r <= x - half;
	}
	// A building stands wholly on the ground inside, the rooms of swollen walls included.
	bool holds(const Rect &area) const {
		for (double k = 0; k <= area.size.x; k += span)
			for (double y : {double(area.position.y), double(area.position.y) + area.size.y})
				if (!holds(vec(area.position.x + k, y), 0)) return false;
		return holds(vec(area.position.x + area.size.x, area.position.y), 0) &&
				holds(vec(area.position.x + area.size.x, area.position.y + area.size.y), 0);
	}
	bool outside(V p) const {
		if (p.x < rear) return true;
		if (!swollen || (p.y >= north && p.y <= south)) return p.y < north || p.y > south;
		return (p.y < side_at(p.x, p.y < north).line) == (p.y < north);
	}
	// SiegeRing._around_swell: the taut line within a room a side wall makes by swelling out.
	V around_side(V a, V b, double r, bool upper) const {
		const double margin = r + 8, into = upper ? 1 : -1, way = b.x >= a.x ? 1 : -1;
		double best = (double(b.y) - a.y) * into / max(abs(double(b.x) - a.x), .01);
		V chosen = vec(inf, inf);
		for (const auto &s : upper ? top : bottom) {
			const double y = s.line + into * (half + s.deep + margin);
			for (double corner : {s.lo - margin, s.hi + margin}) {
				const double ahead = (corner - a.x) * way, out = (y - a.y) * into;
				if (ahead <= 0 && (ahead < -margin || out <= 4)) continue;
				if (vec(corner, y).distance_squared_to(a) <= 1) continue;
				if ((corner - b.x) * way > ((y - b.y) * into > 0 ? margin : 0)) continue;
				const double turn = out / max(ahead, .01);
				if (turn > best) {
					best = turn;
					chosen = vec(corner, y);
				}
			}
		}
		return chosen;
	}
	V around_swell(V a, V b, double r) const {
		if (swollen && a.x >= rear)
			for (V p : {a, b}) {
				if (p.y < north + (half + r)) return around_side(a, b, r, true);
				if (p.y > south - (half + r)) return around_side(a, b, r, false);
			}
		return vec(inf, inf);
	}
	V around(V a, V b, double r) const {
		// The taut line round the outside of the salients: the corner that turns the walker
		// outwards most is always in clear view (SiegeRing._around_salient).
		constexpr double reached = 4;
		const double margin = r + 8, way = b.y >= a.y ? 1 : -1;
		double best = (double(a.x) - b.x) / std::max(std::abs(double(b.y) - a.y), .01);
		V chosen = vec(inf, inf);
		for (Rect box : bastions) {
			const double corner = box.position.x - margin, out = a.x - corner;
			for (double y : {box.position.y - margin, box.get_end().y + margin}) {
				const double ahead = (y - a.y) * way;
				if (ahead <= 0 && (ahead < -margin || out <= reached)) continue;
				if (dist(a, vec(corner, y)) <= 1) continue;
				if ((y - b.y) * way > (corner < b.x ? margin : 0)) continue;
				const double turn = out / std::max(ahead, .01);
				if (turn > best) {
					best = turn;
					chosen = vec(corner, y);
				}
			}
		}
		return chosen;
	}

	// -1 on the field north of the castle, 1 south of it, 0 anywhere else.
	int beside(V p) const {
		if (p.x < rear || p.x >= x || !outside(p)) return 0;
		return p.y < y_middle() ? -1 : 1;
	}
	// Through an open gate or a fallen piece of a side wall, straight across its band; not finite when the
	// walker needs none.
	V side_goal(V a, V b, double r) const {
		const V none = vec(inf, inf);
		const int from = beside(a), to = beside(b);
		const auto inside = [&](V p) { return p.x >= rear && p.x < x && !outside(p); };
		for (const bool upper : {true, false}) {
			const double out = upper ? -1 : 1;
			const auto &s = side_at(a.x, upper);
			const double off = (a.y - s.line) * out, outer = half + r + 4, inner = -(half + s.deep + r + 4);
			if (!s.open || off >= outer - 1 || off <= inner + 1 || abs(a.x - s.middle()) > s.gap(opening) - r) continue;
			if (first_contact(a, b, r) >= 1) return none;
			return vec(s.middle(), s.line + out * (to == int(out) ? outer : inner));
		}
		if (from == to || !((from && inside(b)) || (to && inside(a)))) return none;
		if (first_contact(a, b, r) >= 1) return none;
		const bool upper = (from ? from : to) < 0;
		const double out = upper ? -1 : 1;
		double best = inf;
		V waypoint = none;
		for (const auto &s : upper ? top : bottom) {
			if (!s.open || s.gap(opening) <= r) continue;
			const double outer = s.line + out * (half + r + 4), inner = s.line - out * (half + s.deep + r + 4);
			const V entry = vec(s.middle(), from ? outer : inner), exit = vec(s.middle(), from ? inner : outer);
			V via = dist(a, entry) <= 6 ? exit : entry;
			const double cost = dist(a, entry) + dist(exit, b);
			if (cost >= best) continue;
			if (via == entry && first_contact(a, entry, r) < 1) {
				via = around_side(a, entry, r, upper);
				if (!via.is_finite()) continue;
			}
			best = cost;
			waypoint = via;
		}
		return waypoint;
	}

	// Both ends on one field right outside the castle, with its towers between them: straight off
	// the wall, along it clear of everything, and in again. Not finite for any other way.
	static constexpr double BERTH = 90;
	// The height of the road along the northern (-1) or the southern (1) wall, clear of every
	// swell and corner tower.
	double road(int aside) const {
		constexpr double ROOM = 44;
		const Rect ground = yard();
		double at = aside < 0 ? ground.position.y - BERTH : double(ground.get_end().y) + BERTH;
		for (const Rect &box : bastions) {
			if (aside < 0 && box.position.y < north) at = min(at, box.position.y - ROOM);
			if (aside > 0 && box.get_end().y > south) at = max(at, double(box.get_end().y) + ROOM);
		}
		return aside < 0 ? max(at, double(bounds.position.y) + 30) : min(at, double(bounds.get_end().y) - 30);
	}
	V along_wall(V a, V b, double r) const {
		constexpr double NEAR = 4, LEVEL = 48;
		const V none = vec(inf, inf);
		const bool front_field = a.x >= x + half + r && b.x >= x;
		const int aside = front_field ? 0 : beside(a);
		if (!front_field && (!aside || (aside != beside(b) && b.x >= rear && b.x < x))) return none;
		// Someone level with his place already goes straight in: it may lie against the masonry.
		if (abs(front_field ? double(b.y) - a.y : double(b.x) - a.x) < LEVEL || first_contact(a, b, r) >= 1) return none;
		const double rim = front_field ? x + half + BERTH : road(aside);
		const V out = front_field ? vec(max(rim, double(a.x)), a.y) : vec(a.x, aside < 0 ? min(rim, double(a.y)) : max(rim, double(a.y)));
		if (dist(a, out) > NEAR) return out;
		const V in = front_field ? vec(a.x, b.y) : vec(b.x, a.y);
		return dist(a, in) > NEAR ? in : b;
	}

	V goal(V a, V b, double r) const {
		if (sides) {
			const V across = side_goal(a, b, r);
			if (across.is_finite()) return across;
			const V along = along_wall(a, b, r);
			if (along.is_finite()) return along;
		}
		b = front_goal(a, b, r);
		if (back.empty()) return b;
		double extent = half + r, pad = extent + 4;
		if (west && abs(a.x - rear) < extent) {
			double local = std::floor((a.y - back.front().lo) / span);
			const auto &piece = back[size_t(clip(local, 0, double(back.size() - 1)))];
			double room = piece.gap(opening) - r;
			if (piece.open && room > 0 && abs(a.y - piece.middle()) <= room) {
				if (abs(b.x - rear) <= extent && abs(b.y - piece.middle()) <= room) return b;
				return vec(rear + side(b.x, rear) * pad, piece.middle());
			}
		}
		if (first_contact(a, b, r) >= 1) return b;
		double dir = side(a.x, rear);
		if (dir == side(b.x, rear)) {
			const V round = around_swell(a, b, r);
			if (round.is_finite()) return round;
			if (a.x < rear - half && !bastions.empty()) {
				V via = around(a, b, r);
				if (via.is_finite()) return via;
			}
			double margin = extent + clearance + 2;
			V out = b;
			if (a.y < north + margin && b.y > a.y)
				out = vec(a.x, north + margin);
			else if (a.y > south - margin && b.y < a.y)
				out = vec(a.x, south - margin);
			return dist(a, out) <= 1 || first_contact(a, out, r) < 1 ? b : out;
		}
		double best = inf;
		V waypoint = b;
		for (const auto &s : back) {
			double gap = west ? s.gap(opening) : opening;
			if (!s.open || (!west && !s.gate) || gap <= r) continue;
			V entry = vec(s.line, s.middle()) + vec(dir * pad, 0);
			V exit = entry - vec(dir * pad * 2, 0);
			if (abs(a.x - rear) <= pad + 6 && abs(a.y - s.middle()) < gap - r) entry = exit;
			V via = entry;
			if (first_contact(a, entry, r) < 1) {
				if (dir < 0 && bastions.empty()) continue;
				via = dir > 0 ? around_swell(a, entry, r) : around(a, entry, r);
				if (!via.is_finite()) continue;
			}
			double score = dist(a, via) + dist(via, entry) + dist(exit, b);
			if (score < best) {
				best = score;
				waypoint = via;
			}
		}
		return waypoint;
	}

	static double entry(Rect box, V a, V b) {
		V d = b - a, from_min = a - box.position, from_max = box.get_end() - a;
		// Reject segments wholly outside a slab before dividing. Use the
		// same rounded offsets as the clip below and retain closed tangents.
		if (from_min.x < 0 && d.x < -from_min.x) return -1;
		if (from_max.x < 0 && d.x > from_max.x) return -1;
		if (from_min.y < 0 && d.y < -from_min.y) return -1;
		if (from_max.y < 0 && d.y > from_max.y) return -1;
		double low = 0, high = 1;
		for (int i = 0; i < 2; ++i) {
			double v = d[i], left = from_min[i], right = from_max[i];
			if (abs(v) < 1e-5) {
				if (left < 0 || right < 0) return -1;
				continue;
			}
			low = max(low, v > 0 ? left / -v : right / v);
			high = min(high, v > 0 ? right / v : left / -v);
			if (low > high) return -1;
		}
		return low;
	}
	static V nearest_face(Rect area, V p) {
		const V lo = area.position, hi = area.get_end();
		const double left = double(p.x) - lo.x, right = double(hi.x) - p.x;
		const double top_gap = double(p.y) - lo.y, bottom_gap = double(hi.y) - p.y;
		const double least = min(min(left, right), min(top_gap, bottom_gap));
		if (least == left) return V(real_t(lo.x - 0.01), p.y);
		if (least == right) return V(real_t(hi.x + 0.01), p.y);
		if (least == top_gap) return V(p.x, real_t(lo.y - 0.01));
		return V(p.x, real_t(hi.y + 0.01));
	}
	// FortificationJoints.push_out: beside the defenders' own walls the nearest face can lie
	// inside the next piece or the castle's masonry. Take the nearest one that is open ground.
	V push_out(Rect area, V p, double r) const {
		const V fallback = nearest_face(area, p);
		const auto open = [&](V at) { return available(at, r) && step(p, at, r).is_equal_approx(at); };
		if (field.empty() || open(fallback)) return fallback;
		V best = fallback;
		double distance = inf;
		for (Rect edge : solids) {
			const Rect box = edge.grow(real_t(r));
			if (!box.has_point(p) && !box.intersects(area)) continue;
			const V lo = box.position, hi = box.get_end();
			for (V exit : {V(real_t(lo.x - 0.01), p.y), V(real_t(hi.x + 0.01), p.y),
					V(p.x, real_t(lo.y - 0.01)), V(p.x, real_t(hi.y + 0.01))}) {
				const double cost = exit.distance_squared_to(p);
				if (cost < distance && open(exit)) {
					best = exit;
					distance = cost;
				}
			}
		}
		return best;
	}
	V slide(V a, V b, double r) const {
		if (turrets.clear(b.x,b.x,r)) return b;
		for (Rect solid : solids) {
			Rect area = solid.grow(real_t(r));
			if (!area.has_point(b)) continue;
			V lo = area.position, hi = area.get_end();
			if (a.x <= lo.x)
				b.x = real_t(lo.x - 0.01);
			else if (a.x >= hi.x)
				b.x = real_t(hi.x + 0.01);
			else if (a.y <= lo.y)
				b.y = real_t(lo.y - 0.01);
			else if (a.y >= hi.y)
				b.y = real_t(hi.y + 0.01);
			else {
				b = push_out(area, b, r);
			}
		}
		return b;
	}
	bool available(V p, double r) const {
		if (!bounds.has_point(p)) return false;
		for (Rect rect : solids)
			if (rect.grow(real_t(r)).has_point(p)) return false;
		return true;
	}
	V detour(V a, V b, double r, bool finish_field_corner = false) const {
		return route(a,b,r,[](V from, V to) { return dist(from,to); },false,finish_field_corner);
	}
	template <class Leg>
	V route(V a, V b, double r, const Leg &leg, bool breakthrough, bool finish_field_corner = false) const {
		if (turrets.clear(min(a.x,b.x),max(a.x,b.x),r+1)) return b;
		const bool walking = !field.empty() && !breakthrough;
		double nearest = inf;
		Rect blocking;
		for (Rect block : blocks) {
			Rect box = block.grow(real_t(r + 1));
			if (box.has_point(a)) {
				// A body sliding on a field wall's face stands inside the extra pixel of
				// the margin, not in the masonry: it keeps its way round.
				if (!walking) continue;
				box = block.grow(real_t(r));
				if (box.has_point(a)) continue;
			}
			double t = entry(box, a, b);
			if (t >= 0 && t < nearest) {
				nearest = t;
				blocking = box;
			}
		}
		if (nearest == inf) return b;
		if (walking && blocking.has_point(b)) {
			// A rank turning beside masonry can put its slot inside it.
			b = push_out(blocking, b, r);
			if (entry(blocking, a, b) < 0) return b;
		}
		V best = a;
		double cost = inf;
		Rect around_box = blocking.grow(real_t(detour_margin));
		V lo = around_box.position, hi = around_box.get_end();
		std::array<V, 4> corners{lo, vec(hi.x, lo.y), hi, vec(lo.x, hi.y)};
		for (V p : corners) {
			if (dist(a, p) < 6) {
				// A walking anchor must be able to finish the short leg past an inside
				// corner. Skipping it can send the anchor back towards the opposite face
				// on alternate ticks. Only finish when the next leg clears this block.
				if (!finish_field_corner || !walking || a.is_equal_approx(p) || entry(blocking, p, b) >= 0)
					continue;
				const auto is_field_wall = [&](Rect wall) { return wall.intersects(blocking); };
				if (std::none_of(walls.begin(), walls.end(), is_field_wall)) continue;
				const auto crosses_solid = [&](Rect solid) { return entry(solid.grow(real_t(r)), a, p) >= 0; };
				if (std::any_of(solids.begin(), solids.end(), crosses_solid)) continue;
			}
			if (!available(p, r) || entry(blocking, a, p) >= 0 || !step(a, p, r).is_equal_approx(p))
				continue;
			double rest = inf;
			if (entry(blocking, p, b) < 0)
				rest = leg(p, b);
			else
				for (V exit : corners) {
					if (exit == p || !available(exit, r) || entry(blocking, p, exit) >= 0 ||
					    entry(blocking, exit, b) >= 0 || !step(p, exit, r).is_equal_approx(exit))
						continue;
					rest = min(rest, leg(p, exit) + leg(exit, b));
				}
			double total = leg(a, p) + rest;
			if (total < cost) {
				cost = total;
				best = p;
			}
		}
		if (breakthrough) {
			const double straight = dist(a,b);
			if (cost - straight > 420 && straight > 1)
				return a.lerp(b, real_t(max(0.0, nearest - 2.0/straight)));
		}
		return best;
	}
};

// Every row is read-only. Route 0 is always an explicit refusal, never a result.
enum Route {
	REFUSE,
	SLOT,
	FLY_OR_TUNNEL,
	WALK,
	GROUND_GOAL,
	GROUND_STEP,
	DIFFERENT_Z,
	MELEE_LINE,
	SHOT_ELEVATED,
	SHOT_DISABLED,
	SHOT_MASONRY,
	SHOT_FIELD,
	SHOT_CLEAR
};
constexpr int stride = 11;
inline Route solve(const Map &map, const double *q, V &out) {
	for (int i = 0; i < stride; ++i)
		if (!(abs(q[i]) < 1e6)) return REFUSE;
	if (q[7] < 0 || q[8] < 0 || q[8] > 31 || std::floor(q[8]) != q[8]) return REFUSE;
	V a = vec(q[1], q[2]), b = vec(q[3], q[4]);
	double z = q[5], target_z = q[6], radius = q[7];
	int flags = int(q[8]);
	if (q[0] == 1 || q[0] == 2) {
		if (flags & 1) {
			out = vec(q[9], q[10]);
			return SLOT;
		}
		if (flags & 6) {
			out = b;
			return FLY_OR_TUNNEL;
		}
		if (z > 0) {
			out = map.walk(a, b, radius);
			return WALK;
		}
		if (q[0] == 1) {
			out = map.detour(a, map.goal(a, b, radius), radius);
			return GROUND_GOAL;
		}
		out = map.slide(a, map.step(a, b, radius), radius);
		return GROUND_STEP;
	}
	if (q[0] == 3) {
		if (z != target_z) return DIFFERENT_Z;
		out.x = !map.blocked(a, b, z);
		return MELEE_LINE;
	}
	if (q[0] != 4) return REFUSE;
	if (z > 0 || target_z > 0 || (flags & 10)) {
		out.x = 1;
		return SHOT_ELEVATED;
	}
	if (!(flags & 16)) {
		out.x = 1;
		return SHOT_DISABLED;
	}
	if (map.blocked(a, b, 0)) return SHOT_MASONRY;
	for (Rect wall : map.walls) {
		double t = Map::entry(wall, a, b);
		if (t >= 0 && t < 1) return SHOT_FIELD;
	}
	out.x = 1;
	return SHOT_CLEAR;
}
} // namespace siege_shadow
