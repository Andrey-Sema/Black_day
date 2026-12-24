#include "battle_events.hpp"
#include "native_siege_session.h"

using namespace blackday;
using godot::Vector2;

bool NativeSiegeSession::player_officers(int64_t generation, const I &links) {
	const auto &w = core_.w;
	return generation > 0 && uint64_t(generation) == w.generation &&
			w.mode == BattleState::Mode::AUTHORITATIVE && !w.aborted && !w.tick &&
			core_.configure_player_officers(links);
}

bool NativeSiegeSession::Core::configure_player_officers(const I &links) {
	constexpr int64_t stride = 16;
	if (!player_officer_links.empty() || links.is_empty() || links.size() % stride ||
			size_t(links.size()) > w.squads.size() * stride) return BD_NO;
	std::vector<bool> linked(w.squads.size());
	std::vector<PlayerOfficer> candidate;
	int64_t identity = 0;
	for (int64_t i = 0; i < links.size(); i += stride) {
		const auto *r = links.ptr() + i;
		const auto valid = [](int64_t n, int64_t low, int64_t high) { return n >= low && n <= high; };
		if (!valid(r[0],1,int64_t(w.squads.size())) || !valid(r[1],1,int64_t(w.squads.size())) ||
				r[0] == r[1] || r[2] <= identity || !valid(r[3],0,15) || !valid(r[4],0,15) ||
				!valid(r[5],-10,15) || !valid(r[6],0,12) || !valid(r[7],0,5) || !valid(r[8],60,350) ||
				!valid(r[9],24,100) || !valid(r[10],0,10) || !valid(r[11],0,20) || !valid(r[12],0,30) ||
				!valid(r[13],0,20) || !valid(r[14],0,15) || !valid(r[15],8,50)) return BD_NO;
		const size_t figure = size_t(r[0] - 1), company = size_t(r[1] - 1);
		const auto &a = w.squads[figure];
		const auto &s = w.squads[company];
		if (linked[figure] || linked[company] || a.team != w.combat.player_team ||
				s.team != a.team || a.members.size() != 1 || s.members.empty() ||
				a.wall_section >= 0 || a.spirit.role != BattleSpirit::ORDINARY) return BD_NO;
		const auto &body = w.actors[size_t(a.members.front().id-1)];
		if (!body.alive || body.max_hp < 300 || body.max_hp > 712 ||
				!(w.definitions[size_t(body.def_id)].tags & BattleEvents::INFANTRY)) return BD_NO;
		candidate.push_back({figure, company, r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9],
				r[10], r[11], r[12], r[13], r[14], r[15]});
		identity = r[2];
		linked[figure] = linked[company] = true;
	}
	for (const auto &officer : candidate) {
		const auto &a = w.squads[officer.figure];
		w.actors[size_t(a.members.front().id-1)].campaign_officer = true;
	}
	player_officer_links = std::move(candidate);
	return true;
}

void NativeSiegeSession::Core::player_officer_phase() {
	for (auto &link : player_officer_links) {
		auto &company = w.squads[link.company];
		const auto &figure = w.squads[link.figure];
		const auto *officer = first(figure.key.id);
		const bool nearby = officer && !officer->withdrawing && !figure.routed &&
				!company.members.empty() && !company.routed &&
				company.anchor.distance_squared_to(figure.anchor) <= double(link.range*link.range);
		const auto resolve = nearby ? link.resolve : 0;
		const auto steady = nearby ? link.steady : 0;
		const auto damage = nearby ? link.damage : 0;
		const auto guard = nearby ? link.guard + (
				link.ability == 1 && !orders[link.company].active() &&
				company.contact_until >= w.tick ? link.brace : 0) : 0;
		company.veteran_resolve += resolve - link.live_resolve;
		company.drill.steady += steady - link.live_steady;
		company.drill.damage_percent += damage - link.live_damage;
		company.drill.guard_percent += guard - link.live_guard;
		link.live_resolve = resolve;
		link.live_steady = steady;
		link.live_damage = damage;
		link.live_guard = guard;
		company.officer_aim = nearby && link.ability == 2 ? link.aim : 0;
		company.officer_engine = nearby && link.ability == 3 ? link.engine : 0;
		company.officer_charge = nearby && link.ability == 4 ? link.charge : 0;
		if (nearby && link.ability == 5 && !link.rally_used && company.shock >= link.trigger) {
			company.shock = std::max<int64_t>(0, company.shock - link.fallback);
			link.rally_used = true;
		}
	}
}

bool NativeSiegeSession::Core::follow_player_company(size_t index) {
	if (player_officer_links.empty() ||
			!w.actors[size_t(w.squads[index].members.front().id-1)].campaign_officer) return false;
	for (const auto &link : player_officer_links) {
		if (link.figure != index) continue;
		const auto &company = w.squads[link.company];
		auto &figure = w.squads[index];
		auto &o = orders[index];
		o.target = -1;
		o.mode = 2;
		figure.think_now = false;
		figure.thought_pass = figure.thought_tick = w.tick;
		if (company.members.empty() || company.routed) return true;
		const auto point = company.anchor - company.facing * float(link.spacing);
		if (map.bounds.has_point(point) && !map.blocked(figure.anchor, point, 0))
			move_anchor(index, point, 14);
		return true;
	}
	return BD_NO;
}
