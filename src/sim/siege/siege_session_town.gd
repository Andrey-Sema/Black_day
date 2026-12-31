extends RefCounted
const Hard = preload("res://src/sim/siege/siege_session_hard.gd")
## A fresh day-one courtyard in any story. Its buildings are physical targets; the
## battle's own buildings act through BattleSupplies. Sabotage tickets follow the
## incident order (SiegeIncidents.buildings), not the order the sites were built in.
const SITES := [
	"market",
	"tenement",
	"smithy",
	"infirmary",
	"house",
	CourtResidences.KIND,
	"barracks",
	"war_school",
	"cathedral",
	"chapel",
	"guild",
	"school",
	"armory",
	"tiltyard",
	"mercenary_camp",
	"quarry",
]
## Battle buildings (BattleSupplies.BATTLE_BUILDINGS) the owner plays. The sanctuary's whole
## battle effect is the garrison's drill at deployment (TownDrill: resolve, undead ward); the
## guild's is the shaved ill omen, sent with the morale rules (SiegeSession.Care). The armory
## and the school stand in the yard only: their kits and drill travel with the roster, like the
## tiltyard's; the quarry and the hired companies go in work().
const STOCK := ["barracks", "infirmary", "warehouse", "war_school", "cathedral", "chapel", "guild"]
## Added to the ordinary defense mode in the native header (NativeDefense::YARD_MODE).
const YARD_MODE := 64
const NAMED := 8
# Existing yard scalar. 0–2 retain their original wire meanings. The new tag
# declares the keep bonus 1–10 and, independently, the complete forge's +2.
const KEEP_ARMOR_TAG := 32
const FULL_FORGE_BIT := 16
## Most buildings a yard projects: several of a kind (barracks) count each (MAX_YARD_SITES).
const MAX_SITES := CampaignBuildings.MAX_SITES


## A full courtyard, including a later defense after the physical magazine was lost.
## Leave an unenhanced old three-site second morning on its original packet.
## A campaign's castle with nothing built yet is a courtyard too: its owner takes every order
## and the enemy answers its defenders (before 0.36 group orders were refused there).
static func first(w: SimWorld) -> bool:
	# Validate explicit input as a full town even if its claims are malformed.
	if w.supplies != null and w.supplies.typed_storeless_town != 0:
		return true
	if w.siege.works.buildings.is_empty() and not _campaign_castle(w):
		return false
	if w.commander.camp_day == 1 or w.siege.powder_hp != 0:
		return true
	var legacy := _legacy_courtyard(w)
	if legacy:
		return w.supplies.town_forge_rules and _requires_full_yard(w)
	return no_store(w)


## The legacy three-site packet has neither total armor nor the captain's
## Rally/vest contract. Author those already supported mechanics as a full town.
## The required format is chosen before validating the facts: a false claim
## about the destroyed magazine must still meet the typed town's checks.
static func _requires_full_yard(w: SimWorld) -> bool:
	if w.supplies.armor > 0:
		return true
	for squad in w.squads:
		if (
			squad.team == 0
			and squad.def.id == &"captain"
			and squad.hero_gear in [HeroProgress.Gear.SEAL, HeroProgress.Gear.VEST]
		):
			return true
	return false


static func _campaign_castle(w: SimWorld) -> bool:
	return (
		w.siege.ring_turrets != null
		and w.supplies.town_forge_rules
		and ("warehouse" in w.supplies.buildings or no_store(w))
	)


## The lost structure is not the same as the keep's remaining reserve of powder.
static func no_store(w: SimWorld) -> bool:
	return (
		(w.commander.raid or w.commander.camp_day >= 2)
		and w.siege.powder_hp == 0
		and "warehouse" not in w.supplies.buildings
	)


static func expected_sites(state: CampaignState, kind: String) -> int:
	var count := state.building_count(kind)
	# Each rank upgrades the same site; repeatable purchases occupy separate sites.
	return mini(count, 1) if kind in CampaignState.LEVELED else count


