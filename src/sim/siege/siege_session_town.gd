extends RefCounted
## Opt-in exact day-one courtyard. Legacy day-two packet and receipts are unchanged.

const ENVELOPE := -23301
const VERSION := 1
const SITES := ["market", "tenement", "smithy", "infirmary", "house", "barracks"]


static func first(w: SimWorld) -> bool:
	return w.commander.camp_day == 1 and not w.siege.works.buildings.is_empty()


static func campaign(state: CampaignState, w: SimWorld) -> bool:
	return (
		state.story_id == "raven_keep"
		and state.day == 1
		and not state.challenge
		and state.buildings.size() == 2
		and state.building_count("warehouse") == 1
		and state.building_count("market") == 1
		and not CampaignSmithy.staffed(state)
		and w.siege.works.buildings.size() == 1
	)


static func fits(w: SimWorld) -> bool:
	var d := w.commander
	var p := w.supplies
	var s := w.siege
	var rows := s.works.buildings
	if (
		not first(w)
		or d.raid
		or d.escalation
		or d.difficulty
		or d.oaths not in [0, AssaultDirector.Oath.NIGHT_RAIDS]
		or d.wave_count != 3
		or w.front != null
		or w.opening == null
		or w.opening.kind != "reserve"
		or w.squads.size() != 12
		or s.ring_turrets == null
		or s.ring_turrets.act_id != 1
		or s.powder_hp != 135
		or not p.town_forge_rules
		or p.buildings != PackedStringArray(["warehouse"])
		or p.smithy_working
		or p.armor
		or rows.size() != 1
		or s.incidents.buildings != PackedStringArray(["market"])
	):
		return false
	var b := rows[0]
	if b.kind != "market" or not b.point.is_finite() or b.hp != 160 or b.max_hp != b.hp:
		return false
	var plot := SiegeBuilding.footprint(b.point)
	return (
		s.fortress.courtyard_bounds().encloses(plot)
		and not plot.intersects(SiegeBuilding.footprint(s.powder_position))
		and not plot.intersects(SiegeBuilding.footprint(s.keep.point).grow(26.0))
	)


static func pack(w: SimWorld, kernel: Object, legacy: PackedFloat64Array) -> PackedFloat64Array:
	if not first(w):
		return legacy
	if (
		not fits(w)
		or kernel == null
		or not kernel.has_method(&"courtyard_buildings_version")
		or kernel.call(&"courtyard_buildings_version") != VERSION
	):
		return PackedFloat64Array()
	var b := w.siege.works.buildings[0]
	var half := SiegeBuilding.SIZE * 0.5
	# One typed record after the unchanged defense payload.
	var record := PackedFloat64Array(
		[half.x, half.y, 1, 1, SITES.find(b.kind), b.point.x, b.point.y, b.hp]
	)
	return (
		PackedFloat64Array([ENVELOPE, VERSION, legacy.size()])
		+ legacy
		+ PackedFloat64Array([1, record.size()])
		+ record
	)


static func project(w: SimWorld, frame: Dictionary) -> bool:
	if not first(w):
		return not frame.has("yard_hp") and not frame.has("disabled_sites")
	if (
		not frame.get("yard_hp") is PackedInt64Array
		or not frame.get("disabled_sites") is PackedInt64Array
	):
		return false
	var hp: PackedInt64Array = frame.yard_hp
	var ids: PackedInt64Array = frame.disabled_sites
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
