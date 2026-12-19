extends RefCounted
## A fresh day-one courtyard in any story. Its buildings are physical targets; the
## battle's own buildings act through BattleSupplies. Sabotage tickets follow the
## incident order (SiegeIncidents.buildings), not the order the sites were built in.
const SITES := ["market", "tenement", "smithy", "infirmary", "house", "barracks", "war_school"]
const STOCK := ["barracks", "infirmary", "warehouse", "war_school"]
## Added to the ordinary defense mode in the native header (NativeDefense::YARD_MODE).
const YARD_MODE := 64
const NAMED := 4


static func first(w: SimWorld) -> bool:
	return w.commander.camp_day == 1 and not w.siege.works.buildings.is_empty()


static func campaign(state: CampaignState, w: SimWorld) -> bool:
	if state.day != 1 or state.challenge:
		return false
	if state.buildings.size() != w.siege.works.buildings.size() + 1:
		return false
	for kind: String in state.buildings:
		if state.building_count(kind) != 1 or (kind != "warehouse" and kind not in SITES):
			return false
	return state.buildings.has("warehouse")


static func fits(w: SimWorld) -> bool:
	var d := w.commander
	var p := w.supplies
	var s := w.siege
	var rows := s.works.buildings
	var kinds := PackedStringArray()
	for b in rows:
		kinds.append(b.kind)
	if (
		not first(w)
		or d.raid
		or w.front != null
		or rows.size() > SITES.size()
		or s.ring_turrets == null
		or s.powder_hp != 135
		or not p.town_forge_rules
		or "warehouse" not in p.buildings
		or p.armor not in [0, 2]
		or (p.armor and not p.smithy_working)
		or (p.smithy_working and "smithy" not in kinds)
		or s.incidents.buildings.size() > NAMED
	):
		return false
	for kind in p.buildings:
		if kind not in STOCK:
			return false
	var named := PackedStringArray()
	for kind in s.incidents.buildings:
		if kind in named or kind not in kinds:
			return false
		named.append(kind)
	var seen := PackedStringArray()
	var boxes: Array[Rect2] = []
	for b in rows:
		var rect := SiegeBuilding.footprint(b.point)
		if (
			b.kind not in SITES
			or b.kind in seen
			or b.hp <= 0
			or b.max_hp != b.hp
			or not b.point.is_finite()
			or not s.fortress.courtyard_bounds().encloses(rect)
		):
			return false
		for other in boxes:
			if rect.intersects(other):
				return false
		seen.append(b.kind)
		boxes.append(rect)
	return true


static func append_sites(w: SimWorld, out: PackedFloat64Array) -> void:
	var yard := w.siege.works.buildings
	var inc := w.siege.incidents
	var first_day := first(w)
	if first_day:
		var rules := w.db.rules.buildings
		var infirmary := Misfortune.has_building(w, "infirmary")
		out.append(w.supplies.armor)
		out.append(rules.barracks_rallies if Misfortune.has_building(w, "barracks") else 0)
		out.append(rules.infirmary_heal if infirmary else 0)
		out.append(rules.infirmary_return_percent if infirmary else 0)
		_append_rally(w, out)
	out.append(yard.size())
	if yard.is_empty():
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


static func project(w: SimWorld, p: Dictionary) -> bool:
	if not first(w):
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
		if hp[i] < 0 or hp[i] > yard[i].hp:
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
	if rows.is_empty():
		return not w.supplies.smithy_working and inc.buildings.is_empty()
	if (
		not w.supplies.smithy_working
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
			or not w.siege.fortress.courtyard_bounds().encloses(SiegeBuilding.footprint(b.point))
		):
			return false
		expected.remove_at(index)
	return expected.is_empty()
