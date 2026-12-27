#pragma once

#include "battle_state.hpp"
#include "siege_geometry.hpp"
#include "steady_angle.hpp"

#include <algorithm>
#include <cmath>
#include <limits>

namespace blackday {

// The simulation owner supplies a validated roster in creation/id order. Never
// resolve a delayed action to a reused slot. Applied actions are not replayable.
class BattleEvents {
	friend class BattleStructures;
	friend class BattleFire;
	friend class BattleSiege;
public:
	enum Result { INVALID = -1, IGNORED = 0, APPLIED = 1, MISFIRE = 2 };
	enum Kind : uint32_t { SWING, FIRE, HIT, MISS, CHARGE, BRACED, DIED, IMPACT, TALK = 9 };
	enum Tags : uint64_t {
		SHIELD = 1, ARMORED = 2, CAVALRY = 4, INFANTRY = 8, POLEARM = 16, BRACE = 32,
		GUNPOWDER = 64, ELITE = 128, UNDEAD = 256, FLYER = 512, RANGED = 1024,
		MAGE = 2048, MAGIC_FIRE = 4096, PATRIARCH = 8192, MAGIC_FROST = 16384,
		MAGIC_CURSE = 32768, GRENADE = 65536, HUNTER = 131072, SAPPER = 262144,
		VITAL = 524288, LEADER = 1048576, FEAR = 2097152,
		FAST = 1ULL << 22, ENGINE = 1ULL << 23, SPECIALIST = 1ULL << 24,
		WILD = 1ULL << 25, SABOTEUR = 1ULL << 26, BURROWER = 1ULL << 27, DRILL = 1ULL << 28,
		CIVILIAN = 1ULL << 29
	};

	explicit BattleEvents(BattleState &state) : w(state) {}

	// Run once after bootstrap. A rejected configuration belongs to the reference
	// from the start; a failed transition after mutation instead aborts the tick.
	bool ready() const {
		if (!w.generation || !(w.rng_inc & 1) || w.supplies < -1 ||
				w.combat.crit_cap < 0 || w.combat.powder_cost < 0 ||
				w.combat.player_team < 0 || w.combat.player_team > 1 ||
				w.next_projectile_id < 1 || w.corpses.size() > 800 ||
				!ordered(w.actors) || !ordered(w.squads) || !ordered(w.sections) ||
				!ordered(w.machines) || w.combat.field_max.x <= w.combat.field_min.x ||
				w.combat.field_max.y <= w.combat.field_min.y) return false;
		for (const auto &b : w.actors) {
			auto *s = lookup(w.squads, b.squad_id);
			if (!s || s->team != b.team || b.def_id < 0 || size_t(b.def_id) >= w.definitions.size() ||
					b.hp < 0 || b.hp > b.max_hp || b.alive != (b.hp > 0) ||
					std::find(s->members.begin(), s->members.end(), b.key) == s->members.end()) return false;
		}
		for (const auto &s : w.squads) {
			for (auto key : s.members) {
				auto *b = lookup(w.actors, key.id);
				if (!b || b->key != key || b->squad_id != s.key.id) return false;
			}
		}
		return writable();
	}

	// The test mode: a mortal blow from nowhere (battle_trial.cpp).
	void fell(BattleActor &b, BattleSquad &squad) { hurt(b,squad,b.max_hp*10000,b.position,0); }

private:
	bool writable() const {
		return !w.aborted && w.mode != BattleState::Mode::PROPOSAL;
	}

	template <class T>
	static bool ordered(const std::vector<T> &items) {
		int64_t previous = -1;
		for (const auto &item : items) {
			if (!item.key.generation || item.key.id <= previous) return false;
			previous = item.key.id;
		}
		return true;
	}

