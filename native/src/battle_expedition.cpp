#include "native_siege_session.h"
#include "battle_structures.hpp"

namespace blackday {
using siege_shadow::vec;
using siege_shadow::rect;
using Vec = godot::Vector2;
using Machine = BattleMachine;

bool NativeSiegeSession::Core::configure_expedition(const F &p) {
	if (p.size() == 1 && p[0] == 0) return true;
	// After troop offers: field margin and four (price, machine template) rows.
	if (p.size() < 18 || !(p[p.size() - 1] >= 0 && p[p.size() - 1] <= Camp::COUNT &&
			p[p.size() - 1] == std::floor(p[p.size() - 1]))) return BD_NO;
	const auto inherited = int64_t(p[p.size() - 1]);
	const auto camp_offset = p.size() - 18 - 4 * inherited;
	if (camp_offset < 3 || !configure_camp(p.ptr() + camp_offset + 1)) return BD_NO;
	// One-way bootstrap. Defender turrets draw from this stock, never from
	// the expedition wagon. Supplies can be zero even with a full wagon.
	const double stock = p[camp_offset];
	if (!(stock >= 0 && stock <= 1000000 && stock == std::floor(stock))) return BD_NO;
	w.defender_powder = int64_t(stock);
	const auto count = p[camp_offset - 1], response = p[camp_offset - 2], factor = p[camp_offset - 3];
	if (!(count >= 0 && count <= 24 && count == std::floor(count) &&
			response >= 1 && response <= 10000 && response == std::floor(response) &&
			factor > 0 && factor <= 10)) return BD_NO;
	const int64_t tail = camp_offset - 3 - int64_t(count);
	const int64_t end_offers = tail - 1 - 4 * 18;
	if (end_offers < 15 || end_offers > 15 + 5 * 128 || (end_offers - 15) % 5 || p[0] != 1 ||
			map.west || water.active()) return BD_NO;
	for (int64_t i = 0; i < end_offers; ++i) {
		if (!(std::abs(p[i]) <= 1000000.0)) return BD_NO;
		if ((i < 3 || i >= 12) && p[i] != std::floor(p[i])) return BD_NO;
	}
	if (p[1] < 0 || p[2] < 0 || p[2] > 128 || p[3] < 1 || p[3] > 1000 ||
			p[6] < 1 || p[7] < 1 || p[10] < 1 || p[11] < 1 || p[12] < 1 ||
			p[13] < 1 || p[13] > 10000 || p[14] < 1 || p[14] > 128) return BD_NO;
	auto &e = expedition;
	e.camp = rect(p[4], p[5], p[6], p[7]);
	e.court = rect(p[8], p[9], p[10], p[11]);
	if (!map.bounds.encloses(e.camp) || !map.bounds.encloses(e.court) ||
			double(e.camp.position.x) <= map.x + map.half || e.camp.size.x * e.camp.size.y / (p[3]*p[3]) > 4096) return BD_NO;
	e.gold = int64_t(p[1]);
	e.room = int64_t(p[2]);
	e.step = p[3];
	e.pulse = int64_t(p[12]);
	e.reach = p[13];
	e.limit = int64_t(p[14]);
	for (int64_t i = 15; i < end_offers; i += 5) {
		if (p[i] < 0 || size_t(p[i]) >= roster.size() || roster[size_t(p[i])].team != 1 || p[i + 1] < 1) return BD_NO;
		if (p[i + 3] < 0 || p[i + 3] >= 128 || p[i + 4] < 0 || p[i + 4] > 1000) return BD_NO;
		const auto slot_id = size_t(p[i + 3]);
		if (slot_id >= e.offers.size()) e.offers.resize(slot_id + 1);
		if (e.offers[slot_id].cost) return BD_NO;
		for (const auto &other : e.offers) if (other.cost && other.type == size_t(p[i])) return BD_NO;
		e.offers[slot_id] = {size_t(p[i]), int64_t(p[i + 1]), int64_t(p[i + 2]), int64_t(p[i + 4])};
	}
	e.margin = p[end_offers];
	if (!(e.margin > 0 && e.margin < 10000)) return BD_NO;
	for (int64_t i = end_offers + 1; i < tail; i += 18) {
		if (!(p[i] >= 1 && p[i] <= 100000 && p[i] == std::floor(p[i]))) return BD_NO;
		auto &quote = e.purchases.emplace_back();
		if (!decode_machine(quote.model, p.ptr() + i + 1) || quote.model.target_section != gate) return BD_NO;
		const auto mode = quote.model.action;
		if (mode != Machine::RAM && mode != Machine::LOB && mode != Machine::BALL && mode != Machine::ACCESS_WORK) return BD_NO;
		quote.cost = int64_t(p[i]);
	}
	e.response = int64_t(response);
	e.melee_factor = factor;
	for (int64_t i = tail; i < camp_offset - 3; ++i) {
		if (!(p[i] >= 1 && p[i] <= double(orders.size()) && p[i] == std::floor(p[i]))) return BD_NO;
		const auto j = size_t(p[i]) - 1;
		const auto &s = w.squads[j];
		const auto &a = w.actors[size_t(s.members.front().id - 1)];
		const auto &def = w.definitions[size_t(a.def_id)];
		if (s.team || s.wall_section >= 0 || s.anchor.x <= map.x + map.half ||
				(def.tags & BattleEvents::FLYER) || orders[j].patrol) return BD_NO;
		orders[j].patrol = true;
		e.patrols.push_back(j);
	}
	int64_t serial = 0;
	for (const auto &m : w.machines) {
		if (m.action == Machine::CAMP || m.key.id != ++serial) return BD_NO;
	}
	w.combat.player_team = 1;
	if (!restore_camp(p.ptr() + camp_offset + 17, size_t(inherited))) return BD_NO;
	e.enabled = true;
	return true;
}

BattleMachine *NativeSiegeSession::Core::engine(int64_t id) {
	for (auto &m : w.machines) {
		if (m.key.id == id && m.action != Machine::CAMP && m.phase < Machine::ACCESS && m.hp > 0) return &m;
	}
	return nullptr;
}

// Validate the entire initial order bundle without changing a command, the
// clock or either roster. Machine and squad identifiers use separate spaces.
// An unquoted hire or a mixed unsupported order refuses the whole bundle.
bool NativeSiegeSession::Core::opening_orders(const I &commands) {
	if (commands.size() % 4) return BD_NO;
	std::vector<bool> engines(w.machines.size()), squads(w.squads.size());
	for (int64_t i = 0; i < commands.size(); i += 4) {
		const auto op = commands[i], id = commands[i + 1], x = commands[i + 2], y = commands[i + 3];
		if (id <= 0) return BD_NO;
		const size_t at = size_t(id - 1);
		if (op == ADVANCE_ENGINE) {
			if (at >= engines.size() || engines[at] || !engine(id) || y || x < 0 ||
					size_t(x) >= map.front.size() || w.sections[size_t(x)].hp <= 0) return BD_NO;
			engines[at] = true;
		} else if (op == ATTACK_MOVE) {
			if (at >= squads.size() || squads[at] || w.squads[at].team != 1 ||
					w.squads[at].wall_section >= 0 || w.squads[at].routed || !first(id) || first(id)->campaign_officer ||
					double(x) != keep.x || double(y) != keep.y) return BD_NO;
			squads[at] = true;
		} else return BD_NO;
	}
	return true;
}

// Keep expedition authority and quotes separate from ordinary lab commands.
bool NativeSiegeSession::Core::allowed_expedition_order(const I &commands) {
	if (commands.is_empty()) return true;
	const auto op = commands[0], id = commands[1];
	if (op == HIRE) {
		const auto &e = expedition;
		if (commands.size() != 2 || id < 0 || size_t(id) >= e.offers.size() ||
				int64_t(e.hired.size()) >= e.room) return BD_NO;
		const auto &quote = e.offers[size_t(id)];
		return quote.cost > 0 && quote.cost <= e.gold - e.spent && int64_t(w.actors.size()) + roster[quote.type].size <= MAX_ACTORS;
	}
	if (op == BUILD_CAMP) return commands.size() == 4 && can_build(id, vec(double(commands[2]), double(commands[3])));
	if (op == BUY_ENGINE) {
		const auto &e = expedition;
		if (commands.size() != 2 || id < 0 || size_t(id) >= e.purchases.size() || e.bought >= 12 ||
				e.purchases[size_t(id)].cost > e.gold - e.spent) return BD_NO;
		int active = 0;
		for (const auto &m : w.machines)
			if (m.phase < Machine::SPENT && m.action != Machine::CAMP) ++active;
		return active < 4;
	}
	if (op == HOLD_ENGINE) return commands.size() == 2 && engine(id);
	if (op == ADVANCE_ENGINE) {
		return commands.size() == 4 && commands[3] == 0 && engine(id) &&
				commands[2] >= 0 && size_t(commands[2]) < w.sections.size() && w.sections[size_t(commands[2])].hp > 0;
	}
	if (op == MARCH_KEEP || op < FREE_FIRE || op == TOGGLE_REPAIR || op > VOLLEY) return BD_NO;
	if (op >= MOVE && op <= RETREAT) return commands.size() == 4 && first(id) && !first(id)->campaign_officer && first(id)->team == 1;
	for (int64_t i = 0; i < commands.size(); i += 2) {
		if (commands[i] != FREE_FIRE && commands[i] != HOLD_FIRE && commands[i] != VOLLEY) return BD_NO;
		const auto *a = first(commands[i + 1]);
		if (!a || a->campaign_officer || a->team != 1) return BD_NO;
	}
	return true;
}

int64_t NativeSiegeSession::Core::expedition_support_width(int64_t op) {
	if (op == ADVANCE_ENGINE) return 4;
	if (op == HOLD_ENGINE || op == HIRE) return 2;
	return 0;
}

// Only mixed support for an imported expedition after its opening tick.
// Other command families and homogeneous packets keep their existing decoder.
int64_t NativeSiegeSession::Core::expedition_support_count(const I &commands, int64_t command_tick) const {
	if (!expedition.imported || command_tick <= 1 || commands.is_empty()) return 0;
	bool mixed = false;
	int64_t count = 0;
	for (int64_t at = 0; at < commands.size(); ++count) {
		const auto op = commands[at];
		const auto width = expedition_support_width(op);
		if (!width) return 0;
		if (width > commands.size() - at) return -1;
		mixed |= op != commands[0];
		at += width;
	}
	constexpr int64_t max_support_orders = 128;
	return !mixed ? 0 : (count <= max_support_orders ? count : -1);
}

bool NativeSiegeSession::Core::expedition_support(const I &commands, bool commit) {
	std::optional<Vec> landing;
	// One paid recruit may be mixed with engine controls. Engine orders
	// change no position, occupation or treasury before movement runs,
	// so the same recruitment site and validations apply in journal order.
	for (int64_t at = 0; at < commands.size();) {
		const auto op = commands[at];
		const auto width = expedition_support_width(op);
		if (!width || width > commands.size() - at) return BD_NO;
		const auto leaf = commands.slice(at, at + width);
		if (!allowed_expedition_order(leaf)) return BD_NO;
		if (op == ADVANCE_ENGINE && size_t(leaf[2]) >= map.front.size()) return BD_NO;
		if (op == HIRE) {
			if (landing) return BD_NO;
			const auto offer = size_t(leaf[1]);
			const auto type = expedition.offers[offer].type;
			if (talk.active() && (talk.speakers.size() != w.squads.size() ||
					type >= talk.archetypes.size())) return BD_NO;
			landing = expedition_hire_site(offer, true);
			if (!landing) return BD_NO;
		}
		at += width;
	}
	if (!commit) return true;
	for (int64_t at = 0; at < commands.size(); at += expedition_support_width(commands[at])) {
		const auto op = commands[at];
		const auto id = commands[at + 1];
		if (op == HIRE) {
			if (!enlist_expedition_hire(size_t(id), *landing)) return BD_NO;
		} else {
			command_engine(id, op == HOLD_ENGINE ? -1 : commands[at + 2]);
		}
	}
	return true;
}

void NativeSiegeSession::Core::buy_engine(size_t offer) {
	auto &e = expedition;
	const auto &q = e.purchases[offer];
	const auto field = map.bounds.grow(real_t(-e.margin));
	for (int i = 0; i < 8; ++i) {
		const Vec at = q.model.position + vec(0, (i - 4) * e.step);
		if (!field.has_point(at)) continue;
		bool free_slot = true;
		for (const auto &m : w.machines) {
			if (m.phase < Machine::SPENT && m.position.distance_squared_to(at) < e.step * e.step * 0.5) {
				free_slot = false;
				break;
			}
		}
		if (!free_slot) continue;
		auto &m = w.machines.emplace_back(q.model);
		m.key.id = int64_t(w.machines.size());
		m.position = at;
		camp_works.max_hp.push_back(m.hp);
		++e.bought;
		e.spent += q.cost;
		return;
	}
}

void NativeSiegeSession::Core::command_engine(int64_t id, int64_t section) {
	auto &m = *engine(id);
	if (section < 0) {
		m.ordered = false;
		return;
	}
	if (m.ordered && m.target_section == section) return;
	if (m.target_section != section) {
		m.phase = Machine::APPROACH;
		m.aim = {};
		m.aim_moves = 0;
		m.goal = {};
	}
	m.target_section = section;
	m.ordered = true;
	m.moved_at = w.tick;
}

// StoryAssault._muster: centre first, then column-major.
std::optional<Vec> NativeSiegeSession::Core::expedition_hire_site(size_t offer, bool exact) {
	const auto &e = expedition;
	const auto &q = e.offers[offer];
	const auto &d = roster[q.type];
	const auto *barracks = building(Camp::BARRACKS);
	const auto center = barracks ? barracks->position + vec(e.step, 0) : e.camp.get_center();
	const auto safe = map.bounds.grow(real_t(-d.radius));
	BattleSquad shape;
	shape.anchor = center;
	shape.facing = {-1, 0};
	const size_t files = size_t((d.size + d.ranks - 1) / d.ranks);
	auto fits = [&](Vec at) {
		auto placement = shape;
		placement.anchor = at;
		for (size_t n = 0; n < size_t(d.size); ++n) {
			const auto point = exact ? slot(placement, d, files, n) : at + slot(shape, d, files, n) - center;
			if (!safe.has_point(point) || covers(point, d.radius)) return false;
			if (exact) {
				// A mixed purchase must be guaranteed to fit the actual enlist call,
				// not merely the historical camp-vacancy estimate.
				if (std::abs(double(point.x) - map.x) < map.half + d.radius) return false;
				for (const auto &box : map.ring) if (box.grow(real_t(d.radius)).has_point(point)) return false;
			}
			for (size_t j : bodies.query(point, d.radius + max_body_radius + 1)) {
				const auto &b = w.actors[j];
				if (!b.alive) continue;
				const double clearance = d.radius + b.radius;
				if (point.distance_squared_to(b.position) < clearance * clearance) return false;
			}
		}
		return true;
	};
	if (fits(center)) return center;
	if (barracks) {
		for (Vec offset : {vec(0, -e.step), vec(0, e.step), vec(e.step, 0), vec(-e.step, 0)}) {
			const auto at = (center + offset).clamp(e.camp.position, e.camp.get_end());
			if (fits(at)) return at;
		}
	}
	const int rows = int(std::ceil(e.camp.size.y / e.step));
	const int columns = int(std::ceil(e.camp.size.x / e.step));
	for (int x = 0; x < columns; ++x) {
		for (int y = 0; y < rows; ++y) {
			const auto at = e.camp.position + vec(x + 0.5, y + 0.5) * real_t(e.step);
			if (e.camp.has_point(at) && fits(at)) return at;
		}
	}
	return std::nullopt;
}

bool NativeSiegeSession::Core::enlist_expedition_hire(size_t offer, Vec at) {
	auto &e = expedition;
	const auto &q = e.offers[offer];
	const auto size = roster[q.type].size;
	if (!enlist(q.type, at, size) || !talk.enlist(w, q.type)) return BD_NO;
	auto &s = w.squads.back();
	s.spirit.initial = size;
	s.spirit.baseline = q.baseline;
	s.drill.damage_percent = q.damage;
	e.hired.push_back(s.key.id);
	e.spent += q.cost;
	return true;
}

// Keep the old single-order no-vacancy response: no charge and no new ID.
bool NativeSiegeSession::Core::hire(size_t offer) {
	const auto at = expedition_hire_site(offer, false);
	return !at || enlist_expedition_hire(offer, *at);
}

// StoryGarrisonResponse.update. Reactive reserves see only grounded enemy
// anchors physically inside the court. Match nearest first, then stable ID.
void NativeSiegeSession::Core::respond() {
	auto &e = expedition;
	if (!e.patrols.empty() && w.tick % e.response == 0) sortie();
	if (w.tick % e.pulse) return;
	size_t intruder = w.squads.size();
	const double limit = e.reach * e.reach;
	double best = limit;
	e.reserves.clear();
	for (size_t i : anchors.query(keep, e.reach + 1)) {
		const auto &s = w.squads[i];
		if (s.members.empty() || s.routed || s.wall_section >= 0 || !e.court.has_point(s.anchor)) continue;
		const auto &a = w.actors[size_t(s.members.front().id - 1)];
		if (airborne(a)) continue;
		const double square = keep.distance_squared_to(s.anchor);
		if (s.team == 1) {
			if (square < best || (square == best && intruder != w.squads.size() && i < intruder)) {
				intruder = i;
				best = square;
			}
			continue;
		}
		const auto &o = orders[i];
		if (square <= limit && !keep.is_equal_approx(s.anchor) && !(w.definitions[size_t(a.def_id)].tags & BattleEvents::RANGED) &&
				o.task < 0 && !o.marching && !o.seeking && o.focus < 0 && !s.spirit.returning) e.reserves.push_back(i);
	}
	if (intruder == w.squads.size()) return;
	const auto foe = w.squads[intruder].anchor;
	std::sort(e.reserves.begin(), e.reserves.end(), [&](size_t x, size_t y) {
		const auto left = foe.distance_squared_to(w.squads[x].anchor);
		const auto right = foe.distance_squared_to(w.squads[y].anchor);
		return left < right || (left == right && x < y);
	});
	const auto intercept = keep.lerp(foe, real_t(0.55));
	for (size_t n = 0; n < std::min(e.reserves.size(), size_t(e.limit)); ++n) {
		const auto i = e.reserves[n];
		auto &s = w.squads[i];
		auto &o = orders[i];
		const double r = w.actors[size_t(s.members.front().id - 1)].radius;
		const auto margin = vec(r, r);
		const auto point = intercept + vec(0, (double(n) - 1.5) * r * 2);
		o.destination = point.clamp(e.court.position + margin, e.court.get_end() - margin);
		o.facing = o.destination.direction_to(foe);
		if (o.facing.is_zero_approx()) o.facing = {1, 0};
		o.target = -1;
		o.progress = {};
		o.seeking = o.direct = true;
		s.think_now = true;
	}
}

// ExpeditionDirector.update: unmounted raiders in the open field. Buildings
// outrank ordinary engines; preserve insertion order on ties within each tier.
void NativeSiegeSession::Core::sortie() {
	for (auto i : expedition.patrols) {
		auto &s = w.squads[i];
		if (s.members.empty() || s.routed) continue;
		auto &o = orders[i];
		double best = siege_shadow::inf;
		int64_t target = -1;
		bool work = false;
		for (const auto &m : w.machines) {
			if (m.phase >= Machine::SPENT) continue;
			if (m.key.id == camp_works.ids[camp_works.preferred]) { target = m.key.id; break; }
			if (m.action == Machine::CAMP && !work) { best = siege_shadow::inf; work = true; }
			if (work && m.action != Machine::CAMP) continue;
			const auto gap = s.anchor.distance_squared_to(m.position);
			if (gap >= best) continue;
			best = gap;
			target = m.key.id;
		}
		if (target < 0 || target == o.task) continue;
		o.task = target;
		o.target = o.focus = -1;
		o.seeking = o.direct = o.marching = o.retreat = false;
		s.think_now = true;
	}
}

// SiegeThreats.camp_guard: the garrison of a camp in reach of a charging rider, nearest first.
int64_t NativeSiegeSession::Core::camp_guard(size_t i, const BattleMachine &camp) const {
	constexpr double camp_reach = 220.0;
	const auto &s = w.squads[i];
	const auto def = size_t(w.actors[size_t(s.members.front().id - 1)].def_id);
	if (camp.action != Machine::CAMP || !(w.definitions[def].tags & BattleEvents::CAVALRY)) return -1;
	const double limit = std::min(roster[def].sight, camp_reach);
	double best = limit * limit;
	int64_t guard = -1;
	for (const auto &enemy : w.squads) {
		if (enemy.team == s.team || enemy.members.empty() || enemy.routed || enemy.wall_section >= 0 ||
				enemy.anchor.distance_squared_to(camp.position) > camp_reach * camp_reach ||
				map.blocked(s.anchor, enemy.anchor, 0.0)) continue;
		const double distance = enemy.anchor.distance_squared_to(s.anchor);
		if (distance < best || (distance == best && guard > 0 && enemy.key.id < guard)) {
			best = distance;
			guard = enemy.key.id;
		}
	}
	return guard;
}

// SiegeOrders._hit_engine: resolve at squad cadence, before normal soldier
// cooldowns. Completion immediately releases that same squad back to combat.
void NativeSiegeSession::Core::intercept_engine(size_t i) {
	auto &s = w.squads[i];
	auto &o = orders[i];
	s.think_now = false;
	s.thought_pass = s.thought_tick = w.tick;
	o.mode = 2;
	o.every_tick = true;
	auto *m = &w.machines[size_t(o.task - 1)];
	if (m->phase >= Machine::SPENT || std::none_of(s.members.begin(), s.members.end(),
			[&](const auto &k) { const auto &u = w.actors[size_t(k.id - 1)]; return u.alive && !u.withdrawing; })) {
		o.task = -1;
		return;
	}
	if (const auto guard = camp_guard(i, *m); guard > 0) {
		o.target = guard;
		fight(i, true);
		return;
	}
	const auto &a = w.actors[size_t(s.members.front().id - 1)];
	const auto &d = w.definitions[size_t(a.def_id)];
	const auto reach = d.reach + a.radius + 12;
	if (s.anchor.distance_to(m->position) > reach * 0.9 || map.blocked(s.anchor, m->position, 0.0)) {
		move_anchor(i, m->position, reach * 0.9 * 0.7);
		return;
	}
	if (d.tags & BattleEvents::RANGED) {
		shoot_engine(i,m,reach);
		return;
	}
	BattleEvents events(w);
	BattleStructures structures(events);
	for (const auto &k : s.members) {
		auto &u = w.actors[size_t(k.id - 1)];
		if (!u.alive || u.withdrawing || u.cooldown_ticks || u.position.distance_to(m->position) > reach ||
				map.blocked(u.position, m->position, u.z)) continue;
		u.cooldown_ticks = d.attack_interval;
		if (m->phase >= Machine::SPENT) continue;
		const auto damage = std::max<int64_t>(1, int64_t(std::round(double(d.damage) * expedition.melee_factor * (1.0 + double(s.officer_engine) / 100.0))));
		if (structures.hit_machine(m->key, damage, false) != BattleEvents::APPLIED) { w.aborted = true; return; }
		blow(u, m->position);
	}
	if (m->phase >= Machine::SPENT) o.task = -1;
}

} // namespace blackday
