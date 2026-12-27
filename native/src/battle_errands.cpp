#include "native_siege_session.h"
#include "battle_ring.hpp"
#include "battle_events.hpp"

#include <cstring>

// Work ordered from afar (SiegeOrders._player_task): mend a wall, push a ladder off, light the
// tar or a wooden engine, countermine, attack an engine. battle_defense_orders.cpp does the
// work itself and takes it on only from where it can begin at once. An errand remembers the
// work and sends the squad there by an ordinary order, a march or a climb, and hands over as
// soon as the work can begin. Any other order of the player ends it.
namespace blackday {
using V = godot::Vector2;

namespace {
constexpr int64_t PATIENCE = 20*240; // an engine may take minutes to come within reach
constexpr int LEGS = 3; // the engine rolls on while the squad walks: set out again after it
constexpr double WALL_STRIKE = 150; // SiegeOrders.WALL_STRIKE_REACH

int64_t raw32(real_t value) {
	int32_t bits;
	const float one = float(value);
	std::memcpy(&bits,&one,sizeof bits);
	return bits;
}
} // namespace

bool NativeSiegeSession::Core::gates_mended() const {
	const auto &t = defense.work;
	if (t.smithy_idle) return false;
	for (size_t i=0;i<t.sites.size();++i)
		if (t.sites[i].forge && i<defense.yard.size() && defense.yard[i].hp<=0) return false;
	return true;
}

// SiegeBattle.needs_repair for the sappers of the garrison.
bool NativeSiegeSession::Core::needs_mending(int64_t section) const {
	if (section<0 || size_t(section)>=w.sections.size() || repairs<=0) return false;
	const auto &part = w.sections[size_t(section)];
	if (part.captured || part.field) return false;
	if (part.flammable_gate) {
		if (!gates_mended()) return false;
		if (part.hp<=0) {
			// A ruined gate may be raised only by a real town's staffed forge.
			// The old/untyped workless packets do not name the smithy and market.
			const auto &work = defense.work;
			if (!defense.town || !work.enabled ||
					std::count_if(work.sites.begin(),work.sites.end(),[](const auto &site) { return site.forge; })<2)
				return false;
		}
	}
	if (part.hp<part.max_hp) return true;
	return std::any_of(w.towers.begin(),w.towers.end(),[&](const auto &t) {
		return !t.on_field && t.section==section && t.hp>0 && t.hp<t.max_hp;
	});
}

bool NativeSiegeSession::Core::work_allowed(size_t i, const Errand &e) {
	if (e.op==LIGHT_TAR) return light_tar_allowed(i,e.target);
	if (e.op==SAPPER_REPAIR) return repair_allowed(i,e.target);
	return e.mode ? engine_work_allowed(i,e.target,e.mode) :
			defense_engine_allowed(i,e.target) || engine_from_wall(i,e.target) || camp_near(i,e.target);
}

// The enemy's camp on the field is a target like an engine for whoever is out there.
bool NativeSiegeSession::Core::camp_near(size_t i, int64_t target) const {
	if (!defense.commanded || target<=0 || size_t(target)>w.machines.size()) return false;
	const auto &s = w.squads[i];
	const auto &m = w.machines[size_t(target-1)];
	const auto out = [&](V p) { return p.x>=map.x || curtain::outside(map,p); };
	return m.action==BattleMachine::CAMP && m.hp>0 && m.phase<BattleMachine::SPENT &&
			s.wall_section<0 && s.climb_machine<0 && out(s.anchor) && out(m.position);
}

// Whoever stands on the wall an engine works at strikes it from there: bows in their reach,
// everybody else when it is at the foot of the wall (SiegeOrders._hit_engine).
bool NativeSiegeSession::Core::engine_from_wall(size_t i, int64_t target) {
	if (!defense.commanded || target<=0 || size_t(target)>w.machines.size()) return false;
	const auto &s = w.squads[i];
	const auto &m = w.machines[size_t(target-1)];
	if (m.hp<=0 || m.phase>=BattleMachine::SPENT || m.action==BattleMachine::CAMP ||
			(m.phase==BattleMachine::APPROACH && m.bearers>0) ||
			s.wall_section<0 || s.wall_modules.empty() || s.climb_machine>=0) return false;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	const double away = s.anchor.distance_to(m.position);
	if ((d.tags & BattleEvents::RANGED) && !orders[i].hold_fire)
		return away<=(d.reach+a.radius+12+wall_reach)*0.9 && !map.blocked(s.anchor,m.position,a.z);
	return away<=WALL_STRIKE+a.radius && posted_at(s,m.target_section) &&
			w.sections[size_t(m.target_section)].hp>0;
}

bool NativeSiegeSession::Core::posted_at(const BattleSquad &s, int64_t section) const {
	return section>=0 && size_t(section)<w.sections.size() && s.wall_section>=0 && (s.wall_section==section ||
			std::find(s.wall_modules.begin(),s.wall_modules.end(),section)!=s.wall_modules.end());
}

// Whether this squad can ever do that work: who it takes, and that there is still work.
bool NativeSiegeSession::Core::errand_fits(size_t i, const Errand &e) {
	if (!defense.commanded || orders[i].wave.royal) return false;
	const auto &s = w.squads[i];
	if (s.members.empty() || s.routed || s.climb_machine>=0) return false;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	const bool sapper = (tags & BattleEvents::SAPPER)!=0, rider = (tags & BattleEvents::CAVALRY)!=0;
	if (e.op==SAPPER_REPAIR) return sapper && needs_mending(e.target);
	if (e.op==LIGHT_TAR) return tar_at(e.target)!=nullptr;
	if (e.op!=DEFENDER_ENGINE || e.mode<0 || e.mode>3 || e.target<=0 || size_t(e.target)>w.machines.size()) return false;
	const auto &m = w.machines[size_t(e.target-1)];
	if (m.key.id!=e.target || m.hp<=0 || m.phase>=BattleMachine::SPENT) return false;
	const bool carried = m.phase==BattleMachine::APPROACH && m.bearers>0;
	const bool wall = m.target_section>=0 && size_t(m.target_section)<w.sections.size() &&
			w.sections[size_t(m.target_section)].hp>0 && !w.sections[size_t(m.target_section)].captured;
	if (e.mode==0) return m.action!=BattleMachine::DIG && (!carried || first(m.bearers));
	if (e.mode==1) return m.action==BattleMachine::ACCESS_WORK && !rider && wall;
	if (e.mode==2) return m.wood && !carried;
	return m.action==BattleMachine::DIG && sapper && wall &&
			curtain::run(map,size_t(m.target_section))!=curtain::WEST;
}

// The order that brings the squad to its work; empty when there is no way.
NativeSiegeSession::I NativeSiegeSession::Core::errand_leg(size_t i, const Errand &e) {
	const auto &s = w.squads[i];
	const auto id = s.key.id;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	const auto march = [&](V to) {
		I p;
		for (const int64_t v : {int64_t(LINE_MOVE),int64_t(1),raw32(to.x),raw32(to.y),id,int64_t(0)}) p.push_back(v);
		return s.anchor.distance_squared_to(to)>1 && line_move(p,false) ? p : I();
	};
	const auto climb = [&](int64_t section) {
		I p;
		if (section<0 || size_t(section)>=w.sections.size() || w.sections[size_t(section)].hp<=0 || w.sections[size_t(section)].captured ||
				posted_at(s,section) || !(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::CAVALRY) || a.radius>15) return p;
		if (s.wall_section>=0 && !shared_shooter(s,a) && !changes_field(s,section) && wall_walk_plan(i,section)<0)
			return march(curtain::inner_foot(map,w.sections[size_t(section)],a.radius+4)); // down, and up again there
		for (const int64_t v : {int64_t(MOUNT),id,section,int64_t(0)}) p.push_back(v);
		return p;
	};
	if (e.op==SAPPER_REPAIR) return march(repair_point(e.target,a));
	V place;
	int64_t section = e.target;
	bool shoots = false;
	if (e.op==LIGHT_TAR) {
		place = tar_at(e.target)->position;
	} else {
		const auto &m = w.machines[size_t(e.target-1)];
		section = m.target_section;
		place = m.position;
		if (e.mode==1) return climb(section);
		if (e.mode==3) return march(V(real_t(map.x-map.half-a.radius-4),w.sections[size_t(section)].center.y));
		shoots = e.mode==0 && (tags & BattleEvents::RANGED) && !orders[i].hold_fire &&
				!(m.phase==BattleMachine::APPROACH && m.bearers>0);
	}
	const bool inside = s.wall_section>=0 || (s.anchor.x<map.x && !curtain::outside(map,s.anchor));
	const bool out = place.x>=map.x || curtain::outside(map,place);
	// Bows go up on the wall rather than out through the gate; the rest only if they must.
	if (inside && out && shoots) {
		const auto up = climb(section);
		if (!up.is_empty()) return up;
	}
	const auto on = march(place);
	return on.is_empty() && inside && out ? climb(section) : on;
}

void NativeSiegeSession::Core::set_out(size_t i, const I &leg, const Errand &e) {
	auto &o = orders[i];
	if (leg[0]==MOUNT) {
		order_mount(i,leg[2]);
	} else if (!line_move(leg,true)) {
		o.errand = {};
		return;
	}
	o.next.clear();
	o.errand = e;
}

bool NativeSiegeSession::Core::errand_order(size_t i, const Errand &e, bool apply) {
	if (work_allowed(i,e)) {
		if (apply && talk.active()) TalkTurn(talk,w,bodies).heard(i,false);
		if (apply) begin_work(i,e);
		return true;
	}
	if (!errand_fits(i,e)) return BD_NO;
	const auto leg = errand_leg(i,e);
	// Already on the wall it is to work from: it waits there for the engine.
	const bool waits = leg.is_empty() && e.op==DEFENDER_ENGINE && e.mode<3 && e.mode!=2 &&
			posted_at(w.squads[i],w.machines[size_t(e.target-1)].target_section);
	if (leg.is_empty() && !waits) return BD_NO;
	if (!apply) return true;
	auto wanted = e;
	wanted.until = w.tick+PATIENCE;
	wanted.legs = 1;
	if (waits) {
		if (talk.active()) TalkTurn(talk,w,bodies).heard(i,false);
		orders[i].next.clear();
		orders[i].errand = wanted;
	} else set_out(i,leg,wanted);
	return true;
}

// On the way, every time the squad decides: is the work within reach, is it still wanted?
void NativeSiegeSession::Core::errand_step(size_t i) {
	auto &o = orders[i];
	const auto e = o.errand;
	const auto &s = w.squads[i];
	if (w.tick>=e.until || !errand_fits(i,e)) {
		o.errand = {};
		return;
	}
	if (work_allowed(i,e)) {
		begin_work(i,e);
		return;
	}
	if (o.marching || o.mount>=0 || !s.wall_walk_path.empty() || (s.wall_section>=0 && o.direct)) return;
	const auto leg = errand_leg(i,e);
	if (leg.is_empty()) {
		if (s.wall_section<0) o.errand = {};
		return; // on the wall: until the engine comes
	}
	if (e.legs>=LEGS) {
		o.errand = {};
		return;
	}
	auto again = e;
	++again.legs;
	set_out(i,leg,again);
}

void NativeSiegeSession::Core::begin_work(size_t i, const Errand &e) {
	auto &o = orders[i];
	o.errand = {};
	o.next.clear();
	o.focus = o.target = o.mount = -1;
	o.marching = o.direct = o.seeking = o.retreat = o.keep_priority = false;
	o.detour = 0;
	o.progress = {};
	o.defender_engine = e.op == DEFENDER_ENGINE ? e.target : -1;
	o.engine_mode = e.op == DEFENDER_ENGINE ? e.mode : 0;
	o.engine_due = 0;
	o.tar_job = e.op == LIGHT_TAR ? e.target : -1;
	o.repair_job = e.op == SAPPER_REPAIR ? e.target : -1;
	o.repair_due = 0;
	w.squads[i].think_now = true;
}
} // namespace blackday
