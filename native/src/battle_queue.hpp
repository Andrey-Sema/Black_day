#pragma once
#include "battle_formation.hpp"

namespace blackday::formation {
// A single queue policy for an approach, a ladder and an occupied wall face.
// Only ground formations already holding in this decision pass can reserve space.
template<class Session>
godot::Vector2 line_up(const Session &session, size_t index, godot::Vector2 entry, double side, bool along) {
	const auto &w = session.w;
	const auto &orders = session.orders;
	const auto &map = session.map;
	const auto &roster = session.roster;
	const auto &ladder = session.ladder;
	const auto &s = w.squads[index];
	const auto extent = [&](size_t j) {
		const auto &other = w.squads[j];
		const auto &b = w.actors[size_t(other.members.front().id - 1)];
		const auto files = orders[j].files;
		const double spacing = session.formation_spacing(j,roster[size_t(b.def_id)]);
		return formation::WaitingSquad{other.key.id,other.anchor,b.radius,double(files)*spacing,
				b.radius + double((other.members.size()-1)/files)*spacing};
	};
	std::vector<formation::WaitingSquad> allies;
	for (size_t j=0; j<w.squads.size(); ++j) {
		const auto &other = w.squads[j];
		if (j!=index && other.team==s.team && !other.members.empty() && !other.routed &&
				other.wall_section<0 && orders[j].mode==2) allies.push_back(extent(j));
	}
	return formation::waiting(extent(index),allies,entry,side,map.bounds,along,ladder.gap,9,ladder.limit)
			.clamp(w.combat.field_min,w.combat.field_max);
}
} // namespace blackday::formation
