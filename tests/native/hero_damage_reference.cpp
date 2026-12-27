// Isolated combat ordering oracle: consume DAMAGE rows from hero_damage_reference.gd.
// Current native schema has no per-hero vest term. Compare control rows exactly,
// and report divergence from the independently measured paid-vest GD rows.
// Two deliberate counterfactual mappings expose why reusing existing armor fields
// is unsafe. They are not claims about the production implementation.
#include "battle_events.hpp"

#include <iostream>
#include <sstream>
#include <string>

namespace {
using namespace blackday;
enum class Mapping { Current, TemplateArmor, DrillArmor };
struct Row {
	std::string fixture, scope;
	int vest = 0, raw = 0, supply = 0, drill_guard = 0, drill_armor = 0, guarded = 0;
	double guard_factor = 1;
	int champion_ward = 0, expected = 0;
};

int damage(const Row &r, Mapping map) {
	BattleState world;
	world.mode = BattleState::Mode::SHADOW;
	world.generation = 1;
	world.tick = 0;
	world.combat.rewards = true;
	world.combat.supply_armor = r.supply;
	world.combat.guard_damage_factor = r.guard_factor;
	world.combat.hero_ward = r.champion_ward;
	world.definitions.resize(2);
	world.definitions[1].melee_damage = r.raw;
	world.actors.resize(2);
	world.squads.resize(2);
	for (int i = 0; i < 2; ++i) {
		auto &body = world.actors[i];
		auto &squad = world.squads[i];
		body.key = squad.key = {i + 1, 1};
		body.squad_id = squad.key.id;
		body.team = squad.team = i;
		body.def_id = i;
		body.hp = body.max_hp = 1000;
		body.alive = true;
		squad.members.push_back(body.key);
	}
	auto &hero = world.squads[0];
	hero.spirit.role = BattleSpirit::CAPTAIN;
	hero.guard_until = r.guarded;
	hero.drill.guard_percent = r.drill_guard;
	hero.drill.armor = r.drill_armor;
	// This isolated backup hit takes raw as an already computed damage amount.
	// Armor here is zero by design unless demonstrating the incorrect mapping.
	#ifdef HERO_VEST_FIELD
	if (r.vest && map == Mapping::Current) hero.HERO_VEST_FIELD = 4;
#endif
	if (r.vest && map == Mapping::TemplateArmor) world.actors[0].armor = 4;
	if (r.vest && map == Mapping::DrillArmor) hero.drill.armor += 4;
	BattleEvents combat(world);
	if (combat.strike(world.actors[1].key, world.actors[0].key, true, true) != BattleEvents::APPLIED)
		return -1;
	return int(1000 - world.actors[0].hp);
}
} // namespace

int main() {
	std::string line, prefix;
	int controls = 0, vests = 0, missing = 0, template_mismatch = 0, drill_mismatch = 0;
	while (std::getline(std::cin, line)) {
		std::istringstream input(line);
		input >> prefix;
		if (prefix != "DAMAGE") continue;
		Row r;
		if (!(input >> r.fixture >> r.scope >> r.vest >> r.raw >> r.supply >> r.drill_guard >>
				r.drill_armor >> r.guarded >> r.guard_factor >> r.champion_ward >> r.expected)) {
			std::cerr << "malformed input: " << line << '\n';
			return 1;
		}
		const auto current = damage(r, Mapping::Current);
		if (current < 0) return 1;
		if (!r.vest) {
			++controls;
			if (current != r.expected) {
				std::cerr << "control mismatch: " << line << " actual " << current << '\n';
				return 1;
			}
			continue;
		}
		++vests;
		missing += current != r.expected;
		template_mismatch += damage(r, Mapping::TemplateArmor) != r.expected;
		drill_mismatch += damage(r, Mapping::DrillArmor) != r.expected;
	}
	// A later implementation may explicitly name its *production* per-squad
	// vest field at compile time. In that mode every paid vest reference must match.
#ifdef HERO_VEST_FIELD
	const bool vest_ok = missing == 0;
#else
	const bool vest_ok = missing > 0;
#endif
	if (!controls || !vests || !vest_ok || !template_mismatch || !drill_mismatch) {
		std::cerr << "oracle input failed to exercise current or incorrect mappings\n";
		return 1;
	}
	std::cout << controls << " native baseline hits matched; " << vests
		<< " measured vest references; current tested mapping differs at " << missing
		<< ", template armor hypothetical differs at " << template_mismatch
		<< ", drill armor hypothetical differs at " << drill_mismatch << '\n';
}