	// PCG-XSH-RR 64/32. The unsigned transition wraps, just as in Godot.
	// rng_inc is the actual odd stream increment, not the seed or sequence.
	uint32_t next() { return draw(w.rng_state,w.rng_inc); }

public:
	static uint32_t draw(uint64_t &state, uint64_t inc) {
		const uint64_t old = state;
		state = old * 6364136223846793005ULL + inc;
		const uint32_t bits = uint32_t(((old >> 18) ^ old) >> 27);
		const uint32_t shift = uint32_t(old >> 59);
		return (bits >> shift) | (bits << ((0u - shift) & 31));
	}

private:
	uint32_t bounded(uint32_t bound) {
		const uint32_t threshold = (0u - bound) % bound;
		uint32_t value;
		do {
			value = next();
		} while (value < threshold);
		return value % bound;
	}

	float fraction() { return fraction(w.rng_state,w.rng_inc); }

public:
	static float fraction(uint64_t &state, uint64_t inc) {
		const uint32_t sample = draw(state,inc);
		if (!sample) return 0;
		int power = -32;
		for (uint32_t mask = 1u << 31; (sample & mask) == 0; mask >>= 1) --power;
		return std::ldexp(float(draw(state,inc) | 0x80000001u), power);
	}

private:
	bool roll(int64_t chance) { return chance > 0 && bounded(100) < chance; }

	public:
	// Godot randi_range draws nothing when its limits are equal.
	int64_t surge_wait(int64_t low, int64_t high) {
		return low + (high > low ? bounded(uint32_t(high-low+1)) : 0u);
	}
	// The caller resolves melee_possible on the current revision of the map.
	Result strike(BattleKey source, BattleKey target, bool backup, bool possible,
			const siege_shadow::Map *layout = nullptr, const std::vector<size_t> *nearby = nullptr) {
		if (!writable()) return INVALID;
		auto *a = find_actor(source);
		auto *b = find_actor(target);
		if (!a || !b || a->team == b->team) return INVALID;
		if (!possible || !a->alive || !b->alive) return IGNORED;
		auto &as = *squad(*a);
		auto &bs = *squad(*b);
		const auto &ad = def(*a);
		const auto &bd = def(*b);
		between(SWING, *a, *b);
		if (backup) {
			const int64_t damage = positive(ad.melee_damage - b->armor);
			engage(*a, as);
			engage(*b, bs);
			between(HIT, *a, *b, damage);
			hurt(*b, bs, damage, a->position, a->team == 0 ? as.drill.kill_gold : 0);
			return APPLIED;
		}
		if (braced(*a, ad) && charge(*b, bd) >= 0.3) {
			b->run_ticks = 0;
			counter(*a, *b);
			return APPLIED;
		}
		const double rush = charge(*a, ad);
		int64_t chance = ad.crit_chance;
		if (chance > 0) {
			if (b->engaged_ticks > 0 && b->target_id >= 0 && b->target_id != a->key.id) {
				chance += w.combat.crit_busy;
			}
			chance += as.drill.crit;
		}
		const bool crit = rush < 0.3 && roll(situation(chance, a->position, *b, bs));
		int64_t damage = base_damage(ad, *b, crit) + as.hero_bonus;
		damage = damage * (100 + as.spirit.command) / 100;
		damage = positive(damage * (100 + as.drill.damage_percent) / 100 + as.drill.flat_damage);
		if (a->cursed_until > w.tick) damage = positive(damage * 3 / 4);
		if ((bd.tags & CAVALRY) && (ad.tags & INFANTRY) && !(ad.tags & POLEARM)) {
			damage = positive(rounded(double(damage) * w.combat.mounted_guard_factor));
		}
		damage = ward(ad, bs, damage);
		if (rush >= 0.3) {
			a->run_ticks = 0;
			if (braced(*b, bd)) {
				counter(*b, *a);
				return APPLIED;
			}
			// A champion sidesteps the lance: normal hit, same charge event,
			// shock and run counter reset (Combat.melee_attack).
			if (bs.spirit.role != BattleSpirit::CAPTAIN)
				damage = rounded(double(damage) * (1.0 + ad.charge_bonus * rush));
			if ((ad.tags & CAVALRY) && as.officer_charge && !as.officer_charge_used) {
				damage = rounded(double(damage) * (1.0 + double(as.officer_charge) / 100.0));
				as.officer_charge_used = true;
			}
			between(CHARGE, *a, *b, damage);
			shock(bs, w.combat.charge_shock_cap, w.combat.charge_shock);
		}
		engage(*a, as);
		engage(*b, bs);
		between(HIT, *a, *b, damage).critical = crit;
		if (crit) shock(bs, w.combat.crit_shock_cap, w.combat.crit_shock);
		hurt(*b, bs, damage, a->position, 0);
		if (layout && nearby && as.spirit.role == BattleSpirit::CAPTAIN && swept(*a) && w.combat.hero_cleave)
			sweep(*a,*b,damage,*layout,*nearby);
		return APPLIED;
	}

