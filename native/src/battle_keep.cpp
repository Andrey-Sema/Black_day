#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_formation.hpp"
#include <cstring>
#include <godot_cpp/variant/array.hpp>

namespace blackday {
namespace {
using siege_shadow::vec;

bool integer(double value, double low, double high) {
	return value >= low && value <= high && value == std::floor(value);
}

int64_t event_bits(double value) {
	int64_t raw = 0;
	static_assert(sizeof(raw) == sizeof(value));
	std::memcpy(&raw,&value,sizeof(raw));
	return raw;
}
}

bool NativeSiegeSession::Core::read_keep(const F &data) {
	if (!defense.active || data.size() < 11 || !integer(data[0],1,2) || data[1] != 1 ||
			data[2] != (data[0] == 2 ? 2 : 0) || (data[0] == 1 && data.size() != 11) ||
			!integer(data[3],0,double(roster.size())-2) || !integer(data[4],0,32) ||
			!integer(data[5],1,100) || !(data[6] > 0 && data[6] <= 512) ||
			!(data[7] > 0 && data[7] <= 512) || !(data[8] > 0 && data[8] <= 2048)) return false;
	auto &q = keep_defense;
	q.level = int64_t(data[0]); q.guard = int64_t(data[1]); q.swords = int64_t(data[2]);
	q.archer = int64_t(data[3]); q.arrows = int64_t(data[4]); q.retarget = int64_t(data[5]);
	q.spread = data[6]; q.elevation = data[7]; q.guard_range = data[8];
	q.post = vec(data[9],data[10]);
	const auto index = size_t(q.archer);
	const auto &d = w.definitions[index];
	return roster[index].team == 0 && d.projectile == 1 && d.reach > 0 && d.speed > 0 &&
			map.bounds.has_point(q.post) &&
			map.bounds.has_point(keep+vec(q.spread,0)) && map.bounds.has_point(keep-vec(q.spread,0)) &&
			(q.level == 1 || read_castle_events(data.slice(11,data.size())));
}

bool NativeSiegeSession::Core::keep_roster() {
	auto &q = keep_defense;
	if (!q.level) return true;
	const auto id = size_t(q.guard-1);
	if (id >= w.squads.size()) return false;
	const auto &s = w.squads[id];
	if (s.team || s.anchor != q.post || s.facing != vec(0,1) ||
			s.members.empty() || s.wall_section >= 0 || orders[id].stance != 1) return false;
	const auto type = size_t(w.actors[size_t(s.members.front().id-1)].def_id);
	const auto tags = w.definitions[type].tags;
	if (!(tags & BattleEvents::INFANTRY) || !(tags & BattleEvents::POLEARM) ||
			(tags & (BattleEvents::CAVALRY | BattleEvents::RANGED)) ||
			s.members.size() != size_t(roster[type].size)) return false;
	if (q.level == 1) return true;
	const auto swords = size_t(q.swords-1);
	if (swords >= w.squads.size()) return false;
	const auto &garrison = w.squads[swords];
	if (!valid_gate(gate) || size_t(gate) >= map.front.size() || garrison.team || garrison.members.empty() || garrison.wall_section >= 0 ||
			garrison.facing != vec(1,0) || orders[swords].stance != 2 ||
			garrison.anchor != vec(map.x-map.half-70,map.front[size_t(gate)].middle())) return false;
	const auto stock = size_t(w.actors[size_t(garrison.members.front().id-1)].def_id);
	const auto stock_tags = w.definitions[stock].tags;
	if (!(stock_tags & BattleEvents::INFANTRY) || (stock_tags & (BattleEvents::CAVALRY | BattleEvents::RANGED)) ||
			garrison.members.size() != size_t(roster[stock].size)) return false;
	for (const auto &wall : w.sections)
		if (wall.hp > 0 && !wall.flammable_gate) q.events.watch_walls.push_back(wall.key.id);
	for (const auto &tower : w.towers)
		if (tower.hp > 0) q.events.watch_towers.emplace_back(tower.key.id,tower.hp);
	return true;
}

bool NativeSiegeSession::Core::keep_fire() {
	auto &q = keep_defense;
	if (!q.level || keep_hp <= 0) return true;
	const auto type = size_t(q.archer);
	const auto &d = w.definitions[type];
	BattleEvents events(w);
	BattleActor a;
	a.key = {-1,w.generation}; a.team = 0; a.def_id = q.archer;
	a.radius = roster[type].radius; a.z = q.elevation;
	for (size_t i=0;i<q.ready.size();++i) {
		if (q.ready[i]>w.tick) continue;
		a.position = keep+vec(i ? q.spread : -q.spread,0);
		const BattleActor *target = nullptr;
		double best = d.reach;
		for (const auto j : bodies.query(a.position,d.reach+a.radius+max_body_radius)) {
			const auto &candidate = w.actors[j];
			if (!candidate.alive || candidate.team != 1) continue;
			const double gap = std::max(0.0,double(a.position.distance_to(candidate.position))-a.radius-candidate.radius);
			if (gap <= best && (!target || gap < best || candidate.key.id < target->key.id)) {
				best = gap;
				target = &candidate;
			}
		}
		if (!target) { q.ready[i] = w.tick + q.retarget; continue; }
		for (int64_t shot=0;shot<q.arrows;++shot)
			if (events.window_shot(a,*target) != BattleEvents::APPLIED) return false;
		q.ready[i] = w.tick+d.attack_interval;
	}
	return true;
}

void NativeSiegeSession::Core::keep_duty(size_t index) {
	const auto &q = keep_defense;
	auto &guard = w.squads[index];
	auto &o = orders[index];
	const double range = q.guard_range*q.guard_range;
	const auto intruder = [&](const BattleSquad &s) {
		return s.team == 1 && !s.routed && !s.members.empty() &&
				!airborne(w.actors[size_t(s.members.front().id-1)]) &&
				s.anchor.distance_squared_to(keep) <= range && !curtain::outside(map,s.anchor);
	};
	if (o.target > 0 && (size_t(o.target) > w.squads.size() || !intruder(w.squads[size_t(o.target-1)])))
		o.target = -1;
	if ((w.tick+guard.key.id) % q.retarget == 0) {
		double best = siege_shadow::inf;
		for (const auto j : anchors.query(keep,q.guard_range)) {
			const auto &other = w.squads[j];
			if (!intruder(other)) continue;
			const double distance = guard.anchor.distance_squared_to(other.anchor);
			if (distance < best || (distance == best && o.target > 0 && other.key.id < o.target)) {
				best = distance;
				o.target = other.key.id;
			}
		}
	}
	if (o.target > 0) { fight(index,true); return; }
	const auto *a = first(guard.key.id);
	if (!a) return;
	const bool arrived = move_anchor(index,q.post,a->radius,1.0,true);
	o.mode = arrived ? 2 : 0;
	guard.think_now = false;
	guard.thought_pass = guard.thought_tick = w.tick;
}


bool NativeSiegeSession::Core::read_castle_events(const F &data) {
	auto &e = keep_defense.events;
	int64_t at = 0;
	bool ok = true;
	auto number = [&](double low, double high) {
		if (at >= data.size()) { ok = false; return 0.0; }
		const double value = data[at++];
		if (!(value >= low && value <= high)) { ok = false; return 0.0; }
		return value;
	};
	auto whole = [&](double low, double high) {
		const auto value = number(low,high);
		if (value != std::floor(value)) ok = false;
		return int64_t(value);
	};
	auto point = [&]() {
		const auto x = number(-100000,100000), y = number(-100000,100000);
		const auto position = vec(x,y);
		if (!map.bounds.has_point(position)) ok = false;
		return position;
	};
	auto record = [&](std::vector<int64_t> &values, int low, int high) {
		const auto count = whole(0,128);
		for (int64_t j=0;j<count;++j) {
			const auto id = whole(low,high);
			if (std::find(values.begin(),values.end(),id)!=values.end()) ok = false;
			values.push_back(id);
		}
	};
	e.day = whole(1,100); e.room = whole(0,128);
	e.cavalry_day = whole(0,double(e.day)); e.gold_day = whole(0,double(e.day));
	e.guard_used = whole(0,1)!=0;
	e.vassal_period = whole(1,100000); e.vassal_chance = whole(0,10000);
	e.speed = number(0.001,10000); e.spacing = whole(0,10000);
	e.gold_period = whole(1,100000); e.gold_chance = whole(0,10000);
	e.gold_min = whole(0,100000); e.gold_max = whole(double(e.gold_min),100000);
	e.gold_cap = whole(0,1000000);
	e.walls_needed = whole(1,128); e.towers_needed = whole(1,128);
	e.guard_offset = number(0,512); e.guard_lateral = number(0,512);
	e.guard_margin = number(1,128);
	const auto well = point();
	const double width = number(1,512), height = number(1,512);
	e.well_clear = siege_shadow::rect(well.x,well.y,width,height);
	for (auto &muster : e.muster_points) muster = point();
	const auto route_size = whole(2,5);
	for (int64_t i=0;i<route_size;++i) e.route.push_back(point());
	record(e.breaches,0,512);
	record(e.hit_towers,-10000,30000);
	for (size_t i=0;i<e.troops.size();++i) {
		auto &troop = e.troops[i];
		troop.type = whole(0,double(roster.size())-2);
		troop.morale = whole(0,1000);
		troop.veteran = whole(-100,1000);
		auto &d = troop.drill;
		d = {whole(-100,1000),whole(0,1000),whole(-100,1000),whole(0,1000),
				whole(0,100),whole(0,100),whole(0,100),whole(0,100),whole(0,1000),
				whole(0,1000),whole(0,1000),whole(0,100)};
		const auto type = size_t(troop.type);
		const auto tags = w.definitions[type].tags;
		if (roster[type].team || bool(tags & BattleEvents::CAVALRY) != (i == 0) ||
				(i && (!(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::RANGED)))) return false;
		for (size_t j=0;j<i;++j) if (e.troops[j].type == troop.type) return false;
	}
	return ok && at == data.size() && map.bounds.encloses(e.well_clear) &&
			e.route.back() == e.muster_points[0] && e.gold_cap >= 0;
}

bool NativeSiegeSession::Core::is_castle_guard(int64_t id) const {
	const auto &guards = keep_defense.events.guards;
	return std::find(guards.begin(),guards.end(),id)!=guards.end();
}

bool NativeSiegeSession::Core::castle_event_spawn(int index, godot::Vector2 point, bool &mustered) {
	auto &e = keep_defense.events;
	const auto &troop = e.troops[size_t(index)];
	const auto type = size_t(troop.type);
	const auto &d = roster[type];
	formation::Landing q;
	q.preferred = q.old_anchor = point;
	q.courtyard = siege_shadow::rect(map.rear + map.half,map.north + map.half,
			map.x - map.rear - 2*map.half,map.south - map.north - 2*map.half);
	if (!index) q.keep_clear = e.well_clear;
	q.radius = d.radius;
	BattleSquad shape;
	shape.anchor = point;
	shape.facing = vec(1,0);
	const auto files = size_t((d.size+d.ranks-1)/d.ranks);
	for (size_t i=0;i<size_t(d.size);++i) q.original_slots.push_back(slot(shape,d,files,i));
	auto clear = [&](godot::Vector2 candidate) {
		if (!defense.clear(candidate,d.radius)) return false;
		for (const auto j : bodies.query(candidate,d.radius+max_body_radius)) {
			const auto &body = w.actors[j];
			const auto gap = body.radius+d.radius;
			if (body.alive && body.z == 0 && candidate.distance_squared_to(body.position) < gap*gap) return false;
		}
		return true;
	};
	godot::Vector2 at;
	mustered = formation::landing(q,map,clear,at);
	if (!mustered) return true;
	if (w.actors.size()+size_t(d.size)>MAX_ACTORS || !enlist(type,at,d.size,vec(1,0)) || !talk.enlist(w,type))
		return false;
	auto &s = w.squads.back();
	orders.back().stance = 2;
	if (talk.active()) talk.speakers.back().holds = true;
	s.spirit.baseline = troop.morale;
	s.spirit.initial = d.size;
	s.veteran_resolve = troop.veteran;
	s.drill = troop.drill;
	if (!index) e.cavalry.push_back(s.key.id);
	else {
		e.guards.push_back(s.key.id);
		s.spirit.resolve = 0;
		if (e.has_target) {
			const auto court = q.courtyard.grow(real_t(-e.guard_margin));
			const auto target = e.target.clamp(court.position,court.get_end());
			const auto face = at.is_equal_approx(target) ? vec(1,0) : at.direction_to(target);
			start_order(w.squads.size()-1,Intent{target,face,-1,true});
		}
	}
	return true;
}

bool NativeSiegeSession::Core::castle_event_step() {
	if (keep_defense.level != 2) return true;
	auto &e = keep_defense.events;
	auto roll = [&](int field, int64_t chance) {
		godot::Array words;
		words.append(int64_t(defense.rules.seed)); words.append(e.day); words.append(w.tick);
		words.append(field); words.append(424739);
		return int64_t(words.hash()%10000U)<chance;
	};
	if (e.cavalry_day != e.day && e.room-int64_t(raid_hire_state.hired.size())>=2 &&
			w.tick%e.vassal_period==0 && roll(1,e.vassal_chance)) {
		e.cavalry_day = e.day;
		e.roll_start = w.tick;
		e.pending = 2;
		if (raid_hire_state.enabled) raid_hire_state.room = std::min(raid_hire_state.room,e.room-2);
	}
	if (e.gold_day != e.day && w.tick%e.gold_period==0 && roll(2,e.gold_chance)) {
		e.gold_day = e.day;
		godot::Array words;
		words.append(int64_t(defense.rules.seed)); words.append(e.day); words.append(463193);
		const auto span = uint32_t(e.gold_max-e.gold_min+1);
		e.recovered = std::min(e.gold_min+int64_t(words.hash()%span),e.gold_cap);
		if (raid_hire_state.enabled) raid_hire_state.budget += e.recovered;
		w.find.cap = std::max<int64_t>(0,w.find.cap-e.recovered);
	}
	if (e.pending && w.tick%5==0) {
		const auto ordinal = size_t(2-e.pending);
		const auto elapsed = w.tick-e.roll_start-int64_t(ordinal)*e.spacing;
		double distance = 0;
		for (size_t k=1;k<e.route.size();++k) distance += e.route[k-1].distance_to(e.route[k]);
		if (elapsed>=0 && double(elapsed)*e.speed/20>=distance) {
			bool mustered = false;
			if (!castle_event_spawn(0,e.muster_points[ordinal],mustered)) return false;
			if (mustered) --e.pending;
		}
	}
	if (!e.guard_used) {
		for (const auto id : e.watch_walls) {
			const auto &wall = w.sections[size_t(id)];
			if (wall.hp || std::find(e.breaches.begin(),e.breaches.end(),id)!=e.breaches.end()) continue;
			if (e.breaches.size()<128) e.breaches.push_back(id);
			e.has_target = true;
			e.target = wall.center+(wall.horizontal ? vec(0,map.half+42) : vec(wall.front ? -map.half-42 : map.half+42,0));
			if (wall.horizontal && curtain::run(map,size_t(id))==curtain::SOUTH) e.target = wall.center-vec(0,map.half+42);
		}
		for (const auto &watched : e.watch_towers) {
			if (std::find(e.hit_towers.begin(),e.hit_towers.end(),watched.first)!=e.hit_towers.end()) continue;
			const auto tower = std::find_if(w.towers.begin(),w.towers.end(),[&](const auto &t){return t.key.id==watched.first;});
			if (tower==w.towers.end() || tower->hp>=watched.second) continue;
			if (e.hit_towers.size()<128) e.hit_towers.push_back(watched.first);
			e.has_target = true;
			e.target = tower->position;
		}
		if (int64_t(e.breaches.size())>=e.walls_needed || int64_t(e.hit_towers.size())>=e.towers_needed) {
			e.guard_used = true;
			e.guard_pending = 2;
		}
	}
	if (w.tick%5==0) {
		while (e.guard_pending > 0) {
			const int index = 3-int(e.guard_pending);
			bool mustered = false;
			const auto desired = keep+vec(radius+e.guard_offset,index==1 ? -e.guard_lateral : e.guard_lateral);
			if (!castle_event_spawn(index,desired,mustered)) return false;
			if (!mustered) break;
			--e.guard_pending;
		}
	}
	return true;
}

NativeSiegeSession::I NativeSiegeSession::Core::keep_snapshot() const {
	I out;
	const auto &q = keep_defense;
	if (!q.level) return out;
	for (const auto value : {q.level,q.guard,q.swords,q.ready[0],q.ready[1]}) out.append(value);
	return out;
}

NativeSiegeSession::I NativeSiegeSession::Core::castle_event_snapshot() const {
	I out;
	if (keep_defense.level != 2) return out;
	const auto &e = keep_defense.events;
	for (const auto value : {e.day,e.cavalry_day,e.gold_day,int64_t(e.guard_used),e.recovered,
			e.roll_start,e.pending,e.guard_pending,int64_t(e.has_target)}) out.append(value);
	if (e.has_target) { out.append(event_bits(e.target.x)); out.append(event_bits(e.target.y)); }
	for (const auto *list : {&e.breaches,&e.hit_towers,&e.cavalry,&e.guards}) {
		out.append(int64_t(list->size()));
		for (const auto id : *list) out.append(id);
	}
	return out;
}

} // namespace blackday
