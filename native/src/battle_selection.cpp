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
bool NativeSiegeSession::Core::selection(const I &p, bool apply) {
	if (!expedition.imported || p.size() < 4 || (p.size() & 1)) return false;
	const auto arg = p[1];
	const bool attack = p[0] == SELECT_TARGET;
	if (attack) {
		const auto *opponent = first(arg);
		if (!opponent || opponent->team != 0 || airborne(*opponent)) return false;
	} else if (p[0] != SET_RANKS || arg < 0 || arg >= 3) return false;
	std::vector<bool> selected(w.squads.size());
	for (int64_t j=2; j<p.size(); j+=2) {
		const auto id = p[j];
		if (id < 1 || size_t(id) > selected.size() || p[j+1] != 0) return false;
		const size_t i = size_t(id-1);
		const auto &s = w.squads[i];
		const auto *a = first(id);
		if (selected[i] || !a || s.team != 1 || s.routed || s.wall_section >= 0 ||
				s.climb_machine >= 0 || (attack && airborne(*a))) return false;
		if (!attack && arg == 2 && !(w.definitions[size_t(a->def_id)].tags & BattleEvents::SHIELD))
			return false;
		selected[i] = true;
	}
	if (!apply) return true;
	for (int64_t j=2; j<p.size(); j+=2) {
		const auto i = size_t(p[j]-1);
		auto &o = orders[i];
		auto &s = w.squads[i];
		if (!attack) {
			o.layout = int(arg);
			s.projectile_damage_factor = layouts[o.layout].cover;
			continue;
		}
		o.focus = arg;
		o.destination = w.squads[size_t(arg-1)].anchor;
		o.facing = s.facing;
		o.mount = o.target = -1;
		o.detour = 0;
		o.progress = {};
		o.marching = o.direct = o.every_tick = o.seeking = o.retreat = o.keep_priority = false;
		s.think_now = true;
	}
	if (talk.active()) {
		for (int64_t j=2; j<p.size(); j+=2) TalkTurn(talk,w,bodies).heard(size_t(p[j]-1),false);
	}
	return true;
}
} // namespace blackday
