#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"

namespace blackday {
using V = godot::Vector2;

// [COURTYARD_PAIR, first width, first order..., second order...].
// Exactly one single-squad LINE move and OPEN/CLOSE or HOLD_FIRE. No nesting.
bool NativeSiegeSession::Core::courtyard_pair(const I &p) {
	if (!defense.active || defense.raid || p.size()<10 || p.size()>142 || p.size()%2 ||
			p[1]<2 || p[1]>p.size()-4 || p[1]%2) return false;
	const auto one = p.slice(2,2+p[1]), two = p.slice(2+p[1]);
	const auto move = [](const I &a) {
		return a.size()==6 && (a[0]==LINE_MOVE || a[0]==NEXT_LINE) && a[1]==1 && a[5]==0;
	};
	const auto control = [&](const I &a) {
		if (a[0]==HOLD_FIRE) return a.size()==2 && defense_order(a);
		if ((a[0]!=OPEN && a[0]!=CLOSE) || a.size()>130 || !defense_order(a.slice(0,2))) return false;
		std::vector<bool> seen(w.squads.size());
		for (int64_t j=2;j<a.size();j+=2) {
			const auto id = a[j];
			if (id<=0 || size_t(id)>w.squads.size() || a[j+1]) return false;
			const auto i = size_t(id-1);
			if (seen[i] || w.squads[i].team!=0) return false;
			seen[i] = true;
		}
		return true;
	};
	if (move(one)) return control(two) && line_move(one,false);
	if (!move(two) || !control(one)) return false;
	if (!gate_op(one[0])) return line_move(two,false);
	auto geometry = map;
	preview_gate(one, geometry);
	return line_move(two,false,nullptr,&geometry);
}

// Used only after defense_order proved that any nested record is a legal control.
NativeSiegeSession::I NativeSiegeSession::Core::gate_packet(const I &p) {
	if (p.size()==2 && gate_op(p[0])) return p;
	if (!p.is_empty() && p[0]==COURTYARD_PAIR) {
		const auto second = 2+p[1];
		if (gate_op(p[2])) return p.slice(2,4);
		if (gate_op(p[second])) return p.slice(second,second+2);
	}
	return {};
}

// Admission runs before any purchase, RNG draw or crossing of the commit
// point. Only a homogeneous courtyard move batch can carry multiple orders.
bool NativeSiegeSession::Core::defense_order(const I &commands) {
	if (commands.is_empty()) return true;
	if (defense.raid) return false;
	const auto op = commands[0];
	if (op == LINE_MOVE || op == NEXT_LINE) return line_move(commands,false);
	if (op == SQUAD_BATCH) return squad_batch(commands,false);
	if (op == COURTYARD_PAIR) return courtyard_pair(commands);
	if (commands.size()!=2 && commands.size()!=4) return false;
	const auto id = commands[1];
	if (op >= OPEN && op <= LOWER)
		return commands.size()==2 && valid_gate(id) && w.sections[size_t(id)].hp > 0;
	auto *a = first(id);
	if (!a || a->team != 0) return false;
	const auto &s = w.squads[size_t(id-1)];
	if (s.routed) return false;
	const auto tags = w.definitions[size_t(a->def_id)].tags;
	if (op == FREE_FIRE || op == HOLD_FIRE || op == VOLLEY)
		return commands.size()==2 && (tags & BattleEvents::RANGED);
	if (commands.size()!=4 || s.wall_section >= 0 || airborne(*a)) return false;
	if (op == MOUNT) {
		const auto section = commands[2];
		return !commands[3] && section>=0 && size_t(section)<w.sections.size() &&
				w.sections[size_t(section)].hp > 0 && !w.sections[size_t(section)].captured &&
				(tags & BattleEvents::INFANTRY) &&
				!(tags & BattleEvents::CAVALRY) && a->radius <= 15;
	}
	if (op != MOVE) return false;
	const V destination{real_t(commands[2]),real_t(commands[3])};
	if (!map.bounds.has_point(destination) || s.anchor.distance_squared_to(destination) <= 1) return false;
	if (curtain::outside(map,s.anchor) || s.anchor.x >= map.x) return false;
	// A lone captain may ride from the yard to an unclaimed purse via
	// the open ford gate. No general outside orders, group or queue ABI.
	const bool outside = curtain::outside(map,destination) || destination.x >= map.x;
	if (outside) {
		const auto &b = defense.barn;
		if (!defense.ferry || b.gold <= 0 || b.taken || b.armed || destination != b.point ||
				s.members.size() != 1 || s.spirit.role != BattleSpirit::CAPTAIN) return false;
		const auto gate = size_t(water.primary_gate());
		if (gate >= map.front.size() || !map.front[gate].open || w.sections[gate].hp <= 0) return false;
	}
	const auto &d = roster[size_t(a->def_id)];
	const auto files = orders[size_t(id-1)].files;
	const double width = a->radius + double(files-1)*d.spacing*0.5;
	const double depth = a->radius + double((s.members.size()-1)/files)*d.spacing;
	const double clearance = std::hypot(width,depth)+2;
	if (!map.bounds.grow(real_t(-clearance)).has_point(destination)) return false;
	for (const auto &body : s.members)
		if (w.actors[size_t(body.id-1)].engaged_ticks) return false;
	return outside || map.step(s.anchor,destination,a->radius).is_equal_approx(destination);
}

void NativeSiegeSession::Core::to_wall(size_t index) {
	auto &o = orders[index];
	auto &s = w.squads[index];
	s.thought_tick = s.thought_pass = w.tick;
	s.think_now = false;
	o.every_tick = false;
	o.mode = 2;
	auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto primary = size_t(o.mount);
	o.mount = -1;
	if (w.sections[primary].hp <= 0 || s.wall_section >= 0) return;
	// SiegeOrders rechecks availability while walking. The request is not
	// itself a reservation. Alternate +1, -1 along the same straight wall.
	const auto run = curtain::run(map,primary);
	for (int64_t turn=0;turn<int64_t(w.sections.size())*2;++turn) {
		const auto candidate = int64_t(primary)+(turn+1)/2*(turn%2 ? 1 : -1);
		if (candidate<0 || size_t(candidate)>=w.sections.size() ||
				curtain::run(map,size_t(candidate))!=run || !reserve_modules(s,a,size_t(candidate),false)) continue;
		const auto &section = w.sections[size_t(candidate)];
		auto point = section.center-curtain::outward(run)*real_t(map.half+a.radius+4);
		if (run == curtain::WEST) point.x = real_t(map.rear+map.half+a.radius+4);
		constexpr double work_reach = 45;
		if (s.anchor.distance_to(point) > work_reach) {
			o.mount = int64_t(primary);
			move_anchor(index,point,work_reach*0.6);
		} else {
			Lane lane;
			if (!occupy(index,size_t(candidate),lane)) w.aborted = true;
		}
		return;
	}
}

// AlliedWalkaround: only player travel, only when the route is already
// straight. Both legs must clear the wall and the field works.
V NativeSiegeSession::Core::around(size_t i, V goal, V geometric) {
	auto &o = orders[i];
	const auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	if (!goal.is_equal_approx(geometric)) {
		o.detour = 0;
		return geometric;
	}
	if (o.detour == 2) {
		if (s.anchor.distance_squared_to(o.side)>1) return o.side;
		o.detour = 1;
	}
	if (o.detour == 1) {
		if (s.anchor.distance_squared_to(o.exit)>1) return o.exit;
		o.detour = 0;
	}
	if ((w.tick+s.key.id)%10) return geometric;
	const auto offset = goal-s.anchor;
	const double length = offset.length();
	const double half = std::max(a.radius,double(o.files)*formation_spacing(i,roster[size_t(a.def_id)])*0.5);
	if (length < half+32) return geometric;
	const V direction = offset / real_t(length);
	const V across(direction.y,-direction.x);
	const double reach = std::min(190.0,length-a.radius);
	bool blocked = false;
	double far = 0, low = 0, high = 0;
	for (auto id : bodies.query(s.anchor,385)) {
		const auto &u = w.actors[id];
		if (!u.alive || u.team!=s.team || u.squad_id==s.key.id || u.z>0 || u.engaged_ticks || airborne(u) ||
				u.def_id == defense.evacuation.type) continue;
		const auto &other = orders[size_t(u.squad_id-1)];
		if (other.mode!=2 || other.focus>0 || other.marching || other.seeking || other.retreat) continue;
		const auto delta = u.position - s.anchor;
		const double forward = delta.dot(direction), lateral = delta.dot(across);
		if (forward < -u.radius || forward > reach || std::abs(lateral)>195) continue;
		const auto guard = u.radius+half+12;
		blocked |= std::abs(lateral)<guard;
		far = std::max(far,forward+u.radius);
		low = std::min(low,lateral-guard);
		high = std::max(high,lateral+guard);
	}
	if (!blocked) return geometric;
	const auto clear = [&](V from, V to) {
		return to.clamp(map.bounds.position,map.bounds.get_end()).is_equal_approx(to) &&
				map.step(from,to,a.radius).is_equal_approx(to) && map.slide(from,to,a.radius).is_equal_approx(to);
	};
	const auto next = std::min(length,far+half+12);
	double best = siege_shadow::inf;
	for (double lateral : {low,high}) {
		if (std::abs(lateral)>195) continue;
		const auto side = s.anchor + across*real_t(lateral);
		const auto out = side + direction*real_t(next);
		if (!clear(s.anchor,side) || !clear(side,out) || !clear(out,goal)) continue;
		const double cost = std::abs(lateral)+out.distance_to(goal);
		if (cost<best) {
			best=cost;
			o.side=side;
			o.exit=out;
			o.detour=2;
		}
	}
	return o.detour ? o.side : geometric;
}
} // namespace blackday
