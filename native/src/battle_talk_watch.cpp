#include "battle_talk.hpp"
#include "battle_events.hpp"
#include "steady_angle.hpp"

namespace blackday {

void TalkTurn::down(size_t victim, int64_t killer, bool fighting) {
	const auto &body = w.actors[victim];
	const size_t i = size_t(body.squad_id-1);
	const auto &s = w.squads[i];
	auto &a = t.speakers[i];
	auto dead = [&](BattleKey key) { return !w.actors[size_t(key.id-1)].alive; };
	if (std::all_of(s.members.begin(),s.members.end(),dead)) {
		size_t best = w.squads.size();
		double range = r.reach*r.reach*4;
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &other = w.squads[j];
			if (s.team != other.team || i == j || other.routed || other.members.empty()) continue;
			const auto d = other.anchor.distance_squared_to(s.anchor);
			if (d < range) { best = j; range = d; }
		}
		if (best < w.squads.size()) {
			const auto &listener = w.squads[best];
			const auto delta = s.anchor-listener.anchor;
			const double length = delta.length();
			const auto f = listener.facing;
			const auto side = length < 1 ? 0 : (double(f.x)*delta.y-double(f.y)*delta.x)/length;
			t.note(best,T::ALLY_DOWN,std::abs(side) < 0.5 ? 0 : (side < 0 ? -1 : 1));
		}
		if (a.immortal) t.stats |= 8;
	} else if (int64_t(s.members.size())*2 <= s.spirit.initial) {
		if (!(a.flags & T::SAID_LOSSES)) {
			a.flags |= T::SAID_LOSSES;
			t.note(i,T::LOSSES);
		}
	} else if (fighting) {
		if (w.tick-a.losses_since > 100) { a.losses_since = w.tick; a.lost = 0; }
		if (++a.lost == 2) t.note(i,T::FAILURE);
	}
	if (killer < 1 || size_t(killer) > w.actors.size()) return;
	const size_t j = size_t(w.actors[size_t(killer-1)].squad_id-1);
	// A projectile may outlive its shooter. A unit killed earlier this tick
	// still exists until compact(); one removed in a prior tick does not.
	const auto &members = w.squads[j].members;
	if (std::none_of(members.begin(),members.end(),[&](BattleKey key) { return key.id == killer; })) return;
	if (w.definitions[size_t(body.def_id)].tags & (BattleEvents::LEADER | BattleEvents::DRILL | BattleEvents::FEAR)) {
		t.note(j,T::BIG_KILL);
		return;
	}
	auto &k = t.speakers[j];
	if (w.tick-k.kills_since > 100) { k.kills_since = w.tick; k.kills = 0; }
	if (++k.kills == 2) t.note(j,T::SUCCESS);
}

void TalkTurn::watch() {
	t.tokens = std::min(double(r.burst),t.tokens+r.lines/20);
	for (const auto &e : w.events) {
		if (e.kind == BattleEvents::IMPACT) {
			for (auto k : grid.query(e.position,90)) {
				const auto &a = w.actors[k];
				if (a.position.distance_to(e.position) > 90) continue;
				const auto &members = w.squads[size_t(a.squad_id-1)].members;
				if (!a.alive && std::none_of(members.begin(),members.end(),
						[&](BattleKey key) { return key.id == a.key.id; })) continue;
				t.note(size_t(a.squad_id-1),T::BOMBARD);
				break;
			}
			continue;
		}
		if (e.target.id < 1 || size_t(e.target.id) > w.actors.size()) continue;
		const size_t victim = size_t(e.target.id-1);
		const auto &target = w.actors[victim];
		const size_t i = size_t(target.squad_id-1);
		if (e.kind == BattleEvents::DIED) {
			int64_t killer = -1;
			for (const auto &hit : w.events) {
				if (hit.kind == BattleEvents::HIT && hit.target.id == e.target.id && hit.source.id >= 0) killer = hit.source.id;
			}
			down(victim,killer,t.speakers[i].mode == 1);
		} else if (e.kind == BattleEvents::CHARGE && e.source.id > 0 && size_t(e.source.id) <= w.actors.size()) {
			const auto &a = w.actors[size_t(e.source.id-1)];
			if (w.squads[i].facing.dot(a.position-target.position) < 0) t.note(size_t(a.squad_id-1),T::MANEUVER);
		}
	}
}

void TalkTurn::sweep(size_t i, double sight, bool busy, bool defending) {
	const auto &s = w.squads[i];
	auto &a = t.speakers[i];
	if ((w.tick+s.key.id)%r.sweep || s.routed || s.members.empty()) return;
	auto once = [&](int64_t flag) {
		if (a.flags & flag) return false;
		a.flags |= flag;
		return true;
	};
	bool seen = false, dread = false;
	for (size_t j = 0; j < w.squads.size(); ++j) {
		const auto &other = w.squads[j];
		if (other.team == s.team || other.members.empty() || other.routed || other.anchor.distance_to(s.anchor) > sight) continue;
		seen = true;
		dread = dread || t.speakers[j].dread;
	}
	if (seen) {
		a.idle_since = w.tick;
		if (once(T::SEEN_ENEMY) && t.roll(100) < 45) t.note(i,T::APPROACH);
		if (dread && once(T::SEEN_DREAD)) t.note(i,T::DREAD);
		int ours = 0, theirs = 0, mask = 0;
		for (size_t k : grid.query(s.anchor,260)) {
			const auto &b = w.actors[k];
			if (!b.alive || b.position.distance_to(s.anchor) > 260) continue;
			if (b.team == s.team) { ++ours; continue; }
			++theirs;
			const auto delta = b.position-s.anchor;
			if (delta.length() <= 160) mask |= 1 << ((int(std::round(steady::atan2(delta.y, delta.x)/1.5707963267948966))+4)%4);
		}
		if (theirs >= 6 && ours*2 <= theirs && once(T::SAID_OUTNUMBERED)) t.note(i,T::OUTNUMBERED);
		else if (ours >= 6 && theirs*2 <= ours && theirs && once(T::SAID_OUTNUMBER)) t.note(i,T::OUTNUMBER);
		int sides = 0;
		for (int j = 0; j < 4; ++j) sides += (mask >> j)&1;
		if (sides >= 3 && once(T::SAID_SURROUNDED)) t.note(i,T::SURROUNDED);
	} else if (w.tick < 800 && once(T::SAID_WAITING) && t.roll(100) < 25) t.note(i,T::WAITING);
	if (!s.team && !(a.flags & T::SEEN_ENGINE)) {
		for (const auto &m : w.machines) {
			// TalkWatch observes every active machine in a defense,
			// including the enemy camp tents. Do not include the attacker's
			// own imported field structures on the expedition path.
			if ((!defending && m.action == BattleMachine::CAMP) || m.phase >= BattleMachine::SPENT ||
					m.position.distance_to(s.anchor) > 520) continue;
			a.flags |= T::SEEN_ENGINE;
			t.note(i,T::ENGINES);
			break;
		}
	}
	if (busy) a.idle_since = w.tick;
	else if (w.tick-a.idle_since >= r.idle && once(T::SAID_IDLE)) {
		t.note(i,T::IDLE);
		if (w.tick-a.idle_since >= r.idle*2) strange(i);
	}
	if (s.spirit.initial > 1 && s.members.size() == 1) {
		if (!a.survivor) a.survivor = w.tick;
		else if (w.tick-a.survivor >= 400 && once(T::SAID_SURVIVOR)) strange(i);
	}
}

} // namespace blackday
