#pragma once
#include "battle_water.hpp"
#include "battle_danger.hpp"
#include "battle_turrets.hpp"
#include "battle_defense.hpp"
#include "battle_magic.hpp"
#include "battle_riders.hpp"
#include "battle_state.hpp"
#include "battle_grid.hpp"
#include "battle_talk.hpp"
#include "separation_kernel.hpp"
#include "siege_geometry.hpp"

#include <array>
#include <functional>
#include <optional>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace blackday {

// Stage 5. This is intentionally not a NativeTargets subclass: a running simulation
// cannot be written to via the proposal/mirror API, even by accident.
class NativeSiegeSession : public godot::RefCounted {
	GDCLASS(NativeSiegeSession, godot::RefCounted)
	using F = godot::PackedFloat64Array;
	using I = godot::PackedInt64Array;
public:
	static constexpr int64_t OWNER_VERSION = 101;
	int64_t owner_version() const { return OWNER_VERSION; }
	static godot::String last_refusal();
	bool bootstrap(const I &header, const F &rules, const F &layout, const I &sections,
			const F &definitions, const F &actors, const F &siege, const F &garrison, const F &care, const F &spellbook, const F &campaign, const F &access, const F &initial, const I &speech, const F &defense_data);
	bool step(int64_t generation, int64_t tick, const I &commands);
	// After step() refused a tick with orders: the battle as it stood before that tick, so that
	// the same tick can be played without them. False when nothing can bring it back.
	bool undo(int64_t generation);
#ifdef DEBUG_ENABLED
	// Tests: the next tick with orders fails after it has changed everything it changes.
	// With [dead] every tick fails from now on, orders or not.
	void fail_next(bool dead) { fail_next_ = true; dead_ = dead; }
#endif
	I snapshot() const;
	bool display_open(int64_t generation);
	int64_t published_winner(int64_t generation) const;
	bool accepts(int64_t generation,int64_t tick,const I &commands);
	godot::Dictionary display_state(int64_t generation);
	godot::Dictionary display_events(int64_t generation);
	bool display_ack(int64_t generation, int64_t through);
	godot::Dictionary frame() const;
	godot::Dictionary receipt(int64_t generation, int64_t tick) const;
	// Before bootstrap only: the walls the defenders built before the castle.
	bool field_walls(const F &data);
	bool player_officers(int64_t generation, const I &links);
	bool raid_hires(int64_t generation, const F &definitions, const F &offers);
	bool raid_specialists(int64_t generation, const F &definitions, const F &offer);
	int64_t raid_quote_status(int64_t generation, int64_t tick, const I &orders);
	bool raid_matchups(int64_t generation, const F &factors);
	bool keep_defense(int64_t generation, const F &data);
	bool keep_relief(int64_t generation, const F &data);
	bool side_fronts(int64_t generation, const F &data);
	bool town_work(int64_t generation, const F &data);
	bool castle_events(int64_t generation, const F &definitions, const F &data);
	bool escort_opening(int64_t generation, const F &data);
	bool battle_script(int64_t generation, const F &definitions, const F &data);

protected:
	static void _bind_methods();

private:
	enum ColdRosterWire : int64_t { ROSTER_ORDINARY = 5, ROSTER_DEFENSE_VEST = 6, ROSTER_EXPEDITION_VEST = 7 };
	struct Definition {
		double radius, sight;
		int64_t armor, hp, team, guard;
		double projectile_guard, speed, pace, spacing;
		int64_t ranks, size;
		double aura_range = 0;
		int64_t aura_percent = 0;
		bool steadfast = false;
	};
	enum Command { OPEN = 1, CLOSE, RAISE, LOWER, FREE_FIRE, HOLD_FIRE, TOGGLE_REPAIR, MARCH_KEEP, MOVE, ATTACK, ATTACK_MOVE, RETREAT, VOLLEY, HIRE, ADVANCE_ENGINE, HOLD_ENGINE, BUY_ENGINE, BUILD_CAMP, MOUNT, LINE_MOVE, LINE_ATTACK, SELECT_TARGET, SET_RANKS, LINE_RETREAT, SET_STANCE, NEXT_LINE, NEXT_ASSAULT, NEXT_RETREAT, NEXT_TARGET, SQUAD_BATCH, HERO_RALLY, FIRE_GROUP, SORTIE_PLAN, DRAW_FRONT, DEFENDER_ENGINE, TURN_BATTERY, LIGHT_TAR, DEFENSE_PAIR, MOUNT_COMPANY, SAPPER_REPAIR, RAID_HIRE, FOCUS_BATTERY, COMPACT_POST, TRIAL, ORDER_LIST, QUOTED_RAID_HIRE };
	struct Intent {
		godot::Vector2 point, facing;
		int64_t focus = -1;
		bool seeking = false, retreat = false, keep_priority = false;
		size_t frontage = 0;
	};
	// Work the squad is on its way to (battle_errands.cpp).
	struct Errand {
		int64_t op = 0, target = -1, mode = 0, until = 0;
		int legs = 0;
	};
	struct Orders {
		std::vector<Intent> next;
		bool active() const { return marching || seeking || focus > 0; }
		int stance = 2;
		bool hold_point = false;
		NativeDefense::Order wave;
		BattleTravelProgress progress;
		bool squeezing = false, rejoining = false;
		int64_t squeezed = 0, squeeze_rest = 0;
		bool direct = false, seeking = false, retreat = false, keep_priority = false;
		godot::Vector2 destination, facing, turn, slot_right, kite;
		int64_t target = -1, focus = -1, task = -1, defender_engine = -1, tar_job = -1;
		int64_t repair_job = -1, repair_due = 0;
		// SiegeOrders engine tasks behind DEFENDER_ENGINE: 0 attack, 1 push, 2 ignite, 3 countermine.
		int64_t engine_mode = 0, engine_due = 0;
		Errand errand;
		int layout = 0;
		// KeepRelief: away at the keep, the post to return to and its stance.
		bool relieving = false, at_breach = false;
		int relief_stance = 2;
		godot::Vector2 relief_post;
		bool patrol = false;
		bool tunnel_open = false, risen = false;
		int64_t tunnel_ready = 0;
		bool hold_fire = false, volley = false;
		bool marching = false, every_tick = false;
		int64_t mode = 0;
		size_t files = 1, wall_files = 1, frontage = 0;
		double wall_spacing = 0;
		int wall_place = 0;
		int64_t mount = -1;
		int detour = 0;
		// SimSquad.siege_detour_lane / siege_detour_until (SiegeThreats.recover_foot_lane).
		int64_t detour_lane = -1, detour_until = 0;
		godot::Vector2 side, exit;
	};
	struct Motion {
		int64_t withdrawal = 0;
		int64_t flank_until = -1000, blocked_ticks = 0; // SimUnit: no cooldown before the first flank.
		double blocked_gap = 0;
		int flank_side = 1;
		godot::Vector2 previous, carry, later, last, shoved;
		bool attacking = false, moving = false, squeezing = false, bracing = false;
	};
	struct Core {
		BattleState w;
		NativeDefense defense;
		bool wave_setup(const F &p);
		bool deploy_opening();
		bool release_reserve();
		bool deploy_groups(const std::vector<DefensePlan::Entry> &entries, bool ordered, bool announce = true);
		bool aid_groups();
		void move_column(size_t i, bool decide);
		// battle_sides.cpp: columns against the northern and the southern wall.
		bool configure_sides(const F &data);
		// battle_quarry.cpp: the quarry's crew and hired companies.
		void quarry();
		int64_t douse(int64_t workers);
		void mend();
		bool mercenaries_quit(size_t squad, int64_t initial) const;
		bool awaits_ram(size_t index) const;
		void direct_sides();
		godot::Vector2 flank_way(godot::Vector2 from, int wall, godot::Vector2 goal) const;
		std::optional<godot::Vector2> east_way(godot::Vector2 from, godot::Vector2 goal, double body) const;
		bool awaits_gate(size_t i) const;
		godot::Vector2 sally_way(godot::Vector2 from, godot::Vector2 goal, double body) const;
		bool sally_open(const siege_shadow::Map &geometry, godot::Vector2 beside, double body) const;
		static bool each_order(const I &p, const std::function<bool(const I &)> &body);
		bool order_list(const I &p);
		bool sally_march(const siege_shadow::Map &geometry, godot::Vector2 from, godot::Vector2 to, double body) const;
		// What a storming squad outside measures its ways in by.
		godot::Vector2 hold_point(godot::Vector2 from) const;
		size_t foot_lane(size_t i);
		bool carried(BattleMachine &m);
		void escort();
		void incidents();
		bool visit_barn();
		// battle_trial.cpp: the author's test mode. Orders [TRIAL, kind, amount, side].
		enum TrialKind { TRY_ENEMY_GOLD, TRY_STRIKE, TRY_PURSE, TRY_POWDER, TRY_REPAIR, TRY_HEAL, TRY_GUARD, TRY_SLAY, TRY_WIN, TRY_LOSE, TRIAL_KINDS };
		struct Trial {
			struct Strike { int64_t gold, side, due; };
			bool used = false, slay = false, win = false, lose = false;
			int64_t purse = 0; // gold given to the player in this battle, settled with it
			int64_t gift = 0; // gold given to the enemy that the coming waves still have to share
			std::vector<Strike> strikes; // paid columns still to march in, a detachment at a time
		} trial;
		static constexpr int64_t TRIAL_ROOM = 200; // actors kept free for aid and relief squads
		bool trial_allowed(const I &commands) const;
		static int64_t trial_gift(const I &commands);
		void trial_orders(const I &commands);
		void trial_march(int64_t gold);
		void trial_wave(int64_t spent);
		bool trial_strikes();
		bool trial_wonders();
		bool royal_aid();
		// Night-raid reinforcements (RaidHireCommand): offers, purse and muster points
		// arrive once at tick 0; each order lands one fresh squad by the well.
		struct RaidOffer {
			int64_t type = -1, full = 0, discount = -1, morale = 0, veteran = 0;
			int64_t role = BattleSpirit::ORDINARY;
			BattleDrill drill;
		};
		enum RaidQuoteStatus : int64_t {
			RAID_OK = 0, RAID_UNAVAILABLE, RAID_NO_ROOM, RAID_STALE_PRICE,
			RAID_NO_GOLD, RAID_ACTOR_LIMIT, RAID_UNBOUND_MIX, RAID_MALFORMED, RAID_NO_GROUND
		};
		struct RaidReservation {
			int64_t room, gold, kits, actors;
		};
		struct RaidPayment {
			int64_t squad, offer, type, price, kit;
		};
		struct RaidHires {
			bool enabled = false;
			int64_t room = 0, budget = 0, kits = 0, kits_used = 0, spent = 0;
			size_t specialists = 0; // appended after the original dynamic type slots
			godot::Rect2 courtyard, keep_clear;
			std::vector<godot::Vector2> points;
			std::vector<RaidOffer> offers;
			std::vector<int64_t> hired;
			std::vector<RaidPayment> payments;
		} raid_hire_state;
		bool configure_raid_hires(const F &defs, const F &data);
		bool configure_raid_specialist(const F &defs, const F &data);
		static int64_t raid_price(const RaidOffer &q, int64_t kits);
		RaidReservation raid_reservation() const;
		RaidQuoteStatus reserve_raid_hire(int64_t offer, int64_t expected, RaidReservation &available) const;
		RaidQuoteStatus raid_quote_plan(const I &commands);
		bool raid_hire_allowed(int64_t offer, int64_t expected = -1) const;
		bool raid_hire(int64_t offer, int64_t expected = -1);
		void raid_hire_refused(RaidQuoteStatus reason);
		I raid_ledger() const;
		bool rally(size_t i, godot::Vector2 centre);
		NativeTalk talk;
		ExpeditionDanger danger;
		siege_shadow::Map map{};
		BattleWater water;
		SpiritRules morale;
		struct Front {
			int64_t tunnel_ticks = 0, cooldown = 0, limit = 0, raised = 0, baseline = 0;
			double reach = 0;
			bool summoning = false;
		} front_abilities;
		bool tunnel(size_t i);
		bool raise_corpses();
		bool configure_morale(const F &care);
		BattleMagic spells;
		BattleRiders riders;
		bool configure_riders(const F &rules, int64_t base);
		bool set_pikes(size_t index, const BattleSquad &enemy, bool holding);
		bool regroup(size_t index, const BattleSquad &enemy, bool decide, int64_t elapsed);
		bool rider_order(size_t index, godot::Vector2 point) const;
		bool approach_wall(size_t index);
		bool strike_wall(size_t index);
		bool configure_magic(const F &spellbook);
		void cast(size_t index);
		struct PlayerOfficer {
			size_t figure = 0, company = 0;
			int64_t identity = 0;
			int64_t resolve = 0, steady = 0, damage = 0, guard = 0, ability = 0;
			int64_t range = 0, spacing = 0, brace = 0, aim = 0, engine = 0, charge = 0;
			int64_t fallback = 0, trigger = 0;
			int64_t live_resolve = 0, live_steady = 0, live_damage = 0, live_guard = 0;
			bool rally_used = false;
		};
		std::vector<PlayerOfficer> player_officer_links;
		bool configure_player_officers(const I &links);
		void player_officer_phase();
		bool follow_player_company(size_t index);
		bool assess_morale();
		bool recover(size_t index, bool forced = false);
		godot::Vector2 front_of(const BattleSquad &s) const;
		void leader_losses();
		bool volley_shock(size_t target_squad);
		void fugitive(size_t index);
		void treat(size_t index);
		int64_t weighted_target(size_t index, double reach, bool ranged, bool lost);
		bool airborne(const BattleActor &a) const;
		std::vector<Definition> roster;
		static void trial_trim(const NativeDefense &d, const std::vector<Definition> &roster, DefensePlan &plan, int64_t room);
		std::vector<Orders> orders;
		std::vector<Motion> motion;
		int64_t end = 0, night = 0, night_end = 0, winner = -1, gate = -1;
		godot::Vector2 keep;
		int64_t keep_hp = 0, keep_max_hp = 0, held = 0, required = 0, repairs = 0;
		double radius = 0, line = 0, zone = 0, store_radius = 0;
		int64_t think = 0, doze = 0;
		double max_radius = 0, wall_rate = 0;
		bool night_repair = true;
		bool wake = false;
		bool balanced = false, shared_posts = false;
		struct Latch { bool leaves = false, raised = true; };
		std::vector<Latch> latches;
		bool walls(const I &hp, bool inherited);
		bool corner_fire();
		NativeTurrets turrets;
		// KeepDefense (a castle of rank 1 or more): archer shots from both battlements,
		// without soldiers, and an autonomous gate guard that answers only its duty.
		struct KeepBattlements {
			bool enabled = false;
			int64_t arrows = 0, retry = 0, guard = 0;
			godot::Vector2 emitter[2], post;
			double z = 0, range = 0;
			int64_t ready[2] = {0, 0};
		} battlements;
		bool configure_keep(const F &data);
		bool keep_fire();
		void keep_duty(size_t index);
		// KeepRelief: the idle foot reserve by the keep goes for whoever reaches it.
		struct KeepAid {
			bool enabled = false;
			double range = 0, reach = 0;
			int64_t retry = 1;
			int64_t breach = 0; // percent of the reserve that leaves the keep for a breach
			std::vector<bool> answers;
		} keep_aid;
		bool configure_relief(const F &data);
		bool relieve_keep(size_t index);
		bool idle_reserve(size_t index) const;
		int64_t breach_intruder(size_t index) const;
		bool intruder(const BattleSquad &squad, double reach) const;
		int64_t nearest_intruder(const BattleSquad &squad, int64_t best, double reach, bool look);
		bool keep_guard(int64_t id) const { return battlements.guard > 0 && id == battlements.guard; }
		// CastleSiegeEvents (a castle of rank 2): the vassal's cavalry rides a fixed route to
		// the well, a corrupt official's gold is recovered, and Ferdinand's Guard answers the
		// third breach or the seventh struck tower. Rolls hash like the reference's.
		struct CastleEvents {
			struct Spawn { size_t type = 0; int64_t morale = 0, veteran = 0; BattleDrill drill; };
			struct Wall { int64_t section = 0, id = 0; godot::Vector2 target; };
			struct Tower { size_t index = 0; int64_t site = 0, start = 0; godot::Vector2 target; };
			bool enabled = false, guard_used = false;
			int64_t day = 0, room = 0, seed = 0, cavalry_day = 0, gold_day = 0;
			int64_t vassal_period = 1, vassal_chance = 0, spacing = 0, gold_period = 1, gold_chance = 0;
			int64_t gold_min = 0, gold_max = 0, gold_cap = 0, lost_walls = 0, hit_towers_needed = 0;
			double pace = 0; // route pixels a tick
			Spawn cavalry, guard[2];
			std::vector<godot::Vector2> route;
			godot::Vector2 well[2], origin[2];
			godot::Rect2 well_clear, courtyard, goal;
			std::vector<Wall> walls;
			std::vector<Tower> towers;
			std::vector<int64_t> breaches, hit_towers, cavalry_ids, guard_ids;
			int64_t corruption_gold = 0, roll_start = 0, pending = 0, guard_next = 0;
			godot::Vector2 guard_target{INFINITY, INFINITY};
		} castle;
		// StoryOpening "escort": a convoy walks from the road to the gate while a living
		// defender holds its circle and no attacker stands in it; a closed gate stops it.
		struct Convoy {
			bool enabled = false, complete = false, escorted = false, blocked = false;
			godot::Vector2 point, goal;
			double radius = 0, speed = 0, threshold = 0;
			size_t gate = 0;
		} convoy;
		bool configure_convoy(const F &data);
		void convoy_step();
		bool configure_castle(const F &defs, const F &data);
		bool castle_step();
		I castle_record() const;
		bool castle_roll(int64_t field, int64_t chance) const;
		godot::Vector2 castle_convoy(int64_t ordinal, int64_t tick) const;
		bool castle_muster(const CastleEvents::Spawn &spawn, godot::Vector2 desired,
				godot::Rect2 keep_clear, godot::Vector2 facing, godot::Rect2 courtyard, bool &landed);
		// battle_script.cpp: columns written out by the campaign's author and the order to
		// leave the castle.
		struct Script {
			enum Outcome { OPEN_END, HELD, AWAY, LOST };
			enum Goal { STAND, ROUT, CONVOY }; // hold the castle, beat every enemy, bring the convoy in
			struct March {
			int64_t tick = 0, side = 0, kind = 0, squads = 0;
			int64_t price = 0, tier = 0, deployed = 0;
		};
			bool enabled = false, importing = false, open = false, exact = false;
		int64_t plan_gold = 0, paid = 0;
			int64_t exit_tick = 0, share = 0, grace = 0, crowd = 0, residents = 0;
			double radius = 0;
			godot::Vector2 exit, muster;
			godot::Rect2 court, clear;
			CastleEvents::Spawn resident;
			std::vector<March> marches;
			std::array<int64_t,4> ready{}, sent{};
			std::array<bool,4> seen{};
			std::vector<int64_t> left; // soldiers who got away
			int64_t general_kind = -1, general = -1, placed = 0, people = 0, present = 0, fallen = 0;
			size_t roll = 0; // actors on the list when the order came
			Outcome outcome = OPEN_END;
			Goal goal = STAND;
			int64_t patience = 0, plunder = 0; // ticks the convoy may stand in enemy hands, and has
			bool leaving(godot::Vector2 to) const { return open && to.distance_squared_to(exit) <= radius*radius; }
		} script;
		bool configure_script(const F &defs, const F &data);
		void script_notice(int kind, int64_t value);
		bool script_pending() const;
		bool script_marches();
		void script_leave(size_t i);
		bool script_step();
		void script_verdict();
		void script_goal();
		I script_record() const;
		I script_plan_record() const;
		int64_t script_stage(std::vector<DefensePlan::Entry> &entries, int64_t side);
		bool load_turrets(const F &initial, int64_t at);
		bool turret_obstacles(bool verify);
		// The defenders' own walls before the castle (battle_field_walls.cpp). Sections after
		// the ring's hold their wall walks; public ids are the game's module numbers.
		struct FieldWall { int64_t id = 0, level = 1; size_t section = 0; godot::Rect2 box; };
		struct FieldWalls {
			std::vector<FieldWall> walls;
			double strike = 0;
			bool shield_break = false, shield = false, answered = false;
		} ramparts;
		F field_offer;
		int64_t public_section(int64_t id) const;
		int64_t dense_section(int64_t id) const;
		bool load_field_walls(const F &data);
		static void merge_works(std::vector<godot::Rect2> &rects);
		int strike_field_wall(godot::Vector2 point, double reach, int64_t amount);
		int64_t field_blow(const BattleDefinition &d) const;
		bool full_sapper(const BattleDefinition &d) const;
		bool changes_field(const BattleSquad &s, int64_t target) const;
		bool shield_break();
		int64_t shield_lane() const;
		bool turret_fire();
		bool window_fire(int64_t section, godot::Vector2 at, godot::Vector2 facing, bool great, int64_t &ready_at);
		int64_t windows = 0, corner_ready[4] = {}, corner_shot[4] = {-1,-1,-1,-1};
		double corner_z = 0, window_reach = 0;
		bool valid_gate(int64_t id) const;
		bool occupied(const BattleSection &s) const;
		bool gate_change(int64_t id, bool door, bool opening, Latch &latch, bool *blocked = nullptr) const;
		void operate_gate(int64_t id, bool door, bool opening);
		bool hero_rally(int64_t id);
		void set_standing(BattleSection &s, bool standing);
		bool at_keep(const BattleActor &a) const;
		std::vector<godot::Rect2> wall_groups;
		size_t wall_groups_of = 0;
		BattleSection *near_wall(godot::Vector2 point, double reach, godot::Vector2 &face);
		struct Relief { size_t type, lane; godot::Vector2 preferred; int64_t baseline; };
		std::vector<Relief> relief;
		int64_t relief_deadline = 0;
		bool relief_complete = false;
		bool read_relief(const F &initial, int64_t &at);
		bool deploy_relief(const Relief &task);
		bool wall_reservation_free(size_t slot, const BattleSquad *except = nullptr,
				const std::vector<int64_t> *preview = nullptr) const;
		bool reserve_modules(BattleSquad &sq, BattleActor &actor, size_t primary, bool commit = true,
				bool exempt_self = false, const std::vector<int64_t> *preview = nullptr, bool retake = false);

