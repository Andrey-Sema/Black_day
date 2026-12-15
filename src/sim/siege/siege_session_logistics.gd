extends RefCounted
## Expedition-only bootstrap. Buildings follow the opening four engines and
## keep their actual creation order, even when morning adds a lower catalog key.


static func configure(w: SimWorld, config: Dictionary) -> bool:
	var player := w.assault_player
	var camp := player.field_camp
	var shop := StoryFieldCamp.new(w.db, true)
	var kit := StoryAssault.KIT
	var list := w.siege.machines
	if (
		camp.spent
		or camp.offers != shop.offers
		or list.size() != kit.size() + camp.entries.size()
		or player.engine_offers.size() != kit.size()
	):
		return false
	for kind in kit:
		if player.engine_offers.get(kind) != w.db.rules.director.engine_cost.get(String(kind)):
			return false
	var powder := w.db.rules.economy.powder_shipment if camp.entries.has(&"warehouse") else 0
	if camp.powder_left != powder:
		return false
	var sites: Dictionary[StringName, Vector2] = {}
	var hp := {}
	for i in list.size():
		var m := list[i]
		if m.id != i + 1:
			return false
		if i < kit.size():
			if m.profile.id != kit[i]:
				return false
			continue
		var key := m.expedition_work
		if (
			m.profile.id != &"camp_works"
			or key not in StoryFieldCamp.BUILDINGS
			or sites.has(key)
			or camp.entries.get(key) != m
			or m.max_hp != w.db.rules.camp.building_hp
			or m.hp <= 0
			or m.hp > m.max_hp
			or not m.active()
		):
			return false
		sites[key] = m.pos
		hp[String(key)] = m.hp
	if not sites.is_empty():
		config["inherited"] = {"camp": ExpeditionPlan.write(sites), "camp_hp": hp}
	return true


## Reconstruct only the terminal camp. Field logistics do not tick here.
static func restore(world: SimWorld, r: Dictionary) -> bool:
	var states: PackedInt64Array = r.camp_hp
	var points: PackedVector2Array = r.camp_sites
	var catalog := StoryFieldCamp.BUILDINGS
	if states.size() != catalog.size() or points.size() != catalog.size():
		return false
	var camp := world.assault_player.field_camp
	for i in catalog.size():
		var kind := catalog[i]
		var hp := states[i]
		var work: SiegeMachine = camp.entries.get(kind)
		if hp < 0:
			if hp != -1 or work != null:
				return false
			continue
		if (
			hp > world.db.rules.camp.building_hp
			or not points[i].is_finite()
			or not StoryFieldCamp.zone(world).encloses(StoryFieldCamp.footprint(points[i]))
		):
			return false
		if work == null:
			camp.place_prepaid(world, kind, points[i])
			work = camp.entries[kind]
		if work.pos != points[i]:
			return false
		work.hp = hp
		if not hp:
			work.state = SiegeMachine.State.DESTROYED
	camp.powder_left = r.camp_stock
	return true
