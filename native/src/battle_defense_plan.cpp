#include "battle_tactics.hpp"
#include "battle_defense.hpp"
#include "battle_defense_profile.hpp"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include <algorithm>
#include <cstring>
#include <tuple>

namespace blackday {
namespace {
using namespace siege_shadow;
int64_t raw(double value) {
	int64_t bits;
	std::memcpy(&bits,&value,sizeof(bits));
	return bits;
}

// Ruse RNG is separate from combat; a declined preview cannot consume either.
int ruse(const DefenseRules &rules,int64_t wave) {
	if (wave < 0 || wave >= int64_t(rules.dice.size())) return -1;
	auto dice = rules.dice[size_t(wave)];
	auto draw = [&](uint32_t cap) {
		for (;;) {
			const auto sample = BattleEvents::draw(dice,(1442695040888963407ULL << 1) | 1);
			if (sample >= (0u-cap)%cap) return int(sample%cap);
		}
	};
	return draw(100) < rules.ruse ? draw(3)+1 : 0;
}

} // namespace

// AssaultDirector.alternate_front: only the defender line visible from the
// front and the last 90 s of approach casualties inform a recruit's split.
int64_t DefensePlan::weakest(const NativeDefense &d,const BattleState &w,const Map &map,
		bool wheel_allowed,int64_t exclude,bool watch_crossfire) const {
	const auto excluded_y = exclude >= 0 ? map.front[size_t(exclude)].middle() : 0.0;
	const auto gate = map.front[size_t(d.rules.gate)].middle();
	int64_t winner = -1;
	double best = inf;
	for (size_t i = 0; i < map.front.size(); ++i) {
		const auto y = map.front[i].middle();
		if (int64_t(i) == exclude || (!wheel_allowed && std::abs(excluded_y-y)<225)) continue;
		double weight = double(w.sections[i].hp)+105*std::max(0.0,std::abs(double(y)-gate)/d.rules.lane_span-1.0);
		if (!d.intel.empty()) weight -= double(d.intel[i]);
		if (map.front[i].open) weight *= 0.35;
		double pressure = 0;
		for (size_t j=0;j+d.fixed_towers<w.towers.size();++j) {
			const auto &tower = w.towers[j];
			if (!tactics::tower_threat(d.tactics_level, tower)) continue;
			if (tower.built && tower.position.x < map.x) continue; // hidden behind the curtain
			if (!tower.on_field && tower.section == int64_t(i)) weight += 150;
			else if ((watch_crossfire || d.difficulty || !d.intel.empty()) && tower.base_damage > 0 && tower.reach > 0) {
				const auto delta = vec(map.x+map.half+180,y)-tower.position;
				if (tower.sector && delta.length_squared() >= 1 && delta.normalized().dot(tower.facing) < tower.arc_cos) continue;
				pressure += std::clamp(1.0-delta.length()/(tower.reach*0.8),0.0,1.0)*100.0;
			}
		}
		weight += std::min(pressure,220.0);
		weight += std::min(270,18*observed[i]);
		for (const auto &s : w.squads) {
			if (s.team || s.routed || s.members.empty() || std::abs(double(s.anchor.y)-y) >= 75) continue;
			if (w.actors[size_t(s.members.front().id-1)].def_id == d.evacuation.type) continue;
			if (!curtain::on_ring(map,s.wall_section) ? (s.anchor.x >= map.x && s.anchor.x <= map.x+260) :
					size_t(s.wall_section) < map.front.size()) {
				const auto &body = w.actors[size_t(s.members.front().id-1)];
				weight += tactics::line_cost(d.tactics_level, s, w.definitions[size_t(body.def_id)].tags);
			}
		}
		if (weight < best) { best = weight; winner = int64_t(i); }
	}
	return winner;
}

namespace {
// EnemyBattery._lanes is independent of the western purse. Built-in corner
// and gate turrets don't count toward the density of purchased defenses.
void battery_lanes(const NativeDefense &d, const BattleState &w, const Map &map,
		std::vector<int64_t> &targets) {
	if (d.waves+1 < d.rules.battery || !d.rules.battery_max) return;
	int64_t total = 0;
	std::vector<int> lanes(map.front.size());
	for (size_t j=0;j+d.fixed_towers<w.towers.size();++j) {
		const auto &t = w.towers[j];
		// EnemyBattery.wanted uses EngineAim.towers(siege, false). A wall
		// tower can retain HP after capture but stops drawing a battery;
		// free-standing sites are independent of the wall below them.
		if (t.hp<=0 || t.base_damage<=0 || t.masked || t.position.x<map.rear) continue;
		const auto section = t.on_field ? int64_t(&map.at(t.position.y)-map.front.data()) : t.section;
		if (size_t(section)>=lanes.size() || (!t.on_field && w.sections[size_t(section)].captured)) continue;
		++total;
		++lanes[size_t(section)];
	}
	const auto wanted = std::min(d.rules.battery_max,total/d.rules.per_battery);
	if (!wanted) return;
	// Several engines (EnemyBattery KINDS by turn): one per battery_towers of the player's.
	std::vector<int64_t> ranked;
	for (size_t j = 0; j < lanes.size(); ++j) {
		if (w.sections[j].hp > 0 && lanes[j] > 0) ranked.push_back(int64_t(j));
	}
	if (ranked.empty()) ranked.push_back(d.rules.gate);
	std::stable_sort(ranked.begin(),ranked.end(),[&](int64_t a,int64_t b) {
		return lanes[size_t(a)] > lanes[size_t(b)];
	});
	for (int64_t i = 0; i < wanted; ++i) targets.push_back(ranked[size_t(i)%ranked.size()]);
}

void purchases(DefensePlan &plan, const NativeDefense &d) {
	const auto &r = d.rules;
	plan.tents = d.inherited_tents;
	plan.buildings = d.inherited_buildings;
	plan.stakes = d.inherited_stakes;
	const auto cap = std::min(r.limit,r.free+int64_t(plan.buildings.size()));
	auto raise = [&](int64_t kind) {
		auto &b = plan.buildings;
		if (int64_t(b.size()) < cap && std::find(b.begin(),b.end(),kind) == b.end())
			b.push_back(kind);
	};
	for (int k = 0; k < 6; ++k) if (r.keep & (int64_t{1} << k)) raise(k);
	for (int k = 0; k < 6; ++k) raise((r.seed+k)%6);
	const auto &b = plan.buildings;
	const bool market = std::find(b.begin(),b.end(),3) != b.end();
	if (std::find(b.begin(),b.end(),5) != b.end()) plan.rate = r.reload;
	plan.budget = std::min(d.ceiling-d.west_budget,d.budget+(market ? d.budget*r.market/100 : 0));
	const auto purse = plan.budget*r.share/100;
	auto &tents = plan.tents;
	for (int guard = 0; guard < 40; ++guard) {
		const auto left = purse-plan.camp;
		const auto count = int64_t(tents.size());
		if (count < r.tents && left >= r.price) {
			auto branch = (r.seed/7)%6;
			while (std::any_of(tents.begin(),tents.end(),[&](auto &v){ return v.branch == branch; }))
				branch = (branch+1)%6;
			tents.push_back({branch,1,r.price});
			plan.camp += r.price;
		} else if (plan.stakes < std::min(r.stakes,count) && left >= r.stake) {
			plan.camp += r.stake;
			++plan.stakes;
		} else {
			auto match = std::min_element(tents.begin(),tents.end(),[](auto &a,auto &z) { return a.level<z.level; });
			if (match == tents.end() || match->level >= r.levels || left < r.upgrade) break;
			++match->level;
			match->cost += r.upgrade;
			plan.camp += r.upgrade;
		}
	}
	plan.budget -= plan.camp;
}

} // namespace

namespace {
V column_entry(const Map &map, curtain::Run wall, double middle, double row, double file) {
	const auto end = map.bounds.get_end();
	if (!curtain::across(wall)) {
		const auto first = map.band.position.y+85.0, last = map.band.get_end().y-85.0;
		return vec(map.bounds.position.x+85.0+65.0*row,clip(clip(middle,first+195,last-195)+file,first,last));
	}
	const auto first = map.rear+85.0, last = map.x-85.0;
	return vec(clip(clip(middle,first+195,last-195)+file,first,last),
			wall == curtain::NORTH ? map.bounds.position.y+85.0+65.0*row : end.y-85.0-65.0*row);
}

// WestAssault._choose_lane, for any wall but the front: the cheapest module and its price.
std::pair<int64_t,double> column_lane(const NativeDefense &d, const BattleState &w, const Map &map, curtain::Run wall, int64_t only = -1) {
	const bool aside = curtain::across(wall);
	const auto &modules = curtain::row(map,wall);
	const auto base = int64_t(curtain::base(map,wall));
	const auto outward = curtain::outward(map,wall);
	int64_t lane = -1;
	double best = inf;
	for (int64_t i = 0; i < int64_t(modules.size()); ++i) {
		if (only >= 0 && base+i != only) continue;
		const auto &s = w.sections[size_t(base+i)];
		const auto &row = modules[size_t(i)];
		if (s.closed && !row.gate && s.hp > 0) continue; // a tower of the castle: no ladder reaches a walk there
		double price = double(s.hp);
		// AttackPlan.crossfire at the scouting point plus a standing tower on the section
		// itself. Ring turrets are not player works; field towers count only behind the wall.
		const auto scout = s.center+outward*real_t(map.half+180);
		double pressure = 0;
		bool held = false;
		for (size_t j=0;j+d.fixed_towers<w.towers.size();++j) {
			const auto &tower = w.towers[j];
			if (!tower.on_field && tower.section == base+i) {
				held |= tower.hp > 0;
				continue;
			}
			if (!aside && tower.on_field && tower.position.x > map.rear) continue;
			if (tower.hp <= 0 || tower.base_damage <= 0 || tower.reach <= 0) continue;
			const auto delta = scout-tower.position;
			if (tower.sector && delta.length_squared() >= 1 && delta.normalized().dot(tower.facing) < tower.arc_cos) continue;
			pressure += std::clamp(1.0-delta.length()/(tower.reach*0.8),0.0,1.0)*100.0;
		}
		price += std::min(pressure,220.0);
		if (held) price += 150;
		if (aside) {
			// Seen from the field: the squads that stand on this wall or run to it, those near
			// the ladder above all.
			for (const auto post : d.sides.manned)
				if (post >= base && post < base+int64_t(modules.size()))
					price += s.center.distance_to(w.sections[size_t(post)].center) < 260 ? 90 : 30;
			// Even walls look alike from the field: the day's dice choose among them, away
			// from the corner towers. The same wave always reads them the same way.
			if (i < 3 || i+3 >= int64_t(modules.size())) price += 120;
			const auto dice = uint64_t(d.rules.seed*31+int64_t(wall)*7919+((d.waves-1)/2)*104729+i/4)*0x9E3779B97F4A7C15ULL;
			price += double((dice >> 40) % 160);
		} else {
			const auto origin = column_entry(map,wall,row.middle(),0,0);
			const auto face = s.center - vec(map.half+160,0);
			price += d.west_losses.price(origin,face,origin.distance_to(face));
		}
		// Seen from the side fields a gate is one of the likely places, not the only one.
		if (row.gate && aside) price *= 0.95;
		else if (row.gate) price = price*0.55 + 20.0*double((base+i+d.waves+1)%2);
		if (row.open || !row.standing) price *= 0.25;
		if (price < best) { best = price; lane = i; }
	}
	return {lane,best};
}

// The western purse's part of one wave: every wave left takes an equal share of what it holds.
int64_t western_share(const DefensePlan &plan, const NativeDefense &d) {
	return (d.west_budget-plan.western)/(d.wave_count-d.waves);
}

std::array<int64_t,3> column_kinds(const NativeDefense &d) {
	const auto &f = d.sortie;
	if (!d.faction_wave()) return {DefensePlan::SWORD,DefensePlan::ARCHER,DefensePlan::MILITIA};
	return {f.line,f.special,f.screen >= 0 ? f.screen : f.line};
}
int64_t column_cost(const NativeDefense &d, int64_t kind) {
	return d.faction_wave() ? d.sortie.cost[size_t(kind)] : d.rules.troops[size_t(kind)];
}

// A column of [share] gold (-1: the wave's whole western part) at the wall that is not the front.
// Only a column alone may borrow from later waves for a ladder; one of a pair keeps to its half.
bool send_west(DefensePlan &plan, const NativeDefense &d, const BattleState &w, const Map &map, int64_t &squads,
		curtain::Run wall = curtain::WEST, int64_t share = -1) {
	const auto &r = d.rules;
	const bool aside = curtain::across(wall);
	const auto &modules = curtain::row(map,wall);
	const auto base = int64_t(curtain::base(map,wall));
	const auto count = int64_t(modules.size());
	if (count < 1 || size_t(base+count) > w.sections.size()) return BD_NO;
	auto entry = [&](int64_t index, double row, double file) {
		return column_entry(map,wall,modules[size_t(index)].middle(),row,file);
	};
	const auto lane = column_lane(d,w,map,wall).first;
	if (lane < 0) return aside; // nowhere to raise a ladder: the purse waits for the next wave
	auto rally = [&](int64_t index) {
		const auto &row = modules[size_t(index)];
		return double(real_t(row.line+(wall == curtain::SOUTH ? 1.0 : -1.0)*(map.half+160)));
	};
	auto &spent = plan.western;
	auto engine = [&](DefensePlan::Machine kind, int64_t index, int64_t maximum) {
		if (spent+r.cost[kind] > maximum) return false;
		spent += r.cost[kind];
		const auto point = entry(index,2,kind == DefensePlan::CATAPULT ? 65 : aside && kind == DefensePlan::RAM ? 0 : -65);
		const auto crew = kind == DefensePlan::LADDER ? ++squads : -1;
		plan.entries.push_back({true,kind,base+index,point,rally(index),(r.hp[kind]*d.hp_percent+50)/100,crew});
		if (crew > 0) plan.entries.push_back({false,DefensePlan::CREW,base+index,point,rally(index),0,-1});
		return true;
	};
	const bool paired = share >= 0;
	auto limit = spent+(paired ? share : western_share(plan,d));
	const auto &main = modules[size_t(lane)];
	const auto kinds = column_kinds(d);
	auto cost = [&](int64_t k) { return column_cost(d,k); };
	if (!main.open && main.standing) {
		const auto support = std::min({cost(kinds[0]),cost(kinds[1]),cost(kinds[2])});
		double distance = inf;
		int64_t artillery = -1;
		if (!aside) for (const auto &t : w.towers) {
			if (t.hp <= 0 || t.damage <= 0 || t.position.x > map.rear) continue;
			const auto gap = std::abs(double(t.position.y)-main.middle());
			if (gap >= distance) continue;
			distance = gap;
			artillery = 0;
			while (artillery+1<count && t.position.y >= map.back[size_t(artillery)].hi) ++artillery;
		}
		const auto used = std::count_if(w.machines.begin(),w.machines.end(),[](const auto &m) {
			return m.action == BattleMachine::LOB;
		});
		// WestAssault runs after the eastern purchases. Those machines
		// are still in this plan, not in w.machines, but use the same cap.
		const auto paid = std::count_if(plan.entries.begin(),plan.entries.end(),[](const auto &e) {
			return e.engine && e.kind == DefensePlan::CATAPULT;
		});
		if (artillery >= 0 && (r.catapults<0 || used+paid < r.catapults)) engine(DefensePlan::CATAPULT,artillery,limit-support);
		const auto opener = main.gate ? DefensePlan::RAM : DefensePlan::LADDER;
		const bool bought_opener = (!aside || opener != DefensePlan::RAM || d.sides.rams > 0) &&
				engine(opener,lane,limit-support);
		if (!bought_opener) {
			for (int64_t turn = 0; turn <= 8; ++turn) { // WestAssault.LADDER_SEARCH either way
				const auto index = lane + (turn+1)/2 * (turn % 2 ? -1 : 1);
				if (index < 0 || index >= count || modules[size_t(index)].gate || !modules[size_t(index)].standing ||
						w.sections[size_t(base+index)].closed) continue;
				const auto most = paired ? limit-support : d.west_budget-support*(d.wave_count-d.waves);
				if (engine(DefensePlan::LADDER,index,most)) limit = std::max(limit,spent+support);
				break;
			}
		}
		// Heavy engines of a side column come after its ladder and never at the cost of the men
		// who are to climb: three squads' pay stays in the purse.
		if (aside) {
			auto lobs = used+paid;
			for (int64_t k = 0; k < d.sides.catapults && (r.catapults < 0 || lobs < r.catapults); ++k, ++lobs)
				if (!engine(DefensePlan::CATAPULT,lane,limit-3*support)) break;
			// A ram bought to open a gate counts toward the column's limit.
			for (int64_t k = bought_opener && opener == DefensePlan::RAM ? 1 : 0; k < d.sides.rams; ++k)
				if (!engine(DefensePlan::RAM,lane,limit-3*support)) break;
		}
	}
	const double slots[] = {-1,1,-2,2,-3,3};
	for (int i = 0; i < 10; ++i) {
		int64_t pick = -1;
		for (int j = 0; j < 3; ++j) {
			const auto k = kinds[(i+j)%3];
			if (spent+cost(k) <= limit) { pick = k; break; }
		}
		if (pick < 0) break;
		spent += cost(pick);
		const auto point = entry(lane,i/7,i ? 65.0*slots[(i-1)%6] : 0);
		plan.entries.push_back({false,pick,base+lane,point,rally(lane),0,-1});
		++squads;
	}
	return true;
}

// The columns of a side wave: one at the weaker of the northern and the southern wall, or both
// walls at once on two halves of the same gold. Both come only when each has a place to attack
// and its half pays a ladder and the rule's number of squads.
bool send_sides(DefensePlan &plan, const NativeDefense &d, const BattleState &w, const Map &map, int64_t &squads) {
	const auto north = DefensePlan::side_order(d,w,map,curtain::NORTH), south = DefensePlan::side_order(d,w,map,curtain::SOUTH);
	const auto first = north.second <= south.second ? curtain::NORTH : curtain::SOUTH;
	const auto whole = western_share(plan,d);
	const auto kinds = column_kinds(d);
	const auto support = std::min({column_cost(d,kinds[0]),column_cost(d,kinds[1]),column_cost(d,kinds[2])});
	if (!d.sides.pair || north.first < 0 || south.first < 0 || whole/2 < d.rules.cost[DefensePlan::LADDER]+support*d.sides.pair)
		return send_west(plan,d,w,map,squads,first);
	const auto before = plan.western;
	return send_west(plan,d,w,map,squads,first,whole/2) &&
			send_west(plan,d,w,map,squads,first == curtain::NORTH ? curtain::SOUTH : curtain::NORTH,before+whole-plan.western);
}
} // namespace

std::pair<int64_t,double> DefensePlan::side_order(const NativeDefense &d, const BattleState &w, const Map &map, int wall, int64_t only) {
	auto [lane,price] = column_lane(d,w,map,curtain::Run(wall),only);
	return {lane < 0 ? lane : lane+int64_t(curtain::base(map,curtain::Run(wall))),price};
}

// The test mode's detachment: engines first, then up to twelve squads, all from [gold].
int64_t DefensePlan::strike(const NativeDefense &d, const BattleState &w, const Map &map, int side, int64_t gold) {
	const auto &r = d.rules;
	const auto wall = curtain::Run(side);
	const auto &modules = curtain::row(map,wall);
	const auto base = int64_t(curtain::base(map,wall));
	const auto count = int64_t(modules.size());
	if (count < 1 || size_t(base+count) > w.sections.size()) return 0;
	const bool eastern = wall == curtain::EAST;
	observed.assign(map.front.size(),0); // no wave of its own to learn from
	const auto lane = eastern ? std::clamp<int64_t>(weakest(d,w,map,true),0,count-1) : column_lane(d,w,map,wall).first;
	if (lane < 0) return 0;
	const auto edge = map.bounds.get_end().x-60.0;
	const auto front = map.x+map.half;
	auto entry = [&](int64_t index, double row, double file) {
		const auto middle = modules[size_t(index)].middle();
		if (!eastern) return column_entry(map,wall,middle,row,file);
		return vec(edge-80.0*row,middle+file).clamp(map.bounds.position,map.bounds.get_end());
	};
	auto rally = [&](int64_t index, double ahead) {
		if (eastern) return front+ahead;
		return double(real_t(modules[size_t(index)].line+(wall == curtain::SOUTH ? 1.0 : -1.0)*(map.half+ahead)));
	};
	int64_t paid = 0, squads = int64_t(w.squads.size());
	const auto &f = d.sortie;
	const int64_t field[] = {f.line,f.special,f.screen >= 0 ? f.screen : f.line};
	const int64_t ordinary[] = {SWORD,ARCHER,MILITIA};
	std::vector<std::pair<int64_t,int64_t>> kinds;
	for (const auto k : d.faction_wave() ? field : ordinary) {
		if (k < 0 || d.troops[size_t(k)].type < 0) continue;
		const auto price = d.faction_wave() ? f.cost[size_t(k)] : r.troops[size_t(k)];
		if (price > 0) kinds.push_back({k,price});
	}
	if (kinds.empty()) return 0;
	const auto least = std::min_element(kinds.begin(),kinds.end(),[](auto &a, auto &b) { return a.second < b.second; })->second;
	auto engine = [&](Machine kind, int64_t index, double file) {
		const auto price = r.cost[kind];
		if (index < 0 || index >= count || price <= 0 || r.hp[kind] <= 0 || paid+price+least > gold) return;
		const auto &row = modules[size_t(index)];
		if (!row.standing || row.open || (kind == LADDER && (row.gate || w.sections[size_t(base+index)].closed))) return;
		paid += price;
		const auto point = entry(index,2,file);
		const auto at = rally(index,kind == CATAPULT ? 420 : 175);
		const auto crew = kind == LADDER ? ++squads : -1;
		entries.push_back({true,kind,base+index,point,at,(r.hp[kind]*d.hp_percent+50)/100,crew});
		if (crew > 0) entries.push_back({false,CREW,base+index,point,at,0,-1});
	};
	const bool gate = modules[size_t(lane)].gate;
	engine(gate ? RAM : LADDER,lane,0);
	engine(LADDER,lane+1,65);
	if (gold >= 10*least) {
		engine(LADDER,lane-1,-65);
		engine(CATAPULT,lane,130);
	}
	const double slots[] = {-1,1,-2,2,-3,3};
	for (int i = 0; i < 12; ++i) {
		size_t pick = kinds.size();
		for (size_t j = 0; j < kinds.size() && pick == kinds.size(); ++j) {
			const auto k = (size_t(i)+j)%kinds.size();
			if (paid+kinds[k].second <= gold) pick = k;
		}
		if (pick == kinds.size()) break;
		paid += kinds[pick].second;
		const auto point = entry(lane,i/7,i%7 ? 65.0*slots[i%7-1] : 0);
		entries.push_back({false,kinds[pick].first,base+lane,point,rally(lane,160),0,-1});
	}
	return paid;
}

// A detachment of a written battle (battle_script.cpp): [count] squads of one kind, or engines.
// The first of a side goes where that wall is the weakest; the next ones beside it.
void DefensePlan::column(const NativeDefense &d, const BattleState &w, const Map &map, int side, int64_t kind, int64_t count, int64_t turn) {
	const auto wall = curtain::Run(side);
	const auto &modules = curtain::row(map,wall);
	const auto base = int64_t(curtain::base(map,wall));
	const auto many = int64_t(modules.size());
	if (many < 1 || size_t(base+many) > w.sections.size()) return;
	const bool eastern = wall == curtain::EAST;
	observed.assign(map.front.size(),0); // no wave of its own to learn from
	const auto best = eastern ? std::clamp<int64_t>(weakest(d,w,map,true),0,many-1) : column_lane(d,w,map,wall).first;
	if (best < 0) return;
	const auto usable = [&](int64_t i) {
		return i >= 0 && i < many && (modules[size_t(i)].gate || !w.sections[size_t(base+i)].closed);
	};
	const int64_t beside[] = {0,3,-3,6,-6};
	auto lane = best+beside[turn%5];
	if (!usable(lane)) lane = best;
	const auto edge = map.bounds.get_end().x-60.0;
	const auto front = map.x+map.half;
	auto entry = [&](int64_t index, double row, double file) {
		const auto middle = modules[size_t(index)].middle();
		if (!eastern) return column_entry(map,wall,middle,row,file);
		return vec(edge-80.0*row,middle+file).clamp(map.bounds.position,map.bounds.get_end());
	};
	auto rally = [&](int64_t index, double ahead) {
		if (eastern) return front+ahead;
		return double(real_t(modules[size_t(index)].line+(wall == curtain::SOUTH ? 1.0 : -1.0)*(map.half+ahead)));
	};
	const double slots[] = {-1,1,-2,2,-3,3};
	if (kind >= 0) {
		for (int64_t i = 0; i < count; ++i)
			entries.push_back({false,kind,base+lane,entry(lane,double(i/7),i%7 ? 65.0*slots[i%7-1] : 0),rally(lane,160),0,-1});
		return;
	}
	const auto engine = kind == -1 ? RAM : kind == -2 ? LADDER : kind == -5 ? BALLISTA : CATAPULT;
	const auto fits = [&](int64_t i) {
		if (i < 0 || i >= many) return false;
		const auto &m = modules[size_t(i)];
		if (engine == CATAPULT || engine == BALLISTA) return true;
		if (!m.standing || m.open) return false;
		if (engine == RAM) return m.gate || !eastern;
		return !m.gate && !w.sections[size_t(base+i)].closed;
	};
	int64_t squads = int64_t(w.squads.size()), placed = 0;
	for (int64_t step = 0; step < 2*many && placed < count; ++step) {
		const auto index = lane + (step+1)/2 * (step%2 ? -1 : 1);
		if (!fits(index)) continue;
		const bool artillery = engine == CATAPULT || engine == BALLISTA;
		const auto file = artillery ? 65.0*double(placed%2 ? -1-placed : 1+placed) : 0.0;
		const auto point = entry(index,1,file);
		const auto at = rally(index,artillery ? 420 : 175);
		const auto crew = engine == LADDER ? ++squads : -1;
		entries.push_back({true,engine,base+index,point,at,(d.rules.hp[engine]*d.hp_percent+50)/100,crew});
		if (crew > 0) entries.push_back({false,CREW,base+index,point,at,0,-1});
		++placed;
	}
}

bool DefenseRules::load(const godot::PackedFloat64Array &p) {
	if (p.size()<28+64) return BD_NO;
	int64_t i = 28;
	bool ok = true;
	auto get = [&](double lo = 0,double hi = 1000000) {
		const auto v = p[i++];
		if (v >= lo && v <= hi && v == std::floor(v)) return int64_t(v);
		ok = false;
		return int64_t(0);
	};
	seed = get(0,4294967295.0);
	gate = get(); keep = get(0,63); free = get(0,6); limit = get(0,6);
	market = get(0,100); share = get(0,100); tents = get(0,6); stakes = get(0,6);
	price = get(1); stake = get(1); upgrade = get(1); levels = get(1,3);
	tent_hp = get(1); gain = get(0,1000); works_hp = get(1); depth = get(1);
	reload = get(0,100); approach = get(); interval = get(1); speed = get(1,1000);
	catapults = get()-1; ruse = get(0,100); split = get(0,100); battery = get(); captains = get();
	intel = get(0,1); vigor = get();
	dice[0] = uint64_t(get(0,4294967295.0));
	dice[0] |= uint64_t(get(0,4294967295.0)) << 32;
	for (size_t k = 0; k < 3; ++k) { cost[k] = get(1); hp[k] = get(1); }
	for (auto &value : troops) value = get(1);
	// The oathbound commander is an extra entry before
	// the two officers. Other Empire packets retain the old ceiling.
	// A courtyard front adds the counter pavise to the roster (Town.append_answer).
	const int extra = yard ? 1 : 0;
	types = p[0] == int(defense_profile::Mode::BaronRoster) ? get(27,27) :
			p[0] == 39 ? get(7,32) : (p[0] == 18 || p[0] == 19) ? get(26,26+extra) : get(7,((p[0] == 9 || p[0] == 10) ? 26 : 25)+extra);
	for (auto &value : muster) value = get(0,double(types-1));
	reserve_percent = get(0,100);
	reserve_ticks = get(1,10000);
	return ok && i == 92;
}

static int abreast(int file) { return ((file+1)/2)*(file%2 == 1 ? 1 : -1); }

static bool two_front_shape(int64_t shape,int index,double &depth,double &across) {
		if (shape == 5) { // PINCER
		const int rank = index/2;
		depth += rank*110*0.7;
		across = (index%2 ? 170 : -170)+((rank%2)-0.5)*30;
	} else if (shape == 7) { // W
		const auto file = abreast(index%5);
		depth += (index/5+std::abs(file)%2)*110;
		across = file*150;
	} else if (shape == 12) { // CLOVER
		const auto petal = index%3, rank = index/3;
		depth += (rank+(petal != 0))*110;
		across = abreast(petal)*150*1.8 + abreast(rank%3)*150*0.6;
	} else return BD_NO;
	depth = std::min(depth,780.0);
	across = clip(across,-390,390);
	return true;
}

// FactionWave, after any main-lane equipment and captain recruitment. The
// flanking rider does not consume a place in the primary formation.
bool DefensePlan::faction(const NativeDefense &d, const BattleState &w, const Map &map, int64_t limit, int64_t &squads,int placed) {
	const auto &f = d.sortie;
	const auto first = map.x+map.half;
	const double edge = map.bounds.get_end().x;
	auto flank = weakest(d,w,map,false,main);
	if (flank < 0) flank = main; // no other stretch far enough is left standing
	const auto middle = clip(map.front[size_t(main)].middle(),map.band.position.y+410.0,map.band.get_end().y-410.0);
	// FactionWave: from VETERAN on the wave's role squad answers the threat (the
	// doctrine's screen against shooters, its brace against riders) and
	// EnemyAdaptation.counters join the reinforcement mix. Only a courtyard
	// front sends them (Town.append_answer); elsewhere a threat was refused.
	const auto &a = d.answer;
	int64_t lead = f.line;
	std::vector<int64_t> counters;
	if (a.enabled && (ranged || riders)) {
		if (d.difficulty >= 1) lead = ranged > riders ? a.screen : a.brace;
		for (int64_t i = 0; i < a.weight; ++i) {
			if (ranged >= a.ranged) counters.insert(counters.end(),{a.crossbow,a.pavise});
			if (riders >= a.riders) counters.push_back(a.pike);
		}
	}
	auto price_of = [&](int64_t kind) -> int64_t {
		if (kind < 0 || size_t(kind) >= f.cost.size()) return 0;
		if (f.cost[size_t(kind)] || !a.enabled) return f.cost[size_t(kind)];
		for (auto [k,c] : {std::pair{a.screen,a.screen_cost},{a.brace,a.brace_cost},
				{a.crossbow,a.crossbow_cost},{a.pavise,a.pavise_cost},{a.pike,a.pike_cost}})
			if (k == kind) return c;
		return 0;
	};
	if (price_of(lead) <= 0) lead = f.line;
	if (price_of(lead) <= 0) return BD_NO;
	counters.erase(std::remove_if(counters.begin(),counters.end(),
			[&](int64_t kind) { return price_of(kind) <= 0; }),counters.end());
	auto hire = [&](int64_t kind, bool flank_order = false) {
		const auto price = price_of(kind);
		if (spent+price > limit) return false;
		spent += price;
		++squads;
		if (flank_order) {
			const auto shift = std::max(double(d.rules.approach),edge-60-map.x-900.0);
			const auto at = vec(std::min(edge-60,first+245+shift),map.front[size_t(flank)].middle());
			entries.push_back({false,kind,flank,at,first+245,0,-1});
			return true;
		}
		const int index = placed++;
		const bool air = d.evacuation.beasts && kind == f.special;
		const double role = d.horde ? 45.0 : d.evacuation.beasts ? (air || kind == d.wight ? 45.0 : 0.0) :
				(kind == f.special ? 155.0 : (d.barons() || kind == d.wight ? 45.0 : 0.0));
		double offset = role, across = 0;
		if (shape == 6) {
			// AttackPlan._screen: shields and armour up front, shooters behind,
			// everyone else between; no role offset.
			const auto tags = w.definitions[size_t(d.troops[size_t(kind)].type)].tags;
			const int row = (tags & BattleEvents::SHIELD) || ((tags & BattleEvents::ARMORED) && !(tags & BattleEvents::CAVALRY)) ? 0 :
					(tags & BattleEvents::RANGED) ? 2 : 1;
			const int count = screened[row]++;
			offset = row*110.0+(count/5)*110.0*0.6;
			across = abreast(count%5)*150.0;
		} else if (d.company.enabled && two_front_shape(shape,index,offset,across)) {
			// Role offset is added before the shared double-front fan.
		} else if (shape == 1 || shape == 4) {
			const int file = index%5;
			if (shape == 4) offset += 110*1.1 - ((file+1)/2)*110*0.55;
			offset += (index/5)*110.0;
			across = ((file+1)/2)*(file%2 ? 150.0 : -150.0);
		} else if (shape == 9) {
			if (index < 5) across = ((index+1)/2)*(index%2 ? 150.0 : -150.0);
			else {
				offset += (index-4)*110.0;
				across = index%2 ? 90.0 : 0.0;
			}
		} else if (shape == 3) {
			offset += index*66.0;
			across = (index-2)*105.0;
		} else if (shape == 10) {
			static constexpr int x[]{0,1,1,2,2,3,3,4}, y[]{0,-1,1,-2,2,-1,1,0};
			offset += (4*(index/8)+x[index%8])*110.0;
			across = y[index%8]*150.0;
		} else {
			int row = 0, start = 0;
			while (start+row+1 <= index) { start += row+1; ++row; }
			offset += row*88.0;
			across = (index-start-0.5*row)*150.0;
			if (shape == 8 && index >= 3 && index%3 == 0) across *= 0.5;
			if (shape == 11) {
				if (index < 6) across *= 1.2;
				else {
					offset = role+(index-3)*110; // SPADE tail keeps each role depth
					across = (index%3 == 1 ? 150 : index%3 == 2 ? -150 : 0)*0.55;
				}
			}
		}
		offset = std::min(offset,640.0);
		const auto x = air ? std::min(edge-60,first+140+offset+std::max(double(d.rules.approach),edge-60-map.x-900.0)) : edge-900+8+offset;
		const auto at = vec(x,middle+std::clamp(across,-390.0,390.0));
		entries.push_back({false,kind,main,at,first+140+offset,0,-1,true});
		return true;
	};
	hire(lead);
	hire(f.special);
	hire(f.flank,true);
	if (!d.sortie.enabled && d.field_front() && (d.company.enabled || d.veteran.flank_seed[size_t(d.waves)]%100 < d.rules.split ||
			observed[size_t(main)]*18 >= 135)) {
		const auto &row = map.front[size_t(flank)];
		const auto machine = row.gate ? RAM : LADDER;
		const auto screen = f.screen >= 0 ? f.screen : f.line;
		const auto charge = f.cost[size_t(screen)] + f.cost[size_t(f.special)] + (row.open ? 0 : d.rules.cost[machine]);
		// EnemyDirector refuses incomplete flank groups.
		if (spent+charge <= limit) {
			auto post = [&](int64_t depth) {
				const auto shift = std::max(double(d.rules.approach),edge-60-map.x-900.0);
				return vec(std::min(edge-60,first+double(depth)+shift),row.middle());
			};
			if (!row.open) {
				const auto crew = machine == LADDER ? ++squads : -1;
				entries.push_back({true,machine,flank,post(115),first+115,(d.rules.hp[machine]*d.hp_percent+50)/100,crew});
				if (crew > 0) entries.push_back({false,CREW,flank,post(115),first+115,0,-1});
			}
			entries.push_back({false,screen,flank,post(145),first+145,0,-1});
			entries.push_back({false,f.special,flank,post(330),first+330,0,-1});
			squads += 2;
			spent += charge;
		}
	}
	if (d.company.enabled) hire(d.wight);
	hire(f.line);
	std::vector<int64_t> reserve = {f.line,lead,d.company.enabled ? d.wight : f.special};
	reserve.insert(reserve.end(),counters.begin(),counters.end());
	if (d.ordered_faction_ruses && reserve_at) {
		for (auto kind : reserve) {
			const auto cost = price_of(kind);
			if (cost <= 0 || size_t(kind) >= d.troops.size() || d.troops[size_t(kind)].type < 0) return BD_NO;
			reserve_mix.emplace_back(kind,cost);
		}
	}
	const auto kinds = int64_t(reserve.size());
	for (int64_t i=0; i<d.extra; ++i) {
		int64_t j = 0;
		while (j < kinds && !hire(reserve[size_t((i+j)%kinds)])) ++j;
		if (j == kinds) break;
	}
	return true;
}

// NightRaid._threat: exposed defenders within SCOUT_WIDTH of the lane's
// middle that the scouts can see (rampart and the approach before it).
std::pair<int64_t,int64_t> DefensePlan::raid_threat(const NativeDefense &d, const BattleState &w, const siege_shadow::Map &map, int64_t lane) const {
	const auto middle = map.front[size_t(lane)].middle();
	int64_t opposing_ranged = 0, opposing_riders = 0;
	for (const auto &s : w.squads) {
		if (s.team || s.routed || s.members.empty() || std::abs(double(s.anchor.y)-middle) > 140) continue;
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		if (a.def_id == d.evacuation.type) continue;
		if (!curtain::on_ring(map,s.wall_section) ? (s.anchor.x < map.x || s.anchor.x > map.x+260) : size_t(s.wall_section) >= map.front.size()) continue;
		const auto tags = w.definitions[size_t(a.def_id)].tags;
		if (tags & BattleEvents::RANGED) opposing_ranged += int64_t(s.members.size());
		if (tags & BattleEvents::CAVALRY) opposing_riders += int64_t(s.members.size());
	}
	return {opposing_ranged,opposing_riders};
}

// NightRaid._lane: the cheapest lane by masonry, travel from the gate, a
// manned firing tower, recent losses, crossfire and exposed defenders.
int64_t DefensePlan::raid_lane(const NativeDefense &d, const BattleState &w, const siege_shadow::Map &map, int64_t excluded) const {
	const auto gate = map.front[size_t(d.rules.gate)].middle();
	int64_t winner = -1;
	double best = inf;
	for (size_t i = 0; i < map.front.size(); ++i) {
		const auto y = map.front[i].middle();
		// NightRaid.MIN_FRONT_SEPARATION: a second front keeps out of the main kill zone.
		if (excluded >= 0 && std::abs(double(y)-double(map.front[size_t(excluded)].middle())) < 225.0) continue;
		const bool passable = map.front[i].open || w.sections[i].hp <= 0;
		double score = (passable ? 0.0 : double(w.sections[i].hp)) + std::abs(double(y)-gate)*0.65;
		double pressure = 0;
		for (size_t j=0;j+d.fixed_towers<w.towers.size();++j) {
			const auto &tower = w.towers[j];
			if (tower.hp <= 0 || tower.base_damage <= 0) continue;
			if (!tower.on_field && tower.section == int64_t(i)) {
				score += 150;
				continue;
			}
			// AttackPlan.crossfire: a courtyard tower shows only by its shots.
			if (tower.on_field && tower.position.x < map.x) continue;
			if (tower.reach <= 0) continue;
			const auto delta = vec(map.x+map.half+180,y)-tower.position;
			if (tower.sector && delta.length_squared() >= 1 && delta.normalized().dot(tower.facing) < tower.arc_cos) continue;
			pressure += std::clamp(1.0-delta.length()/(tower.reach*0.8),0.0,1.0)*100.0;
		}
		score += std::min(pressure,220.0) + std::min(270,18*observed[i]);
		const auto seen = raid_threat(d,w,map,int64_t(i));
		score += double(seen.first)*8.0 + double(seen.second)*5.0;
		if (score < best) { best = score; winner = int64_t(i); }
	}
	return winner;
}

bool DefensePlan::ordered_ruses_supported(const NativeDefense &d) {
	for (int64_t wave = 0; wave < d.wave_count; ++wave) {
		const auto ploy = ruse(d.rules,wave);
		if (ploy != 0 && ploy != 2 && ploy != 3) return BD_NO;
	}
	return true;
}

bool DefensePlan::make(const NativeDefense &d, const BattleState &w, const siege_shadow::Map &map) {
	const auto &r = d.rules;
	const bool recruit_two = d.recruit_two_front_day();
	if (!d.active || w.tick+1 != d.next || d.day < 1 || d.waves >= d.wave_count ||
			(!d.faction_wave() && !d.veteran.enabled && !d.raid && (d.difficulty || r.split || r.battery <= 1)) ||
			(d.oaths & 5 && !recruit_two && !(d.veteran.enabled && d.oaths == 1) && !d.hard_story && !d.dread_line() && !d.raid && !d.company.enabled) || r.captains || bool(r.intel) != (d.day == 2 || (d.day >= 3 && !d.raid)) ||
			size_t(r.gate) >= map.front.size() || !map.west || map.band.size.y < 1200 ||
			w.sections.size() < map.front.size() || w.towers.size() < d.fixed_towers) return BD_NO;
	// NightRaid.send: one wave from the raid purse, no ruses, captains,
	// battery or second front (a split needs veterans or two fronts).
	// The night-raid oath only schedules raids; an even-night story raid has no oath.
	// A veteran raid adds a second front (below), the oath of dread wights to the follow-up.
	if (d.raid && (d.faction_wave() || d.waves || (d.oaths & 4 && d.wight < 0) || d.wave_count != 1)) return BD_NO;
	// AssaultDirector.observe_wave_losses samples at wave entry, not
	// again at reserve release. Avoid one full corpse scan per lane.
	observed.assign(map.front.size(),0);
	for (const auto &b : w.corpses) if (b.team == 1 && b.tick >= d.next-1800 && b.position.x > map.x &&
			b.position.x < map.x+2*d.wait)
		++observed[size_t(&map.at(b.position.y) - map.front.data())];
	const auto ploy = d.raid || plain ? 0 : ruse(r,d.waves);
	if (d.field_front() && !d.company.enabled && ploy &&
			!(d.baron_boss && (ploy == 2 || (d.ordered_faction_ruses && ploy == 3)))) return BD_NO;
	// AssaultRuses.prepare: a hidden reserve on any difficulty. Veteran
	// packets carry their own copy of the same stratagem rules.
	const auto reserve_delay = d.veteran.reserve_delay ? d.veteran.reserve_delay : r.reserve_ticks;
	const auto reserve_percent = d.veteran.reserve_delay ? d.veteran.reserve_percent : r.reserve_percent;
	const bool reserve = ploy == 3 && reserve_delay && reserve_delay < r.interval*100/r.speed;
	main = d.raid ? raid_lane(d,w,map) : (d.veteran.enabled || d.faction_wave()) ? weakest(d,w,map,true,d.sortie.enabled ? r.gate : -1) : r.gate;
	// Plain waves normally repeat the gate attack. After a costly approach
	// switch to the least defended alternative while the gate stays closed.
	if (!d.raid && !d.veteran.enabled && !d.faction_wave() &&
			tactics::change_front(d.tactics_level,d.waves,map.front[size_t(r.gate)].open,observed[size_t(r.gate)])) {
		// This reaction scouts the approach even before any intelligence has been carried over.
		const auto flank = weakest(d,w,map,true,r.gate,true);
		if (flank >= 0) main = flank;
	}
	const auto chief_lane = main; // boss is deployed before any feint changes the formation lane
	// AssaultRuses.WHEEL: the whole group starts at the decoy. Veterans wheel too (C++ reference).
	const bool wheels = d.ordered_ruses() || d.veteran.enabled;
	if (main < 0 || (d.difficulty && ploy != 0 && ploy != 2 && !(wheels && ploy == 1) && !reserve)) return BD_NO;
	if (ploy == 1) {
		// A wheel has no minimum separation. The whole group starts
		// opposite the decoy and turns back to the real gate together.
		const auto decoy = weakest(d,w,map,true,main);
		if (decoy >= 0) {
			split_lane = main;
			wheel = true;
			main = decoy;
		}
	} else if (ploy == 2) split_lane = weakest(d,w,map,false,main);
	else if (ploy != 0 && !reserve) return BD_NO;
	const auto &gate = map.front[size_t(main)];
	const auto &segment = w.sections[size_t(main)];
	if (!gate.gate && main == r.gate) return BD_NO;
	const bool opening = gate.open || segment.hp*3 <= segment.max_hp;
	int64_t opposing_ranged = 0, opposing_riders = 0;
	if (d.raid) std::tie(opposing_ranged,opposing_riders) = raid_threat(d,w,map,main);
	else for (const auto &s : w.squads) {
		if (s.team || s.routed || s.members.empty()) continue;
		if (w.actors[size_t(s.members.front().id-1)].def_id == d.evacuation.type) continue;
		if (!curtain::on_ring(map,s.wall_section) ? (s.anchor.x < map.x || s.anchor.x > map.x+260) : size_t(s.wall_section) >= map.front.size()) continue;
		const auto &a = w.actors[size_t(s.members.front().id-1)];
		const auto tags = w.definitions[size_t(a.def_id)].tags;
		if (tags & BattleEvents::RANGED) opposing_ranged += int64_t(s.members.size());
		if (tags & BattleEvents::CAVALRY) opposing_riders += int64_t(s.members.size());
	}
	if (r.intel && !d.raid) {
		// AssaultIntel.threat: three parts today, one part yesterday.
		opposing_ranged = (opposing_ranged*3+d.seen_ranged)/4;
		opposing_riders = (opposing_riders*3+d.seen_riders)/4;
	}
	this->ranged = opposing_ranged;
	this->riders = opposing_riders;
	// Recruit rotates ordinary drill into column/echelon/crescent/T. Other
	// deployments require additional role offsets; do not approximate them.
	const auto drill = r.seed+d.waves;
	const auto alternate = (d.veteran.enabled || d.company.enabled || recruit_two) ? weakest(d,w,map,false,main) : -1;
	const bool two = alternate >= 0 && (d.oaths & 1);
	if (opposing_ranged >= 6 && opposing_ranged > opposing_riders*2) shape = 6; // SCREEN
	else if (opposing_riders >= 3) shape = 1;
	else if (!opening && two) {
		// Pincer takes priority over the normal five-turn rotation,
		// but never over an opening, screen or anti-cavalry line.
		static constexpr int jaws[]{5,7,12};
		shape = jaws[drill%3];
	} else if (opening || drill%5 == 4) {
		static constexpr int wedge[]{2,8,11};
		shape = wedge[drill%3];
	} else if (drill%5 == 3 || (d.difficulty && drill%5 == 0)) shape = 1;
	else if (d.bank) {
		// A non-armored melee Horde line uses the ordinary front variants.
		static constexpr int horde_drill[]{0,3,4};
		shape = horde_drill[drill%3];
	} else if (d.faction_wave() && !d.sortie.winter) {
		static constexpr int empire_drill[]{9,3,10}, beast_drill[]{10,8,2};
		shape = (d.evacuation.beasts ? beast_drill : empire_drill)[drill%3];
	} else {
		static constexpr int drill_table[]{0,3,4,9};
		shape = drill_table[drill%4];
	}
	// AssaultDirector._form_up: shields up front under SCREEN_TOWERS (5) or
	// more standing player-built towers (EngineAim.towers without the ring).
	int64_t built = 0;
	for (size_t j=0;j+d.fixed_towers<w.towers.size();++j) {
		const auto &t = w.towers[j];
		if (t.hp > 0 && !t.masked && (t.on_field || (size_t(t.section) < w.sections.size() && !w.sections[size_t(t.section)].captured))) ++built;
	}
	if (built >= 5) shape = 6;
	if (plain) {
		shape = d.company.enabled ? 5 : 1;
		opposing_ranged = opposing_riders = 0;
		this->ranged = this->riders = 0;
	}
	// A courtyard front answers the defenders (Town.append_answer): AttackPlan's
	// screen and line join the faction drills below; without it a threat refuses.
	const bool threat = (opposing_ranged || opposing_riders) && !d.answer.enabled;
	const bool answer_shape = d.answer.enabled && (shape == 6 || shape == 1);
	if (!plain && d.company.enabled && (threat || (!answer_shape && shape!=5 && shape!=7 && shape!=12 &&
			!(opening && (shape==2 || shape==8 || shape==11))))) return BD_NO;
	if (!plain && d.evacuation.beasts && !d.company.enabled && (threat || (!answer_shape && shape!=1 && shape!=2 && shape!=8 && shape!=10 && shape!=11))) return BD_NO;
	if (!plain && d.bank && (threat || (!answer_shape && shape != 1 && shape != 2 && shape != 4 &&
			!(opening && (shape == 8 || shape == 11))))) return BD_NO;
	// The typed Baron uses the same ranged-faction variants in any wave. Wedges
	// also rotate into the drill on an intact lane, and echelon is a standard
	// ranged variant. All these offsets already exist in faction(). Keep the
	// old narrow decoder and every unimplemented formation fail-closed.
	const bool orchard_shape = d.baron_boss && (shape==10 || (opening && (shape==2 || shape==11)) ||
			(d.ordered_faction_ruses && (shape==2 || shape==3 || shape==11)));
	if (!plain && d.barons() && (threat || (!answer_shape && shape!=1 && shape!=8 && shape!=9 && !orchard_shape))) return BD_NO;
	if (!plain && d.marshal.enabled && !d.baron_boss && !d.company.enabled && (threat || (!answer_shape && shape != 1 && shape != 3 && shape != 11))) return BD_NO;
	if (!plain && d.sortie.enabled && !d.company.enabled && (threat || (!answer_shape && shape != 1 && shape != 8 && shape != 2 && !((shape == 3 || shape == 10) && !d.sortie.winter)))) return BD_NO;
	// Veterans answer the threat in the courtyard and with yesterday's intel.
	const bool veteran_counters = d.veteran.enabled && (d.town || (r.intel && !d.raid));
	if (!plain && d.veteran.enabled && !d.hard_story && ((!veteran_counters && (opposing_ranged || opposing_riders)) ||
			(shape != 1 && shape != 4 && shape != 9 && shape != 11 && !(veteran_counters && shape == 6) &&
			!(two && (shape == 5 || shape == 7 || shape == 12)) &&
			!(d.drill.bulwark_rallies && (shape == 0 || shape == 3)) &&
			!(opening && (shape == 2 || shape == 8)) && !(d.veteran.reserve_delay && shape == 8)))) return BD_NO;
	if (d.raid) budget = d.budget;
	else if (!d.waves) purchases(*this,d);
	else {
		budget = d.budget;
		spent = d.spent;
		western = d.west_spent;
		stakes = d.wave.stakes;
		tents = d.wave.tents;
		buildings = d.wave.buildings;
	}
	const auto edge = map.bounds.get_end().x-60.0;
	const auto shift = std::max(double(r.approach),edge-map.x-900.0);
	auto entry = [&](V point) { return vec(std::min(edge,point.x+shift),point.y); };
	const auto x = std::min(map.x+double(r.depth),edge-60);
	auto row_y = [&](size_t i,size_t count) {
		return map.band.position.y+80.0 + (map.band.size.y-160.0)*double(i+1)/double(count+1);
	};
	for (size_t i = 0; !d.waves && i < tents.size()+buildings.size(); ++i) {
		const bool tent = i < tents.size();
		const auto y = tent ? row_y(i,tents.size()) : row_y(i-tents.size(),buildings.size());
		const auto at = vec(x+(tent ? 0 : 170),y).clamp(map.bounds.position,map.bounds.get_end());
		const auto lane = int64_t(&map.at(at.y)-map.front.data());
		const auto hp = tent ? r.tent_hp*(100+(tents[i].level-1)*r.gain)/100 : r.works_hp;
		entries.push_back({true,tent ? TENT : BUILDING,lane,at,0,hp,-1});
	}
	auto limit = spent + (budget-spent)/(d.wave_count-d.waves);
	auto squads = musters = int64_t(w.squads.size());
	const auto first = map.x+map.half;
	if (d.ram_objective && !d.waves) {
		// Draw from the full purse, on the lane selected before the first
		// feint. Unlike ordinary ladders, this purchase also occurs when
		// the player's first command opened that gate.
		if (spent+r.cost[BOMBARD] > budget) return BD_NO;
		spent += r.cost[BOMBARD];
		limit = std::max(limit,spent);
		const auto at = vec(first+112,map.front[size_t(chief_lane)].middle());
		entries.push_back({true,BOMBARD,chief_lane,entry(at),at.x,(r.hp[BOMBARD]*d.hp_percent+50)/100,-1});
	}
	if (d.marshal.enabled && !d.waves) {
		// Its purchase draws on the entire purse after computing the
		// per-wave ceiling. The marshal never takes a formation slot.
		if (spent+d.marshal.cost > budget) return BD_NO;
		spent += d.marshal.cost;
		limit = std::max(limit,spent);
		const auto point = vec(first+104,map.front[size_t(chief_lane)].middle());
		entries.push_back({false,d.marshal.kind,chief_lane,entry(point),point.x,0,-1});
		++squads;
	}
	// Hidden reserves take their share after the marshal has been paid.
	if (reserve) {
		reserve_gold = (limit-spent)*reserve_percent/100;
		reserve_at = d.next+reserve_delay;
		limit -= reserve_gold;
	}
	std::vector<int64_t> battery;
	if (!d.sortie.enabled && !d.raid) battery_lanes(d,w,map,battery);
	auto catapults = std::count_if(w.machines.begin(),w.machines.end(),[](const auto &m) {
		return m.action == BattleMachine::LOB;
	});
	for (size_t i = 0; i < battery.size(); ++i) {
		const auto kind = i%2 || (r.catapults>=0 && catapults>=r.catapults) ? BALLISTA : CATAPULT;
		if (spent+r.cost[kind] > limit) continue;
		spent += r.cost[kind];
		catapults += kind == CATAPULT;
		const auto lane = battery[i];
		const auto at = vec(first+420+35.0*double(i),map.front[size_t(lane)].middle());
		entries.push_back({true,kind,lane,entry(at),at.x,(r.hp[kind]*d.hp_percent+50)/100,-1});
	}
	// EnemyAdaptation.breakers: rams for the defenders' own walls, on the busiest lanes.
	if (!d.raid && d.breaker_engines) {
		std::vector<int64_t> counts(map.front.size());
		int64_t standing = 0;
		for (size_t i = map.pieces(); i < w.sections.size(); i += 2) {
			if (w.sections[i].hp <= 0) continue;
			const auto y = (double(w.sections[i].center.y)+w.sections[i+1].center.y)*0.5;
			++standing;
			++counts[size_t(&map.at(y) - map.front.data())];
		}
		std::vector<int64_t> lanes;
		for (size_t i = 0; i < counts.size(); ++i) if (counts[i] && w.sections[i].hp > 0) lanes.push_back(int64_t(i));
		if (lanes.empty()) lanes.push_back(r.gate);
		std::stable_sort(lanes.begin(),lanes.end(),[&](int64_t a,int64_t b) { return counts[size_t(a)] > counts[size_t(b)]; });
		const auto wanted = std::min(d.breaker_engines,standing/d.walls_per_breaker);
		for (int64_t i = 0; i < wanted && spent+r.cost[RAM] <= limit; ++i) {
			const auto lane = lanes[size_t(i)%lanes.size()];
			const auto at = vec(first+300+40.0*double(i),map.front[size_t(lane)].middle());
			spent += r.cost[RAM];
			entries.push_back({true,RAM,lane,entry(at),at.x,(r.hp[RAM]*d.hp_percent+50)/100,-1});
			++breakers;
		}
	}
	// EnemyAdaptation answers visible traps before the separate local
	// lane escort. Unlike the escort, this purchase consumes a formation slot.
	auto jaws = [this](int index, double &depth, double &across) {
		return two_front_shape(shape,index,depth,across);
	};
	int formed = 0;
	if (!d.sortie.enabled && (d.veteran.enabled || d.field_front())) {
		std::vector<int64_t> counts(map.front.size());
		int64_t seen = 0;
		for (const auto &trap : w.traps) {
			if (!trap.hp || trap.mode == BattleTrap::MINE || (trap.position.x < map.x && trap.position.x > map.rear)) continue;
			++seen;
			++counts[size_t(&map.at(trap.position.y) - map.front.data())];
		}
		const auto hires = std::min(d.veteran.sappers,seen/d.veteran.traps_per_sapper);
		// EnemyAdaptation._busiest: the lanes with the most traps, in turn.
		std::vector<int64_t> busy;
		for (size_t i = 0; i < counts.size(); ++i)
			if (w.sections[i].hp > 0 && counts[i] > 0) busy.push_back(int64_t(i));
		if (busy.empty()) busy.push_back(r.gate);
		std::stable_sort(busy.begin(),busy.end(),[&](int64_t left, int64_t right) {
			return counts[size_t(left)] > counts[size_t(right)];
		});
		for (int64_t hire = 0; hire < hires && spent+r.troops[SAPPER] <= limit; ++hire) {
			const auto slot = busy[size_t(hire)%busy.size()];
			++squads;
			spent += r.troops[SAPPER];
			if (slot == main) {
				// AttackPlan.place applies the specialist's role offset in
				// every drill. COLUMN keeps the hire's 114 px lead; the
				// first echelon file is two files left of centre.
				// A screen takes no role offset: sappers are neither shields nor shooters.
				double distance = (shape ? 140 : 114)+45+(shape==4 ? 121 : 0);
				if (shape == 6) distance = 140+110+(screened[1]++/5)*66;
				double lateral = shape==3 ? -2*150*0.7 : 0;
				if (two) jaws(formed,distance,lateral);
				const auto y = clip(gate.middle(),map.band.position.y+410.0,map.band.get_end().y-410.0) + lateral;
				const auto point = shape ? vec(edge+60-900+8+distance-140,y) : entry(vec(first+distance,y));
				entries.push_back({false,SAPPER,main,point,first+distance,0,-1,true});
				++formed;
			} else {
				const auto at = vec(first+114,map.front[size_t(slot)].middle());
				entries.push_back({false,SAPPER,slot,entry(at),at.x,0,-1});
			}
		}
	}
	// EnemyCaptains.deploy pays both prices or neither, before sappers.
	const auto escort = d.company.enabled ? d.sortie.line : int64_t(SWORD);
	const auto charge = d.company.enabled ? d.sortie.cost[size_t(escort)] : r.troops[SWORD];
	for (int i=0; i<(d.company.enabled ? d.company.count : d.oathbound() ? 2 : 1); ++i) {
		if (d.raid || d.waves != i/2) continue;
		const auto &officer = d.company.enabled ? d.company.slots[size_t(i)] : d.officer(i);
		if (officer.kind < 0 || spent+charge+officer.cost > limit) continue;
		spent += charge+officer.cost;
		const auto delta = (i%3)*18;
		const auto left = vec(first+205+delta,gate.middle()), right = vec(first+255+delta,gate.middle());
		entries.push_back({false,escort,main,entry(left),left.x,0,-1});
		entries.push_back({false,officer.kind,main,entry(right),right.x,0,squads+1});
		squads += 2;
	}
	for (const auto &trap : w.traps) {
		if (d.raid) break;
		if (!trap.hp || trap.mode == BattleTrap::MINE || (trap.position.x < map.x && trap.position.x > map.rear) ||
				trap.position.distance_squared_to(vec(first+130,gate.middle())) >= 310*310) continue;
		if (spent+r.troops[SAPPER] <= limit) {
			spent += r.troops[SAPPER];
			const auto at = vec(first+114,gate.middle());
			entries.push_back({false,SAPPER,main,entry(at),at.x,0,-1});
			++squads;
		}
		break;
	}
	auto buy = [&](Machine kind, int64_t buy_lane, double distance) {
		if ((d.oathbound() || d.company.enabled) && map.front[size_t(buy_lane)].open) return;
		if (r.cost[kind] < 0 || spent+r.cost[kind]>limit) return;
		spent += r.cost[kind];
		const auto at = vec(first+distance,map.front[size_t(buy_lane)].middle());
		const auto crew = kind == LADDER ? ++squads : -1;
		entries.push_back({true,kind,buy_lane,entry(at),at.x,(r.hp[kind]*d.hp_percent+50)/100,crew});
		if (crew > 0) entries.push_back({false,CREW,buy_lane,entry(at),at.x,0,-1});
	};
	if (d.raid) {
		// NightRaid._open: no engine for a passable lane; a charge only
		// finishes fragile masonry, otherwise a ram or a ladder at 88.
		const auto &section = w.sections[size_t(main)];
		if (!gate.open && section.hp > 0) {
			if (section.hp <= (gate.gate ? d.petard_damage : d.miner_damage))
				buy(gate.gate ? PETARDIER : MINER,main,88);
			else
				buy(gate.gate ? RAM : LADDER,main,88);
		}
	} else if (!d.sortie.enabled) {
		if (d.field_front()) {
			if (!gate.open) buy((d.evacuation.beasts || d.ram_objective) ? LADDER : (d.barons() ? RAM : BOMBARD),main,180);
		} else buy(gate.gate ? RAM : LADDER,main,175);
		for (int64_t i = 0; i < d.ladders; ++i) {
			const auto ladder_lane = main + ((i%2) ? -1 : 1)*((i+1)/2);
			buy(LADDER,std::clamp(ladder_lane,int64_t(0),int64_t(map.front.size()-1)),160+12.0*double(i));
		}
	}
	if (d.faction_wave()) {
		if (!faction(d,w,map,limit,squads,formed)) return BD_NO;
	} else {
		// _send_wave: with yesterday's intel the line answers the threat.
		int64_t line = SWORD;
		if ((r.intel && !d.raid) || veteran_counters) {
			if (opposing_ranged >= std::max<int64_t>(1,opposing_riders)) line = d.pavise;
			else if (opposing_riders > 0) line = d.pike;
		}
		if (reserve) reserve_front = line;
		const int64_t regular[] = {line,line == d.pike ? d.pike : int64_t(RONDASH),d.veteran.medic,CROSSBOW,MILITIA};
		static constexpr double slots[] = {135,223,290,360,405};
		auto price = [&](int64_t kind) {
			return kind == d.wight ? d.wight_cost : kind == d.veteran.medic ? d.veteran.care :
					kind == d.pavise ? d.pavise_cost : kind == d.pike ? d.pike_cost : r.troops[size_t(kind)];
		};
		// AttackPlan.place for one paid squad. COLUMN takes the requested
		// hire distance; other drills place by index and skip it.
		auto hire = [&](int64_t kind, double distance) {
			if (kind < 0 || d.troops[size_t(kind)].type < 0) return false;
			const auto tags = w.definitions[size_t(d.troops[size_t(kind)].type)].tags;
			const bool back = (tags & BattleEvents::RANGED) || kind == d.veteran.medic;
			const int index = formed++;
			double depth = 140, lateral = 0;
			if (shape == 6) {
				// AttackPlan._screen: shields and armour up front, shooters and
				// healers behind, everyone else between; no role offset.
				const int row = (tags & BattleEvents::SHIELD) || ((tags & BattleEvents::ARMORED) && !(tags & BattleEvents::CAVALRY)) ? 0 : back ? 2 : 1;
				const int placed = screened[row]++;
				depth = 140.0+row*110.0+(placed/5)*110.0*0.6;
				lateral = abreast(placed%5)*150.0;
			} else {
				// _role_offset: heavier foot lead, light foot follow,
				// shooters and healers work from behind them.
				double role = 45;
				if (tags & BattleEvents::CAVALRY) {
					role = 90;
					lateral = index%2 == 0 ? -110 : 110;
				} else if (back) role = 155;
				else if (tags & (BattleEvents::SHIELD|BattleEvents::ARMORED|BattleEvents::POLEARM)) role = 0;
				double dx = 140, dy = 0;
				if (shape == 0) dx = distance;
				else if (shape == 5 || shape == 7 || shape == 12) {
					// Both specialist and regular slots share the same files;
					// the role offset comes before the shared fan.
					dx += role;
					role = 0;
					if (!two_front_shape(shape,index,dx,dy)) return false;
				} else if (shape == 1 || shape == 4) {
					const int file = abreast(index%5);
					dx += (index/5)*110.0;
					if (shape == 4) dx += 110*1.1-std::abs(file)*110*0.55;
					dy = file*150.0;
				} else if (shape == 2 || shape == 8 || shape == 11) {
					int row = 0, start = 0;
					while (start+row+1 <= index) { start += row+1; ++row; }
					dx += row*110*0.8;
					dy = (index-start-row*0.5)*150;
					if (shape == 8 && index >= 3 && index%3 == 0) dy *= 0.5;
					if (shape == 11) {
						if (index < 6) dy *= 1.2;
						else {
							dx = 140+(index-3)*110.0;
							dy = abreast(index%3)*150*0.55;
						}
					}
				} else if (shape == 3) {
					dx += index*110*0.6;
					dy = (index-2)*150*0.7;
				} else if (shape == 9) {
					if (index < 5) dy = abreast(index)*150.0;
					else {
						dx += (index-4)*110.0;
						dy = abreast(index%2)*150*0.6;
					}
				} else if (shape == 10) {
					static constexpr int cx[]{0,1,1,2,2,3,3,4}, cy[]{0,-1,1,-2,2,-1,1,0};
					dx += (cx[index%8]+(index/8)*4)*110.0;
					dy = cy[index%8]*150.0;
				} else return false;
				depth = dx+role;
				lateral += dy;
			}
			depth = std::min(depth,780.0);
			lateral = std::clamp(lateral,-390.0,390.0);
			const auto y = clip(gate.middle(),map.band.position.y+410.0,map.band.get_end().y-410.0)+lateral;
			const auto point = shape ? vec(edge+60-900+8+depth-140,y) : entry(vec(first+depth,y));
			entries.push_back({false,kind,main,point,first+depth,0,-1,true});
			++squads;
			return true;
		};
		std::vector<int64_t> mix = {line,d.dread_line() ? d.wight : int64_t(CROSSBOW),SWORD};
		for (int64_t i = 0; i < d.veteran.counter_weight; ++i) {
			if (opposing_ranged >= d.adapt_ranged) mix.insert(mix.end(),{CROSSBOW,d.pavise});
			if (opposing_riders >= d.adapt_riders) mix.push_back(d.pike);
		}
		double behind = 450.0;
		auto extra = d.extra;
		if (d.raid) {
			// NightRaid._escort: pikes against riders, pavises against shooters.
			const auto answer = [&](int64_t shooters, int64_t horsemen) -> int64_t {
				if (horsemen >= d.adapt_riders && horsemen > shooters) return d.pike;
				return shooters >= d.adapt_ranged ? d.pavise : int64_t(RONDASH);
			};
			const auto escorting = answer(opposing_ranged,opposing_riders);
			for (const auto &[kind,distance] : {std::pair<int64_t,double>{escorting,110.0},{CROSSBOW,155.0}}) {
				if (spent+price(kind) > limit) continue;
				spent += price(kind);
				if (!hire(kind,shape ? 0.0 : distance)) return BD_NO;
			}
			// The saboteur keeps out of the formation and carries the smoke.
			if (spent+d.raid_cost <= limit) {
				spent += d.raid_cost;
				const auto at = vec(first+120,gate.middle());
				entries.push_back({false,d.saboteur,main,entry(at),at.x,0,-1});
				++squads;
			}
			// NightRaid._second_front (veterans): an escort and its support at the next
			// cheapest east lane with its own way in, all or nothing. A horse cannot climb
			// a ladder: a standing wall gets crossbowmen. The western option is not ported.
			const auto other = d.difficulty >= 1 || (d.oaths & 1) ? raid_lane(d,w,map,main) : -1;
			if (other >= 0 && d.raid_flank >= 0) {
				const auto &row = map.front[size_t(other)];
				const auto &part = w.sections[size_t(other)];
				const bool passable = row.open || part.hp <= 0;
				const auto seen = raid_threat(d,w,map,other);
				const auto guard = answer(seen.first,seen.second);
				const int64_t support = passable || row.gate ? d.raid_flank : int64_t(CROSSBOW);
				const auto support_cost = support == d.raid_flank ? d.raid_flank_cost : r.troops[CROSSBOW];
				int engine = -1;
				if (!passable) {
					const bool use_charge = part.hp <= (row.gate ? d.petard_damage : d.miner_damage);
					engine = use_charge ? (row.gate ? PETARDIER : MINER) : (row.gate ? RAM : LADDER);
				}
				const auto engine_cost = engine >= 0 ? std::max<int64_t>(0,r.cost[size_t(engine)]) : 0;
				if (spent+price(guard)+support_cost+engine_cost <= limit) {
					if (engine >= 0) buy(Machine(engine),other,88);
					for (const auto &[kind,distance] : {std::pair<int64_t,double>{guard,120.0},{support,175.0}}) {
						const auto at = vec(first+distance,row.middle());
						entries.push_back({false,kind,other,entry(at),at.x,0,-1});
						spent += kind == d.raid_flank ? d.raid_flank_cost : price(kind);
						++squads;
					}
				}
			}
			mix[0] = RONDASH;
			mix[1] = escorting;
			mix[2] = CROSSBOW;
			if (d.oaths & 4) mix.push_back(d.wight);
			behind = 195.0;
			extra = d.raid_extra;
		}
		for (size_t slot = 0; slot < 5 && !d.raid; ++slot) {
			auto kind = regular[slot];
			if (kind < 0) continue;
			if (kind == CROSSBOW && (d.veteran.enabled || recruit_two)) {
				// AssaultDirector._contest_flank pays for the entire
				// detachment or none of it. A free passage needs no engine.
				if (alternate >= 0 && (two || (d.veteran.enabled && d.veteran.flank_seed[size_t(d.waves)]%100 < r.split))) {
					const auto &row = map.front[size_t(alternate)];
					const auto engine = row.gate ? RAM : LADDER;
					const auto pack = r.troops[RONDASH]+r.troops[CROSSBOW]+(row.open ? 0 : r.cost[engine]);
					// One front or two: the detachment marches at the alternate lane either way.
					if ((!recruit_two || row.open || r.cost[engine] >= 0) && spent+pack <= limit) {
						if (!row.open) buy(engine,alternate,115);
						for (auto fighter : {RONDASH,CROSSBOW}) {
							const auto point = vec(first+(fighter==RONDASH ? 145 : 330),row.middle());
							entries.push_back({false,fighter,alternate,entry(point),point.x,0,-1});
							spent += r.troops[size_t(fighter)];
							++squads;
						}
					}
				}
				// AssaultDirector._smoke_attack: from the second wave a saboteur keeps out
				// of the formation and carries the smoke to the wall (as in a night raid).
				if (d.veteran.enabled && d.waves && spent+d.veteran.smoke <= limit) {
					if (d.saboteur < 0) return BD_NO;
					spent += d.veteran.smoke;
					const auto at = vec(first+105,gate.middle());
					entries.push_back({false,d.saboteur,main,entry(at),at.x,0,-1});
					++squads;
				}
			}
			if (kind == CROSSBOW && d.dread_line()) kind = d.wight;
			const auto cost = price(kind);
			if (spent+cost > limit) continue;
			spent += cost;
			if (!hire(kind,shape ? 0.0 : slots[slot]))
				return BD_NO;
		}
		// AssaultDirector._reinforce: up to `extra` more squads from the
		// leftover purse, cycling the regular mix and the veteran counters.
		if (!d.raid && d.extra && d.difficulty && !veteran_counters && (opposing_ranged || opposing_riders)) return BD_NO;
		const auto front = first+behind;
		const auto room = edge-shift-front;
		const int64_t rows = std::max<int64_t>(1,int64_t(std::floor(room/d.extra_spacing))+1);
		for (int64_t i = 0; i < extra; ++i) {
			int64_t kind = -1;
			for (size_t step = 0; step < mix.size() && kind < 0; ++step) {
				const auto candidate = mix[(size_t(i)+step)%mix.size()];
				if (spent+price(candidate) <= limit) kind = candidate;
			}
			if (kind < 0) break;
			spent += price(kind);
			if (shape) {
				if (!hire(kind,0)) return BD_NO;
				continue;
			}
			const auto column = i/rows;
			const double side = column == 0 ? 0.0 : (column%2 == 1 ? 1.0 : -1.0);
			const auto at = vec(front+double(i%rows)*d.extra_spacing,gate.middle()+side*double((column+1)/2)*70.0)
					.clamp(map.bounds.position,map.bounds.get_end());
			entries.push_back({false,kind,main,entry(at),at.x,0,-1});
			++squads;
		}
	}
	east = entries.size();
	if (!d.raid) {
		if (!(d.sides.due(d.waves) ? send_sides(*this,d,w,map,squads) : send_west(*this,d,w,map,squads))) return BD_NO;
	}
	for (size_t i = 0; !d.waves && i < tents.size(); ++i) {
		const auto &t = tents[i];
		const auto kind = r.muster[size_t(3*t.branch+t.level-1)];
		const auto place = entries[i].point;
		entries.push_back({false,kind,main,entry(place),place.x,0,-1});
	}
	next_wave = d.next + r.interval*100/r.speed;
	return true;
}

godot::PackedInt64Array DefensePlan::trace() const {
	std::vector<int64_t> out = {budget,spent,western,main,next_wave,shape,camp,stakes,rate,int64_t(buildings.size())};
	out.insert(out.end(),buildings.begin(),buildings.end());
	out.push_back(int64_t(tents.size()));
	for (const auto &t : tents) out.insert(out.end(),{t.branch,t.level,t.cost});
	// IDs are monotone within each object pool. The ladder's crew ID
	// additionally checks interleaving between those creation streams.
	for (const bool machine : {true,false}) for (const auto &e : entries) {
		if (machine != e.engine) continue;
		out.insert(out.end(),{machine,e.kind,e.lane,raw(e.point.x),raw(e.point.y),raw(e.rally),e.hp,e.crew});
	}
	godot::PackedInt64Array result;
	result.resize(int64_t(out.size()));
	std::memcpy(result.ptrw(),out.data(),out.size()*sizeof(int64_t));
	return result;
}
} // namespace blackday