	// Unit fire and the defence of a wall against an engine charge the same stock.
	bool pay_shot(const BattleActor &a) {
		if (a.team != w.combat.player_team || !(def(a).tags & GUNPOWDER)) return true;
		const int64_t cost = w.combat.powder_cost;
		if (w.supplies >= 0 && w.supplies < cost) return false;
		if (!roll(squad(a)->drill.powder_save) && w.supplies >= 0) {
			w.supplies -= cost;
			w.powder_spent += cost;
		}
		return true;
	}

	// One powder decision, then N independent launches in storage order.
	// Gate/line/firearm readiness is checked before consuming any random value.
	Result fire(BattleKey source, BattleKey target, bool clear) {
		if (!writable()) return INVALID;
		auto *a = find_actor(source);
		auto *b = find_actor(target);
		if (!a || !b || a->team == b->team) return INVALID;
		const auto tags = def(*a).tags;
		const int64_t count = !(tags & MAGE) ? 1 : (tags & PATRIARCH) ? w.combat.patriarch_volley :
				(squad(*a)->surge_until > w.tick ? w.combat.surge_shots : 1);
		if (count <= 0 || count > 1024 ||
				w.next_projectile_id > std::numeric_limits<int64_t>::max() - count) return INVALID;
		const auto &d = def(*a);
		auto &formation = *squad(*a);
		const auto &drill = formation.drill;
		if (d.speed <= 0 || d.reach + double(drill.extra_reach) <= 0 || d.projectile == 0) return INVALID;
		if (!a->alive || !b->alive || !clear) return IGNORED;
		// Rain consumes one combat draw only for a clear bullet shot,
		// before payment. A wet lock is not a shortage of ammunition.
		if (d.projectile == 3 && w.combat.rain_misfire > 0 &&
				fraction() < w.combat.rain_misfire) return MISFIRE;
		if (!pay_shot(*a)) return IGNORED;
		for (int64_t i = 0; i < count; ++i) {
			if (formation.officer_aim && !formation.officer_aim_used) {
				auto aim = drill;
				aim.aim_percent = std::min<int64_t>(100, aim.aim_percent + formation.officer_aim);
				launch(*a, *b, d, aim);
				formation.officer_aim_used = true;
			} else launch(*a, *b, d, drill);
		}
		return APPLIED;
	}

	// Siege corners shoot from unregistered windows. A private source must
	// never claim a world id, squad drill, cooldown, powder or a target slot.
	Result window_shot(const BattleActor &a, const BattleActor &b, const godot::Rect2 *court = nullptr) {
		if (!writable() || a.key.id != -1 || a.team != 0 || a.def_id < 0 ||
				size_t(a.def_id) >= w.definitions.size() || a.z <= 0 || !b.alive || b.team != 1 ||
				w.next_projectile_id == std::numeric_limits<int64_t>::max()) return INVALID;
		const auto &d = def(a);
		if (d.projectile != 1 || d.speed <= 0 || d.reach <= 0) return INVALID;
		launch(a, b, d, BattleDrill{}, court);
		return APPLIED;
	}

