#include "native_battle.h"
#include <godot_cpp/core/class_db.hpp>
#include <cmath>

using namespace godot;

namespace blackday {
namespace {
using siege_shadow::Map;
using siege_shadow::clip;
using siege_shadow::vec;
using siege_shadow::y_at;

enum Field {
	X, Y, FaceX, FaceY, WayX, WayY, Stop, Factor, Pace, Speed, Radius, Files, RightX,
	RightY, Spacing, Wait, Face, Routed, Wild, Bypass, MinX, MinY, MaxX, MaxY, Header
};
enum Member { PosX, PosY, SlotIndex, Withdrawing, Engaged, Stride };

bool bounded(const PackedFloat64Array &packet) {
	for (int64_t i = 0; i < packet.size(); ++i) {
		if (!(std::abs(packet[i]) < 1e8)) return false;
	}
	return true;
}

// SquadRouting.uses_narrow_gate. A rear breach narrower than the formation
// also counts as a gate. Own members on the opposite side prevent a deadlock.
bool narrow_gate(const Map &map, const Vector2 &anchor, const Vector2 &goal,
		double radius, double width, const double *members, int64_t size) {
	const double clearance = map.half + radius + 10;
	const bool rear = map.west && std::abs(anchor.x - map.rear) <= clearance * 3;
	const double line = rear ? map.rear : map.x;
	if (std::abs(anchor.x - line) > clearance * 3) return false;
	const bool side = anchor.x < line;
	const bool crossing = side != (goal.x < line);
	const bool approaching = std::abs(goal.x - line) <= clearance;
	const double y = crossing ? y_at(anchor, goal, line) : (approaching ? goal.y : anchor.y);
	const auto &section = rear
			? map.back[size_t(clip(std::floor((y - map.back.front().lo) / map.span), 0, double(map.back.size() - 1)))]
			: map.at(y);
	const bool narrow = (section.gate && section.standing) ||
			(rear && !section.standing && section.hi - section.lo < width);
	if (!narrow || !section.admits(map.opening, y, radius)) return false;
	if (crossing || approaching) return true;
	for (int64_t i = 0; i < size; i += Stride) {
		if (!members[i + Withdrawing] && (members[i + PosX] < line) != side) return true;
	}
	return false;
}
} // namespace

void NativeBattle::_bind_methods() {
	ClassDB::bind_method(D_METHOD("battle_version"), &NativeBattle::battle_version);
	ClassDB::bind_method(D_METHOD("open_battle", "generation", "rules"), &NativeBattle::open_battle);
	ClassDB::bind_method(D_METHOD("squad_schedule", "request"), &NativeBattle::squad_schedule);
	ClassDB::bind_method(D_METHOD("squad_placement", "key", "request"), &NativeBattle::squad_placement);
	ClassDB::bind_method(D_METHOD("squad_anchor", "key", "request"), &NativeBattle::squad_anchor);
}

bool NativeBattle::open_battle(int64_t generation, const PackedFloat64Array &rules) {
	if (generation == 0 || generation_ != 0 || rules.size() != 6 || !bounded(rules) ||
			rules[0] < 0 || rules[1] <= rules[0] || rules[2] <= rules[1] || rules[3] < 0 ||
			rules[4] < 0 || rules[5] < 1 || rules[4] != std::floor(rules[4]) ||
			rules[5] != std::floor(rules[5])) return false;
	generation_ = uint64_t(generation);
	ease_ = rules[0];
	slow_ = rules[1];
	wait_ = rules[2];
	engaged_ = rules[3];
	patience_ = int64_t(rules[4]);
	tick_rate_ = int64_t(rules[5]);
	return true;
}

// Header: world generation, tick, next sequence, squad ID, squad generation.
// IDs only grow in SimWorld. Reuse requires a new owner, never silently rebind.
bool NativeBattle::accepts(const int64_t *key) const {
	if (!generation_ || uint64_t(key[0]) != generation_ || key[1] < state_.tick ||
			key[1] > 1000000000 || key[2] != sequence_ + 1 || key[2] > 1000000000 ||
			key[3] <= 0 || !key[4]) return false;
	const auto found = squads_.find(key[3]);
	return found == squads_.end() ? squads_.size() < 65536 :
			state_.squads[found->second].key.generation == uint64_t(key[4]);
}

BattleSquad &NativeBattle::record(const int64_t *key) {
	state_.tick = key[1];
	sequence_ = key[2];
	const auto row = squads_.emplace(key[3], state_.squads.size());
	if (row.second) {
		// A routed or walking squad may be encountered after a later recruit.
		// Restore authored hire order once, before any event can consume the row.
		auto &ordered = state_.squads;
		auto pos = std::lower_bound(ordered.begin(), ordered.end(), key[3],
				[](const BattleSquad &s, int64_t id) { return s.key.id < id; });
		auto index = size_t(pos - ordered.begin());
		ordered.emplace(pos)->key = {key[3], uint64_t(key[4])};
		for (; index < ordered.size(); ++index) squads_.at(ordered[index].key.id) = index;
	}
	return state_.squads[row.first->second];
}

PackedInt64Array NativeBattle::squad_schedule(const PackedInt64Array &request) {
	// phase 0: _thinks, elapsed and retarget_due. Phase 1: dozes and skipped
	// passes. Never reuse pre-decision flags for the later soldier phase.
	if (request.size() != 14 || !accepts(request.ptr())) return {};
	const auto *p = request.ptr();
	for (int i = 5; i < 14; ++i) {
		if (p[i] < -1 || p[i] > 1000000000) return {};
	}
	const int64_t tick = p[1], id = p[3], phase = p[5], period = p[6], pass = p[7];
	const int64_t last = p[8], flags = p[9], previous = p[10], stagger = p[11], interval = p[12];
	if (phase < 0 || phase > 1 || period < 1 || pass < 0 || last > pass || flags < 0 ||
			previous > tick || stagger < 0 || interval < 1 || p[13] != 1) return {};
	PackedInt64Array out;
	if (out.resize(4) != OK) return {};
	auto &squad = record(p);
	out[0] = sequence_;
	if (phase == 0) {
		squad.thought_pass = last;
		squad.thought_tick = previous;
		out[1] = flags != 0 || (tick + id) % period == 0;
		out[2] = last < 0 ? 1 : pass - last;
		const int64_t next = previous + 1;
		const int64_t offset = (interval - (next + stagger) % interval) % interval;
		out[3] = period == 1 ? (tick + stagger) % interval == 0 :
				(tick - previous >= interval || next + offset <= tick);
	} else {
		squad.updated_pass = last;
		out[1] = flags == 0 && (pass + id) % period != 0;
		out[2] = last < 0 || pass <= last ? 0 : pass - 1 - last;
		out[3] = 0;
	}
	return out;
}

PackedFloat64Array NativeBattle::squad_anchor(const PackedInt64Array &key, const PackedFloat64Array &packet) {
	const auto *map = active_siege();
	if (!map || key.size() != 5 || !accepts(key.ptr()) || packet.size() < Header ||
			packet.size() > Header + 65536 * Stride || (packet.size() - Header) % Stride ||
			!bounded(packet)) return {};
	const double *p = packet.ptr();
	if (p[Files] < 1 || p[Files] != std::floor(p[Files]) || p[Wait] < 0 ||
			p[Wait] != std::floor(p[Wait]) || p[Radius] <= 0 || p[Spacing] <= 0 ||
			p[Stop] < 0 || p[Factor] < 0 || p[Pace] < 0 || p[Speed] < 0 ||
			p[MinX] > p[MaxX] || p[MinY] > p[MaxY]) return {};
	const int64_t files = int64_t(p[Files]);
	const Vector2 anchor = vec(p[X], p[Y]), facing = vec(p[FaceX], p[FaceY]);
	const Vector2 right = vec(p[RightX], p[RightY]);
	const Vector2 waypoint = vec(p[WayX], p[WayY]), offset = waypoint - anchor;
	const double distance = offset.length(), stop = p[Routed] ? 0 : p[Stop];
	int64_t wait = int64_t(p[Wait]);
	bool engaged = false, gate = false, arrived = false;
	double total = 0, factor = p[Factor];
	int64_t active = 0;
	for (int64_t i = Header; i < packet.size(); i += Stride) {
		const auto *member = p + i;
		if (member[SlotIndex] < 0 || member[SlotIndex] != std::floor(member[SlotIndex])) return {};
		engaged |= member[Engaged] > 0;
		if (member[Withdrawing]) continue;
		const int64_t slot = int64_t(member[SlotIndex]);
		const Vector2 expected = formation::slot(anchor, facing, right, files, p[Spacing], slot);
		total += vec(member[PosX], member[PosY]).distance_to(expected);
		++active;
	}
	const double scatter = active ? total / double(active) : 0;
	Vector2 moved = anchor, direction = facing;
	if (distance <= stop) {
		arrived = !p[Routed];
	} else {
		bool paused = false;
		if (p[Wild] > 0) {
			factor *= p[Wild];
		} else {
			gate = !p[Bypass] && scatter >= ease_ && narrow_gate(*map, anchor, waypoint,
					p[Radius], double(files) * p[Spacing], p + Header, packet.size() - Header);
			if (scatter < wait_ || gate) {
				wait = 0;
			} else if (wait < patience_) {
				++wait;
				paused = true;
			}
			const double lag = clip((scatter - ease_) / (slow_ - ease_), 0, 1);
			if (!gate) factor *= 1.0 - 0.5 * lag;
		}
		if (!paused) {
			if (engaged) factor *= engaged_;
			const double step = p[Speed] * p[Pace] * factor / double(tick_rate_);
			const double travel = std::min(step, distance - stop);
			const Vector2 request = (anchor + offset / real_t(distance) * real_t(travel)).clamp(
					vec(p[MinX], p[MinY]), vec(p[MaxX], p[MaxY]));
			moved = p[Bypass] ? request : map->slide(anchor, map->step(anchor, request, p[Radius]), p[Radius]);
			if (p[Face] && distance > 1) direction = offset / real_t(distance);
			arrived = !p[Routed] && travel >= distance - stop && moved.is_equal_approx(request);
		}
	}
	PackedFloat64Array result;
	if (result.resize(8) != OK) return {};
	auto &squad = record(key.ptr());
	squad.previous = anchor;
	squad.anchor = moved;
	squad.facing = direction;
	squad.straggler_wait = wait;
	result[0] = static_cast<double>(sequence_);
	result[1] = moved.x;
	result[2] = moved.y;
	result[3] = direction.x;
	result[4] = direction.y;
	result[5] = static_cast<double>(wait);
	result[6] = arrived;
	result[7] = gate;
	return result;
}

// Spatial proposals never relocate troops in-place. The world commits exactly one
// answer after checking the sequence, including no-room and queue decisions.
PackedFloat64Array NativeBattle::squad_placement(const PackedInt64Array &key, const PackedFloat64Array &packet) {
	const auto *map = active_siege();
	if (!map || key.size() != 5 || !accepts(key.ptr()) || packet.size() < 2 ||
			packet.size() > 400000 || !bounded(packet)) return {};
	const auto *p = packet.ptr();
	const int64_t size = packet.size();
	Vector2 point;
	int action = 1;
	int64_t when = 0;
	if (p[0] == 1 || p[0] == 2) {
		// [op, wait.xy, outward, gap, slots, limit, self.xy, radius, width, back],
		// then ordered [id, xy, radius, width, back] of eligible allies.
		if (size < 12 || (size - 12) % 6 || p[5] < 1 || p[5] > 64 || p[6] < 1 || p[6] > 128) return {};
		const formation::WaitingSquad self{key[3], vec(p[7], p[8]), p[9], p[10], p[11]};
		waiting_.clear();
		for (int64_t i = 12; i < size; i += 6) {
			waiting_.push_back({int64_t(p[i]), vec(p[i + 1], p[i + 2]), p[i + 3], p[i + 4], p[i + 5]});
		}
		point = formation::waiting(self, waiting_, vec(p[1], p[2]), p[3], map->bounds,
				p[0] == 2, p[4], int(p[5]), int(p[6]));
	} else if (p[0] == 3) {
		// Formation slots, live buildings, other ground bodies. A failed search
		// returns a valid negative answer, not a transport error.
		if (size < 19 || p[13] < 1 || p[14] < 0 || p[14] > 10 || p[15] <= 0 ||
				p[16] < 1 || p[17] < 0 || p[18] < 0 || p[16] > 512 ||
				p[3] <= 0 || p[4] <= 0 || p[3] / p[13] > 256 || p[4] / p[13] > 256) return {};
		const int64_t slots = int64_t(p[16]), buildings = int64_t(p[17]), bodies = int64_t(p[18]);
		if (size != 19 + slots * 2 + buildings * 4 + bodies * 3) return {};
		auto &q = landing_;
		q.courtyard = siege_shadow::rect(p[1], p[2], p[3], p[4]);
		q.keep_clear = siege_shadow::rect(p[5], p[6], p[7], p[8]);
		q.preferred = vec(p[9], p[10]);
		q.old_anchor = vec(p[11], p[12]);
		q.step = p[13];
		q.local_rings = int(p[14]);
		q.radius = p[15];
		q.original_slots.clear();
		int64_t offset = 19;
		for (int64_t i = 0; i < slots; ++i, offset += 2) {
			q.original_slots.push_back(vec(p[offset], p[offset + 1]));
		}
		const auto clear = [&](Vector2 at) {
			int64_t cursor = offset;
			for (int64_t i = 0; i < buildings; ++i, cursor += 4) {
				if (siege_shadow::rect(p[cursor], p[cursor + 1], p[cursor + 2], p[cursor + 3])
						.grow(real_t(q.radius)).has_point(at)) return false;
			}
			for (; cursor < size; cursor += 3) {
				const double gap = q.radius + p[cursor + 2];
				if (vec(p[cursor], p[cursor + 1]).distance_squared_to(at) < gap * gap) return false;
			}
			return true;
		};
		action = formation::landing(q, *map, clear, point) ? 1 : 0;
	} else if (p[0] == 4) {
		// Ordered ladder reservations. Only the owner still in reach reserves a
		// ladder. A queue position does not start a timer.
		if (size < 13 || (size - 13) % 3 || p[8] < 0 || p[11] < 0 || p[12] < 0) return {};
		const Vector2 anchor = vec(p[1], p[2]), entry = vec(p[3], p[4]), outward = vec(p[5], p[6]);
		const double radius = p[7], reach = p[8];
		const bool nearby = p[9] != 0;
		bool occupied = false;
		for (int64_t i = 13; nearby && i < size; i += 3) {
			const Vector2 other = vec(p[i], p[i + 1]);
			if (other.distance_squared_to(entry + outward * real_t(p[i + 2] - radius)) <= reach * reach) {
				occupied = true;
				break;
			}
		}
		if (occupied) {
			action = 2;
		} else if (anchor.distance_to(entry) > reach) {
			action = nearby ? 1 : 0;
		} else {
			when = p[10] ? int64_t(p[11]) : key[1] + int64_t(p[12]);
			action = key[1] >= when ? 4 : 3;
		}
	} else {
		return {};
	}
	PackedFloat64Array out;
	if (out.resize(5) != OK) return {};
	record(key.ptr());
	out[0] = double(sequence_);
	out[1] = action;
	out[2] = point.x;
	out[3] = point.y;
	out[4] = double(when);
	return out;
}
} // namespace blackday
