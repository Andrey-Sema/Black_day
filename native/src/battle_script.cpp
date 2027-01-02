#include "native_siege_session.h"
#include "battle_defense_plan.hpp"
#include "battle_events.hpp"
#include "battle_ring.hpp"
#include "battle_structures.hpp"

#include <algorithm>
#include <cmath>
#include <utility>

// A battle the campaign's author has written out (docs/tasks/PROLOGUE.md): columns that take the
// field at a given second from a given side, and an order to leave the castle for a place in the
// field. Everything comes in as data (src/sim/siege/siege_session_script.gd); the ordinary
// director still sends its own waves from its own purse.
namespace blackday {
using siege_shadow::vec;
namespace {
constexpr int64_t SCRIPT_HEAD = 23;
constexpr int64_t MARCH_ROW = 4;
constexpr int64_t MARCH_GAP = 60; // ticks between two detachments from the same side
constexpr int64_t DETACHMENT = 14; // squads in one: two ranks of seven
constexpr int64_t SPAWN_ROOM = 200; // actors kept free for the director, aid and relief
constexpr int64_t PLAN_HEAD = 4; // version, budget, minimum/maximum tier
constexpr int64_t PLAN_ROW = 2; // whole price, body tier (0 for uncrewed engines)
int64_t machine_kind(int64_t kind) {
	using P = DefensePlan;
	return kind == -1 ? P::RAM : kind == -2 ? P::LADDER : kind == -3 ? P::CATAPULT : kind == -5 ? P::BALLISTA : -1;
}

bool whole(double v, double low, double high) {
	return std::isfinite(v) && v == std::floor(v) && v >= low && v <= high;
}
} // namespace

bool NativeSiegeSession::battle_script(int64_t generation, const F &definitions, const F &data) {
	auto &c = core_;
	if (generation <= 0 || c.w.generation != uint64_t(generation) ||
			c.w.mode != BattleState::Mode::AUTHORITATIVE || c.w.aborted || c.w.tick != 0 ||
			!c.defense.active || !c.defense.ready || c.defense.raid || c.script.enabled) return BD_NO;
	return c.configure_script(definitions, data);
}

// Header: [exit tick (0: nobody has to leave), exit x, y, radius, percent of the people that must
//  get away, grace after the keep has fallen, most attackers alive at once, resident squads,
//  their muster x, y, the courtyard (4), the well's clearance (4), pace of the general, general's
//  morale, march rows, goal, ticks the convoy may stay in enemy hands]. Then the residents' and the general's voices [profile, rank, dread,
//  holds] and the rows [tick, side, kind, squads] in the order of their ticks. A kind is an index
//  of the director's troops, or -1 a ram, -2 a ladder, -3 a catapult, -4 the general.
bool NativeSiegeSession::Core::configure_script(const F &defs, const F &data) {
	Script q;
	auto &d = defense;
	if (data.size() < SCRIPT_HEAD + 8) return BD_NO;
	for (int64_t j = 0; j < data.size(); ++j) if (!std::isfinite(data[j])) return BD_NO;
	const double *h = data.ptr();
	if (!whole(h[0],0,1000000) || !(h[3] > 0 && h[3] <= 1000) || !whole(h[4],0,100) || !whole(h[5],0,100000) ||
			!whole(h[6],1,double(MAX_ACTORS)) || !whole(h[7],0,64) || !(h[18] > 0 && h[18] <= 10) ||
			!whole(h[19],0,1000) || !whole(h[20],0,4096) || !whole(h[21],0,2) || !whole(h[22],0,100000)) return BD_NO;
	if (h[21] > 0 && h[0] > 0) return BD_NO; // one thing to do in a battle
	if ((h[21] == Script::CONVOY) != convoy.enabled) return BD_NO;
	const auto rows = int64_t(h[20]);
	const auto base_size = SCRIPT_HEAD + 8 + rows * MARCH_ROW;
	const bool exact = data.size() == base_size + PLAN_HEAD + rows * PLAN_ROW;
	if (!exact && data.size() != base_size) return BD_NO;
	const double *policy = h + base_size;
	if (exact && (policy[0] != 1 || !whole(policy[1],1,1000000) || !whole(policy[2],1,10) ||
			!whole(policy[3],policy[2],10) || !rows || rows > 128 || h[6] > 6000 || d.budget != 1 || d.west_budget != 1 ||
			d.wave_count != 1 || d.extra || d.ladders || d.faction_wave() || d.reserve_task ||
			!d.inherited_buildings.empty() || !d.inherited_tents.empty() || d.inherited_stakes)) return BD_NO;
	q.exact = exact;
	q.plan_gold = exact ? int64_t(policy[1]) : 0;
	int64_t total = 0, population = 0, machines = 0, general_count = 0;
	q.exit = vec(h[1],h[2]);
	q.muster = vec(h[8],h[9]);
	q.court = siege_shadow::rect(h[10],h[11],h[12],h[13]);
	q.clear = siege_shadow::rect(h[14],h[15],h[16],h[17]);
	if (!map.bounds.has_point(q.exit) || !map.bounds.has_point(q.muster) || !map.bounds.encloses(q.court) ||
			h[16] < 0 || h[17] < 0) return BD_NO;
	const auto first = roster.size();
	std::array<NativeTalk::Speaker,2> voices{};
	const bool with_talk = talk.active();
	if (with_talk) {
		if (talk.archetypes.size() != first) return BD_NO;
		for (int k = 0; k < 2; ++k) {
			const double *v = h + SCRIPT_HEAD + k * 4;
			if (!whole(v[0],0,double(talk.profiles.size()) - 1) || !whole(v[1],0,10) || !whole(v[2],0,1) ||
					!whole(v[3],0,1)) return BD_NO;
			auto &voice = voices[size_t(k)];
			voice.profile = voice.voice = int64_t(v[0]);
			voice.rank = int64_t(v[1]);
			voice.dread = v[2] != 0;
			voice.holds = v[3] != 0;
		}
	}
	q.marches.reserve(size_t(rows));
	int64_t last = 0;
	bool sides = h[0] > 0;
	for (int64_t j = 0; j < rows; ++j) {
		const double *v = h + SCRIPT_HEAD + 8 + j * MARCH_ROW;
		if (!whole(v[0],double(last),1000000) || !whole(v[1],0,3) || !whole(v[2],exact ? -5 : -4,double(d.troops.size()) - 1) ||
				!whole(v[3],1,1000) || curtain::row(map,curtain::Run(int(v[1]))).empty()) return BD_NO;
		Script::March m{int64_t(v[0]),int64_t(v[1]),int64_t(v[2]),int64_t(v[3])};
		if (m.kind >= 0 && d.troops[size_t(m.kind)].type < 0) return BD_NO;
		if (m.kind == -4 && m.squads != 1) return BD_NO;
		if (exact) {
			const double *quote = policy + PLAN_HEAD + j * PLAN_ROW;
			if (!whole(quote[0],1,1000000) || !whole(quote[1],0,10) || m.tick >= end ||
					(quote[1] > 0 && (quote[1] < policy[2] || quote[1] > policy[3]))) return BD_NO;
			m.price = int64_t(quote[0]); m.tier = int64_t(quote[1]);
			if (m.kind >= 0) {
				if (!m.tier || (size_t(m.kind) < d.rules.troops.size() && m.price != d.rules.troops[size_t(m.kind)])) return BD_NO;
				population += roster[size_t(d.troops[size_t(m.kind)].type)].size * m.squads;
			} else if (m.kind == -4) {
				if (!m.tier || ++general_count > 1) return BD_NO;
				population += m.squads;
			} else {
				const auto engine = machine_kind(m.kind);
				if (engine < 0 || d.rules.cost[size_t(engine)] != m.price ||
						(d.machines[size_t(engine)].hp <= 0) || ((m.kind == -2) != (m.tier > 0))) return BD_NO;
				machines += m.squads;
				if (m.kind == -2) population += roster[size_t(d.troops[DefensePlan::CREW].type)].size * m.squads;
			}
			for (const auto &prior : q.marches)
				if (prior.kind == m.kind && (prior.price != m.price || prior.tier != m.tier)) return BD_NO;
			total += m.price*m.squads;
		}
		last = m.tick;
		sides |= curtain::across(curtain::Run(m.side));
		q.marches.push_back(m);
	}
	if (exact && (total != q.plan_gold || population + int64_t(w.actors.size()) > MAX_ACTORS - SPAWN_ROOM ||
			machines + int64_t(w.machines.size()) > MAX_MACHINES)) return BD_NO;
	// The geometry, voices and every march are valid. Import only the two new
	// definitions now. The importer appends as it reads, so a bad second row
	// must undo both append-only vectors before a corrected script can be tried.
	const auto first_def = w.definitions.size();
	script.importing = true;
	const bool read = definitions(defs);
	script.importing = false;
	if (!read || roster.size() != first + 2 || roster[first].team != 0 || roster[first+1].team != 1 ||
			roster[first+1].size != 1) {
		roster.resize(first);
		w.definitions.resize(first_def);
		return BD_NO;
	}
	w.definitions[first].tags |= BattleEvents::CIVILIAN;
	w.definitions[first+1].tags |= BattleEvents::LEADER;
	if (with_talk) talk.archetypes.insert(talk.archetypes.end(),voices.begin(),voices.end());
	NativeDefense::Template general;
	general.type = int64_t(first) + 1;
	general.morale = int64_t(h[19]);
	general.pace = h[18];
	q.general_kind = int64_t(d.troops.size());
	d.troops.push_back(general);
	q.resident.type = first;
	q.exit_tick = int64_t(h[0]);
	q.radius = h[3];
	q.share = int64_t(h[4]);
	q.grace = int64_t(h[5]);
	q.crowd = int64_t(h[6]);
	q.residents = int64_t(h[7]);
	q.goal = Script::Goal(int(h[21]));
	q.patience = int64_t(h[22]);
	q.enabled = true;
	script = std::move(q);
	if (exact) {
		// The ordinary director's preflight may have prepared a free camp. A complete
		// written army owns its one purse and must never inherit those purchases.
		d.wave = DefensePlan{};
		d.wave.main = d.rules.gate;
		d.sides.enabled = false;
	}
	if (sides) map.sides = true;
	return true;
}

void NativeSiegeSession::Core::script_notice(int kind, int64_t value) {
	++w.notice_count;
	const auto what = BattleNotice::Kind(kind);
	if (w.publish) w.pending_notices.push_back({w.events.size(), {what, value}});
	if (w.notices.size() >= 6) w.notices.erase(w.notices.begin());
	w.notices.push_back({what, value});
}

bool NativeSiegeSession::Core::script_pending() const {
	return script.enabled && std::any_of(script.marches.begin(),script.marches.end(),[](const auto &m) { return m.squads > 0; });
}

// The written army waits at a real free assembly place. Legacy columns keep their
// original coordinates. The exact policy packs whole formation footprints, not
// centers at the old 65px pitch, and never clamps two files onto the same edge.
int64_t NativeSiegeSession::Core::script_stage(std::vector<DefensePlan::Entry> &entries, int64_t side) {
	using Vec = godot::Vector2;
	using Rect = godot::Rect2;
	using P = DefensePlan;
	const auto wall = curtain::Run(int(side));
	const bool horizontal = curtain::across(wall);
	const auto out = curtain::outward(map,wall);
	const bool positive = horizontal ? out.y > 0 : out.x > 0;
	const auto low = map.bounds.position, high = map.bounds.get_end();
	const auto lateral_min = horizontal ? map.rear + map.half + 24 : double(map.band.position.y) + 24;
	const auto lateral_max = horizontal ? map.x - map.half - 24 : double(map.band.get_end().y) - 24;
	const auto edge = horizontal ? double(positive ? high.y : low.y) : double(positive ? high.x : low.x);
	double inner = horizontal ? (positive ? map.south : map.north) : (positive ? map.x : map.rear);
	if (horizontal) for (const auto &module : curtain::row(map,wall))
		inner = positive ? std::max(inner,module.line) : std::min(inner,module.line);
	const auto available = std::abs(edge-inner) - map.half - 100.0;
	std::vector<P::Entry> placed;
	std::vector<Rect> footprints;
	int64_t landed = 0;
	const auto free = [&](Rect box) {
		if (!map.bounds.encloses(box)) return false;
		for (const auto &r : map.ring) if (box.intersects(r.grow(2))) return false;
		for (const auto &r : map.solids) if (box.intersects(r.grow(2))) return false;
		for (const auto &r : footprints) if (box.intersects(r)) return false;
		for (const auto &m : w.machines)
			if (m.hp > 0 && m.phase < BattleMachine::SPENT && box.grow(32).has_point(m.position)) return false;
		const auto middle = box.get_center();
		for (const auto id : bodies.query(middle, box.size.length()*0.5 + max_body_radius)) {
			const auto &a = w.actors[id];
			if (a.alive && a.z == 0 && box.grow(real_t(a.radius)).has_point(a.position)) return false;
		}
		return true;
	};
	for (size_t i = 0; i < entries.size(); ++i) {
		auto e = entries[i];
		const bool carried = e.engine && e.crew > 0;
		const auto troop = !e.engine ? e.kind : carried ? int64_t(P::CREW) : -1;
		double half_width = 36.0, front = 36.0, rear = 36.0;
		if (troop >= 0) {
			const auto &def = roster[size_t(defense.troops[size_t(troop)].type)];
			const auto files = (def.size + def.ranks - 1) / def.ranks;
			const auto spacing = def.spacing * layouts[0].spacing;
			const auto width = (files-1)*spacing*0.5 + def.radius;
			const auto depth = ((def.size-1)/files)*spacing + def.radius;
			half_width = carried ? std::max(half_width,width) : width;
			front = carried ? std::max(front,def.radius) : def.radius;
			rear = carried ? std::max(rear,depth) : depth;
		}
		constexpr double aisle = 12.0;
		const auto spacing = 2*half_width + aisle, depth = rear + front + aisle;
		const auto files = int64_t((lateral_max-lateral_min+aisle)/spacing);
		const auto rows = int64_t(available/depth);
		bool found = false;
		Rect footprint;
		for (int64_t row=0; row<rows && !found; ++row) {
			const auto along = edge - (positive ? 1.0 : -1.0)*(rear + aisle + row*depth);
			for (int64_t file=0; file<files; ++file) {
				const auto lateral = (lateral_min+lateral_max)*0.5 + (file-(files-1)*0.5)*spacing;
				const auto point = horizontal ? vec(lateral,along) : vec(along,lateral);
				const Vec lo = horizontal ? vec(lateral-half_width,along-(positive ? front : rear)) :
						vec(along-(positive ? front : rear),lateral-half_width);
				const Vec extent = horizontal ? vec(2*half_width,front+rear) : vec(front+rear,2*half_width);
				const Rect box(lo,extent);
				if (!free(box.grow(4))) continue;
				e.point = point;
				footprint = box.grow(4);
				found = true;
				break;
			}
		}
		if (!found) break;
		footprints.push_back(footprint);
		++landed;
		if (carried) e.crew = int64_t(w.squads.size())+landed;
		placed.push_back(e);
		if (carried) {
			auto crew = entries[++i];
			crew.point = e.point;
			placed.push_back(crew);
		}
	}
	entries = std::move(placed);
	return landed;
}

// The columns whose hour has come. A crowded field makes them wait at its edge: the army keeps
// coming as fast as it dies.
bool NativeSiegeSession::Core::script_marches() {
	auto &q = script;
	if (!q.enabled || !defense.waves || w.tick % 5 || q.marches.empty() ||
			q.marches.front().tick > w.tick) return true;
	int64_t alive = -1;
	std::array<bool,4> blocked{};
	for (auto &m : q.marches) {
		if (m.tick > w.tick) break;
		if (m.squads <= 0 || blocked[size_t(m.side)]) continue;
		blocked[size_t(m.side)] = true;
		if (q.ready[size_t(m.side)] > w.tick) continue;
		// Nobody can change the roster until a detachment is ready. Count once,
		// before even an engine lands: it contributes to this tick's crowd cap.
		if (alive < 0) {
			alive = 0;
			for (const auto &a : w.actors) alive += a.alive && a.team == 1;
		}
		const auto kind = m.kind == -4 ? q.general_kind : m.kind;
		const auto size = kind >= 0 ? roster[size_t(defense.troops[size_t(kind)].type)].size :
				q.exact ? (kind == -2 ? roster[size_t(defense.troops[DefensePlan::CREW].type)].size : 0) : 1;
		auto count = std::min(m.squads,DETACHMENT);
		if ((kind >= 0 || q.exact) && size > 0)
			count = std::min({count,(q.crowd-alive)/size,(MAX_ACTORS-SPAWN_ROOM-int64_t(w.actors.size()))/size});
		if (q.exact && kind < 0) count = std::min(count,MAX_MACHINES-int64_t(w.machines.size()));
		if (count <= 0) {
			// An exact purchased plan waits, rather than discarding any paid row.
			if (!q.exact && int64_t(w.actors.size())+size > MAX_ACTORS-SPAWN_ROOM) m.squads = 0;
			if (q.exact) q.ready[size_t(m.side)] = w.tick + MARCH_GAP;
			continue;
		}
		DefensePlan plan;
		const auto wall = curtain::Run(int(m.side));
		plan.column(defense,w,map,int(m.side),kind,count,q.sent[size_t(m.side)]);
		if (q.exact) count = script_stage(plan.entries,m.side);
		m.squads -= count;
		q.ready[size_t(m.side)] = w.tick + MARCH_GAP;
		++q.sent[size_t(m.side)];
		if (plan.entries.empty()) continue;
		alive += count*size;
		if (curtain::across(wall) && !q.seen[size_t(m.side)]) {
			BattleEvents events(w);
			BattleStructures(events).side_assault(plan.entries.front().lane);
		}
		q.seen[size_t(m.side)] = true;
		const auto first_squad = w.squads.size();
		if (!deploy_groups(plan.entries,false,false)) return BD_NO;
		if (q.exact) {
			const auto inward = -curtain::outward(map,wall);
			for (size_t i=first_squad;i<w.squads.size();++i) {
				const auto &s = w.squads[i];
				if (s.carried_engine > 0) continue;
				auto &march = orders[i].wave;
				// Short, straight departure, on any of the four axes. Release
				// the line on contact, arrival or after five seconds of approach.
				march.marker = s.anchor + inward*120.0f;
				march.script_stage_until = w.tick + 100;
			}
			m.deployed += count;
			q.paid += count*m.price;
		}
		if (m.kind == -4) {
			auto &s = w.squads.back();
			s.spirit.role = BattleSpirit::CAPTAIN;
			q.general = s.key.id;
			script_notice(BattleNotice::GENERAL_ARRIVES,s.key.id);
		}
	}
	return true;
}

// One squad is out of danger: its men are gone from the field but not dead.
void NativeSiegeSession::Core::script_leave(size_t i) {
	auto &q = script;
	auto &s = w.squads[i];
	for (const auto &key : s.members) {
		auto &a = w.actors[size_t(key.id-1)];
		if (!a.alive) continue;
		a.alive = false; // no corpse, DIED event, shock or bounty
		q.left.push_back(key.id);
	}
	script_notice(BattleNotice::SQUAD_AWAY,s.key.id);
}

bool NativeSiegeSession::Core::script_step() {
	auto &q = script;
	if (!q.enabled) return true;
	if (!script_marches()) return BD_NO;
	if (!q.exit_tick || w.tick < q.exit_tick) return true;
	if (!q.open) {
		q.open = true;
		battlements.guard = 0; // the gate guard leaves with the others
		for (const auto &a : w.actors) q.present += a.alive && a.team == 0;
		q.roll = w.actors.size();
		script_notice(BattleNotice::EVACUATE,(end-w.tick)/20);
	}
	if (w.tick % 5) return true;
	for (bool landed = true; landed && q.placed < q.residents;) {
		if (!castle_muster(q.resident,q.muster,q.clear,vec(-1,0),q.court,landed)) return BD_NO;
		if (!landed) break;
		++q.placed;
	}
	// Whoever joins later, the townsfolk included, has to be led out as well.
	q.people = q.present + std::count_if(w.actors.begin()+int64_t(q.roll),w.actors.end(),[](const auto &a) { return a.team == 0; });
	for (size_t i = 0; i < w.squads.size(); ++i) {
		const auto &s = w.squads[i];
		if (s.team != 0 || s.members.empty() || s.anchor.distance_squared_to(q.exit) > q.radius*q.radius) continue;
		if (std::none_of(s.members.begin(),s.members.end(),[&](const auto &key) {
				const auto &a = w.actors[size_t(key.id-1)];
				return a.alive && a.position.distance_squared_to(q.exit) <= q.radius*q.radius;
			})) continue;
		script_leave(i);
		// An officer who rides with the company goes with it.
		for (const auto &link : player_officer_links)
			if (link.company == i && link.figure < w.squads.size() && !w.squads[link.figure].members.empty())
				script_leave(link.figure);
	}
	return true;
}

// Once the order to leave is out, the fall of the keep does not end the battle at once: whoever
// is on the road still has [grace]. Held: the keep stands at the end with fighting men in it, or
// nobody is left to take it.
void NativeSiegeSession::Core::script_verdict() {
	auto &q = script;
	if (!q.enabled) return;
	if (q.goal != Script::STAND) { script_goal(); return; }
	if (!q.open) return;
	bool alive = false, garrison = false;
	for (const auto &a : w.actors) {
		if (!a.alive || a.team != 0) continue;
		alive = true;
		garrison |= !(w.definitions[size_t(a.def_id)].tags & BattleEvents::CIVILIAN) && a.position.x < map.x &&
				!curtain::outside(map,a.position);
	}
	if (defense.general_fell) { // no road saves a battle without the General
		q.outcome = Script::LOST;
		winner = 1;
		return;
	}
	if (winner == 1 && !q.fallen) {
		q.fallen = w.tick;
		script_notice(BattleNotice::KEEP_LOST,q.grace/20);
	}
	const bool beaten = winner == 0 && w.tick < end;
	const bool over = w.tick >= end || (q.fallen && w.tick-q.fallen >= q.grace) || !alive;
	winner = -1;
	if (!over && !beaten) return;
	// An exact evacuation can end in a hold only against the entire authored
	// army. A deadline with unpaid rows is not a secret victory. Actual escape
	// remains valid even if a later detachment has not reached the field.
	const bool entire_army = !q.exact || q.paid == q.plan_gold;
	if (!q.fallen && (garrison || beaten) && entire_army) q.outcome = Script::HELD;
	else if (!q.left.empty() && int64_t(q.left.size())*100 >= q.people*q.share) q.outcome = Script::AWAY;
	else q.outcome = Script::LOST;
	winner = q.outcome == Script::LOST ? 1 : 0;
}

// A battle with a task of its own: its hour is a deadline, not a relief. The convoy is lost once
// the enemy has stood over it without an escort for [patience] ticks on end.
void NativeSiegeSession::Core::script_goal() {
	auto &q = script;
	const bool lost = winner == 1;
	bool won = winner == 0 && w.tick < end;
	if (q.goal == Script::CONVOY) {
		won = convoy.complete;
		q.plunder = convoy.blocked && !convoy.escorted ? q.plunder+1 : 0;
	}
	const bool late = w.tick >= end || (q.patience > 0 && q.plunder >= q.patience);
	winner = -1;
	if (!lost && !won && !late) return;
	q.outcome = !lost && won ? Script::HELD : Script::LOST;
	winner = q.outcome == Script::HELD ? 0 : 1;
}

// [outcome, away, people, share, general, open, fallen, resident squads, exit tick, plunder ticks].
NativeSiegeSession::I NativeSiegeSession::Core::script_plan_record() const {
	I out;
	if (!script.exact) return out;
	out.append(1);
	out.append(script.plan_gold);
	out.append(script.paid);
	for (const auto &m : script.marches) out.append(m.deployed);
	return out;
}

NativeSiegeSession::I NativeSiegeSession::Core::script_record() const {
	const auto &q = script;
	I out;
	for (int64_t v : {int64_t(q.outcome),int64_t(q.left.size()),q.people,q.share,q.general,int64_t(q.open),q.fallen,
			q.placed,q.exit_tick,q.plunder}) out.append(v);
	return out;
}
} // namespace blackday