	// Query returns a reference to the owner's stable scratch in grid order, spanning
	// both direct hits and splash. The first invalid reply poisons the whole tick.
	template <class Query>
	Result resolve(const siege_shadow::Map *map, bool army_balance, double max_radius, Query query) {
		if (!writable() || (w.combat.siege && (!map || map->front.empty()))) return INVALID;
		auto clear = [&](godot::Vector2 a, godot::Vector2 b) {
			if (!map || !army_balance) return true;
			return !map->shot_blocked(a, b);
		};
		auto splash_clear = [&](godot::Vector2 a, godot::Vector2 b, double z) {
			return !map || !map->blocked(a, b, z);
		};
		size_t write = 0;
		for (size_t read = 0; read < w.projectiles.size(); ++read) {
			const auto &p = w.projectiles[read];
			if (p.key.generation != w.generation || p.arrive_tick <= p.launch_tick ||
					p.def_id < 0 || size_t(p.def_id) >= w.definitions.size()) {
				w.aborted = true;
				return INVALID;
			}
			godot::Vector2 point;
			if (map && blocked(p, *map, army_balance, point)) {
				miss(p, point);
			} else if (p.arrive_tick == w.tick) {
				double reach = max_radius + 4;
				const auto tags = w.definitions[p.def_id].tags;
				if (tags & GRENADE) reach = std::max(reach, w.combat.grenade_radius);
				else if (tags & MAGIC_FIRE) reach = std::max(reach, w.combat.fire_radius);
				else if (tags & MAGE) reach = std::max(reach, w.combat.mage_radius);
				if (impact(p, query(p.target, reach), clear, splash_clear) != APPLIED) {
					w.aborted = true;
					return INVALID;
				}
			} else if (p.arrive_tick > w.tick) {
				if (write != read) w.projectiles[write] = p;
				++write;
			}
		}
		w.projectiles.resize(write);
		return APPLIED;
	}

private:
	bool blocked(const BattleProjectile &p, const siege_shadow::Map &map, bool army_balance,
			godot::Vector2 &point) const;

	// Called in active order. The owner queries its current spatial index after
	// previous damage. A projectile outlives its shooter and must not look it up.
	template <class Candidates, class LineClear, class SplashClear>
	Result impact(const BattleProjectile &p, const Candidates &nearby, LineClear clear,
			SplashClear splash_clear) {
		if (!writable() || p.key.generation != w.generation || p.arrive_tick != w.tick ||
				p.def_id < 0 || size_t(p.def_id) >= w.definitions.size()) return INVALID;
		const auto &d = w.definitions[p.def_id];
		BattleActor *best = nullptr;
		double distance = std::numeric_limits<double>::infinity();
		for (auto index : nearby) {
			if (size_t(index) >= w.actors.size()) return INVALID;
			auto &b = w.actors[index];
			if (b.team == p.team || !b.alive || b.z != p.target_height) continue;
			const double gap = length(b.position - p.target);
			if (gap > b.radius + 4.0) continue;
			if (p.origin_height == 0 && b.z == 0 && !(d.tags & FLYER) &&
					!(def(b).tags & FLYER) && !clear(p.target, b.position)) continue;
			if (gap < distance || (gap == distance && best && b.key.id < best->key.id)) {
				best = &b;
				distance = gap;
			}
		}
		if (!best) {
			miss(p, p.target);
			effects(p, nullptr, nearby, splash_clear);
			return APPLIED;
		}
		auto &b = *best;
		auto &bs = *squad(b);
		const auto &bd = def(b);
		const bool crit = roll(situation(p.crit_aim, p.origin, b, bs));
		int64_t damage = base_damage(d, b, crit);
		double cover = 1.0;
		if (w.combat.morale && (bd.tags & SHIELD) && dot(bs.facing, p.origin - b.position) > 0) {
			cover = w.combat.shield_projectile_factor;
		}
		if (p.kind == 1 && (bd.tags & (ARMORED | SHIELD))) {
			cover = std::min(cover, w.combat.arrow_ward_factor);
		}
		if (cover < 1) {
			const double exact = double(damage) * cover;
			const double whole = std::floor(exact);
			damage = positive(int64_t(whole) + (fraction() < exact - whole));
		}
		if (bd.tags & CAVALRY) damage = positive(rounded(double(damage) * w.combat.cavalry_missile_factor));
		if (bs.projectile_damage_factor < 1) {
			damage = positive(rounded(double(damage) * bs.projectile_damage_factor));
		}
		damage = positive(damage * (100 + p.drill_percent) / 100 + p.drill_flat);
		if (p.school_shot_percent > 0) damage = rounded(double(damage * (100 + p.school_shot_percent)) / 100.0);
		if ((d.tags & MAGE) && warded(b)) damage = positive(rounded(double(damage) * w.combat.ward_damage_factor));
		damage = ward(d, bs, damage);
		auto &e = from_shot(HIT, p, b.position);
		e.target = b.key;
		e.target_z = b.z;
		e.amount = damage;
		e.critical = crit;
		if (crit) shock(bs, w.combat.crit_shock_cap, w.combat.crit_shock);
		hurt(b, bs, damage, p.origin, p.school_kill_gold);
		effects(p, &b, nearby, splash_clear);
		return APPLIED;
	}