## Story Recruit changes timing and purchases through the authored director packet.
## Admit only the Hard story contract that the owner actually implements.
static func challenge_fits(state: CampaignState, w: SimWorld) -> bool:
	# A written battle is hard by its columns alone (SceneCalendar.configure).
	if state.challenge == 0 or w.siege.scripted != null:
		return true
	if state.challenge == 1:
		return Hard.fits(w) or Hard.night(w)
	var d := w.commander
	return (
		state.challenge == -1
		and d.difficulty == AssaultDirector.Difficulty.RECRUIT
		and not d.hard
		and (d.oaths & ~AssaultDirector.Oath.NIGHT_RAIDS) == 0
	)


static func campaign(state: CampaignState, w: SimWorld) -> bool:
	var absent_store := no_store(w)
	# The count of a levelled building is its rank: a store of the second level is still one.
	if not challenge_fits(state, w):
		return SiegeRefusal.no(
			(
				"town: unsupported challenge %d (difficulty %d, oaths %d)"
				% [state.challenge, w.commander.difficulty, w.commander.oaths]
			)
		)
	if not w.supplies.typed_town_matches(state):
		return SiegeRefusal.no("town: the authored format")
	if not w.supplies.armor_matches(state):
		return SiegeRefusal.no("town: armor does not match the purchased garrison and forge")
	if expected_sites(state, "warehouse") != (0 if absent_store else 1):
		return SiegeRefusal.no("town: the powder store")
	var placed := {}
	for b in w.siege.works.buildings:
		if b.kind not in SITES:
			return SiegeRefusal.no("town: unknown building %s" % b.kind)
		placed[b.kind] = DataConvert.to_int(placed.get(b.kind, 0)) + 1
	for kind: String in state.buildings.keys():
		# The castle's upgrades raise the keep and the store is the powder; neither is a site.
		if (
			kind in CampaignBuildings.DEFAULT_PLOTS
			and expected_sites(state, kind) != DataConvert.to_int(placed.get(kind, 0))
		):
			return SiegeRefusal.no(
				(
					"town: %d of %s bought, %s stand"
					% [expected_sites(state, kind), kind, placed.get(kind)]
				)
			)
	if CourtResidences.count(state) != DataConvert.to_int(placed.get(CourtResidences.KIND, 0)):
		return SiegeRefusal.no("town: resident homes do not match the saved court")
	for kind: String in placed.keys():
		if kind != CourtResidences.KIND and not state.buildings.has(kind):
			return SiegeRefusal.no("town: %s stands but was not bought" % kind)
	return true


## This authoring fact has a single semantic meaning, not a general bypass.
static func _typed_storeless_fits(w: SimWorld) -> bool:
	return (
		w.supplies.typed_storeless_town == 0
		or (
			w.supplies.typed_storeless_town == 1
			and w.commander.camp_day == 2
			and not w.commander.raid
			and w.assault_player == null
			and no_store(w)
		)
	)


static func _staffed_gate_work_fits(w: SimWorld, kinds: PackedStringArray) -> bool:
	var p := w.supplies
	return (
		p.staffed_gate_work == 0
		or (
			p.staffed_gate_work == 1
			and p.typed_storeless_town == 0
			and not w.commander.raid
			and w.assault_player == null
			and p.town_forge_rules
			and p.smithy_working
			and "smithy" in kinds
			and "market" in kinds
		)
	)


static func _armor_fits(w: SimWorld, kinds: PackedStringArray) -> bool:
	var p := w.supplies
	if p.keep_armor == 0:
		return p.armor in [0, 2] and (not p.armor or p.smithy_working)
	var forge := p.armor - p.keep_armor
	return (
		p.keep_armor > 0
		and p.keep_armor == w.db.rules.keep.armor
		and forge in [0, 2]
		and (not forge or (p.smithy_working and "smithy" in kinds and "market" in kinds))
	)


