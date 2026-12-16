#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

namespace blackday {
namespace {
using Vec = godot::Vector2;
using siege_shadow::vec;
constexpr double GAP = 10.0;
constexpr double PI = 3.141592653589793238462643383279502884;
enum Layout { LINE, COLUMN, WEDGE, SQUARE };

struct Rank {
	size_t index;
	Vec anchor;
	double width, depth, body;
	Vec point;
	Vec facing;
};

bool coordinate(int64_t raw, real_t &value) {
	if (raw < INT32_MIN || raw > INT32_MAX) return false;
	const auto bits = int32_t(raw);
	float x;
	std::memcpy(&x, &bits, sizeof(x));
	if (!(std::abs(x) <= 100000.0f)) return false;
	value = real_t(x);
	return true;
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
	const double angle = std::fmod(double(facing.angle_to(offset)) + PI * 0.25, 2.0 * PI);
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
		const Vec outward = facing.rotated(real_t(double(side) * PI * 0.5));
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
bool NativeSiegeSession::Core::line_move(const I &p, bool apply, std::vector<Orders> *preview,
		const siege_shadow::Map *gate_preview) {
	const auto &geometry = gate_preview ? *gate_preview : map;
	const bool courtyard = defense.active && !defense.raid && !expedition.imported;
	if ((!expedition.imported && !courtyard) || p.size() < 6 || p[1] <= 0 || p[1] > 4094 ||
			p.size() != 4 + 2 * p[1] || p[5] < LINE || p[5] > SQUARE) return false;
	if (courtyard && ((p[5] != LINE && p[5] != COLUMN) || (p[0] != LINE_MOVE && p[0] != NEXT_LINE))) return false;
	const auto &intents = preview ? *preview : orders;
	const bool queued = p[0] == NEXT_LINE || p[0] == NEXT_ASSAULT || p[0] == NEXT_RETREAT;
	const bool seeking = p[0] == LINE_ATTACK || p[0] == NEXT_ASSAULT;
	const bool retreat = p[0] == LINE_RETREAT || p[0] == NEXT_RETREAT;
	Vec point;
	if (!coordinate(p[2], point.x) || !coordinate(p[3], point.y)) return false;
	std::vector<Rank> ranks;
	std::vector<bool> picked(w.squads.size());
	Vec origin, direction;
	for (int64_t j = 4; j < p.size(); j += 2) {
		const int64_t id = p[j];
		if (id <= 0 || size_t(id) > w.squads.size() || p[j+1] != p[5]) return false;
		const size_t i = size_t(id - 1);
		const auto &s = w.squads[i];
		const auto *a = first(id);
		const auto files = orders[i].files;
		if (picked[i] || !a || !files || s.team != (courtyard ? 0 : 1) || s.routed ||
				s.wall_section >= 0 || s.climb_machine >= 0) return false;
		if (p[5] == WEDGE && !(w.definitions[size_t(a->def_id)].tags & BattleEvents::CAVALRY)) return false;
		picked[i] = true;
		const auto spacing = formation_spacing(i, roster[size_t(a->def_id)]);
		const auto &o = intents[i];
		const bool has_order = queued && o.active();
		const auto *tail = queued && !o.next.empty() ? &o.next.back() : nullptr;
		const auto from = tail ? tail->point : (has_order ? o.destination : s.anchor);
		if (courtyard && (airborne(*a) || o.mount >= 0)) return false;
		origin += from;
		direction += tail ? tail->facing : (has_order ? o.facing : s.facing);
		ranks.push_back({i, from, double(files)*spacing,
				double((s.members.size()-1)/files)*spacing + a->radius, a->radius, {}, {}});
	}
	if (!apply && !courtyard) return true;
	if (apply && !courtyard && talk.active()) {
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
	if (courtyard) {
		bool any_crossing = false;
		for (const auto &r : ranks) {
			const auto &s = w.squads[r.index];
			// A queued return is planned from the previous accepted destination.
			// Every exterior placement must cross a usable gate, not a breach or a corner.
			const bool crossing = p[1] <= 8 && curtain::gate_crossing(geometry,r.anchor,r.point,r.body);
			if (!crossing && (curtain::outside(geometry,s.anchor) || s.anchor.x >= geometry.x ||
					curtain::outside(geometry,r.anchor) || r.anchor.x >= geometry.x ||
					curtain::outside(geometry,r.point) || r.point.x >= geometry.x ||
					!geometry.step(r.anchor,r.point,r.body).is_equal_approx(r.point))) return false;
			any_crossing |= crossing;
		}
		if (apply && any_crossing) ground_gate_march = true;
		// Validation must not publish speech, even if a following click is illegal.
		if (apply && talk.active())
			for (const auto &r : ranks) TalkTurn(talk,w,bodies).heard(r.index,false);
	}
	if (!apply && !preview) return true;
	for (const auto &r : ranks) {
		const Intent next{r.point,r.facing,-1,seeking,retreat,
				seeking && point.distance_squared_to(keep) <= radius*radius};
		if (preview) {
			auto &order = (*preview)[r.index];
			if (!queue_intent(order,next,queued)) prepare_intent(order,next);
		} else issue(r.index,next,queued);
	}
	return true;
}
} // namespace blackday