	Result miss(const BattleProjectile &p, godot::Vector2 at) {
		if (!writable() || p.key.generation != w.generation) return INVALID;
		from_shot(MISS, p, at);
		return APPLIED;
	}

private:
	using Vec = godot::Vector2;
	BattleState &w;

	template <typename T>
	static T *lookup(std::vector<T> &table, int64_t id) {
		const auto i = std::lower_bound(table.begin(), table.end(), id,
				[](const T &item, int64_t value) { return item.key.id < value; });
		return i == table.end() || i->key.id != id ? nullptr : &*i;
	}

	BattleSquad *squad(const BattleActor &b) { return lookup(w.squads, b.squad_id); }
	const BattleDefinition &def(const BattleActor &b) const { return w.definitions[b.def_id]; }

	BattleActor *find_actor(BattleKey key) {
		auto *b = lookup(w.actors, key.id);
		if (!b || b->key != key || b->def_id < 0 || size_t(b->def_id) >= w.definitions.size() ||
				!squad(*b)) return nullptr;
		return b;
	}

	static int64_t rounded(double n) { return int64_t(std::round(n)); }
	static int64_t positive(int64_t n) { return std::max<int64_t>(1, n); }
	static double dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y; }
	static double length(Vec v) { return std::sqrt(v.x * v.x + v.y * v.y); }
	static bool braced(const BattleActor &a, const BattleDefinition &d) {
		return (d.tags & BRACE) && a.still_ticks >= 15;
	}
	static double charge(const BattleActor &a, const BattleDefinition &d) {
		return d.charge_bonus > 0 ? std::clamp(double(a.run_ticks) / 20.0, 0.0, 1.0) : 0.0;
	}

	static void shock(BattleSquad &s, int64_t cap, int64_t amount) {
		if (s.shock < cap) s.shock = std::min(cap, s.shock + amount);
	}

	void engage(BattleActor &b, BattleSquad &s) const {
		if (!b.engaged_ticks) {
			s.settled = false;
			if (s.contact_until < w.tick) s.think_now = true;
			s.contact_until = w.tick + 60;
		}
		b.engaged_ticks = 20;
	}

	BattleEvent &event(Kind kind) {
		auto &e = w.events.emplace_back();
		e.tick = w.tick;
		e.sequence = w.events.size() - 1;
		e.kind = kind;
		return e;
	}

	BattleEvent &between(Kind kind, const BattleActor &a, const BattleActor &b, int64_t damage = 0) {
		auto &e = event(kind);
		e.source = a.key;
		e.target = b.key;
		e.origin = a.position;
		e.position = b.position;
		e.source_z = a.z;
		e.target_z = b.z;
		e.source_team = a.team;
		e.projectile_kind = def(a).projectile;
		e.amount = damage;
		return e;
	}

	BattleEvent &from_shot(Kind kind, const BattleProjectile &p, Vec at) {
		auto &e = event(kind);
		e.ranged = true;
		e.source = p.source;
		e.source_team = p.team;
		e.origin = p.origin;
		e.position = at;
		return e;
	}

	void counter(BattleActor &a, BattleActor &b) {
		const int64_t damage = base_damage(def(a), b, false) * 2;
		between(BRACED, a, b, damage);
		engage(a, *squad(a));
		engage(b, *squad(b));
		hurt(b, *squad(b), damage, a.position, 0);
	}