static func armor_word(w: SimWorld) -> int:
	var p := w.supplies
	if p.keep_armor <= 0:
		return p.armor
	var forge := FULL_FORGE_BIT if p.armor - p.keep_armor == 2 else 0
	return KEEP_ARMOR_TAG | forge | p.keep_armor


static func fits(w: SimWorld) -> bool:
	var p := w.supplies
	var s := w.siege
	var rows := s.works.buildings
	var absent_store := no_store(w)
	var kinds := PackedStringArray()
	for b in rows:
		kinds.append(b.kind)
	if (
		not first(w)
		or SiegeRefusal.hit(rows.size() > MAX_SITES, "town: %d buildings" % rows.size())
		or s.ring_turrets == null
		or s.powder_hp > 135
		or (s.powder_hp == 0 and not absent_store)
		or not p.town_forge_rules
		or ("warehouse" not in p.buildings and not absent_store)
		or SiegeRefusal.hit(not _typed_storeless_fits(w), "town: invalid authored format")
		or SiegeRefusal.hit(
			not _staffed_gate_work_fits(w, kinds), "town: invalid authored staffed gate work"
		)
		or SiegeRefusal.hit(not _armor_fits(w, kinds), "town: invalid garrison or forge armor")
		or (p.smithy_working and "smithy" not in kinds)
		or s.incidents.buildings.size() > NAMED
	):
		return SiegeRefusal.no("town: store, smithy or sabotage targets")
	for kind in p.buildings:
		if kind not in STOCK:
			return SiegeRefusal.no("town: %s at work" % kind)
	var named := PackedStringArray()
	for kind in s.incidents.buildings:
		if kind in named or kind not in kinds:
			return false
		named.append(kind)
	var boxes: Array[Rect2] = []
	for b in rows:
		var rect := SiegeBuilding.footprint(b.point)
		if (
			b.kind not in SITES
			or b.hp <= 0
			or b.hp > b.max_hp
			or not b.point.is_finite()
			or not s.fortress.holds(rect)
		):
			return SiegeRefusal.no("town: %s out of place or broken at %s" % [b.kind, b.point])
		for other in boxes:
			if rect.intersects(other):
				return SiegeRefusal.no("town: %s overlaps its neighbour at %s" % [b.kind, b.point])
		boxes.append(rect)
	return true


## The town at work in the battle (native/src/battle_quarry.cpp): the quarry's crew
## (SiegeQuarry), the mercenaries (TownDrill.mercenaries_quit), who does not fear the undead
## (Tiltyard) and whose blows on engines are heavier (BowSchool.engine_damage).
static func configure_work(kernel: Object, generation: int, w: SimWorld) -> bool:
	var siege := w.siege
	var trained := PackedFloat64Array()
	var gate_work := false
	for squad in w.squads:
		gate_work = gate_work or (squad.team == 0 and squad.def.has_tag(&"sapper"))
		var hired := squad.team == 0 and squad.def.has_tag(&"mercenary")
		var drill := squad.drill if squad.team == 0 else null
		var fearless := drill != null and drill.fearless
		var engines := drill.engine_percent if drill != null else 0
		if hired or fearless or engines > 0:
			trained.append_array(PackedFloat64Array([squad.id, int(hired), int(fearless), engines]))
	# A marked town needs forge facts for sapper work even without a quarry
	# or a trained company. Do not change unmarked workless recordings.
	gate_work = (
		gate_work
		and (w.supplies.typed_storeless_town == 1 or w.supplies.staffed_gate_work == 1)
		and w.supplies.town_forge_rules
		and w.supplies.smithy_working
	)
	if siege.quarry_workers <= 0 and trained.is_empty() and not gate_work:
		return true
	var rules := w.db.rules.settlement
	var share := SiegeQuarry.PERIOD / (60.0 * SimWorld.TICK_RATE)
	var data := PackedFloat64Array(
		[
			siege.quarry_workers,
			rules.quarry_fire_ticks,
			maxi(1, roundi(rules.quarry_wall_per_minute * share)),
			maxi(1, roundi(rules.quarry_building_per_minute * share)),
			int(w.supplies.town_forge_rules and not w.supplies.smithy_working),
			w.db.rules.town.mercenary_flee_percent
		]
	)
	for site in siege.works.buildings:
		data.append(site.max_hp)
		data.append(int(w.supplies.town_forge_rules and site.kind in ["smithy", "market"]))
	data.append_array(trained)
	return DataConvert.to_bool(kernel.call(&"town_work", generation, data))


