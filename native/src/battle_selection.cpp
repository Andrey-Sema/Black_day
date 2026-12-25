#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
// Formation settings are immutable parameters, not client-provided damage bonuses.
bool NativeSiegeSession::Core::configure_formations(const F &rules) {
	if (rules.size() < 52 || rules[51] < 0 || rules[51] > 100) return BD_NO;
	loose_penalty = int64_t(rules[51]);
	for (int j = 0; j < 3; ++j) {
		const int k = 42 + 3*j;
		auto &f = layouts[j];
		f = {rules[k],rules[k+1],rules[k+2]};
		if (f.spacing < 1 || f.spacing > 3 || f.speed < 0.1 || f.speed > 2 ||
				f.cover < 0.1 || f.cover > 1) return BD_NO;
	}
	return layouts[0].spacing == 1 && layouts[0].speed == 1 && layouts[0].cover == 1;
}

// [SELECT_TARGET | SET_RANKS, target id | formation kind, (squad id, reserved=0)...].
// Membership validation is atomic. Never issue a partial command on a mixed selection.
bool NativeSiegeSession::Core::selection(const I &p, bool apply, std::vector<Orders> *plan) {
	if ((!expedition.imported && !defense.commanded) || p.size() < 4 || (p.size() & 1)) return BD_NO;
	const auto team = defense.commanded ? 0 : 1;
	const auto arg = p[1];
	const bool attack = p[0] == SELECT_TARGET || p[0] == NEXT_TARGET;
	if (attack) {
		const auto *opponent = first(arg);
		if (!opponent || opponent->team != 1-team || airborne(*opponent) ||
				(defense.commanded && w.squads[size_t(arg-1)].wall_section >= 0)) return BD_NO;
	} else if ((p[0] != SET_RANKS && p[0] != SET_STANCE) || arg < 0 || arg >= 3) return BD_NO;
	std::vector<bool> selected(w.squads.size());
	std::vector<size_t> able;
	for (int64_t j=2; j<p.size(); j+=2) {
		const auto id = p[j];
		if (id < 1 || size_t(id) > selected.size() || p[j+1] != 0) return BD_NO;
		const size_t i = size_t(id-1);
		const auto &s = w.squads[i];
		const auto *a = first(id);
		if (selected[i] || !a || s.team != team) return BD_NO;
		selected[i] = true;
		// A squad of the group that cannot obey now is left out; the rest carry the order.
		// The garrison on its way to a wall still hears its captain, and on the wall it can be
		// told how boldly to fight.
		const bool manned = s.wall_section >= 0 && !(defense.commanded && p[0] == SET_STANCE);
		if (a->campaign_officer || s.routed || manned || keep_guard(id) ||
				s.climb_machine >= 0 || (attack && airborne(*a)) ||
				(p[0] == SET_RANKS && arg == 2 && !(w.definitions[size_t(a->def_id)].tags & BattleEvents::SHIELD)))
			continue;
		able.push_back(i);
	}
	if (able.empty()) return BD_NO;
	if (plan) {
		if (!attack) return BD_NO;
		for (const auto i : able) {
			auto &order = (*plan)[i];
			const Intent next{w.squads[size_t(arg-1)].anchor,w.squads[i].facing,arg};
			if (!queue_intent(order,next,p[0] == NEXT_TARGET)) prepare_intent(order,next,w.squads[i].members.size());
		}
		return true;
	}
	if (!apply) return true;
	for (const auto i : able) {
		auto &o = orders[i];
		auto &s = w.squads[i];
		if (p[0] == SET_STANCE) {
			o.stance = int(arg);
			o.target = -1;
			if (talk.active()) talk.speakers[i].holds = arg == 2;
			continue;
		}
		if (!attack) {
			o.layout = int(arg);
			s.projectile_damage_factor = layouts[o.layout].cover;
			continue;
		}
		issue(i,{w.squads[size_t(arg-1)].anchor,s.facing,arg},p[0] == NEXT_TARGET);
	}
	if (talk.active()) {
		for (const auto i : able) TalkTurn(talk,w,bodies).heard(i,false);
	}
	return true;
}