	int64_t situation(int64_t chance, Vec from, const BattleActor &b, const BattleSquad &bs) const {
		if (chance <= 0) return 0;
		const auto &rules = w.combat;
		const uint64_t tags = def(b).tags;
		const Vec delta = from - b.position;
		const float dist = float(length(delta));
		const double side = (bs.facing.x == 0 && bs.facing.y == 0) ? 1 :
				(dist ? dot(bs.facing, delta / dist) : 0);
		if (side > 0.25) {
			if (tags & SHIELD) return 0;
		} else {
			chance += side < -0.5 ? rules.crit_rear : rules.crit_flank;
		}
		if (b.withdrawing || bs.routed) chance += rules.crit_broken;
		chance -= rounded(double(b.armor) * rules.crit_armor_guard);
		if (tags & (ELITE | LEADER)) chance -= rules.crit_elite_guard;
		return std::clamp<int64_t>(chance, 0, rules.crit_cap);
	}

	int64_t base_damage(const BattleDefinition &d, const BattleActor &b, bool crit) const {
		double mult = 1.0;
		for (const auto &bonus : d.bonus_vs) {
			if (def(b).tags & bonus.mask) mult = std::max(mult, bonus.factor);
		}
		double pierce = d.pierce;
		if (crit && w.combat.crit_armor_ignore > 0) {
			pierce = 1.0 - (1.0 - pierce) * (1.0 - w.combat.crit_armor_ignore);
		}
		const double raw = double(d.damage) * mult * (crit ? d.crit_mult : 1.0);
		return positive(rounded(raw - double(b.armor) * (1.0 - pierce)));
	}

	static int64_t ward(const BattleDefinition &d, const BattleSquad &bs, int64_t damage) {
		if (!(d.tags & UNDEAD)) return damage;
		return positive(damage * (100 - bs.drill.undead_ward) / 100);
	}

	int64_t swept(const BattleActor &a) const {
		return w.combat.hero_targets + (a.team == w.combat.player_team ? w.combat.hero_targets_taught : 0);
	}

	// Champion.cleave is a stable tie-break by gap then actor id. Additional
	// hits don't trigger charge, contact, another critical or another sweep.
	void sweep(const BattleActor &a, const BattleActor &b, int64_t damage,
			const siege_shadow::Map &layout, const std::vector<size_t> &nearby) {
		const auto &r = w.combat;
		std::vector<std::pair<double,size_t>> order;
		for (auto index : nearby) {
			const auto &other = w.actors[index];
			if (other.key == b.key || !other.alive || other.team == a.team || other.z != a.z) continue;
			const double gap = double(other.position.distance_to(b.position)) - other.radius;
			if (gap > r.hero_reach + b.radius || layout.blocked(a.position, other.position, a.z)) continue;
			const auto entry = std::make_pair(gap,index);
			order.insert(std::lower_bound(order.begin(),order.end(),entry),entry);
			if (order.size() > size_t(swept(a))) order.pop_back();
		}
		const auto share = positive(damage * r.hero_cleave / 100);
		for (const auto &entry : order) {
			auto &other = w.actors[entry.second];
			between(HIT,a,other,share);
			hurt(other,w.squads[size_t(other.squad_id - 1)],share,a.position,0);
		}
	}