static func append_sites(w: SimWorld, out: PackedFloat64Array) -> void:
	var yard := w.siege.works.buildings
	var inc := w.siege.incidents
	var first_day := first(w)
	if first_day:
		var rules := w.db.rules.buildings
		var infirmary := Misfortune.has_building(w, "infirmary")
		out.append(armor_word(w))
		out.append(rules.barracks_rallies if Misfortune.has_building(w, "barracks") else 0)
		out.append(rules.infirmary_heal if infirmary else 0)
		out.append(rules.infirmary_return_percent if infirmary else 0)
		_append_rally(w, out)
	out.append(yard.size())
	if yard.is_empty() and not first_day:
		return
	if first_day:
		out.append(inc.buildings.size())
	out.append(SiegeBuilding.SIZE.x * 0.5)
	out.append(SiegeBuilding.SIZE.y * 0.5)
	for b in yard:
		out.append(inc.buildings.find(b.kind))
		out.append(b.point.x)
		out.append(b.point.y)
		out.append(b.hp)


## A faction front's answer to the defenders on a day with a courtyard (FactionWave):
## the doctrine's screen and brace squads (its role by difficulty and threat) and
## EnemyAdaptation.counters. Kinds go by their roster index, -1 when the roster has none:
## the owner refuses a wave that would need a missing one.
## [param counter]: the pavise's own troop row when the roster has none (counter_template);
## it goes as -2 and the row, and the owner hires it as one more kind.
static func append_answer(
	w: SimWorld, troops: Array[StringName], out: PackedFloat64Array, counter := PackedFloat64Array()
) -> void:
	var doctrine := w.front.faction
	var tactic := w.db.rules.stratagems
	var role: Array[StringName] = [
		StringName(str(doctrine["screen"])), StringName(str(doctrine["brace"]))
	]
	for kind: StringName in role + ([&"crossbowman", &"pavise", &"pikeman"] as Array[StringName]):
		var extra := kind == &"pavise" and not counter.is_empty()
		out.append(-2 if extra else troops.find(kind))
		out.append(w.db.get_unit(kind).cost_gold)
		if extra:
			out.append_array(counter)
	var level := clampi(w.commander.difficulty, 0, tactic.adapt_counters.size() - 1)
	out.append_array(
		PackedFloat64Array([tactic.adapt_ranged, tactic.adapt_riders, tactic.adapt_counters[level]])
	)


## The pavise's definition for a front whose roster has none: appended to [param defs] as one
## more template; returns its troop row (template, morale, branch, march, lucky) or empty.
static func counter_template(
	w: SimWorld, samples: SimWorld, defs: PackedFloat64Array, indexes: Dictionary
) -> PackedFloat64Array:
	var label := "pavise:1"
	var s := samples.spawn_squad(&"pavise", 1, samples.bounds.get_center(), Vector2.LEFT, 1)
	if s == null or indexes.has(label):
		return PackedFloat64Array()
	var stats := SiegeSession._definition(s, w.db)
	if stats.is_empty():
		return PackedFloat64Array()
	indexes[label] = indexes.size()
	defs.append_array(stats)
	var rules := w.siege.incidents.rules
	return PackedFloat64Array(
		[
			indexes[label],
			s.def.morale,
			EnemyCamp.BRANCHES.find(s.def.branch),
			SideStats.entry_march(w, s, w.commander.rules.march_speed),
			int(s.def.tier >= rules.find_tier)
		]
	)


