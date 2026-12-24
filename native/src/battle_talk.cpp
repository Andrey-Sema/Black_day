#include "battle_talk.hpp"
#include "battle_events.hpp"
#include <cstring>

namespace blackday {
namespace {
using I = godot::PackedInt64Array;
struct Reader {
	const I &p;
	int64_t at = 0;
	bool valid = true;
	int64_t read() {
		if (at < p.size()) return p[at++];
		valid = false;
		return 0;
	}
	int64_t integer(int64_t lo = 0, int64_t hi = 1000000) {
		const auto x = read();
		if (x >= lo && x <= hi) return x;
		valid = false;
		return 0;
	}
	double number() {
		const auto raw = read();
		double x;
		std::memcpy(&x,&raw,sizeof(x));
		if (!(x >= 0 && x < 1000000)) valid = false;
		return x;
	}
	bool flag() { return integer(0,1) != 0; }
	void group(std::vector<int64_t> &ids, int64_t last) {
		const auto n = integer(0,256);
		for (int64_t j = 0; j < n && valid; ++j) ids.push_back(integer(0,last));
	}
};
}

bool NativeTalk::load(const I &packet, const BattleState &state) {
	if (packet.size() == 1 && packet[0] == 0) return true;
	if (packet.size() < 31 || packet.size() > 2000000 || !state.combat.morale) return BD_NO;
	Reader in{packet};
	if (in.read() != 2) return BD_NO;
	seed = in.read();
	dice = uint64_t(in.read());
	aware = in.flag();
	auto &q = rules;
	q.cooldown = in.integer();
	q.lines = in.number();
	q.burst = in.integer();
	q.reach = in.number();
	q.reply = in.number();
	q.step = in.integer(1);
	q.threshold = in.integer();
	q.rank = in.number();
	q.cheer = in.integer();
	q.steady = in.integer();
	q.fear = in.integer();
	q.taunt = in.integer();
	q.enemy = in.number();
	q.cap = in.integer();
	q.decay = in.integer();
	q.heat = in.integer();
	q.listeners = in.integer();
	q.humor = in.integer(0,1000);
	q.meta = in.integer(0,1000);
	q.idle = in.integer();
	q.sweep = in.integer(1);
	q.chance = in.integer(0,1000);
	q.limit = in.integer();
	q.positive = in.integer(0,100);
	q.negative = in.integer(0,100);
	q.spam = in.integer();
	q.window = in.integer();
	if (!in.valid || q.rank > 100 || q.enemy > 100 || q.reach > 10000 || q.reply > 10000) return BD_NO;
	tokens = double(q.burst);
	echoes.fill(-120);
	const auto texts = in.integer(1,100000);
	for (int64_t i = 0; i < texts && in.valid; ++i) words.push_back(in.integer(0,4294967295LL));
	for (auto &x : priority) x = in.integer(0,100);
	const auto voices = in.integer(1,256);
	for (int64_t i = 0; i < voices && in.valid; ++i) {
		auto &p = profiles.emplace_back();
		p.susceptible = in.number();
		if (p.susceptible > 100) return BD_NO;
		p.takes = in.integer(0,2);
		p.authority = in.flag();
		p.taunts = in.flag();
		p.aware = in.integer(-1,voices-1);
		p.brute = in.flag();
		for (auto &group : p.lines) {
			const auto count = in.integer(0,4096);
			for (int64_t j = 0; j < count && in.valid; ++j) {
				group.push_back({in.integer(0,texts-1),in.integer(0,3),in.integer(0,2),in.integer(0,4)});
			}
		}
	}
	for (auto &options : plans) {
		const auto count = in.integer(0,1024);
		for (int64_t j = 0; j < count && in.valid; ++j) {
			auto &v = options.emplace_back();
			v.aware = in.flag();
			v.mark = in.integer(0,4);
			in.group(v.openers,voices-1);
			const auto steps = in.integer(2,64);
			int64_t roles = 1;
			for (int64_t k = 0; k < steps && in.valid; ++k) {
				auto &s = v.steps.emplace_back();
				s.by = size_t(in.integer(0,k ? roles : 0));
				if (int64_t(s.by) == roles) ++roles;
				s.side = in.integer(0,2);
				s.text = in.integer(0,texts-1);
				s.effect = in.integer(0,4);
				in.group(s.profiles,voices-1);
			}
		}
	}
	if (!in.valid || in.read() != int64_t(state.squads.size())) return BD_NO;
	const auto shapes = in.read();
	if (shapes != 0 && shapes != int64_t(state.definitions.size())) return BD_NO;
	speakers.resize(state.squads.size());
	archetypes.resize(size_t(shapes));
	for (auto *group : {&speakers, &archetypes}) for (auto &s : *group) {
		s.profile = in.integer(0,voices-1);
		s.rank = in.integer(0,10);
		s.dread = in.flag();
		s.holds = in.flag();
		s.voice = in.integer(0,voices-1);
	}
	return in.valid && in.at == packet.size();
}

bool NativeTalk::enlist(const BattleState &state, size_t type) {
	if (!active()) return true;
	if (speakers.size() + 1 != state.squads.size() || type >= state.definitions.size()) return BD_NO;
	// All imported relief types originate from an existing unit definition.
	// Slots live through compact(), so its first squad may already be gone.
	for (const auto &a : state.actors) {
		if (a.def_id != int64_t(type) || a.squad_id < 1 || size_t(a.squad_id) > speakers.size()) continue;
		const auto &previous = speakers[size_t(a.squad_id-1)];
		Speaker fresh;
		fresh.profile = previous.profile;
		fresh.voice = previous.voice;
		fresh.rank = previous.rank;
		fresh.dread = previous.dread;
		fresh.holds = previous.holds;
		speakers.push_back(fresh);
		return true;
	}
	if (type >= archetypes.size()) return BD_NO;
	speakers.push_back(archetypes[type]);
	return true;
}

uint32_t NativeTalk::roll(uint32_t bound) {
	// Independent BattleTalk.dice PCG stream; never consume combat rolls.
	const auto threshold = (0u-bound)%bound;
	for (;;) {
		const auto old = dice;
		dice = old*6364136223846793005ULL + ((1442695040888963407ULL << 1) | 1);
		const auto bits = uint32_t(((old >> 18)^old) >> 27), shift = uint32_t(old >> 59);
		const auto sample = (bits >> shift) | (bits << ((0u-shift)&31));
		if (sample >= threshold) return sample % bound;
	}
}

void NativeTalk::note(size_t who, Situation topic, int side) {
	if (who < speakers.size() && pending.size() < 48) pending.push_back({who,topic,side});
}

void NativeTalk::record(const BattleState &state, std::vector<int64_t> &out) const {
	if (!active()) return;
	int64_t raw;
	std::memcpy(&raw,&tokens,sizeof(raw));
	out.insert(out.end(),{spoken,int64_t(dice),int64_t(chats.size()),awakened,raw,finished,stats});
	for (size_t i = 0; i < speakers.size(); ++i) {
		const auto &s = speakers[i];
		if (state.squads[i].members.empty()) continue;
		out.insert(out.end(),{int64_t(i+1),s.heart,s.awareness,s.ready,s.heat,s.heat_until,s.flags,
			s.orders,s.order_since,s.idle_since,s.kills,s.kills_since,s.lost,s.losses_since,s.survivor,s.immortal});
	}
	for (const auto &e : state.events) {
		if (e.kind != BattleEvents::TALK) continue;
		out.insert(out.end(),{words[size_t(e.text_id)],e.plain_id < 0 ? 5381 : words[size_t(e.plain_id)],e.priority,e.wink});
	}
}
} // namespace blackday