	void hurt(BattleActor &b, BattleSquad &bs, int64_t amount, Vec from, int64_t bounty) {
		if (!b.alive) return;
		const auto &rules = w.combat;
		if (rules.guarded && b.team == rules.player_team) return;
		if (b.team == rules.player_team && rules.rewards) amount = positive(amount - rules.supply_armor);
		if (bs.carried_engine >= 0) {
			const auto armored = positive(amount-rules.bearer_armor);
			amount = positive(rounded(double(armored)*100.0/(100.0+rules.bearer_health)));
		}
		if (bs.guard_until > w.tick) amount = positive(rounded(double(amount) * rules.guard_damage_factor));
		if (bs.hero_vest_armor) amount = positive(amount - bs.hero_vest_armor);
		amount = positive(amount * 100 / std::max<int64_t>(10, 100 + bs.drill.guard_percent) - bs.drill.armor);
		if (bs.spirit.role == BattleSpirit::CAPTAIN) amount = positive(amount * rules.hero_ward / 100);
		if (w.pressure.enabled && b.team == 1 && !(def(b).tags & FLYER) && b.z == 0 &&
				b.position.x > w.pressure.front && amount > 0 && amount < b.hp &&
				b.position.distance_squared_to(from) >= 144*144)
			w.pressure.observe(b,amount,w.tick);
		b.hp = std::max<int64_t>(0, b.hp - amount);
		if (b.hp) return;
		b.alive = false;
		// A persistent player officer leaves the field wounded. No death event,
		// corpse, kill payment or unit loss is created for that officer.
		if (b.campaign_officer) return;
		if (rules.rewards && b.team == 1 - rules.player_team) {
			++w.kills;
			w.bounty += def(b).bounty;
			w.crystals = std::min(rules.crystal_cap, w.crystals + def(b).crystals);
			w.shooter_gold += bounty;
		}
		// Combat.apply_damage calls lucky_find in death order, not at
		// compact time. A dead premium troop can consume combat dice
		// before the next damage in the very same salvo.
		auto &find = w.find;
		if (b.team == 1 && find.chance && def(b).lucky && w.tick >= find.ready &&
				surge_wait(0,9999) < find.chance) {
			const auto gold = std::min(find.cap-find.amount,surge_wait(find.low,find.high));
			if (gold > 0) {
				find.amount += gold;
				find.ready = w.tick + find.cooldown;
			}
		}
		auto &e = event(DIED);
		e.source_team = b.team;
		e.target = b.key;
		e.origin = from;
		e.position = b.position;
		if (w.corpses.size() >= 800) w.corpses.erase(w.corpses.begin());
		w.corpses.push_back({b.position, b.def_id, b.team, w.tick});
	}

	bool warded(const BattleActor &b) const {
		if (def(b).tags & HUNTER) return true;
		if (b.team == 0) {
			for (const auto &trap : w.traps) {
				const Vec delta = trap.position - b.position;
				if (trap.mode == BattleTrap::WARD && trap.hp > 0 &&
						dot(delta, delta) <= trap.reach * trap.reach) return true;
			}
		}
		for (const auto &s : w.squads) {
			if (!s.hunter || s.routed || s.team != b.team) continue;
			const Vec delta = s.anchor - b.position;
			if (dot(delta, delta) <= w.combat.ward_range * w.combat.ward_range) return true;
		}
		return false;
	}

	void slow(BattleActor &b, double factor, int64_t ticks) {
		b.slow_factor = b.slow_until <= w.tick ? factor : std::min(factor, b.slow_factor);
		b.slow_until = std::max(b.slow_until, w.tick + ticks);
	}

	template <class Candidates, class SplashClear>
	void effects(const BattleProjectile &p, BattleActor *victim, const Candidates &nearby,
			SplashClear clear) {
		const auto tags = w.definitions[p.def_id].tags;
		if (!(tags & (MAGE | MAGIC_FIRE | GRENADE))) return;
		const auto &r = w.combat;
		const double radius = (tags & GRENADE) ? r.grenade_radius :
				((tags & MAGIC_FIRE) ? r.fire_radius : r.mage_radius);
		for (auto index : nearby) {
			auto &b = w.actors[index];
			if (&b == victim || b.team == p.team || b.z != p.target_height || !b.alive) continue;
			const Vec delta = b.position - p.target;
			if (dot(delta, delta) > radius * radius || !clear(p.target, b.position, b.z)) continue;
			int64_t value = r.grenade_damage;
			if (tags & MAGIC_FIRE) {
				value = warded(b) ? r.fire_warded : r.fire_damage;
				if (tags & PATRIARCH) value = positive(rounded(double(value * r.patriarch_splash_percent) / 100.0));
			} else if (!(tags & GRENADE)) {
				value = warded(b) ? r.mage_warded : r.mage_damage;
			}
			if (p.school_shot_percent > 0) value = rounded(double(value * (100 + p.school_shot_percent)) / 100.0);
			hurt(b, *squad(b), value, p.target, p.school_kill_gold);
		}
		if (tags & GRENADE) {
			auto &e = event(IMPACT);
			e.position = p.target;
			e.target_z = p.target_height;
		}
		if (!victim || !victim->alive || !(tags & MAGE) || warded(*victim)) return;
		auto &b = *victim;
		if (tags & MAGIC_FROST) slow(b, r.frost_slow, r.frost_ticks);
		if ((tags & MAGIC_CURSE) && !(def(b).tags & UNDEAD)) {
			b.cursed_until = w.tick + r.curse_ticks;
			auto &bs = *squad(b);
			bs.shock = std::min(r.curse_shock_cap, bs.shock + r.curse_shock);
		}
	}

