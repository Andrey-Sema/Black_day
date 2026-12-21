#pragma once
#include "battle_grid.hpp"
#include "battle_state.hpp"
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <array>

namespace blackday {

// No references into the source world: the only mutable speaker/card state
// belongs to the authoritative owner. Lines use the catalog's stable text ids.
struct NativeTalk {
	enum Situation { WAITING, APPROACH, OUTNUMBER, OUTNUMBERED, DREAD, SUCCESS,
		FAILURE, LOSSES, ALLY_DOWN, LEADER_DOWN, WOUNDED, BREACH, BOMBARD, ENGINES,
		BIG_KILL, RETREAT, PANIC, RALLY, REINFORCE, SURROUNDED, NO_AMMO, IDLE,
		ORDER, MANEUVER, VICTORY, DEFEAT, DOUBT, REALIZE, BRAVE, CALM, COUNT };
	enum Effect { NONE, CHEER, STEADY, FEAR, TAUNT };
	enum Flags { SEEN_ENEMY = 1, SEEN_DREAD = 2, SEEN_ENGINE = 4, SAID_LOSSES = 8,
		SAID_WAITING = 16, SAID_OUTNUMBER = 32, SAID_OUTNUMBERED = 64,
		SAID_SURROUNDED = 128, SAID_IDLE = 256, SAID_SURVIVOR = 512, SAID_NO_AMMO = 1024 };
	struct Speaker {
		// The profile a squad is heard with, and the one it speaks with (BattleTalk.voice:
		// from the second grade a veteran of the line speaks as a veteran).
		int64_t profile = 0, voice = 0, rank = 0, mode = 0;
		bool dread = false, holds = false;
		int64_t heart = 0, awareness = 0, ready = 0, heat = 0, heat_until = 0, flags = 0;
		int64_t orders = 0, order_since = 0, idle_since = 0, kills = 0, kills_since = 0;
		int64_t lost = 0, losses_since = 0, survivor = 0;
		bool immortal = false;
	};
	struct Line { int64_t text = -1, tone = 0, mood = 0, when = 0; };
	struct Profile {
		double susceptible = 1;
		int64_t takes = 0, aware = -1;
		bool authority = false, taunts = false, brute = false;
		std::array<std::vector<Line>,COUNT> lines;
	};
	struct Step {
		size_t by = 0;
		int64_t side = 0, text = -1, effect = 0;
		std::vector<int64_t> profiles;
	};
	struct Plan {
		bool aware = false;
		int64_t mark = 0;
		std::vector<int64_t> openers;
		std::vector<Step> steps;
	};
	struct Chat {
		Situation situation = WAITING;
		size_t plan = 0, step = 1;
		int64_t next = 0, started = 0;
		std::vector<size_t> participants;
		std::vector<bool> spoke;
	};
	struct Note { size_t who; Situation topic; int side; };
	struct Rules {
		int64_t cooldown = 0, burst = 0, step = 0, threshold = 0, cheer = 0, steady = 0;
		int64_t fear = 0, taunt = 0, cap = 0, decay = 0, heat = 0, listeners = 0;
		int64_t humor = 0, meta = 0, idle = 0, sweep = 0, chance = 0, limit = 0;
		int64_t positive = 0, negative = 0, spam = 0, window = 0;
		double lines = 0, reach = 0, reply = 0, rank = 0, enemy = 0;
	} rules;
	std::array<int64_t,COUNT> priority{};
	std::array<int64_t,2*COUNT> echoes{};
	std::array<std::vector<Plan>,COUNT> plans;
	std::vector<Speaker> speakers, archetypes;
	std::vector<Profile> profiles;
	std::vector<int64_t> recent, words;
	std::vector<Chat> chats;
	std::vector<Note> pending;
	uint64_t dice = 0;
	int64_t seed = 0, spoken = 0, awakened = 0, stats = 0;
	bool aware = false, finished = false;
	double tokens = 0;
	bool active() const { return !speakers.empty(); }
	bool load(const godot::PackedInt64Array &packet, const BattleState &state);
	bool enlist(const BattleState &state, size_t type);
	uint32_t roll(uint32_t bound);
	void note(size_t who, Situation topic, int side = 0);
	void record(const BattleState &state, std::vector<int64_t> &out) const;
};

// Short-lived references only: hooks never retain a unit or a grid pointer
// across ticks, or call the script world.
class TalkTurn {
	using T = NativeTalk;
	using S = T::Situation;
	T &t;
	BattleState &w;
	BattleGrid &grid;
	const T::Rules &r;
	void emit(size_t i, S topic, int64_t text, int64_t plain, int64_t style, bool wink = false);
	void mood(size_t i, int64_t effect, bool voiced);
	void stage(size_t i, S topic, const T::Profile &voice);
	void say(size_t i, S topic, int side, bool free);
	bool start(size_t i, S topic);
	void speak(T::Chat &chat);
	int64_t pick(size_t i, S topic, bool chat = false) const;
	void down(size_t victim, int64_t killer, bool fighting);
public:
	TalkTurn(T &talk, BattleState &world, BattleGrid &bodies) :
		t(talk), w(world), grid(bodies), r(talk.rules) {}
	void barn(size_t i, int64_t text) { emit(i, T::APPROACH, text, text, 0); }
	bool strange(size_t i);
	void heard(size_t i, bool retreat);
	void sweep(size_t i, double sight, bool busy, bool defending);
	void watch();
	void advance();
	void finish(int winner);
};
} // namespace blackday
