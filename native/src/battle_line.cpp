#include "native_siege_session.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

namespace blackday {
namespace {
using Vec = godot::Vector2;
using siege_shadow::vec;
constexpr double GAP = 10.0;

struct Rank {
	size_t index;
	Vec anchor;
	double width, depth, body;
	Vec point;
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

void arrange(std::vector<Rank> &line, Vec center, Vec facing, Vec lo, Vec hi, bool column) {
	if (column) {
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
	} else line_up(line, center, facing, lo, hi);
	const Vec right(-facing.y, facing.x);
	Vec low = vec(1e9, 1e9), high = -low;
	for (const auto &r : line) {
		const auto side = right.abs() * real_t(r.width) * real_t(0.5);
		const auto forward = r.point + facing * real_t(r.body);
		const auto back = r.point - facing * real_t(r.depth);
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
bool NativeSiegeSession::Core::line_move(const I &p, bool apply) {
	if (!expedition.imported || p.size() < 6 || p[1] <= 0 || p[1] > 4094 ||
			p.size() != 4 + 2 * p[1] || (p[5] != 0 && p[5] != 1)) return false;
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
		if (picked[i] || !a || !files || s.team != 1 || s.routed || s.wall_section >= 0 ||
				s.climb_machine >= 0) return false;
		picked[i] = true;
		const auto spacing = formation_spacing(i, roster[size_t(a->def_id)]);
		const auto &o = orders[i];
		const bool has_order = queued && o.active();
		const auto *tail = queued && !o.next.empty() ? &o.next.back() : nullptr;
		const auto from = tail ? tail->point : (has_order ? o.destination : s.anchor);
		origin += from;
		direction += tail ? tail->facing : (has_order ? o.facing : s.facing);
		ranks.push_back({i, from, double(files)*spacing,
				double((s.members.size()-1)/files)*spacing + a->radius, a->radius, {}});
	}
	if (!apply) return true;
	if (talk.active()) {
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
	arrange(ranks,center,facing,lo,hi,p[5] == 1);
	for (const auto &r : ranks) {
		issue(r.index,{r.point,facing,-1,seeking,retreat,
				seeking && point.distance_squared_to(keep) <= radius*radius},queued);
	}
	return true;
}
} // namespace blackday