	void launch(const BattleActor &a, const BattleActor &b, const BattleDefinition &d,
			const BattleDrill &drill, const godot::Rect2 *court = nullptr) {
		Vec aim = b.position;
		if (w.combat.aim_lead) {
			for (int i = 0; i < 2; ++i) {
				aim = b.position + b.velocity * float(length(a.position - aim) / d.speed);
			}
		}
		const double distance = length(a.position - aim);
		const double reach = d.reach + double(drill.extra_reach);
		const double share = std::clamp(distance / reach, 0.2, 1.2);
		const double spread = d.spread * double(100 - drill.aim_percent) / 100.0;
		double error = spread * share * std::sqrt(double(fraction()));
		if (w.tick < w.combat.smoke_until &&
				w.combat.smoke.distance_squared_to(b.position) <= w.combat.smoke_radius*w.combat.smoke_radius)
			error += w.combat.smoke_spread;
		const float angle = float(double(fraction()) * 6.28318530717958647692);
		aim += steady::direction(angle) * float(error);
		if (w.combat.siege && a.team == 0) {
			int64_t chance = w.combat.miss_percent * 100;
			if (dot(b.velocity, b.velocity) > 64) chance = chance * w.combat.moving_miss_percent / 100;
			if (bounded(10000) < chance) {
				const float offset = float(double(fraction()) * 6.28318530717958647692);
				aim += steady::direction(offset) * float(w.combat.miss_scatter);
			}
		}
		// UnitDef.Projectile.ARROW only: drift is applied after miss scatter
		// and before bounds and friendly courtyard checks. No new RNG draw.
		if (d.projectile == 1 && w.combat.wind_share > 0)
			aim.y = float(aim.y + std::min(w.combat.wind_max, distance * w.combat.wind_share));
		aim.x = std::clamp(aim.x, w.combat.field_min.x, w.combat.field_max.x);
		aim.y = std::clamp(aim.y, w.combat.field_min.y, w.combat.field_max.y);
		// Turret shots consume their normal RNG draws but may never stray into the courtyard.
		if (court && (court->has_point(aim) || siege_shadow::Map::entry(*court, a.position, aim) >= 0)) {
			aim = b.position;
		}
		const double flight = length(a.position - aim);
		auto &p = w.projectiles.emplace_back();
		p.key = {w.next_projectile_id++, w.generation};
		p.source = a.key;
		p.origin = a.position;
		p.target = aim;
		p.team = a.team;
		p.def_id = a.def_id;
		p.kind = d.projectile;
		p.launch_tick = w.tick;
		p.arrive_tick = w.tick + positive(int64_t(std::ceil(flight / d.speed * 20)));
		p.origin_height = a.z;
		p.target_height = b.z;
		p.arc_height = flight * (p.kind == 1 ? 0.3 : (p.kind == 2 ? 0.1 : 0.0));
		if (d.crit_chance > 0) {
			p.crit_aim = d.crit_chance;
			if (a.still_ticks >= w.combat.crit_aim_ticks) p.crit_aim += w.combat.crit_aimed;
			if (distance > reach * w.combat.crit_far_share) p.crit_aim /= 2;
		}
		p.crit_aim += drill.crit + drill.school_crit;
		p.drill_percent = drill.damage_percent;
		p.drill_flat = drill.flat_damage;
		p.school_shot_percent = drill.shot_percent;
		if (a.team == 0) p.school_kill_gold = drill.kill_gold;
		between(FIRE, a, b).ranged = true;
	}
};

} // namespace blackday
