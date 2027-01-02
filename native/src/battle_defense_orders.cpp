#include "native_siege_session.h"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_siege.hpp"
#include "battle_structures.hpp"

namespace blackday {
using V = godot::Vector2;

// [DEFENSE_PAIR, first width, first order..., second order...]. Do not
// flatten two player entries or permit nested/partial/ambiguous packets.
bool NativeSiegeSession::Core::defense_pair(const I &p) {
	if (!defense.commanded || p.size()<8 || p.size()>MAX_ORDER || p.size()%2 ||
			p[1]<2 || p[1]>p.size()-4 || p[1]%2) return BD_NO;
	const auto move_ok = [](const I &order) {
		return order[0]==MOVE || ((order[0]==LINE_MOVE || order[0]==NEXT_LINE) && order[1]==1);
	};
	const auto control_ok = [&](const I &control) {
		if (control[0]==HOLD_FIRE) return defense_order(control);
		if ((control[0]!=OPEN && control[0]!=CLOSE) || size_t(control.size())>2+2*w.squads.size() || !defense_order(control.slice(0,2))) return false;
		std::vector<bool> seen(w.squads.size());
		for (int64_t at=2;at<control.size();at+=2) {
			const auto id = control[at];
			if (id<=0 || size_t(id)>w.squads.size() || control[at+1]) return false;
			const auto i = size_t(id-1);
			if (seen[i] || w.squads[i].team!=0) return false;
			seen[i] = true;
		}
		return true;
	};
	const auto one = p.slice(2,2+p[1]), two = p.slice(2+p[1]);
	if (move_ok(one)) return control_ok(two) && defense_order(one);
	if (!move_ok(two) || !control_ok(one)) return BD_NO;
	if (!gate_op(one[0])) return defense_order(two);
	auto preview = map;
	preview_gate(one,preview);
	return defense_order(two,&preview);
}

// [ORDER_LIST, count, (width, 0, order...)...]: unlike orders given in one pause. Each must
// be possible now; it is checked once more when its turn comes, after the ones before it.
bool NativeSiegeSession::Core::each_order(const I &p, const std::function<bool(const I &)> &body) {
	if (p.size()<2 || p[1]<1) return false;
	int64_t at = 2;
	for (int64_t j=0; j<p[1]; ++j) {
		if (p.size()-at<4 || p[at+1]) return false;
		const auto width = p[at];
		at += 2;
		if (width<2 || width%2 || width>p.size()-at) return false;
		const auto order = p.slice(at,at+width);
		if (order[0]==ORDER_LIST || order[0]==TRIAL || !body(order)) return false;
		at += width;
	}
	return at==p.size();
}

bool NativeSiegeSession::Core::order_list(const I &p) {
	return defense.commanded && p.size()<=MAX_ORDER &&
			(!raid_hire_state.enabled || raid_quote_plan(p)==RAID_OK) &&
			each_order(p,[&](const I &order) { return defense_order(order) && validate_orders(order); });
}

// Only call on a validated packet. The wave planner sees the gate
// transition before any purchases, even when it was the second click.
NativeSiegeSession::I NativeSiegeSession::Core::gate_packet(const I &p) {
	if (!p.is_empty() && p[0]==ORDER_LIST) {
		I gates;
		each_order(p,[&](const I &order) { gates.append_array(gate_packet(order)); return true; });
		return gates;
	}
	if (p.size()==2 && gate_op(p[0])) return p;
	if (!p.is_empty() && p[0]==DEFENSE_PAIR) {
		if (gate_op(p[2])) return p.slice(2,4);
		if (gate_op(p[2+p[1]])) return p.slice(2+p[1],4+p[1]);
	}
	return {};
}

// Admission runs before any purchases, RNG draw or effect publication.
bool NativeSiegeSession::Core::defense_order(const I &commands, const siege_shadow::Map *preview) {
	if (commands.is_empty()) return true;
	const auto op = commands[0];
	if (op == TRIAL) return trial_allowed(commands);
	if (op == ORDER_LIST) return order_list(commands);
	if (op == DEFENSE_PAIR) return defense_pair(commands);
	if (op == MOUNT_COMPANY) return mount_company(commands,false);
	const auto &geometry = preview ? *preview : map;
	if (defense.commanded && (op == SQUAD_BATCH || op == SORTIE_PLAN)) return squad_batch(commands,false);
	if (op == DRAW_FRONT) return draw_front(commands,false);
	if (op == FOCUS_BATTERY) {
		if (commands.size() != 4 || commands[3] || commands[2] <= 0 ||
				size_t(commands[2]) > w.machines.size()) return BD_NO;
		const auto *tower = focus_battery(commands[1]);
		const auto &engine = w.machines[size_t(commands[2] - 1)];
		return tower && engine.key.id == commands[2] &&
				BattleSiege::focus_legal(*tower, engine, geometry, w.tick);
	}
	if (op == TURN_BATTERY)
		return defense.commanded && commands.size()==4 && (commands[3]==1 || commands[3]==-1) &&
				manual_battery(commands[1],commands[2]);
	if (op == FIRE_GROUP) {
		if (!defense.commanded || commands.size() < 6 || size_t(commands.size()) > 2+2*w.squads.size() || commands.size()%2) return BD_NO;
		const auto fire = commands[1];
		if (fire != FREE_FIRE && fire != VOLLEY && fire != HOLD_FIRE) return BD_NO;
		bool ranged = false;
		std::vector<bool> selected(w.squads.size());
		for (int64_t at=2; at<commands.size(); at+=2) {
			const auto who = commands[at];
			const auto *soldier = first(who);
			if (!soldier || soldier->team != 0 || commands[at+1]) return BD_NO;
			const auto i = size_t(who-1);
			if (selected[i]) return BD_NO;
			selected[i] = true;
			// The rest of the group shoot as told.
			if (soldier->campaign_officer || keep_guard(who) || w.squads[i].routed) continue;
			ranged |= (w.definitions[size_t(soldier->def_id)].tags & BattleEvents::RANGED) != 0;
		}
		return ranged;
	}
	if (defense.commanded && (op == LINE_MOVE || op == LINE_ATTACK || op == LINE_RETREAT ||
			(op >= NEXT_LINE && op <= NEXT_RETREAT))) return line_move(commands,false,nullptr,false,preview);
	if (defense.commanded && (op == SELECT_TARGET || op == NEXT_TARGET || op == SET_RANKS || op == SET_STANCE)) return selection(commands,false);
	if (op == RAID_HIRE) return commands.size()==2 && raid_hire_allowed(commands[1]);
	if (op == QUOTED_RAID_HIRE) return commands.size()==4 && commands[2]>0 && !commands[3] &&
			raid_hire_allowed(commands[1],commands[2]);
	if (commands.size()!=2 && commands.size()!=4) return BD_NO;
	const auto id = commands[1];
	if (gate_op(op))
		return commands.size()==2 && valid_gate(id) && w.sections[size_t(id)].hp > 0;
	auto *a = first(id);
	if (!a || a->campaign_officer || a->team != 0 || keep_guard(id)) return BD_NO;
	const auto &s = w.squads[size_t(id-1)];
	if (s.routed) return BD_NO;
	const auto tags = w.definitions[size_t(a->def_id)].tags;
	if (op == HERO_RALLY)
		return defense.commanded && commands.size()==2 && id==defense.hero.hero &&
				s.support_ready <= w.tick && s.spirit.role == BattleSpirit::CAPTAIN;
	if (op == FREE_FIRE || op == HOLD_FIRE || op == VOLLEY)
		return commands.size()==2 && (tags & BattleEvents::RANGED);
	const bool shared = shared_shooter(s,*a);
	if (op == COMPACT_POST) return commands.size()==2 && shared && s.wall_section >= 0;
	if (commands.size()!=4 || airborne(*a)) return BD_NO;
	if (op == DEFENDER_ENGINE || op == LIGHT_TAR || op == SAPPER_REPAIR)
		return (op == DEFENDER_ENGINE || commands[3] == 0) &&
				errand_order(size_t(id-1),{op,commands[2],commands[3]},false);
	const bool descent = defense.commanded && op == MOVE && s.wall_section >= 0;
	if (op == MOUNT) {
		const auto section = dense_section(commands[2]);
		if (commands[3] || section<0 || size_t(section)>=w.sections.size() ||
				w.sections[size_t(section)].hp <= 0 ||
				!(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::CAVALRY) || a->radius > 15)
			return BD_NO;
		return s.wall_section < 0 || shared || changes_field(s,section) || (defense.commanded && wall_walk_plan(size_t(id-1),section)>=0);
	}
	if (s.wall_section >= 0 && !descent) return BD_NO;
	// These added orders are proven in the ordinary Raven morning first,
	// not automatically across all defense, water or attack routes.
	if (defense.commanded && op == ATTACK) {
		const auto target = commands[2];
		const auto *other = first(target);
		return commands[3] == 0 && other && other->team != a->team && !airborne(*other) &&
				w.squads[size_t(target-1)].wall_section < 0 && orders[size_t(id-1)].mount < 0;
	}
	const bool active_travel = defense.commanded && (op == ATTACK_MOVE || op == RETREAT);
	if (op != MOVE && !active_travel) return BD_NO;
	if (active_travel && orders[size_t(id-1)].mount >= 0) return BD_NO;
	const V destination{real_t(commands[2]),real_t(commands[3])};
	if (!geometry.bounds.has_point(destination) || s.anchor.distance_squared_to(destination) <= 1) return BD_NO;
	const auto &intent = orders[size_t(id-1)];
	const bool recall = (op == MOVE || op == RETREAT) &&
			cancel_engine_sortie(size_t(id-1),intent,geometry,s.anchor,destination,a->radius);
	const bool sally = !descent && intent.mount<0 &&
			sally_march(geometry,s.anchor,destination,a->radius);
	const bool crossing = recall || sally || (defense.commanded && !descent && intent.task<=0 && intent.defender_engine<0 &&
			intent.tar_job<0 && intent.repair_job<0 && intent.mount<0 &&
			((op == MOVE && curtain::gate_crossing(geometry,s.anchor,destination,a->radius)) ||
			(op == ATTACK_MOVE && s.spirit.role == BattleSpirit::CAPTAIN && s.members.size()==1 &&
				curtain::east_advance(map,s.anchor,destination,a->radius))));
	if (!descent && !crossing && (curtain::outside(map,s.anchor) || s.anchor.x >= map.x)) return BD_NO;
	// A lone captain may ride from the yard to an unclaimed purse via
	// the open ford gate. No general outside orders, group or queue ABI.
	const bool outside = curtain::outside(map,destination) || destination.x >= map.x;
	if (outside && !crossing) {
		const auto &b = defense.barn;
		if ((!defense.ferry && !defense.sluice) || b.gold <= 0 || b.taken || b.armed || destination != b.point ||
				s.members.size() != 1 || s.spirit.role != BattleSpirit::CAPTAIN) return BD_NO;
		const auto primary_gate_index = size_t(water.primary_gate());
		if (primary_gate_index >= map.front.size() || !map.front[primary_gate_index].open || w.sections[primary_gate_index].hp <= 0) return BD_NO;
	}
	if (descent && (outside || destination.x > map.x-map.half-a->radius || orders[size_t(id-1)].mount >= 0)) return BD_NO;
	const auto &d = roster[size_t(a->def_id)];
	const auto files = orders[size_t(id-1)].files;
	const double width = a->radius + double(files-1)*d.spacing*0.5;
	const double depth = a->radius + double((s.members.size()-1)/files)*d.spacing;
	const double clearance = std::sqrt(width*width+depth*depth)+2;
	if (!map.bounds.grow(real_t(-clearance)).has_point(destination)) return BD_NO;
	// A squad out in the field may be called back from a fight: nobody else can help it there.
	if (!sally) for (const auto &body : s.members)
		if (w.actors[size_t(body.id-1)].engaged_ticks) return BD_NO;
	return descent || crossing || outside || geometry.step(s.anchor,destination,a->radius).is_equal_approx(destination);
}

bool NativeSiegeSession::Core::hero_rally(int64_t id) {
	const auto &rules = defense.hero;
	auto &captain = w.squads[size_t(id-1)];
	captain.support_ready = w.tick + rules.cooldown;
	const auto reach = rules.reach * rules.reach;
	for (size_t i=0;i<w.squads.size();++i) {
		auto &ally = w.squads[i];
		if (ally.team != captain.team || ally.members.empty()) continue;
		if (ally.routed) {
			const auto &lead = w.actors[size_t(ally.members.front().id-1)];
			if (ally.spirit.broken || ally.spirit.rallies >= morale.rally_limit+defense.extra_rallies ||
					(w.definitions[size_t(lead.def_id)].tags & BattleEvents::UNDEAD)) continue;
			V centre;
			for (const auto &key : ally.members) centre += w.actors[size_t(key.id-1)].position;
			centre /= real_t(ally.members.size());
			if (captain.anchor.distance_squared_to(centre) <= reach) {
				if (!rally(i,centre)) return BD_NO;
				BattleEvents events(w);
				BattleStructures(events).defender_rallied(ally.key.id);
			}
		} else if (ally.wall_section == captain.wall_section &&
				captain.anchor.distance_squared_to(ally.anchor) <= reach) {
			ally.shock = 0;
			ally.spirit.rally_until = w.tick + rules.duration;
		}
	}
	return true;
}

// An inward command can cancel a direct artillery attack, but only via a
// real passable gateway. Never allow a new sortie, wall breach traversal,
// route fabrication or cancellation of a different engineering activity.
bool NativeSiegeSession::Core::cancel_engine_sortie(size_t i, const Orders &o,
		const siege_shadow::Map &geometry, V from, V to, double body_radius) const {
	if (!defense.commanded || o.defender_engine <= 0 || o.engine_mode != 0 ||
			o.task > 0 || o.tar_job >= 0 || o.repair_job >= 0 || o.mount >= 0 ||
			size_t(o.defender_engine) > w.machines.size()) return BD_NO;
	const auto &s = w.squads[i];
	if (s.wall_section >= 0 || s.members.empty()) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	if (s.key.id != defense.hero.hero && !(w.definitions[size_t(a.def_id)].tags & BattleEvents::CAVALRY))
		return BD_NO;
	const auto &engine = w.machines[size_t(o.defender_engine-1)];
	if (engine.action != BattleMachine::LOB && engine.action != BattleMachine::BOLT &&
			engine.action != BattleMachine::BALL) return BD_NO;
	if (from.x >= geometry.x) {
		const auto &doorway = geometry.at(from.y);
		return to.x < geometry.x && doorway.gate && doorway.standing &&
				curtain::east_crossing(geometry,from,to,body_radius);
	}
	return geometry.west && from.x < geometry.rear && to.x > geometry.rear &&
			curtain::west_crossing(geometry,from,to,body_radius);
}

bool NativeSiegeSession::Core::defense_engine_allowed(size_t i, int64_t target) {
	if (!defense.commanded || target <= 0 || size_t(target) > w.machines.size()) return BD_NO;
	const auto &s = w.squads[i];
	const auto &m = w.machines[size_t(target-1)];
	if (m.key.id != target || m.hp <= 0 || m.phase >= BattleMachine::SPENT) return BD_NO;
	const bool climbing = m.action == BattleMachine::ACCESS_WORK;
	const bool artillery = m.action == BattleMachine::BOLT || m.action == BattleMachine::BALL;
	const bool field_piece = artillery || m.action == BattleMachine::RAM || m.action == BattleMachine::LOB;
	auto same_exterior = [&]() {
		// Do not turn a machine click into general wall or dock access.
		if (s.wall_section >= 0 || m.target_section < 0 ||
				size_t(m.target_section) >= w.sections.size()) return false;
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		// An engine at the northern or the southern wall: the squad rides out to it.
		if (curtain::across(curtain::run(map,size_t(m.target_section))))
			return map.sides && s.anchor.x < map.x && map.beside(m.position) &&
					(curtain::outside(map,s.anchor) || sally_open(map,m.position,a.radius));
		const bool rear = curtain::run(map,size_t(m.target_section)) == curtain::WEST;
		const double x = rear ? map.rear : map.x;
		const double side = rear ? -1.0 : 1.0;
		return (s.anchor.x-x)*side >= map.half+a.radius && (m.position.x-x)*side >= map.half &&
				s.anchor.y >= map.north && s.anchor.y <= map.south;
	};
	if (artillery) {
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		if (!same_exterior() || (s.key.id != defense.hero.hero &&
				!(w.definitions[size_t(a.def_id)].tags & BattleEvents::CAVALRY))) return BD_NO;
	}
	if (!climbing && !field_piece) return BD_NO;
	if (m.phase == BattleMachine::APPROACH && m.bearers > 0) {
		const auto *crew = first(m.bearers);
		if (!crew || crew->team != 1 || s.wall_section >= 0 || airborne(*crew)) return BD_NO;
	} else if (climbing) {
		if (m.phase == BattleMachine::APPROACH || m.target_section < 0 ||
				size_t(m.target_section) >= w.sections.size()) return BD_NO;
		const auto &post = w.sections[size_t(m.target_section)];
		if (post.hp <= 0 || post.captured || s.wall_section < 0 || s.wall_modules.empty() ||
				(s.wall_section != m.target_section &&
				std::find(s.wall_modules.begin(),s.wall_modules.end(),m.target_section) == s.wall_modules.end())) return BD_NO;
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		if (!(w.definitions[size_t(a.def_id)].tags & BattleEvents::RANGED)) return BD_NO;
	} else if (!artillery && !same_exterior()) return BD_NO;
	return std::any_of(s.members.begin(),s.members.end(),[&](const auto &key) {
		const auto &a = w.actors[size_t(key.id-1)];
		return a.alive && !a.withdrawing;
	});
}

void NativeSiegeSession::Core::defense_engine(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	s.think_now = false;
	s.thought_tick = s.thought_pass = w.tick;
	o.mode = 2;
	o.every_tick = true;
	auto &m = w.machines[size_t(o.defender_engine-1)];
	constexpr int64_t completed = -2;
	if (m.phase >= BattleMachine::SPENT || std::none_of(s.members.begin(),s.members.end(),[&](const auto &key) {
		const auto &u = w.actors[size_t(key.id-1)];
		return u.alive && !u.withdrawing;
	})) {
		o.defender_engine = completed;
		return;
	}
	if (m.phase == BattleMachine::APPROACH && m.bearers > 0) {
		// A carried ladder has no hittable device yet. The job becomes a
		// normal focus without a second journal entry or a fake device hit.
		o.defender_engine = -1;
		if (first(m.bearers)) {
			const Intent attack{w.squads[size_t(m.bearers-1)].anchor,s.facing,m.bearers};
			start_order(i,attack);
		}
		return;
	}
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	const bool posted = s.wall_section >= 0 && (s.wall_section == m.target_section ||
			std::find(s.wall_modules.begin(),s.wall_modules.end(),m.target_section) != s.wall_modules.end()) &&
			w.sections[size_t(m.target_section)].hp > 0 && !w.sections[size_t(m.target_section)].captured;
	const bool ranged = (d.tags & BattleEvents::RANGED) != 0;
	if (ranged && !o.hold_fire) {
		const auto reach = d.reach+a.radius+12+(s.wall_section >= 0 ? wall_reach : 0);
		if (posted || (s.anchor.distance_to(m.position) <= reach*0.9 &&
				!map.blocked(s.anchor,m.position,s.wall_section >= 0 ? a.z : 0)))
			shoot_engine(i,&m,reach);
		else if (s.wall_section >= 0)
			o.defender_engine = completed; // it rolled out of reach: back to the soldiers
		else
			move_anchor(i,m.position,reach*0.9*0.7);
		return;
	}
	// Holding fire switches the same direct order to the archer's sidearm.
	// Infantry or riders with melee weapons retain their ordinary reach.
	const double reach = (posted ? 150.0 : (ranged ? 22.0 : d.reach) + 12) + a.radius;
	if (!posted) {
		if (s.wall_section >= 0 && !dismount(s,w.sections[size_t(s.wall_section)])) { w.aborted = true; return; }
		if (s.anchor.distance_to(m.position) > reach*0.9 || map.blocked(s.anchor,m.position,0)) {
			move_anchor(i,m.position,reach*0.9*0.7);
			return;
		}
	}
	BattleEvents combat(w);
	BattleStructures structures(combat);
	for (const auto &key : s.members) {
		auto &u = w.actors[size_t(key.id-1)];
		if (!u.alive || u.withdrawing || u.cooldown_ticks || u.position.distance_to(m.position) > reach ||
				map.blocked(u.position,m.position,u.z)) continue;
		u.cooldown_ticks = ranged ? 20 : d.attack_interval;
		if (m.phase >= BattleMachine::SPENT) continue;
		const auto base = ranged ? d.melee_damage : d.damage;
		const auto damage = std::max<int64_t>(1,int64_t(std::round(double(base)*defense.melee_factor*(1.0+double(s.drill.engine_percent)/100.0)*(1.0+double(s.officer_engine)/100.0))));
		if (structures.hit_machine(m.key,damage,false) == BattleEvents::INVALID) { w.aborted = true; return; }
		blow(u,m.position);
		auto &swing = w.events.back();
		swing.kind = BattleEvents::SWING;
		swing.ranged = false;
		swing.projectile_kind = 0;
	}
	if (m.phase >= BattleMachine::SPENT) o.defender_engine = completed;
}

// SiegeOrders._engine_task: push a landed ladder off the wall walk it holds,
// set a wooden engine alight within FIRE_REACH, or countermine a working mine
// from the inner face of its section. Only orders that start where the squad
// already stands, or after a short unobstructed walk, are admitted.
bool NativeSiegeSession::Core::engine_work_allowed(size_t i, int64_t target, int64_t mode) {
	if (!defense.commanded || mode < 1 || mode > 3 || target <= 0 || size_t(target) > w.machines.size()) return BD_NO;
	const auto &s = w.squads[i];
	const auto &m = w.machines[size_t(target-1)];
	if (m.key.id != target || m.hp <= 0 || m.phase >= BattleMachine::SPENT || s.climb_machine >= 0 ||
			orders[i].wave.royal) return BD_NO;
	if (std::none_of(s.members.begin(),s.members.end(),[&](const auto &key) {
		const auto &u = w.actors[size_t(key.id-1)];
		return u.alive && !u.withdrawing;
	})) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	if (mode == 2) {
		if (!m.wood || (m.phase == BattleMachine::APPROACH && m.bearers > 0)) return BD_NO;
		return s.anchor.distance_to(m.position) <= 195 &&
				!map.blocked(s.anchor,m.position,s.wall_section >= 0 ? map.height : 0);
	}
	if (m.target_section < 0 || size_t(m.target_section) >= w.sections.size()) return BD_NO;
	const auto &section = w.sections[size_t(m.target_section)];
	if (section.hp <= 0 || section.captured) return BD_NO;
	if (mode == 1) {
		if (m.action != BattleMachine::ACCESS_WORK || m.phase == BattleMachine::APPROACH ||
				(tags & BattleEvents::CAVALRY)) return BD_NO;
		return s.wall_section == m.target_section ||
				std::find(s.wall_modules.begin(),s.wall_modules.end(),m.target_section) != s.wall_modules.end();
	}
	if (m.action != BattleMachine::DIG || !(tags & BattleEvents::SAPPER) || s.wall_section >= 0 ||
			curtain::run(map,size_t(m.target_section)) == curtain::WEST || curtain::outside(map,s.anchor) ||
			s.anchor.x >= map.x) return BD_NO;
	const auto site = V(real_t(map.x-map.half-a.radius-4),section.center.y);
	return s.anchor.distance_to(site) <= 100 &&
			map.goal(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.detour(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.step(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.slide(s.anchor,site,a.radius).is_equal_approx(site);
}

void NativeSiegeSession::Core::engine_work(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	s.think_now = false;
	s.thought_tick = s.thought_pass = w.tick;
	o.mode = 2;
	o.every_tick = true;
	auto &m = w.machines[size_t(o.defender_engine-1)];
	if (m.phase >= BattleMachine::SPENT || m.hp <= 0) {
		o.defender_engine = -2;
		return;
	}
	BattleEvents events(w);
	BattleStructures structures(events);
	if (o.engine_mode == 2) {
		constexpr double reach = 195;
		if (!m.wood) { o.defender_engine = -2; return; }
		if (s.anchor.distance_to(m.position) > reach ||
				map.blocked(s.anchor,m.position,s.wall_section >= 0 ? map.height : 0)) {
			if (s.wall_section >= 0 && !dismount(s,w.sections[size_t(s.wall_section)])) { w.aborted = true; return; }
			move_anchor(i,m.position,reach*0.7);
			return;
		}
		if (m.heat_until <= w.tick) {
			m.heat_until = w.tick+w.combat.fire_ticks;
			structures.engine_fire(m.look);
		}
		o.defender_engine = -2;
		return;
	}
	const auto section = m.target_section;
	if (section < 0 || size_t(section) >= w.sections.size() || w.sections[size_t(section)].captured) {
		o.defender_engine = -2;
		return;
	}
	if (o.engine_mode == 1) {
		const bool posted = s.wall_section == section ||
				std::find(s.wall_modules.begin(),s.wall_modules.end(),section) != s.wall_modules.end();
		if (m.action != BattleMachine::ACCESS_WORK || !posted || w.sections[size_t(section)].hp <= 0) {
			o.defender_engine = -2;
			return;
		}
		if (m.phase != BattleMachine::ACCESS) return;
		if (structures.hit_machine(m.key,m.hp,false) == BattleEvents::INVALID) { w.aborted = true; return; }
		o.defender_engine = -2;
		return;
	}
	if (m.action != BattleMachine::DIG) { o.defender_engine = -2; return; }
	if (s.wall_section >= 0 && !dismount(s,w.sections[size_t(s.wall_section)])) { w.aborted = true; return; }
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto site = V(real_t(map.x-map.half-a.radius-4),w.sections[size_t(section)].center.y);
	constexpr double reach = 45;
	if (s.anchor.distance_to(site) > reach) {
		move_anchor(i,site,reach*0.6);
		return;
	}
	if (m.phase != BattleMachine::WORK) return;
	if (!o.engine_due) {
		o.engine_due = w.tick+2*20;
		return;
	}
	if (w.tick < o.engine_due) return;
	if (structures.hit_machine(m.key,m.hp,false) == BattleEvents::INVALID) { w.aborted = true; return; }
	structures.countermined(section);
	o.defender_engine = -2;
}

BattleTower *NativeSiegeSession::Core::focus_battery(int64_t site) {
	if (!defense.active || !defense.commanded || defense.raid || site < 0) return nullptr;
	for (auto &t : w.towers) {
		if (t.key.id != site) continue;
		const bool heavy = t.mode == BattleTower::BALL || t.mode == BattleTower::SPLASH ||
				t.mode == BattleTower::SKEWER || t.mode == BattleTower::CATAPULT;
		return heavy && !t.on_field && !t.masked && t.hp > 0 && t.section >= 0 &&
				size_t(t.section) < w.sections.size() && !w.sections[size_t(t.section)].captured ?
				&t : nullptr;
	}
	return nullptr;
}

BattleTower *NativeSiegeSession::Core::manual_battery(int64_t section, int64_t site) {
	if (section < 0 || site < 0 || size_t(section) >= w.sections.size()) return nullptr;
	for (auto &t : w.towers) {
		if (t.key.id != site || t.section != section) continue;
		return !t.on_field && t.hp > 0 && !t.masked && t.sector && !t.rotating ? &t : nullptr;
	}
	return nullptr;
}

void NativeSiegeSession::Core::turn_battery(BattleTower &t, int64_t direction) {
	// Authored 15° step, ±60° wall sector and 30-tick aiming hold.
	// The bridge refuses this operation if its catalogue rules differ.
	const auto next = std::clamp<int64_t>(t.aim+direction*15,-60,60);
	if (next == t.aim) return;
	t.aim = next;
	t.facing = steady::rotated(t.outward, float(double(next) * (3.14159265358979323846 / 180)));
	t.ready_at = std::max(t.ready_at,w.tick+30);
}

BattleTrap *NativeSiegeSession::Core::tar_at(int64_t section) {
	if (section < 0 || size_t(section) >= w.sections.size()) return nullptr;
	for (auto &t : w.traps) {
		if (t.field || t.key.id != section) continue;
		return !t.field && t.hp > 0 && t.wood && t.mode == BattleTrap::TAR ? &t : nullptr;
	}
	return nullptr;
}

bool NativeSiegeSession::Core::light_tar_allowed(size_t i, int64_t section) {
	const auto *t = tar_at(section);
	const auto &s = w.squads[i];
	if (!defense.commanded || !t) return BD_NO;
	const double distance = s.anchor.distance_to(t->position);
	if (map.blocked(s.anchor,t->position,s.wall_section >= 0 ? map.height : 0)) return BD_NO;
	if (distance <= 195) return true; // Preserve the old immediate order.

	// Only admit the proven short, unobstructed continuation on the east
	// exterior. Do not promise a landing, closed-gate route or terrain detour.
	if (distance>256 || s.wall_section>=0 || s.climb_machine>=0 ||
			s.spirit.role!=BattleSpirit::CAPTAIN || s.members.size()!=1 ||
			size_t(section)>=map.front.size()) return BD_NO;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const double edge = map.x+map.half+a.radius+4;
	if (a.engaged_ticks || a.withdrawing || s.anchor.x<edge || t->position.x<edge ||
			s.anchor.y<map.north || s.anchor.y>map.south || !map.bounds.has_point(t->position))
		return BD_NO;
	return map.goal(s.anchor,t->position,a.radius).is_equal_approx(t->position) &&
			map.detour(s.anchor,t->position,a.radius).is_equal_approx(t->position) &&
			map.step(s.anchor,t->position,a.radius).is_equal_approx(t->position) &&
			map.slide(s.anchor,t->position,a.radius).is_equal_approx(t->position);
}

void NativeSiegeSession::Core::light_tar(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	s.think_now = false;
	s.thought_tick = s.thought_pass = w.tick;
	o.mode = 2;
	o.every_tick = true;
	auto *tar = tar_at(o.tar_job);
	if (!tar) { o.tar_job = -2; return; }
	constexpr double reach = 195;
	if (s.anchor.distance_to(tar->position) > reach ||
			map.blocked(s.anchor,tar->position,s.wall_section >= 0 ? map.height : 0)) {
		if (s.wall_section >= 0 && !dismount(s,w.sections[size_t(s.wall_section)])) {
			w.aborted = true;
			return;
		}
		move_anchor(i,tar->position,reach*0.7);
		return;
	}
	if (tar->heat_until <= w.tick) {
		tar->heat_until = w.tick+w.combat.fire_ticks;
		BattleEvents events(w);
		BattleStructures(events).tar_ignited(tar->key.id);
	}
	// The completed task grants one fresh decision, not permanent every-tick thinking.
	o.tar_job = -2;
}

// A pre-existing sapper at ground level can mend standing west masonry
// from the court. The player does not set the repair amount or its cadence.
bool NativeSiegeSession::Core::repair_allowed(size_t i, int64_t section) {
	if (!defense.commanded || !needs_mending(section)) return BD_NO;
	const auto &s = w.squads[i];
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	if (!(w.definitions[size_t(a.def_id)].tags & BattleEvents::SAPPER) || s.wall_section>=0 ||
			s.climb_machine>=0 || orders[i].wave.royal || curtain::outside(map,s.anchor) ||
			s.anchor.x>=map.x) return BD_NO;
	const auto site = repair_point(section,a);
	return s.anchor.distance_to(site)<=100 &&
			map.goal(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.detour(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.step(s.anchor,site,a.radius).is_equal_approx(site) &&
			map.slide(s.anchor,site,a.radius).is_equal_approx(site);
}

V NativeSiegeSession::Core::repair_point(int64_t section, const BattleActor &a) const {
	if (curtain::run(map,size_t(section)) == curtain::WEST)
		return V(real_t(map.rear+map.half+a.radius+4),w.sections[size_t(section)].center.y);
	return curtain::inner_foot(map,w.sections[size_t(section)],a.radius+4);
}

void NativeSiegeSession::Core::repair_stone(size_t i) {
	auto &o = orders[i];
	auto &s = w.squads[i];
	s.think_now = false;
	s.thought_tick = s.thought_pass = w.tick;
	o.mode = 2;
	o.every_tick = true;
	auto &part = w.sections[size_t(o.repair_job)];
	if (!needs_mending(o.repair_job)) {
		o.repair_job = -2;
		return;
	}
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto site = repair_point(o.repair_job,a);
	constexpr double reach = 45;
	if (s.anchor.distance_to(site)>reach) {
		move_anchor(i,site,reach*0.6);
		return;
	}
	if (w.tick < o.repair_due) return;
	o.repair_due = w.tick+20;
	if (part.hp >= part.max_hp) {
		// The wall stands whole again: its towers next (SiegeBattle.repair_tower).
		for (auto &t : w.towers)
			if (!t.on_field && t.section == o.repair_job && t.hp > 0 && t.heat_until <= w.tick && t.struck_until <= w.tick)
				t.hp = std::min(t.max_hp,t.hp+repairs);
		if (!needs_mending(o.repair_job)) o.repair_job = -2;
		return;
	}
	const bool rebuilding = part.hp == 0;
	if (part.heat_until>w.tick || (rebuilding && occupied(part))) return;
	part.hp = std::min(part.max_hp,part.hp+repairs);
	if (rebuilding && part.hp>0) {
		++w.passage_revision;
		set_standing(part,true);
		if (part.flammable_gate && o.repair_job == gate) defense.incident.broken = false;
	}
	if (!needs_mending(o.repair_job)) o.repair_job = -2;
}

// Short straight east-curtain transfers only: both members of the selection
// must already be on the wall. On a common destination, later decisions see
// the earlier squad's full corridor, not just its old or eventual slots.
bool NativeSiegeSession::Core::mount_company(const I &p, bool apply) {
	if (!defense.commanded || p.size()!=6 || p[3] || p[5] || p[2]==p[4] ||
			p[1]<0 || size_t(p[1])>=map.front.size()) return BD_NO;
	const auto wanted = p[1];
	const auto &section = w.sections[size_t(wanted)];
	if (section.hp<=0 || section.captured || section.flammable_gate || section.built_over()) return BD_NO;
	const int64_t ids[] = {p[2],p[4]};
	int64_t target[2];
	std::vector<int64_t> reserved;
	const int first_decision = ids[0]<ids[1] ? 0 : 1;
	for (const int j : {first_decision,1-first_decision}) {
		const auto *a = first(ids[j]);
		if (!a || a->campaign_officer || a->team!=0 || airborne(*a) || a->radius>15 || keep_guard(ids[j])) return BD_NO;
		const auto tags = w.definitions[size_t(a->def_id)].tags;
		if (!(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::CAVALRY)) return BD_NO;
		const auto i = size_t(ids[j]-1);
		const auto &s = w.squads[i];
		if (s.routed || s.wall_section<0 || size_t(s.wall_section)>=map.front.size() ||
				s.wall_modules.empty() || !s.wall_walk_path.empty() || s.climb_machine>=0 ||
				orders[i].mount>=0 || orders[i].wave.royal) return BD_NO;
		if (shared_shooter(s,*a)) {
			std::vector<int64_t> corridor;
			target[j] = shared_walk(i,wanted,&corridor,&reserved);
			if (target[j] >= 0) {
				reserved.insert(reserved.end(),corridor.begin(),corridor.end());
				continue;
			}
			// Beside other shooters it claims soldier places on arrival, not a corridor.
			if (shared_seats(i,wanted,false).empty()) return BD_NO;
			target[j] = wanted;
			continue;
		}
		std::vector<int64_t> corridor;
		target[j] = wall_walk_plan(i,wanted,&corridor,&reserved);
		if (target[j]<0) return BD_NO; // A dismount, detour, or new climb isn't this order.
		reserved.insert(reserved.end(),corridor.begin(),corridor.end());
	}
	// The selection order is used for acknowledgments/chatter. Squad
	// decisions and reservation priority are by the simulation order above.
	if (apply)
		for (int j=0;j<2;++j) order_mount(size_t(ids[j]-1),target[j]);
	return true;
}

// An order between the castle and a field wall, or between two field walls.
bool NativeSiegeSession::Core::changes_field(const BattleSquad &s, int64_t target) const {
	if (s.wall_section < 0 || target < 0) return BD_NO;
	const auto from = size_t(s.wall_section), to = size_t(target);
	return (w.sections[from].field || w.sections[to].field) && curtain::run(map,from) != curtain::run(map,to);
}

void NativeSiegeSession::Core::order_mount(size_t index, int64_t section) {
	auto &o = orders[index];
	if (talk.active()) TalkTurn(talk,w,bodies).heard(index,false);
	o.defender_engine = o.tar_job = o.repair_job = -1;
	o.errand = {};
	o.mount = section;
	if (w.squads[index].wall_section >= 0) { o.next.clear(); o.target = -1; }
	o.marching = o.direct = o.retreat = o.seeking = false;
	o.focus = -1;
	o.detour = 0;
	o.progress = {};
	w.squads[index].think_now = true;
}

int64_t NativeSiegeSession::Core::wall_walk_plan(size_t index, int64_t wanted, std::vector<int64_t> *path,
		const std::vector<int64_t> *preview) {
	auto &s = w.squads[index];
	const int64_t source = s.wall_section;
	if (source < 0 || wanted < 0 || size_t(wanted) >= w.sections.size() || s.wall_modules.empty() ||
			!s.wall_walk_path.empty()) return -1;
	// Shooters walk their whole side, like the reference; the rest keep to short transfers.
	const auto reach = s.shared_wall_slots ? int64_t(w.sections.size()) :
			preview ? 4 : int64_t(s.wall_modules.size());
	if (std::abs(wanted-source) > reach) return -1;
	const auto run = curtain::run(map,size_t(source));
	if (curtain::run(map,size_t(wanted)) != run) return -1;
	const auto occupies = [&](int64_t piece) {
		return piece == source || std::find(s.wall_modules.begin(),s.wall_modules.end(),piece) != s.wall_modules.end();
	};
	if (occupies(wanted)) return source;
	auto &body = w.actors[size_t(s.members.front().id-1)];
	for (int64_t turn=0; turn<int64_t(w.sections.size())*2; ++turn) {
		const auto target = wanted + (turn+1)/2*(turn%2 ? 1 : -1);
		if (target<0 || size_t(target)>=w.sections.size() || curtain::run(map,size_t(target))!=run ||
				!reserve_modules(s,body,size_t(target),false,true,preview,w.sections[size_t(wanted)].captured)) continue;
		// With a full requested section, the reference can choose one of
		// our own modules and keep us there without dismounting or retrying.
		if (occupies(target)) return source;
		const auto shift = target-source;
		if (!s.shared_wall_slots && std::abs(shift)>int64_t(s.wall_modules.size())) return -1;
		auto lo = source, hi = source;
		for (const auto current : s.wall_modules) {
			lo = std::min(lo,std::min(current,current+shift));
			hi = std::max(hi,std::max(current,current+shift));
		}
		if (lo < 0 || size_t(hi) >= w.sections.size()) return -1;
		for (auto p=lo; p<=hi; ++p) {
			const auto &piece = w.sections[size_t(p)];
			if (curtain::run(map,size_t(p))!=run || piece.hp<=0 || piece.flammable_gate ||
					piece.built_over() || piece.captured || !wall_reservation_free(size_t(p),&s,preview)) return -1;
		}
		if (path) for (auto p=lo; p<=hi; ++p) path->push_back(p);
		return target;
	}
	return -1;
}

void NativeSiegeSession::Core::start_wall_walk(size_t index, int64_t target, std::vector<int64_t> &&corridor) {
	auto &s = w.squads[index];
	s.wall_walk_target = target;
	s.wall_walk_end = s.anchor+w.sections[size_t(target)].center-w.sections[size_t(s.wall_section)].center;
	s.wall_walk_path = std::move(corridor);
	++w.occupancy_revision;
	wall_walk_step(index);
}

void NativeSiegeSession::Core::wall_walk_step(size_t index) {
	auto &s = w.squads[index];
	const auto &o = orders[index];
	const auto &leader = w.actors[size_t(s.members.front().id-1)];
	const auto &d = roster[size_t(leader.def_id)];
	const auto pace = formation_speed(index,d)*o.wave.pace;
	const auto at = s.anchor.move_toward(s.wall_walk_end,real_t(d.speed*pace/20));
	const auto shift = at-s.anchor;
	const bool arrived = at == s.wall_walk_end;
	const auto delta = s.wall_walk_target-s.wall_section;
	const auto way = w.sections[size_t(s.wall_walk_target)].center-w.sections[size_t(s.wall_section)].center;
	s.previous = s.anchor;
	anchors.move(s.anchor,at,index);
	s.anchor = at;
	for (const auto &key : s.members) {
		const auto i = size_t(key.id-1);
		auto &u = w.actors[i];
		auto point = u.position+shift;
		if (arrived) {
			// The same place of the new modules as he held in the old ones: on a round work
			// the nearest one could be another man's.
			double best = siege_shadow::inf;
			const auto old = point-way;
			for (const auto p : s.wall_modules) for (int slot=0; slot<4; ++slot) {
				const auto distance = old.distance_squared_to(curtain::slot(map,w.sections[size_t(p)],slot));
				if (distance < best) {
					point = curtain::slot(map,w.sections[size_t(p+delta)],slot);
					best = distance;
				}
			}
		}
		motion[i].previous = u.position;
		bodies.move(u.position,point,i);
		u.position = point;
	}
	if (!arrived) return;
	for (auto &p : s.wall_modules) p += delta;
	s.wall_section = s.wall_walk_target;
	s.wall_walk_target = -1;
	s.wall_walk_end = {};
	s.wall_walk_path.clear();
	++w.occupancy_revision;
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
	if (shared_shooter(s,a)) {
		if (w.sections[primary].hp > 0 && !shared_to_wall(index,int64_t(primary))) w.aborted = true;
		return;
	}
	if (s.wall_section >= 0 && changes_field(s,int64_t(primary))) {
		// No walk joins two walls: come down first, then walk to the new one.
		o.mount = int64_t(primary);
		if (!dismount(s,w.sections[size_t(s.wall_section)])) w.aborted = true;
		return;
	}
	if (defense.commanded && s.wall_section >= 0) {
		std::vector<int64_t> corridor;
		const auto target = wall_walk_plan(index,int64_t(primary),&corridor);
		if (target < 0 || corridor.empty()) {
			// Like the reference's completed MOUNT task, wake once and
			// then resume the usual cadence without disturbing the post.
			o.mount = -2;
			return;
		}
		start_wall_walk(index,target,std::move(corridor));
		return;
	}
	if (w.sections[primary].hp <= 0 || s.wall_section >= 0) return;
	// SiegeOrders rechecks availability while walking. The request is not
	// itself a reservation. Alternate +1, -1 along the same straight wall.
	const auto run = curtain::run(map,primary);
	for (int64_t turn=0;turn<int64_t(w.sections.size())*2;++turn) {
		const auto candidate = int64_t(primary)+(turn+1)/2*(turn%2 ? 1 : -1);
		if (candidate<0 || size_t(candidate)>=w.sections.size() ||
				curtain::run(map,size_t(candidate))!=run || !reserve_modules(s,a,size_t(candidate),false,false,nullptr,w.sections[primary].captured)) continue;
		const auto &section = w.sections[size_t(candidate)];
		const auto point = curtain::inner_foot(map,section,a.radius+4);
		constexpr double work_reach = 45;
		if (s.anchor.distance_to(point) > work_reach) {
			o.mount = int64_t(primary);
			move_anchor(index,point,work_reach*0.6);
		} else {
			if (!take_post(index,size_t(candidate),w.sections[primary].captured)) w.aborted = true;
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
	for (auto id : bodies.query(s.anchor,385,int(s.team))) {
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
				map.step(from,to,a.radius).is_equal_approx(to) && map.slide(from,to,a.radius).is_equal_approx(to) &&
				// Before a gate the way aside can lead behind its tower.
				(!map.sides || map.detour(from,to,a.radius).is_equal_approx(to));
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