// Several clicks while paused share a tick. No nested batches, opaque
// trailing words, changes to membership, purchases, or effects at preflight.
// Plans are computed only once the prior click has been applied.
bool NativeSiegeSession::Core::squad_batch(const I &p, bool apply) {
	if ((!expedition.imported && !defense.commanded) || p.size() < 2 || p[1] < 2 ||
			p[1] > 1024) return BD_NO;
	const bool sortie = p[0] == SORTIE_PLAN;
	if (sortie && (!defense.commanded || p[1] != 2)) return BD_NO;
	std::vector<int64_t> sortie_ids;
	// Formation placement for a Shift click uses the *planned* destination
	// of the immediately preceding order. Dry-run only a separate order
	// ledger: never advance the tick, move a unit or publish any speech.
	std::vector<Orders> plan;
	if (defense.commanded && !apply) plan = orders;
	auto *preview = plan.empty() ? nullptr : &plan;
	int64_t at = 2;
	for (int64_t j = 0; j < p[1]; ++j) {
		if (p.size()-at < 2 || p[at+1] != 0) return BD_NO;
		const auto width = p[at];
		at += 2;
		if (width < 4 || width%2 || width > p.size()-at) return BD_NO;
		const auto op = p[at];
		const auto cmd = p.slice(at,at+width);
		if (sortie) {
			if (width < 6 || cmd[1] < 1 || cmd[1] > 4094 || width != 4+2*cmd[1] ||
					(j == 0 ? (op != LINE_RETREAT && op != NEXT_RETREAT) : op != NEXT_ASSAULT)) return BD_NO;
			if (j == 0) {
				for (int64_t k=4;k<width;k+=2) {
					if (cmd[k+1] != 0) return BD_NO;
					sortie_ids.push_back(cmd[k]);
				}
			} else {
				if (size_t(cmd[1]) != sortie_ids.size()) return BD_NO;
				for (int64_t k=4;k<width;k+=2)
					if (cmd[k] != sortie_ids[size_t((k-4)/2)]) return BD_NO;
			}
		}
		if (op == SELECT_TARGET || op == SET_RANKS || op == SET_STANCE || op == NEXT_TARGET) {
			if (defense.commanded && op != SELECT_TARGET && op != NEXT_TARGET) return BD_NO;
			if (!selection(cmd,apply,preview) && !(apply && defense.commanded)) return BD_NO;
		} else if (op == LINE_MOVE || op == LINE_ATTACK || op == LINE_RETREAT ||
				(op >= NEXT_LINE && op <= NEXT_RETREAT)) {
			if (!line_move(cmd,apply,preview,sortie) && !(apply && defense.commanded)) return BD_NO;
		} else if (!sortie && op == DRAW_FRONT) {
			if (!draw_front(cmd,apply,preview) && !(apply && defense.commanded)) return BD_NO;
		} else return BD_NO;
		at += width;
	}
	if (at != p.size()) return BD_NO;
	// SimWorld hears SortieCommand itself, not two separate messages
	// (including no retreat bark for the internal rally leg).
	if (sortie && apply && talk.active())
		for (const auto id : sortie_ids) TalkTurn(talk,w,bodies).heard(size_t(id-1),false);
	return true;
}

void NativeSiegeSession::Core::issue(size_t i, const Intent &next, bool queued) {
	if (!queue_intent(orders[i],next,queued)) start_order(i,next);
}

bool NativeSiegeSession::Core::queue_intent(Orders &order, const Intent &next, bool queued) {
	if (!queued) order.next.clear();
	else if (order.active() || !order.next.empty()) {
		order.next.push_back(next);
		return true;
	}
	return BD_NO;
}

// A queued command retains the placement planned when the player clicked.
// Only SquadAI._decide may take the next item, never the arrival itself.
void NativeSiegeSession::Core::start_order(size_t i, const Intent &next) {
	prepare_intent(orders[i],next,w.squads[i].members.size());
	auto &s = w.squads[i];
	s.think_now = true;
	// The first of the garrison that is told to march round the castle opens the fields beside
	// it (Map::sides). A walk through a gate in line with it needs none of that.
	if (defense.commanded && s.team == 0) orders[i].task = -1;
	if (!map.sides && defense.commanded && s.team == 0 && orders[i].direct &&
			!s.members.empty() && map.west && !map.top.empty()) {
		const double body = w.actors[size_t(s.members.front().id-1)].radius;
		const auto out = [&](godot::Vector2 p) { return p.x >= map.x || curtain::outside(map,p); };
		const bool climbs_down = s.wall_section >= 0;
		if (climbs_down ? out(next.point) : (out(s.anchor) || out(next.point)) && !curtain::gate_crossing(map,s.anchor,next.point,body)) map.sides = true;
	}
}

void NativeSiegeSession::Core::prepare_intent(Orders &o, const Intent &next, size_t members) {
	if (next.frontage) {
		o.frontage = next.frontage;
		o.files = std::min(next.frontage,members);
	}
	o.defender_engine = o.tar_job = o.repair_job = -1;
	o.errand = {};
	o.focus = next.focus;
	o.destination = next.point;
	o.facing = next.facing;
	o.keep_priority = next.keep_priority;
	o.mount = o.target = -1;
	o.detour = 0;
	o.progress = {};
	o.every_tick = false;
	o.seeking = next.seeking;
	o.retreat = next.retreat;
	o.direct = next.focus < 0;
	o.marching = o.direct && !o.seeking;
}
} // namespace blackday