## The captain's cooldown is fixed by the campaign's own progression and doctrine.
## Order packets carry only the squad id; never client-selected strength or timing.
static func _append_rally(w: SimWorld, out: PackedFloat64Array) -> void:
	var hero: SimSquad
	for squad in w.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			if hero != null:
				out.append_array(PackedFloat64Array([0, 0, 0, 0]))
				return
			hero = squad
	if hero == null:
		out.append_array(PackedFloat64Array([0, 0, 0, 0]))
		return
	var rules := w.db.rules.heroes
	var base := (
		rules.seal_cooldown_ticks
		if hero.hero_gear == HeroProgress.Gear.SEAL
		else rules.ability_cooldown_ticks
	)
	var cooldown := HeroProgress.cooldown(w.db.rules.progress, hero.hero_level, base)
	out.append_array(
		PackedFloat64Array(
			[hero.id, DoctrineDrill.cooldown(w, hero, cooldown), rules.guard_ticks, rules.reach]
		)
	)


static func project(w: SimWorld, p: Dictionary, full_yard: bool) -> bool:
	if not full_yard:
		return not p.has("yard_hp") and not p.has("disabled_sites")
	if not p.get("yard_hp") is PackedInt64Array or not p.get("disabled_sites") is PackedInt64Array:
		return false
	var hp: PackedInt64Array = p.yard_hp
	var ids: PackedInt64Array = p.disabled_sites
	var yard := w.siege.works.buildings
	var inc := w.siege.incidents
	if hp.size() != yard.size() or ids.size() < inc.sabotaged.size():
		return false
	var seen := PackedStringArray()
	for i in ids.size():
		var index := ids[i]
		if index < 0 or index >= inc.buildings.size() or inc.buildings[index] in seen:
			return false
		if i < inc.sabotaged.size() and inc.buildings[index] != inc.sabotaged[i]:
			return false
		seen.append(inc.buildings[index])
	for i in hp.size():
		if hp[i] < 0 or hp[i] > yard[i].max_hp:
			return false
	for i in hp.size():
		if yard[i].hp and not hp[i]:
			w.siege.message("%s was destroyed", [yard[i].kind.capitalize()])
		yard[i].hp = hp[i]
	for i in range(inc.sabotaged.size(), seen.size()):
		inc.sabotaged.append(seen[i])
		w.siege.message("Saboteurs! %s is out of action tomorrow", [seen[i].capitalize()])
	return true


# Forge-enabled day two: no upgraded smithy, additional named targets
# or story modifiers. Authored placement order is not the sabotage order.
static func courtyard(w: SimWorld) -> bool:
	var rows := w.siege.works.buildings
	var inc := w.siege.incidents
	if not inc.sabotaged.is_empty():
		return false
	if first(w):
		return fits(w)
	# Work admission does not select the yard projection format.
	if w.supplies.staffed_gate_work != 0:
		return SiegeRefusal.no("town: staffed gate work needs the full courtyard")
	if rows.is_empty():
		return not w.supplies.smithy_working and inc.buildings.is_empty()
	return _legacy_courtyard(w)


static func _legacy_courtyard(w: SimWorld) -> bool:
	var rows := w.siege.works.buildings
	var inc := w.siege.incidents
	if (
		inc == null
		or not w.supplies.smithy_working
		or w.commander.raid
		or w.commander.camp_day != 2
		or w.siege.powder_hp != 0
		or inc.buildings != PackedStringArray(["market", "smithy"])
		or rows.size() != 3
	):
		return false
	var expected := PackedStringArray(["house", "market", "smithy"])
	for b in rows:
		var index := expected.find(b.kind)
		if (
			index < 0
			or not b.point.is_finite()
			or b.hp <= 0
			or b.hp > b.max_hp
			or not w.siege.fortress.holds(SiegeBuilding.footprint(b.point))
		):
			return false
		expected.remove_at(index)
	return expected.is_empty()
