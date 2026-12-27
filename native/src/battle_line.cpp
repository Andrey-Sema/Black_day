#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "steady_angle.hpp"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

namespace blackday {
namespace {
using Vec = godot::Vector2;
using siege_shadow::vec;
constexpr double GAP = 10.0;
constexpr int CLOSE_UP = 12; // tries on the way from a blocked place to the middle of the line
constexpr double PI = 3.141592653589793238462643383279502884;
enum Layout { LINE, COLUMN, WEDGE, SQUARE };

struct Rank {
	size_t index;
	Vec anchor;
	double width, depth, body;
	Vec point;
	Vec facing;
};

// A wide selection can put peripheral ranks on the other side of a
// swollen wall than the clicked destination. Fit those ranks to the
// requested field (or courtyard) before testing their paths.
Vec rank_on_side(const siege_shadow::Map &geometry, const Rank &r, int side, bool outward) {
	const Vec lateral(-r.facing.y,r.facing.x);
	const double x_span = std::abs(r.facing.x)*r.depth + std::abs(lateral.x)*r.width*0.5 + r.body;
	const double y_span = std::abs(r.facing.y)*r.depth + std::abs(lateral.y)*r.width*0.5 + r.body + 8;
	const int normal = outward ? side : -side;
	double y = r.point.y;
	for (const auto &part : side < 0 ? geometry.top : geometry.bottom) {
		if (part.hi < r.point.x-x_span || part.lo > r.point.x+x_span) continue;
		const double edge = part.line + normal*(geometry.half+(outward ? 0 : part.deep)+y_span);
		y = normal < 0 ? std::min(y,edge) : std::max(y,edge);
	}
	return vec(r.point.x,y);
}

bool coordinate(int64_t raw, real_t &value) {
	if (raw < INT32_MIN || raw > INT32_MAX) return BD_NO;
	const auto bits = int32_t(raw);
	float x;
	std::memcpy(&x, &bits, sizeof(x));
	if (!(std::abs(x) <= 100000.0f)) return BD_NO;
	value = real_t(x);
	return true;
}

// The free ground nearest to a place taken by masonry or a building, on the same side of the
// castle's walls as the player pointed. ok says whether the squad can take that place.
template <class Ok>
bool near_ground(const siege_shadow::Map &map, Vec &place, const Ok &ok) {
	constexpr int RING = 16, RINGS = 44;
	const auto side = [&](Vec p) { return p.x >= map.x ? 2 : int(curtain::outside(map,p)); };
	const Vec centre = place;
	const int own = side(centre);
	// Square rings: whole offsets come out the same on every platform, cosines need not.
	for (int ring = 1; ring <= RINGS; ++ring)
		for (int k = -ring; k < ring; k += std::max(1,ring / 4))
			for (const auto &[x, y] : {std::pair{k,-ring}, {ring,k}, {-k,ring}, {-ring,-k}}) {
				const auto at = centre + vec(x * RING,y * RING);
				if (side(at) != own || !map.bounds.has_point(at)) continue;
				place = at;
				if (ok()) return true;
			}
	place = centre;
	return false;
}

double fit(double low, double high, double start, double finish) {
	if (high - low > finish - start) return (start + finish - low - high) * 0.5;
	return std::clamp(0.0, start - low, finish - high);
}

// FormationPlan._battlefield_line and _fit_to_field. Keep vector operations
// at Godot precision and scalar quantities in doubles, including row offsets.
void line_up(std::vector<Rank> &line, Vec center, Vec facing, Vec lo, Vec hi) {
	const Vec right(-facing.y, facing.x);
	double depth = 0, front = 0;
	for (const auto &r : line) {
		depth = std::max(depth, r.depth);
		front = std::max(front, r.body);
	}
	const auto free = (hi - lo) - facing.abs() * real_t(depth + front);
	auto capacity = [](double space, double axis) {
		return std::abs(axis) < 0.00001 ? std::numeric_limits<double>::infinity() :
				space / std::abs(axis);
	};
	const double span = std::min(capacity(free.x, right.x), capacity(free.y, right.y));
	std::sort(line.begin(), line.end(), [right](const Rank &a, const Rank &b) {
		const auto da = a.anchor.dot(right), db = b.anchor.dot(right);
		return da == db ? a.index < b.index : da < db;
	});
	for (size_t start = 0; start < line.size();) {
		size_t end = start + 1;
		double width = line[start].width, used = width + GAP;
		while (end < line.size() && used + line[end].width <= span) {
			width += line[end].width;
			used += line[end++].width + GAP;
		}
		double offset = -(width + GAP * double(end - start - 1)) * 0.5;
		for (size_t j = start; j < end; ++j) {
			line[j].point = center + right * real_t(offset + 0.5 * line[j].width);
			offset += line[j].width + GAP;
		}
		start = end;
		center -= facing * real_t(depth + front + GAP);
	}
}

void wedge(std::vector<Rank> &line, Vec center, Vec facing) {
	const Vec right(-facing.y, facing.x);
	std::sort(line.begin(), line.end(), [right](const Rank &a, const Rank &b) {
		const auto da = a.anchor.dot(right), db = b.anchor.dot(right);
		return da == db ? a.index < b.index : da < db;
	});
	double width = 0;
	for (const auto &r : line) width += r.width;
	double offset = -(width + GAP * double(line.size() - 1)) * 0.5;
	const size_t middle = (line.size() - 1) / 2;
	for (size_t i = 0; i < line.size(); ++i) {
		auto &r = line[i];
		const double lateral = offset + r.width * 0.5;
		const double depth = i == middle ? 0.0 : std::abs(lateral) * 0.65;
		r.point = center + right * real_t(lateral) - facing * real_t(depth);
		offset += r.width + GAP;
	}
}

double square_angle(Vec offset, Vec facing) {
	if (offset.is_zero_approx()) return 0.0;
	const double angle = std::fmod(double(steady::angle_to(facing, offset)) + PI * 0.25, 2.0 * PI);
	return angle < 0.0 ? angle + 2.0 * PI : angle;
}

void square(std::vector<Rank> &line, Vec center, Vec origin, Vec facing) {
	if (line.size() == 1) {
		line.front().point = center;
		return;
	}
	std::sort(line.begin(), line.end(), [origin, facing](const Rank &a, const Rank &b) {
		const auto aa = square_angle(a.anchor - origin, facing);
		const auto ab = square_angle(b.anchor - origin, facing);
		return aa == ab ? a.index < b.index : aa < ab;
	});
	double depth = 0.0, widest = 0.0;
	for (const auto &r : line) depth = std::max(depth, r.depth);
	const size_t side_size = line.size() / 4, extra = line.size() % 4;
	for (size_t side = 0, start = 0; side < 4; ++side) {
		const size_t count = side_size + size_t(side < extra);
		if (count == 0) break;
		double width = 0.0;
		for (size_t j = start; j < start + count; ++j) width += line[j].width;
		widest = std::max(widest, width + GAP * double(count - 1));
		start += count;
	}
	const double radius = widest * 0.5 + depth + GAP;
	for (size_t side = 0, start = 0; side < 4; ++side) {
		const size_t count = side_size + size_t(side < extra);
		if (count == 0) break;
		const size_t end = start + count;
		const Vec outward = steady::rotated(facing, float(double(side) * PI * 0.5));
		const Vec right(-outward.y, outward.x);
		const Vec side_center = center + outward * real_t(radius);
		std::sort(line.begin() + start, line.begin() + end, [right](const Rank &a, const Rank &b) {
			const auto da = a.anchor.dot(right), db = b.anchor.dot(right);
			return da == db ? a.index < b.index : da < db;
		});
		double width = 0.0;
		for (size_t j = start; j < end; ++j) width += line[j].width;
		double offset = -(width + GAP * double(count - 1)) * 0.5;
		for (size_t j = start; j < end; ++j) {
			auto &r = line[j];
			const double half = r.width * 0.5;
			r.point = side_center + right * real_t(offset + half);
			r.facing = outward;
			offset += half * 2.0 + GAP;
		}
		start = end;
	}
}

void arrange(std::vector<Rank> &line, Vec center, Vec origin, Vec facing, Vec lo, Vec hi, int64_t layout) {
	for (auto &r : line) r.facing = facing;
	if (layout == COLUMN) {
		std::sort(line.begin(), line.end(), [facing](const Rank &a, const Rank &b) {
			const auto da = a.anchor.dot(-facing), db = b.anchor.dot(-facing);
			return da == db ? a.index < b.index : da < db;
		});
		double depth = 0;
		for (auto &r : line) {
			if (depth > 0) depth += r.body;
			r.point = center - facing * real_t(depth);
			depth += r.depth + GAP;
		}
		const Vec shift = (line.front().point - line.back().point) * real_t(0.5);
		for (auto &r : line) r.point += shift;
	} else if (layout == WEDGE) wedge(line, center, facing);
	else if (layout == SQUARE) square(line, center, origin, facing);
	else line_up(line, center, facing, lo, hi);
	Vec low = vec(1e9, 1e9), high = -low;
	for (const auto &r : line) {
		const Vec right(-r.facing.y, r.facing.x);
		const auto side = right.abs() * real_t(r.width) * real_t(0.5);
		const auto forward = r.point + r.facing * real_t(r.body);
		const auto back = r.point - r.facing * real_t(r.depth);
		low = low.min(forward.min(back) - side);
		high = high.max(forward.max(back) + side);
	}
	const auto offset = vec(fit(low.x, high.x, lo.x, hi.x), fit(low.y, high.y, lo.y, hi.y));
	for (auto &r : line) r.point = (r.point + offset).clamp(lo, hi);
}
} // namespace

// [LINE_MOVE|LINE_ATTACK, count, x_bits, y_bits, (id, layout)...].
// No placement input from a second solver. Complete every check before
// touching the first squad, including ownership of the last selected id.
bool NativeSiegeSession::Core::line_move(const I &p, bool apply, std::vector<Orders> *plan, bool sortie,
		const siege_shadow::Map *preview) {
	const auto &geometry = preview ? *preview : map;
	if ((!expedition.imported && !defense.commanded) || p.size() < 6 || p[1] <= 0 || p[1] > 4094 ||
			p.size() != 4 + 2 * p[1] || p[5] < LINE || p[5] > SQUARE) return BD_NO;
	const auto &intents = plan ? *plan : orders;
	const bool queued = p[0] == NEXT_LINE || p[0] == NEXT_ASSAULT || p[0] == NEXT_RETREAT;
	const bool seeking = p[0] == LINE_ATTACK || p[0] == NEXT_ASSAULT;
	const bool retreat = p[0] == LINE_RETREAT || p[0] == NEXT_RETREAT;
	Vec point;
	if (!coordinate(p[2], point.x) || !coordinate(p[3], point.y)) return BD_NO;
	std::vector<Rank> ranks;
	std::vector<bool> picked(w.squads.size());
	Vec origin, direction;
	// Squads on the wall come down when nobody else is called; in a mixed group they keep it.
	const auto manned = [&](int64_t id) { return id > 0 && size_t(id) <= w.squads.size() && w.squads[size_t(id-1)].wall_section >= 0; };
	bool all_up = defense.commanded;
	for (int64_t j = 4; j < p.size(); j += 2) all_up = all_up && manned(p[j]);
	// Told to leave the castle for good, everyone comes down, whoever else is called.
	all_up |= script.leaving(point);
	for (int64_t j = 4; j < p.size(); j += 2) {
		const int64_t id = p[j];
		if (id <= 0 || size_t(id) > w.squads.size() || p[j+1] != p[5]) return BD_NO;
		const size_t i = size_t(id - 1);
		const auto &s = w.squads[i];
		const auto *a = first(id);
		const auto files = orders[i].files;
		const bool descent = all_up;
		if (picked[i] || !a || s.team != (defense.commanded ? 0 : 1)) return BD_NO;
		picked[i] = true;
		// A squad of the group that cannot march now stays where it is; the rest go.
		if (a->campaign_officer || !files || s.routed || keep_guard(id) ||
				(s.wall_section >= 0 && !descent) || s.climb_machine >= 0 ||
				(p[5] == WEDGE && !(w.definitions[size_t(a->def_id)].tags & BattleEvents::CAVALRY)) ||
				(defense.commanded && airborne(*a))) {
			if (p[1] > 1) continue;
			return BD_NO;
		}
		const auto spacing = formation_spacing(i, roster[size_t(a->def_id)]);
		const auto &o = intents[i];
		const bool has_order = queued && o.active();
		const auto *tail = queued && !o.next.empty() ? &o.next.back() : nullptr;
		const auto from = tail ? tail->point : (has_order ? o.destination : s.anchor);
		origin += from;
		direction += tail ? tail->facing : (has_order ? o.facing : s.facing);
		ranks.push_back({i, from, double(files)*spacing,
				double((s.members.size()-1)/files)*spacing + a->radius, a->radius, {}, {}});
	}
	if (ranks.empty()) return BD_NO;
	if (!apply && !defense.commanded) return true;
	if (apply && !sortie && talk.active()) {
		for (const auto &r : ranks) TalkTurn(talk,w,bodies).heard(r.index,false);
		// SimWorld._heard_order: all hear the command, only the first
		// selected speaker receives the retreat prompt, before sorting.
		if (retreat) talk.note(ranks.front().index,NativeTalk::RETREAT);
	}
	const auto lo = w.combat.field_min, hi = w.combat.field_max;
	const auto center = point.clamp(lo,hi);
	origin /= real_t(ranks.size());
	const Vec facing = center.distance_squared_to(origin) > 1.0 ? (center-origin).normalized() :
			(direction.is_zero_approx() ? w.squads[ranks.front().index].facing : direction.normalized());
	arrange(ranks,center,origin,facing,lo,hi,p[5]);
	// A long line would end outside the circle of safety: all who leave go inside it.
	if (script.leaving(point)) for (auto &r : ranks)
		r.point = center + (r.point-center).limit_length(real_t(script.radius*0.5));
	const auto reaches = [&](const Rank &r) {
		const auto &s = w.squads[r.index];
		const bool descent = s.wall_section >= 0;
		const auto &intent = intents[r.index];
		if (descent && sally_march(geometry,curtain::inner_foot(map,w.sections[size_t(s.wall_section)],r.body+4),r.point,r.body))
			return true;
		// Queue intake uses the previous planned position, not the soldier's
		// current side. Outside the castle a slot must be one sally_march accepts.
		const bool gate_move = (p[0]==LINE_MOVE || p[0]==NEXT_LINE) && 
				(p[5]==LINE || p[5]==COLUMN) && intent.defender_engine<0 && intent.tar_job<0 && intent.repair_job<0 &&
				curtain::gate_crossing(geometry,r.anchor,r.point,r.body);
		const bool captain_advance = p[1]==1 && p[5]==LINE && (!plan || sortie) &&
				s.spirit.role==BattleSpirit::CAPTAIN && s.members.size()==1 &&
				(p[0]==LINE_ATTACK || (sortie && p[0]==NEXT_ASSAULT)) &&
				curtain::east_advance(map,r.anchor,r.point,r.body);
		const bool recall = p[1] == 1 && (p[5] == LINE || p[5] == COLUMN) &&
				(p[0] == LINE_MOVE || p[0] == LINE_RETREAT) &&
				cancel_engine_sortie(r.index,intent,geometry,r.anchor,r.point,r.body);
		const bool sally = intent.tar_job<0 && intent.repair_job<0 &&
				sally_march(geometry,r.anchor,r.point,r.body);
		const bool crossing = !descent && (sally || gate_move || captain_advance || recall);
		return crossing || !((!descent && (curtain::outside(map,s.anchor) || curtain::outside(map,r.anchor))) ||
				curtain::outside(map,r.point) || r.point.x >= map.x ||
				(descent ? r.point.x > map.x-map.half-r.body :
					!geometry.step(r.anchor,r.point,r.body).is_equal_approx(r.point)));
	};
	if (defense.commanded) {
		const auto is_yard = [&](Vec pnt) {
			return pnt.x >= geometry.rear && pnt.x < geometry.x && !geometry.outside(pnt);
		};
		const bool ring_group = ranks.size() > 1 && geometry.west &&
				!geometry.top.empty() && !geometry.bottom.empty();
		const int field = ring_group ? geometry.beside(center) : 0;
		const bool outward = field && std::any_of(ranks.begin(),ranks.end(),
				[&](const Rank &r) { return is_yard(r.anchor); });
		const bool homeward = ring_group && is_yard(center) &&
				std::any_of(ranks.begin(),ranks.end(),
						[&](const Rank &r) { return geometry.beside(r.anchor) != 0; });
		const auto same_field = [&](Vec pnt) {
			if (outward && pnt.x >= geometry.rear && pnt.x < geometry.x)
				return geometry.beside(pnt) == field;
			return !homeward || is_yard(pnt);
		};
		// A long line does not fit every yard: a squad whose place is behind a wall or a house
		// closes up to the middle of the line; one with no way there at all keeps its post.
		const auto settles = [&](Rank &r) {
			const auto ok = [&] { return same_field(r.point) && reaches(r); };
			if (ok()) return true;
			const auto place = r.point;
			if (!same_field(place)) {
				const int edge = outward ? field : geometry.beside(place);
				if (edge) {
					r.point = rank_on_side(geometry,r,edge,outward);
					if (geometry.available(r.point,r.body) && ok()) return true;
				}
			}
			for (int step = CLOSE_UP-1; ranks.size() > 1 && step >= 0; --step) {
				r.point = point + (place-point)*real_t(double(step)/CLOSE_UP);
				if (ok()) return true;
			}
			r.point = place;
			return near_ground(map,r.point,ok);
		};
		const auto kept = std::stable_partition(ranks.begin(),ranks.end(),settles);
		if (kept == ranks.begin()) return BD_NO;
		ranks.erase(kept,ranks.end());
	}
	if (!apply && !plan) return true;
	for (const auto &r : ranks) {
		const Intent next{r.point,r.facing,-1,seeking,retreat,
				!defense.commanded && seeking && point.distance_squared_to(keep) <= radius*radius};
		if (plan) {
			auto &order = (*plan)[r.index];
			if (!queue_intent(order,next,queued)) prepare_intent(order,next,w.squads[r.index].members.size());
		} else issue(r.index,next,queued);
	}
	return true;
}

// FormationPlan.drawn_line, for the resized frontage produced by a real
// right-button drag. Endpoints, orientation and the selected ids are
// input; the player does not supply widths, ranks or per-squad positions.
bool NativeSiegeSession::Core::draw_front(const I &p, bool apply, std::vector<Orders> *plan) {
	if (!defense.commanded || p.size()<10 || p[1]<1 || p[1]>4094 ||
			p.size()!=8+2*p[1] || p[2]<0 || p[2]>1 || p[3]) return BD_NO;
	const bool queued = p[2]!=0;
	Vec start, stop;
	if (!coordinate(p[4],start.x) || !coordinate(p[5],start.y) || !coordinate(p[6],stop.x) ||
			!coordinate(p[7],stop.y) || start.is_equal_approx(stop)) return BD_NO;
	const Vec lateral = (stop-start).normalized();
	if (lateral.is_zero_approx()) return BD_NO;
	const auto &intent = plan ? *plan : orders;
	auto center = (start*real_t(0.5)+stop*real_t(0.5)).clamp(map.bounds.position,map.bounds.get_end());
	struct FrontRank { size_t i, count, files=0; Vec from, at; double body, spacing, width=0, depth=0; };
	std::vector<FrontRank> ranks;
	std::vector<bool> seen(w.squads.size());
	Vec origin;
	size_t bodies_in_line = 0;
	bool all_up = true; // as in line_move
	for (int64_t at=8;at<p.size();at+=2)
		all_up = all_up && p[at]>0 && size_t(p[at])<=w.squads.size() && w.squads[size_t(p[at]-1)].wall_section>=0;
	for (int64_t at=8;at<p.size();at+=2) {
		const auto id = p[at];
		const auto *u = first(id);
		if (!u || u->team!=0 || p[at+1]) return BD_NO;
		const auto i = size_t(id-1);
		const auto &s = w.squads[i];
		const auto &o = intent[i];
		if (seen[i]) return BD_NO;
		seen[i] = true;
		const auto from = queued && !o.next.empty() ? o.next.back().point :
				(queued && o.active() ? o.destination : s.anchor);
		// As in line_move: whoever cannot take a place in the line stays, the rest form it.
		if (u->campaign_officer || airborne(*u) || keep_guard(id) || s.routed || (s.wall_section>=0 && !all_up) ||
				s.climb_machine>=0) continue;
		origin += from;
		bodies_in_line += s.members.size();
		const auto &d = roster[size_t(u->def_id)];
		const auto spacing = std::max(d.spacing*layouts[o.layout].spacing,d.radius*2);
		const auto begins = s.wall_section<0 || !from.is_equal_approx(s.anchor) ? from :
				curtain::inner_foot(map,w.sections[size_t(s.wall_section)],u->radius+4);
		ranks.push_back({i,s.members.size(),0,begins,{},u->radius,spacing});
	}
	if (ranks.empty()) return BD_NO;
	auto facing = Vec(lateral.y,-lateral.x);
	if (facing.dot(center-origin/real_t(ranks.size())) < -0.001) facing = -facing;
	const Vec right(-facing.y,facing.x);
	std::sort(ranks.begin(),ranks.end(),[&](const auto &a,const auto &b) {
		const auto x = a.from.dot(right), y = b.from.dot(right);
		return x == y ? a.i < b.i : x < y;
	});
	const auto capacity = std::min(double(map.bounds.size.x)/std::max(0.001,std::abs(double(right.x))),
			double(map.bounds.size.y)/std::max(0.001,std::abs(double(right.y))));
	const auto span = siege_shadow::clip(start.distance_to(stop),1,capacity*0.85);
	const auto usable = std::max(0.0,span - GAP*double(ranks.size()-1));
	for (auto &r:ranks) {
		const auto share = usable*double(r.count)/double(bodies_in_line);
		r.files = std::min(r.count,size_t(1+std::floor(std::max(0.0,share-2*r.body)/r.spacing)));
		r.width = r.spacing*double(r.files-1)+2*r.body;
		r.depth = double((r.count-1)/r.files)*r.spacing+r.body;
	}
	double rear = 0;
	for (size_t begin=0;begin<ranks.size();) {
		size_t finish=begin+1;
		double width=ranks[begin].width, front=ranks[begin].body, depth=ranks[begin].depth;
		while (finish<ranks.size() && width+GAP+ranks[finish].width<=span) {
			auto &r=ranks[finish++];
			width+=GAP+r.width;
			front=std::max(front,r.body);
			depth=std::max(depth,r.depth);
		}
		double left=-width*0.5;
		const auto row_at=center-facing*real_t(rear+front);
		for (size_t i=begin;i<finish;++i) {
			auto &r=ranks[i];
			r.at=row_at+right*real_t(left+r.width*0.5);
			left+=r.width+GAP;
		}
		rear+=front+depth+GAP;
		begin=finish;
	}
	Vec low=vec(1e9,1e9), high=-low;
	for (const auto &r:ranks) {
		const size_t last=r.count-1, first_rear=last-last%r.files;
		for (const auto n : {size_t(0),r.files-1,
				first_rear>=r.files ? first_rear-r.files : size_t(0),
				first_rear ? first_rear-1 : size_t(0),first_rear,last}) {
			const auto across=double(n%r.files)-double(r.files-1)*0.5;
			const auto at=r.at+(right*real_t(across)-facing*real_t(n/r.files))*real_t(r.spacing);
			const auto rad=vec(r.body,r.body);
			low=low.min(at-rad);
			high=high.max(at+rad);
		}
	}
	const auto extent=high-low;
	const bool crowded = extent.x>map.bounds.size.x || extent.y>map.bounds.size.y;
	if (crowded && ranks.size()==1) return BD_NO;
	const auto lo=map.bounds.position, hi=map.bounds.get_end();
	const auto shift=vec(fit(low.x,high.x,lo.x,hi.x),fit(low.y,high.y,lo.y,hi.y));
	const auto reaches = [&](const FrontRank &r) {
		if (sally_march(map,r.from,r.at,r.body)) return true;
		if (curtain::outside(map,r.from) || r.from.x>=map.x) return false;
		return map.bounds.has_point(r.at) && !curtain::outside(map,r.at) && r.at.x<map.x &&
				map.step(r.from,r.at,r.body).is_equal_approx(r.at);
	};
	const auto settles = [&](FrontRank &r) {
		r.at+=shift;
		if (reaches(r)) return true;
		const auto place=r.at;
		for (int step=CLOSE_UP-1; ranks.size()>1 && step>=0; --step) {
			r.at=center+(place-center)*real_t(double(step)/CLOSE_UP);
			if (reaches(r)) return true;
		}
		r.at=place;
		return near_ground(map,r.at,[&] { return reaches(r); });
	};
	const auto kept=std::stable_partition(ranks.begin(),ranks.end(),settles);
	if (kept==ranks.begin()) return BD_NO;
	ranks.erase(kept,ranks.end());
	if (apply && talk.active())
		for (int64_t at=8;at<p.size();at+=2) TalkTurn(talk,w,bodies).heard(size_t(p[at]-1),false);
	if (apply || plan) {
		for (const auto &r:ranks) {
			const Intent next{r.at,facing,-1,false,false,false,r.files};
			if (plan) {
				auto &o=(*plan)[r.i];
				if (!queue_intent(o,next,queued)) prepare_intent(o,next,w.squads[r.i].members.size());
			} else issue(r.i,next,queued);
		}
	}
	return true;
}
} // namespace blackday
