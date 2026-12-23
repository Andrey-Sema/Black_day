#pragma once
#include "siege_geometry.hpp"
#include "battle_state.hpp"

#include <algorithm>
#include <cmath>

namespace blackday {
namespace formation {
using godot::Vector2;
using godot::Rect2;
using siege_shadow::vec;

// SquadRouting.uses_narrow_gate. A rear breach narrower than the formation
// also counts as a gate. Own members on the opposite side prevent a deadlock.
template <class Split>
bool narrow_gate(const siege_shadow::Map &map, const Vector2 &anchor, const Vector2 &goal,
		double radius, double width, Split split) {
	const double clearance = map.half + radius + 10;
	// A gate or a breach of a side wall: the same rule across the other axis.
	if (map.sides && !map.top.empty() && anchor.x > map.rear + map.half && anchor.x < map.x - map.half) {
		const bool upper = anchor.y < map.y_middle();
		const auto &section = map.side_at(anchor.x, upper);
		if (section.open && std::abs(anchor.y - section.line) <= clearance * 3 &&
				std::abs(anchor.x - section.middle()) <= section.gap(map.opening) - radius &&
				(section.standing || section.hi - section.lo < width)) {
			const bool before = anchor.y < section.line;
			if (before != (goal.y < section.line) || std::abs(goal.y - section.line) <= clearance) return true;
			return split(before, section.line, true);
		}
	}
	const bool rear = map.west && std::abs(anchor.x - map.rear) <= clearance * 3;
	const double line = rear ? map.rear : map.x;
	if (std::abs(anchor.x - line) > clearance * 3) return false;
	const bool side = anchor.x < line;
	const bool crossing = side != (goal.x < line);
	const bool approaching = std::abs(goal.x - line) <= clearance;
	const double y = crossing ? siege_shadow::y_at(anchor, goal, line) : (approaching ? goal.y : anchor.y);
	const auto &section = rear
			? map.back[size_t(siege_shadow::clip(std::floor((y - map.back.front().lo) / map.span), 0, double(map.back.size() - 1)))]
			: map.at(y);
	const bool narrow = (section.gate && section.standing) ||
			(rear && !section.standing && section.hi - section.lo < width);
	if (!narrow || !section.admits(map.opening, y, radius)) return false;
	if (crossing || approaching) return true;
	return split(side, line, false);
}

// Keep the two vector additions separate: the reference rounds the world-space
// slot, adds the prospective anchor and only then subtracts the old anchor.
inline Vector2 slot(Vector2 anchor, Vector2 facing, Vector2 right, int64_t files,
		double spacing, int64_t index) {
	const double lateral = (double(index % files) - double(files - 1) * 0.5) * spacing;
	return anchor + right * real_t(lateral) - facing * real_t(double(index / files) * spacing);
}

struct Landing {
	Rect2 courtyard;
	Rect2 keep_clear;
	bool inside = false; // the castle's own ground: its walls may swell out of the plain court
	Vector2 preferred;
	double radius = 0;
	double step = 44;
	int local_rings = 5;
	std::vector<Vector2> original_slots;
	Vector2 old_anchor;
};

// Caller contributes non-geometric obstructions (buildings, other bodies).
// No actor, reservation or index is touched until the entire formation fits.
template <class Clear>
bool landing(const Landing &q, const siege_shadow::Map &map, Clear clear, Vector2 &selected) {
	const auto safe = q.courtyard.grow(real_t(-q.radius));
	const auto end = q.courtyard.get_end();
	const auto origin = q.preferred.clamp(safe.position, vec(end.x - q.step, end.y - q.radius));
	const bool avoid = q.keep_clear.has_area();
	const auto exclusion = q.keep_clear.grow(real_t(q.radius));
	const auto fits = [&](Vector2 at) {
		for (const auto &original : q.original_slots) {
			const Vector2 point = at + original - q.old_anchor;
			if (!safe.has_point(point) || (q.inside && map.swollen && !map.holds(point, q.radius)) || (avoid && exclusion.has_point(point)) ||
					!map.available(point, q.radius) || !clear(point)) return false;
		}
		selected = at;
		return true;
	};
	if (fits(origin)) return true;
	for (int ring = 1; ring <= q.local_rings; ++ring) {
		for (int y = -ring; y <= ring; ++y) {
			for (int x = -ring; x <= ring; ++x) {
				if (std::max(std::abs(x), std::abs(y)) == ring &&
						fits(origin + vec(x, y) * real_t(q.step))) return true;
			}
		}
	}
	const double inner = end.x - q.step;
	const int rows = int(std::floor(q.courtyard.size.y / q.step));
	const int columns = int(std::floor((inner - q.courtyard.position.x) / q.step));
	for (int x = 0; x < columns; ++x) {
		for (int y = 0; y < rows; ++y) {
			if (fits(vec(inner - x * q.step, q.courtyard.position.y + (y + 0.5) * q.step))) return true;
		}
	}
	return false;
}

inline bool holdable(const BattleSection &primary, const std::vector<BattleSection> &sections,
		const std::vector<int64_t> &held) {
	if (primary.hp <= 0) return false;
	for (const int64_t id : held) {
		const auto it = std::find_if(sections.begin(), sections.end(),
				[id](const BattleSection &s) { return s.key.id == id; });
		if (it == sections.end() || it->hp <= 0) return false;
	}
	return true;
}

// Pure reservation decision shared by NativeBattle proposals and the owner.
// A waiting place never reserves an engine. Only a climber in reach does.
inline bool occupied(Vector2 other, Vector2 entry, Vector2 outward, double radius_delta, double reach) {
	return other.distance_squared_to(entry + outward * real_t(radius_delta)) <= reach * reach;
}

enum Climb { SKIP, APPROACH, QUEUE, HOLD, MOUNT };
inline Climb climb(Vector2 anchor, Vector2 entry, double reach, bool nearby, bool busy,
		bool same, int64_t current, int64_t tick, int64_t delay, int64_t &when) {
	if (busy) return QUEUE;
	if (anchor.distance_to(entry) > reach) return nearby ? APPROACH : SKIP;
	when = same ? current : tick + delay;
	return tick >= when ? MOUNT : HOLD;
}

struct WaitingSquad {
	int64_t id = -1;
	Vector2 anchor;
	double radius = 0, width = 0, back = 0;
};

// Reference order matters when more than one squad blocks the same spot.
inline Vector2 waiting(const WaitingSquad &self, const std::vector<WaitingSquad> &allies,
		Vector2 desired, double outward, Rect2 bounds, bool along, double gap, int slots, int limit) {
	const double mine = std::abs(double(self.anchor.x) - desired.x);
	const auto blocker = [&](Vector2 spot) -> const WaitingSquad * {
		const double front = spot.x * outward - self.radius;
		const double back = spot.x * outward + self.back;
		for (const auto &other : allies) {
			const double theirs = std::abs(double(other.anchor.x) - desired.x);
			if (theirs > mine || (theirs == mine && other.id > self.id) ||
					std::abs(double(other.anchor.y) - spot.y) * 2 >= other.width + self.width) continue;
			if (std::max(front, other.anchor.x * outward - other.radius - gap * 0.5) <
					std::min(back, other.anchor.x * outward + other.back + gap * 0.5)) return &other;
		}
		return nullptr;
	};
	if (along) {
		for (int i = 0; i < slots; ++i) {
			const double side = ((i + 1) / 2) * (i % 2 == 1 ? 1.0 : -1.0);
			const Vector2 point = desired + vec(0, side * (self.width + gap));
			if (point.y - self.width * 0.5 < bounds.position.y ||
					point.y + self.width * 0.5 > bounds.get_end().y) continue;
			if (blocker(point) == nullptr) return point;
		}
	}
	Vector2 result = desired;
	for (int i = 0; i < limit; ++i) {
		const auto *other = blocker(result);
		if (!other) break;
		result.x = real_t(other->anchor.x + other->back * outward + self.radius * outward + gap * outward);
	}
	return result;
}
} // namespace formation
} // namespace blackday