		bool initialize(const I &header, const F &rules, const F &layout, const I &sections,
				const F &definitions, const F &actors, const F &siege, const F &garrison, const F &care, const F &spellbook, const F &campaign, const F &access, const F &initial, const I &speech, const F &defense_data);
		bool emplacements(const F &data);
		bool warfare();
		struct Lane {
			std::array<int, 8> occupants{};
			std::array<bool, 8> taken{};
		};
		double wall_ratio = 1;
		int wall_places = 1;
		bool mount(const F &data);
		// retake: captured lengths beside this one may be taken back too.
		bool occupy(size_t index, size_t section, Lane &lane, bool retake = false);
		bool take_post(size_t index, size_t section, bool retake);
		bool return_to_post(size_t index);
		bool dismount(BattleSquad &squad, BattleSection &section, bool inside = false);
		struct Access {
			double reach = 0, gap = 0, wait = 0, spacing = 0;
			int limit = 0;
			int64_t delay = 0, exit = 0, response = 0, push_delay = 0, cooldown = 0;
		} ladder;
		bool configure_access(const F &access);
		const BattleMachine *entrance(size_t index, godot::Vector2 point) const;
		bool access_order(size_t index, godot::Vector2 point) const;
		bool step_access(size_t index);
		void board(size_t index, const BattleSection &section);
		void idle_engine_fire(size_t i);
		void shoot_engine(size_t i, const BattleMachine *target, double reach);
		double wall_reach = 0, troop_factor = 0, arrow_travel = 0;
		bool hardware(const F &data, int64_t cursor);
		bool decode_machine(BattleMachine &m, const double *p) const;
		double watch_aura = 0, countermine = 0;
		godot::Vector2 watch;
		bool definitions(const F &data);
		bool spawn(const F &data);
		bool import_roster(const F &actors, const F &initial);
		bool restore_roster(const F &initial);
		bool enlist(size_t type, godot::Vector2 anchor, int64_t count, godot::Vector2 facing = {}, int layout = 0);
		struct Camp {
			enum Building { BARRACKS, INFIRMARY, WORKSHOP, WAREHOUSE, COUNT };
			int64_t price[COUNT] = {}, ids[COUNT] = {};
			int64_t spent = 0, stock = 0, shipment = 0, delivery = 0, cap = 0;
			int64_t hp = 0, heal = 0, repair = 0, preferred = 0, look = 0;
			double radius = 0, gap = 0;
			godot::Vector2 size;
			std::vector<int64_t> max_hp;
		} camp_works;
		bool configure_camp(const double *data);
		bool can_build(int64_t kind, godot::Vector2 point);
		void build(size_t kind, godot::Vector2 point, bool prepaid = false);
		bool restore_camp(const double *sites, size_t count);
		const BattleMachine *building(size_t kind) const;
		bool covers(godot::Vector2 point, double body_radius) const;
		void support_camp();
		struct Expedition {
			struct Offer { size_t type = 0; int64_t cost = 0, baseline = 0, damage = 0; };
			std::vector<Offer> offers;
			struct EngineQuote { BattleMachine model; int64_t cost = 0; };
			std::vector<EngineQuote> purchases;
			int64_t bought = 0;
			double margin = 0;
			std::vector<size_t> reserves, patrols;
			int64_t response = 0;
			double melee_factor = 0;
			std::vector<int64_t> hired;
			godot::Rect2 camp, court;
			int64_t gold = 0, spent = 0, room = 0;
			int64_t pulse = 0, limit = 0;
			double step = 0, reach = 0;
			bool enabled = false, imported = false;
		} expedition;
		bool configure_expedition(const F &packet);
		bool opening_orders(const I &commands);
		bool allowed_expedition_order(const I &commands);
		static int64_t expedition_support_width(int64_t op);
		int64_t expedition_support_count(const I &commands, int64_t command_tick) const;
		bool expedition_support(const I &commands, bool commit);
		std::optional<godot::Vector2> expedition_hire_site(size_t offer, bool exact);
		bool enlist_expedition_hire(size_t offer, godot::Vector2 at);
		bool hire(size_t offer);
		void buy_engine(size_t offer);
		BattleMachine *engine(int64_t id);
		void command_engine(int64_t id, int64_t section);
		void respond();
		void sortie();
		void intercept_engine(size_t i);
		int64_t camp_guard(size_t i, const BattleMachine &camp) const;
		bool defense_engine_allowed(size_t i, int64_t target);
		bool cancel_engine_sortie(size_t i, const Orders &o, const siege_shadow::Map &geometry,
				godot::Vector2 from, godot::Vector2 to, double body_radius) const;
		void defense_engine(size_t i);
		bool engine_work_allowed(size_t i, int64_t target, int64_t mode);
		void engine_work(size_t i);
		BattleTower *manual_battery(int64_t section, int64_t site);
		BattleTower *focus_battery(int64_t site);
		void turn_battery(BattleTower &t, int64_t direction);
		BattleTrap *tar_at(int64_t section);
		bool light_tar_allowed(size_t i, int64_t section);
		void light_tar(size_t i);
		bool repair_allowed(size_t i, int64_t section);
		godot::Vector2 repair_point(int64_t section, const BattleActor &a) const;
		void repair_stone(size_t i);
		// battle_errands.cpp
		bool gates_mended() const;
		bool needs_mending(int64_t section) const;
		bool posted_at(const BattleSquad &s, int64_t section) const;
		bool camp_near(size_t i, int64_t target) const;
		bool engine_from_wall(size_t i, int64_t target);
		bool work_allowed(size_t i, const Errand &e);
		bool errand_fits(size_t i, const Errand &e);
		I errand_leg(size_t i, const Errand &e);
		void set_out(size_t i, const I &leg, const Errand &e);
		bool errand_order(size_t i, const Errand &e, bool apply);
		void errand_step(size_t i);
		void begin_work(size_t i, const Errand &e);
		bool defense_order(const I &commands, const siege_shadow::Map *preview = nullptr);
		bool defense_pair(const I &commands);
		static bool gate_op(int64_t op) { return op >= OPEN && op <= LOWER; }
		static I gate_packet(const I &commands);
		void preview_gate(const I &gate, siege_shadow::Map &preview) const;
		bool drop_order();
		bool apply_orders(const I &commands);
		void to_wall(size_t index);
		int64_t wall_walk_plan(size_t index, int64_t wanted, std::vector<int64_t> *path = nullptr,
				const std::vector<int64_t> *preview = nullptr);
		bool mount_company(const I &commands, bool apply);
		void order_mount(size_t index, int64_t section);
		void wall_walk_step(size_t index);
		bool shared_shooter(const BattleSquad &s, const BattleActor &a) const;
		std::vector<int64_t> shared_seats(size_t index, int64_t target, bool compact) const;
		bool deploy_shared_wall(size_t index, const std::vector<int64_t> &seats, int64_t wanted);
		static int64_t primary_module(const std::vector<int64_t> &seats, int64_t wanted);
		bool shared_to_wall(size_t index, int64_t wanted);
		std::vector<uint8_t> shared_mask(size_t index) const;
		std::vector<int64_t> fill_seats(size_t index, int64_t target, bool compact, const std::vector<uint8_t> &mask) const;
		static std::vector<int64_t> frontage_seats(std::vector<int64_t> frontage, size_t count);
		bool free_frontage(size_t index, size_t primary, const std::vector<uint8_t> &mask,
				std::vector<int64_t> &modules, bool retake) const;
		int64_t shared_walk(size_t index, int64_t wanted, std::vector<int64_t> *corridor,
				const std::vector<int64_t> *preview = nullptr);
		void start_wall_walk(size_t index, int64_t target, std::vector<int64_t> &&corridor);
		bool compact_shared_wall(size_t index);
		godot::Vector2 around(size_t index, godot::Vector2 goal, godot::Vector2 geometric);
		bool advance(const I &commands);
		void think_squad(size_t index);
		bool soldiers(size_t squad);
		bool fire_volley(size_t squad);
		int64_t nearest_shot(const BattleActor &a, int64_t squad, double &distance);
		std::vector<std::pair<BattleKey, BattleKey>> salvo;
		bool soldier(size_t index, godot::Vector2 slot, int64_t elapsed);
		godot::Vector2 slot(const BattleSquad &s, const Definition &d, size_t files, size_t n) const;
		void compact();
		BattleActor *first(int64_t squad_id);
		bool clear_lane(int64_t id);
		bool storm_keep(size_t i);
		void issue(size_t i, const Intent &next, bool queued);
		void start_order(size_t i, const Intent &next);
		godot::Vector2 turn_back(const BattleSquad &s, godot::Vector2 fallback) const;
		void autonomous(size_t i, bool decide);
		bool squad_batch(const I &p, bool apply);
		bool line_move(const I &p, bool apply, std::vector<Orders> *plan = nullptr, bool sortie = false, const siege_shadow::Map *preview = nullptr);
		struct Layout { double spacing=1, speed=1, cover=1; };
		Layout layouts[3];
		int64_t loose_penalty = 0;
		bool configure_formations(const F &rules);
		bool selection(const I &p, bool apply, std::vector<Orders> *plan = nullptr);
		static bool queue_intent(Orders &o, const Intent &next, bool queued);
		static void prepare_intent(Orders &o, const Intent &next, size_t members);
		bool draw_front(const I &p, bool apply, std::vector<Orders> *plan = nullptr);
		double formation_spacing(size_t index, const Definition &d) const {
			const auto spacing = d.spacing * layouts[orders[index].layout].spacing;
			return orders[index].frontage && w.squads[index].wall_section < 0 ?
					std::max(spacing,d.radius*2) : spacing;
		}
		double formation_speed(size_t index, const Definition &d) const {
			return d.pace * layouts[orders[index].layout].speed;
		}
		bool validate_orders(const I &commands);
		bool direct_route(int64_t id, godot::Vector2 point, int64_t op);
		int64_t target_squad(size_t i, bool lost);
		void turn(size_t index, godot::Vector2 previous);
		void march(size_t index, bool decide);
		bool move_anchor(size_t index, godot::Vector2 point, double stop,
				double pace = 1.0, bool face = true);
		bool attack_order(int64_t source, int64_t target);
		void fight(size_t index, bool decide);
		bool approach(size_t i, const BattleActor &target, godot::Vector2 slot);
		int64_t focused(const BattleActor &a, int64_t squad);
		int64_t nearest(const BattleActor &a, double reach, int64_t initial);
		bool follow(size_t index, godot::Vector2 slot);
		bool walk_body(size_t index, godot::Vector2 point, double stop, double pace);
		bool assault(size_t i, bool attacking, godot::Vector2 slot);
		bool goes_in(const BattleActor &a, godot::Vector2 slot) const;
		bool night_step(const I &commands);
		void blow(const BattleActor &a, godot::Vector2 point);
		int64_t choose(const BattleActor &a, int64_t target);
		BattleActor *alive(int64_t id);
		BattleGrid bodies, anchors;
		separation::Scratch push_scratch;
		std::vector<godot::Vector2> pushes;
		double max_body_radius = 0;
		bool separate();
		void squeeze(size_t i);
		bool wall_damage(BattleKey key, int64_t amount, bool guarded = true);
	};
	F field_offer_;
	Core core_;
	// The battle before the last tick that carried orders. An order is checked before it is
	// taken, but two of one pause can still spoil each other in a way no check foresaw: that
	// must cost the player the order, not the battle.
	Core spare_;
	bool armed_ = false;
#ifdef DEBUG_ENABLED
	bool fail_next_ = false;
	bool dead_ = false;
#endif
	static constexpr size_t DISPLAY_HIGH_WATER = 65536;
	static constexpr int64_t DISPLAY_VERSION = 1;
	using DisplayEvent = std::array<int64_t, 21>;
	std::vector<DisplayEvent> messages_;
	int64_t acknowledged_ = 0, offered_ = 0;
	// The rows of the last state handed out: the next one also says what changed since.
	std::vector<double> shown_actors_, shown_squads_;
	std::vector<std::vector<double>> shown_orders_;
	int64_t shown_serial_ = 0;
	bool connected(int64_t generation) const;
	void publish_events();
	int64_t committed_commands_ = 0, event_count_ = 0, rejected_ = 0;
	int64_t lost_[2] = {0, 0};
};
} // namespace blackday
