#include "native_siege_session.h"
#include "battle_events.hpp"

namespace blackday {
// Formation settings are immutable parameters, not client-provided damage bonuses.
bool NativeSiegeSession::Core::configure_formations(const F &rules) {
	if (rules.size() < 52 || rules[51] < 0 || rules[51] > 100) return false;
	loose_penalty = int64_t(rules[51]);
	for (int j = 0; j < 3; ++j) {
		const int k = 42 + 3*j;
		auto &f = layouts[j];
		f = {rules[k],rules[k+1],rules[k+2]};
		if (f.spacing < 1 || f.spacing > 3 || f.speed < 0.1 || f.speed > 2 ||
				f.cover < 0.1 || f.cover > 1) return false;
	}
	return layouts[0].spacing == 1 && layouts[0].speed == 1 && layouts[0].cover == 1;
}

// [SELECT_TARGET | SET_RANKS, target id | formation kind, (squad id, reserved=0)...].
// Membership validation is atomic. Never issue a partial command on a mixed selection.
bool NativeSiegeSession::Core::selection(const I &p, bool apply, std::vector<Orders> *plan) {
	if ((!expedition.imported && !defense.town) || p.size() < 4 || (p.size() & 1)) return false;
	const auto team = defense.town ? 0 : 1;
	const auto &intents = plan ? *plan : orders;
	const auto arg = p[1];
	const bool attack = p[0] == SELECT_TARGET || p[0] == NEXT_TARGET;
	if (attack) {
		const auto *opponent = first(arg);
		if (!opponent || opponent->team != 1-team || airborne(*opponent) ||
				(defense.town && w.squads[size_t(arg-1)].wall_section >= 0)) return false;
	} else if ((p[0] != SET_RANKS && p[0] != SET_STANCE) || arg < 0 || arg >= 3) return false;
	std::vector<bool> selected(w.squads.size());
	for (int64_t j=2; j<p.size(); j+=2) {
		const auto id = p[j];
		if (id < 1 || size_t(id) > selected.size() || p[j+1] != 0) return false;
		const size_t i = size_t(id-1);
		const auto &s = w.squads[i];
		const auto *a = first(id);
		if (selected[i] || !a || s.team != team || s.routed || s.wall_section >= 0 ||
				s.climb_machine >= 0 || (attack && airborne(*a)) ||
				(defense.town && (intents[i].mount >= 0 || intents[i].task > 0))) return false;
		if (p[0] == SET_RANKS && arg == 2 && !(w.definitions[size_t(a->def_id)].tags & BattleEvents::SHIELD))
			return false;
		selected[i] = true;
	}
	if (plan) {
		if (!attack) return false;
		for (int64_t j=2; j<p.size(); j+=2) {
			const auto i = size_t(p[j]-1);
			auto &order = (*plan)[i];
			const Intent next{w.squads[size_t(arg-1)].anchor,w.squads[i].facing,arg};
			if (!queue_intent(order,next,p[0] == NEXT_TARGET)) prepare_intent(order,next);
		}
		return true;
	}
	if (!apply) return true;
	for (int64_t j=2; j<p.size(); j+=2) {
		const auto i = size_t(p[j]-1);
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
		for (int64_t j=2; j<p.size(); j+=2) TalkTurn(talk,w,bodies).heard(size_t(p[j]-1),false);
	}
	return true;
}

// Several clicks while paused share a tick. No nested batches, opaque
// trailing words, changes to membership, purchases, or effects at preflight.
// Plans are computed only once the prior click has been applied.
bool NativeSiegeSession::Core::squad_batch(const I &p, bool apply) {
	if ((!expedition.imported && !defense.town) || p.size() < 2 || p[1] < 2 ||
			p[1] > (defense.town ? 16 : 1024)) return false;
	// Formation placement for a Shift click uses the *planned* destination
	// of the immediately preceding order. Dry-run only a separate order
	// ledger: never advance the tick, move a unit or publish any speech.
	std::vector<Orders> plan;
	if (defense.town && !apply) plan = orders;
	auto *preview = plan.empty() ? nullptr : &plan;
	int64_t at = 2;
	for (int64_t j = 0; j < p[1]; ++j) {
		if (p.size()-at < 2 || p[at+1] != 0) return false;
		const auto width = p[at];
		at += 2;
		if (width < 4 || width%2 || width > p.size()-at) return false;
		const auto op = p[at];
		const auto cmd = p.slice(at,at+width);
		if (op == SELECT_TARGET || op == SET_RANKS || op == SET_STANCE || op == NEXT_TARGET) {
			if (defense.town && op != SELECT_TARGET && op != NEXT_TARGET) return false;
			if (!selection(cmd,apply,preview)) return false;
		} else if (op == LINE_MOVE || op == LINE_ATTACK || op == LINE_RETREAT ||
				(op >= NEXT_LINE && op <= NEXT_RETREAT)) {
			if (!line_move(cmd,apply,preview)) return false;
		} else return false;
		at += width;
	}
	return at == p.size();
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
	return false;
}

// A queued command retains the placement planned when the player clicked.
// Only SquadAI._decide may take the next item, never the arrival itself.
void NativeSiegeSession::Core::start_order(size_t i, const Intent &next) {
	prepare_intent(orders[i],next);
	w.squads[i].think_now = true;
}

void NativeSiegeSession::Core::prepare_intent(Orders &o, const Intent &next) {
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
