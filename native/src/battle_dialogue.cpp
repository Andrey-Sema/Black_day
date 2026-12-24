#include "battle_talk.hpp"
#include "battle_events.hpp"
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/templates/sort_array.hpp>

namespace blackday {
namespace {
using T = NativeTalk;
template <typename List, typename Value> bool has(const List &list, Value value) {
	return std::find(list.begin(),list.end(),value) != list.end();
}

int effect_of(T::Situation topic, const T::Profile &p) {
	switch (topic) {
		case T::SUCCESS: case T::BIG_KILL: case T::RALLY: case T::REINFORCE:
		case T::MANEUVER: case T::VICTORY: case T::OUTNUMBER: return T::CHEER;
		case T::LOSSES: case T::OUTNUMBERED: case T::SURROUNDED: case T::ALLY_DOWN:
		case T::LEADER_DOWN: case T::BREACH:
			return p.authority ? T::STEADY : (p.susceptible >= 1.2 ? T::FEAR : T::NONE);
		case T::PANIC: return p.authority ? T::STEADY : T::FEAR;
		case T::APPROACH: case T::DREAD:
			return p.taunts ? T::TAUNT : (topic == T::DREAD && p.susceptible >= 1.2 ? T::FEAR : T::NONE);
		default: return T::NONE;
	}
}

int style(int64_t effect, int64_t tone, int64_t team) {
	if (tone == 1) return 5;
	if (tone == 3) return 7;
	switch (effect) {
		case T::CHEER: return 1;
		case T::STEADY: return 4;
		case T::FEAR: return 2;
		case T::TAUNT: return team ? 6 : 3;
		default: return 0;
	}
}

void frighten(BattleSquad &s, const T::Profile &p, double amount) {
	if (s.shock < 30) s.shock = std::min<int64_t>(30,s.shock + std::llround(amount*p.susceptible));
}
} // namespace

// Godot hashes StringName and String variants differently. Use its value
// hash only when a line is selected; neither choice advances either RNG.
int64_t TalkTurn::pick(size_t i, S topic, bool chat) const {
	static constexpr const char *names[] = {
		"waiting","approach","outnumber","outnumbered","dread","success","failure","losses",
		"ally_down","leader_down","wounded","breach","bombard","engines","big_kill","retreat",
		"panic","rally","reinforce","surrounded","no_ammo","idle","order","maneuver","victory",
		"defeat","doubt","realize","brave","calm"
	};
	const auto id = w.squads[i].key.id;
	if (chat) return godot::Array::make(t.seed,w.tick,id,godot::String("chat")).hash();
	return godot::Array::make(t.seed,w.tick,id,godot::StringName(names[topic])).hash();
}

void TalkTurn::emit(size_t i, S topic, int64_t text, int64_t plain, int64_t look, bool wink) {
	const auto &s = w.squads[i];
	auto &e = w.events.emplace_back();
	e.tick = w.tick;
	e.sequence = w.events.size()-1;
	e.kind = BattleEvents::TALK;
	e.source = s.key;
	e.source_team = s.team;
	e.target = s.members.empty() ? BattleKey{-1,w.generation} : s.members.front();
	e.origin = s.members.empty() ? s.anchor : w.actors[size_t(e.target.id-1)].position;
	e.amount = look;
	e.text_id = text;
	e.plain_id = plain;
	e.priority = t.priority[topic];
	e.wink = wink;
	t.recent.push_back(text);
	if (t.recent.size() > 16) t.recent.erase(t.recent.begin());
	++t.spoken;
}

void TalkTurn::mood(size_t i, int64_t effect, bool voiced) {
	if (!effect) return;
	const auto &s = w.squads[i];
	const double weight = t.speakers[i].rank >= r.threshold ? r.rank : 1;
	const double radius = r.reach * weight;
	std::vector<std::pair<double,size_t>> heard;
	for (size_t index : grid.query(s.anchor,radius)) {
		const auto &a = w.actors[index];
		if (!a.alive || (a.team != s.team) != (effect == T::TAUNT) || a.squad_id == s.key.id ||
				a.position.distance_to(s.anchor) > radius) continue;
		const size_t k = size_t(a.squad_id-1);
		const auto &other = w.squads[k];
		if (other.routed) continue;
		const auto item = std::make_pair(double(other.anchor.distance_squared_to(s.anchor)),k);
		if (!has(heard,item)) heard.push_back(item);
	}
	std::sort(heard.begin(),heard.end());
	if (heard.size() > size_t(r.listeners)) heard.resize(size_t(r.listeners));
	auto fade = [&](T::Speaker &listener) {
		if (w.tick > listener.heat_until) listener.heat = 0;
		listener.heat_until = w.tick+r.heat;
		return 1.0 / (1.0 + double(listener.heat++));
	};
	for (const auto &item : heard) {
		auto &other = w.squads[item.second];
		auto &listener = t.speakers[item.second];
		const auto &p = t.profiles[size_t(listener.profile)];
		const double strength = fade(listener);
		auto cheer = [&](double value) {
			listener.heart = std::min<int64_t>(r.cap,listener.heart+std::llround(value));
		};
		if (effect == T::CHEER) cheer(double(r.cheer)*weight*strength);
		if (effect == T::STEADY) other.shock = std::max<int64_t>(0,other.shock-std::llround(double(r.steady)*weight*strength));
		if (effect == T::FEAR) frighten(other,p,double(r.fear)*weight*strength);
		if (effect == T::TAUNT) {
			const auto value = double(r.taunt)*r.enemy*weight*strength;
			if (!p.takes) frighten(other,p,value);
			if (p.takes == 1) cheer(value*0.5);
		}
	}
	if (effect == T::FEAR) {
		auto &a = t.speakers[i];
		frighten(w.squads[i],t.profiles[size_t(voiced ? a.voice : a.profile)],double(r.fear)*fade(a));
	}
}

void TalkTurn::say(size_t i, S topic, int side, bool free) {
	const auto &s = w.squads[i];
	auto &a = t.speakers[i];
	const auto &p = t.profiles[size_t(a.voice)];
	if (p.lines[topic].empty()) return;
	const bool holds = a.holds || s.wall_section >= 0 || a.mode == 2 || a.mode == 3 || (!s.team && a.mode != 1);
	const int feeling = (s.routed || s.spirit.resolve < 45) ? 1 : 2;
	const auto roll = pick(i,topic)%1000;
	const int tone = roll < r.meta ? 2 : (roll < r.meta+r.humor ? 1 : 0);
	std::vector<const T::Line *> usable;
	for (const auto &line : p.lines[topic]) {
		if ((line.when == 1 && holds) || (line.when == 2 && !holds) ||
				(line.when == 3 && side >= 0) || (line.when == 4 && side <= 0)) continue;
		usable.push_back(&line);
	}
	auto choose = [&](int wanted, int condition) -> const T::Line * {
		std::vector<const T::Line *> fit;
		for (auto *v : usable) if (v->tone == wanted && (!v->mood || v->mood == condition)) fit.push_back(v);
		if (fit.empty()) return nullptr;
		const size_t first = godot::Array::make(roll,int64_t(fit.size())).hash()%fit.size();
		for (size_t j = 0; j < fit.size(); ++j) {
			auto *v = fit[(j+first)%fit.size()];
			if (!has(t.recent,v->text)) return v;
		}
		return fit[first];
	};
	auto *plain = choose(0,feeling);
	if (!plain) plain = choose(0,0);
	if (!plain) for (auto *v : usable) if (v->tone != 2) { plain = v; break; }
	auto *line = choose(tone,feeling);
	if (!line) line = plain;
	if (!free) --t.tokens;
	a.ready = w.tick+r.cooldown;
	const int effect = effect_of(topic,p);
	if (line && plain) emit(i,topic,line->text,plain->text,style(effect,line->tone,s.team),line->tone == 2);
	else ++t.spoken; // Situation exists, even if no line fits the formation.
	mood(i,effect,true);
}

void TalkTurn::speak(T::Chat &chat) {
	const auto &plan = t.plans[chat.situation][chat.plan];
	const auto &step = plan.steps[chat.step];
	const auto i = chat.participants[step.by];
	const auto &s = w.squads[i];
	auto &a = t.speakers[i];
	int64_t effect = 0;
	if (!chat.spoke[step.by]) {
		chat.spoke[step.by] = true;
		a.ready = w.tick+r.cooldown;
		effect = step.effect;
		if (effect == T::STEADY && !t.profiles[size_t(a.voice)].authority) effect = T::NONE;
	}
	emit(i,chat.situation,step.text,step.text,style(effect,plan.aware ? 3 : 0,s.team));
	mood(i,effect,false);
	++chat.step;
	chat.next = w.tick+r.step;
}

bool TalkTurn::start(size_t i, S topic) {
	const auto &options = t.plans[topic];
	if (t.chats.size() >= 4 || options.empty() || t.roll(1000) >= 450) return BD_NO;
	const auto &a = t.speakers[i];
	std::vector<size_t> fit;
	for (size_t j = 0; j < options.size(); ++j) {
		if (has(options[j].openers,a.voice) && (!options[j].aware || a.awareness)) fit.push_back(j);
	}
	if (fit.empty()) return BD_NO;
	T::Chat chat;
	chat.situation = topic;
	chat.plan = fit[size_t(pick(i,topic,true))%fit.size()];
	chat.started = w.tick;
	chat.participants.push_back(i);
	const auto &plan = options[chat.plan];
	for (const auto &step : plan.steps) {
		if (step.by < chat.participants.size()) continue;
		size_t best = w.squads.size();
		double distance = r.reply*r.reply;
		for (size_t j = 0; j < w.squads.size(); ++j) {
			const auto &other = w.squads[j];
			const auto &listener = t.speakers[j];
			if (other.routed || other.members.empty() || listener.ready > w.tick || has(chat.participants,j)) continue;
			const bool ally = other.team == w.squads[i].team;
			if ((step.side == 1 && !ally) || (step.side == 2 && ally)) continue;
			if (!step.profiles.empty() && !has(step.profiles,listener.voice)) continue;
			const auto d = other.anchor.distance_squared_to(w.squads[i].anchor);
			if (d < distance) { distance = d; best = j; }
		}
		if (best == w.squads.size()) return BD_NO;
		chat.participants.push_back(best);
	}
	chat.spoke.resize(chat.participants.size());
	chat.step = 0;
	--t.tokens;
	speak(chat);
	t.chats.push_back(std::move(chat));
	if (plan.mark) t.stats |= 1LL << plan.mark;
	return true;
}

void TalkTurn::advance() {
	auto stale = [&](T::Chat &chat) {
		if (chat.next > w.tick) return false;
		const auto &opener = w.squads[chat.participants.front()];
		for (auto k : chat.participants) {
			const auto &s = w.squads[k];
			if (s.members.empty() || s.routed || s.anchor.distance_to(opener.anchor) > r.reply*1.5 ||
					s.spirit.alarm > chat.started) return true;
		}
		speak(chat);
		return chat.step >= t.plans[chat.situation][chat.plan].steps.size();
	};
	t.chats.erase(std::remove_if(t.chats.begin(),t.chats.end(),stale),t.chats.end());
	// sort_custom is not stable above the insertion-sort threshold. Equal
	// priorities for the same squad still have to pick the reference note.
	struct Earlier {
		const NativeTalk *talk = nullptr;
		bool operator()(const NativeTalk::Note &a, const NativeTalk::Note &b) const {
			if (talk->priority[a.topic] == talk->priority[b.topic]) return a.who < b.who;
			return talk->priority[a.topic] > talk->priority[b.topic];
		}
	};
	godot::SortArray<T::Note, Earlier> sorter;
	sorter.compare.talk = &t;
	if (!t.pending.empty()) sorter.sort(t.pending.data(),int64_t(t.pending.size()));
	for (const auto &n : t.pending) {
		if (t.tokens < 1) break;
		const auto &s = w.squads[n.who];
		if (s.members.empty() || t.speakers[n.who].ready > w.tick) continue;
		const bool alarm = n.topic == T::PANIC || n.topic == T::RALLY;
		if (s.routed && !alarm) continue;
		auto &echo = t.echoes[size_t(s.team*T::COUNT+n.topic)];
		if (!alarm && n.topic != T::VICTORY && n.topic != T::DEFEAT && w.tick-echo < 120) continue;
		echo = w.tick;
		if (!start(n.who,n.topic)) say(n.who,n.topic,n.side,false);
	}
	t.pending.clear();
}

void TalkTurn::finish(int winner) {
	if (t.finished || !t.active()) return;
	t.finished = true;
	t.tokens = double(r.burst);
	size_t said = 0;
	for (size_t i = 0; i < w.squads.size() && said < 4; ++i) {
		const auto &s = w.squads[i];
		if (s.routed || s.members.empty() || t.roll(100) >= 35) continue;
		say(i,s.team == winner ? T::VICTORY : T::DEFEAT,0,true);
		++said;
	}
}

void TalkTurn::stage(size_t i, S topic, const T::Profile &voice) {
	const auto &lines = voice.lines[topic];
	if (lines.empty() || w.squads[i].members.empty()) return;
	t.speakers[i].ready = w.tick+r.cooldown;
	emit(i,topic,lines[size_t(pick(i,topic))%lines.size()].text,-1,7);
}

bool TalkTurn::strange(size_t i) {
	const auto &members = w.squads[i].members;
	if (!members.empty() && (w.definitions[size_t(w.actors[size_t(members.front().id-1)].def_id)].tags &
			BattleEvents::CIVILIAN)) return BD_NO;
	auto &a = t.speakers[i];
	if (a.awareness >= 2 || (a.awareness == 1 && t.awakened >= r.limit) || t.roll(1000) >= r.chance) return BD_NO;
	++a.awareness;
	auto index = t.profiles[size_t(a.profile)].aware;
	if (index < 0) return BD_NO;
	const auto &p = t.profiles[size_t(index)];
	if (a.awareness == 1) { stage(i,T::DOUBT,p); return BD_NO; }
	++t.awakened;
	t.stats |= 2;
	stage(i,T::REALIZE,p);
	a.awareness = 3;
	const int64_t reaction = t.roll(100);
	if (reaction < r.positive) {
		stage(i,T::BRAVE,p);
		if (p.brute) a.immortal = true;
		if (!t.aware) return BD_NO;
		w.squads[i].shock = 0;
		a.heart = std::min(r.cap,a.heart+2*r.cheer);
		return w.squads[i].routed;
	}
	if (reaction < r.positive+r.negative) {
		stage(i,T::DREAD,p);
		if (t.aware) frighten(w.squads[i],p,3.0*double(r.fear));
	} else stage(i,T::CALM,p);
	return BD_NO;
}

void TalkTurn::heard(size_t i, bool retreat) {
	auto &a = t.speakers[i];
	if (w.tick-a.order_since > r.window) { a.order_since = w.tick; a.orders = 0; }
	++a.orders;
	a.idle_since = w.tick;
	a.flags &= ~int64_t(T::SAID_IDLE);
	if (a.orders == r.spam) { t.note(i,T::ORDER); strange(i); }
	if (retreat) t.note(i,T::RETREAT);
}

} // namespace blackday
