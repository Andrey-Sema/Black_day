extends RefCounted
## One-way import of modern, fresh expedition fronts. No data from a running battle,
## incomplete save, inherited building or pre-issued machine order is approximated.


static func configuration(w: SimWorld) -> Dictionary:
	if (
		w == null
		or w.tick != 0
		or not w.attacker_controlled
		or w.commander != null
		or w.siege == null
		or w.assault_player == null
		or w.supplies == null
		or w.morale == null
		or w.front != null
		or w.water != null
		or not w.army_balance
		or not w.siege_tuning
		or not w.castle_balance
		or not w.corpses.is_empty()
		or not w.projectiles.active.is_empty()
		or w.bounds != w.db.siege.march_field()
	):
		return {}
	var e := w.assault_player
	if (
		e.director == null
		or e.field_camp == null
		or e.garrison_response == null
		or not e.prioritize_keep
		or not e.hired.is_empty()
		or e.engine_purchases != 0
		or e.spent != 0
		or not _fresh_stock(w.supplies)
		or not _fresh_works(w.siege)
	):
		return {}
	for squad in w.squads:
		var aggressive := e.director.patrols.has(squad.id)
		var stance := SimSquad.Stance.AGGRESSIVE if aggressive else SimSquad.Stance.HOLD_GROUND
		if squad.stance != stance:
			return {}
	# The saved catalog is sparse from C++'s perspective. Keep original slots.
	var quotes: Array[StringName] = []
	for kind: StringName in e.offers:
		if kind in SiegeSession.ADMITTED and StoryAssault.eligible(w.db.get_unit(kind)):
			quotes.append(kind)
	var config := {
		"gold": e.gold_left(),
		"room": e.room_left(),
		"offers": quotes,
		"defender_powder": e.defender_powder
	}
	if not preload("res://src/sim/siege/siege_session_logistics.gd").configure(w, config):
		return {}
	if not e.director.patrols.is_empty():
		config["patrols"] = e.director.patrols
		config["policy"] = e.director.policy
	return {"ring": true, "morale": true, "powder": w.supplies.powder, "expedition": config}


static func _fresh_stock(s: BattleSupplies) -> bool:
	return (
		s.armor == 0
		and s.powder_spent == 0
		and not s.warehouse_lost
		and not s.hungry
		and s.buildings.is_empty()
		and s.books.is_empty()
		and s.kills == 0
		and s.bounty == 0
		and s.crystals == 0
		and s.shooter_gold == 0
	)


static func _fresh_works(s: SiegeBattle) -> bool:
	if (
		s.phase != SiegeBattle.Phase.ASSAULT
		or s.winner != SimWorld.NO_WINNER
		or s.fortress.ring == null
		or s.fortress.west_field
		or s.corners != null
		or not s.shots.is_empty()
		or not s.tasks.is_empty()
		or s.machines.size() < StoryAssault.KIT.size()
	):
		return false
	for m in s.machines:
		if (
			m.state != SiegeMachine.State.APPROACH
			or m.player_ordered
			or m.ready_at != 0
			or m.shots != 0
			or m.heat_until != 0
			or (m.profile.id not in StoryAssault.KIT and m.profile.id != &"camp_works")
		):
			return false
	for t: SiegeTower in s.towers.values():
		if t.ready_at != 0 or t.struck_until != 0 or t.heat_until != 0 or t.sabotaged_until != 0:
			return false
	for trap: SiegeTrap in s.traps.values():
		if trap.ready_at != 0 or trap.spent or trap.heat_until != 0:
			return false
	return true


static func encode_camp(
	world: SimWorld, config: Dictionary, packet: PackedFloat64Array, player: StoryAssault
) -> PackedFloat64Array:
	var rules := world.db.rules.camp
	var policy: Variant = config.get("policy", ExpeditionDirector.Plan.RAID)
	if (
		not policy is int
		or policy < ExpeditionDirector.Plan.RAID
		or policy >= ExpeditionDirector.COUNT
	):
		return PackedFloat64Array()
	var preferred := ExpeditionDirector.TARGETS[(policy as int) - ExpeditionDirector.Plan.RAID]
	var stock: Variant = config.get("defender_powder", 0)
	if not stock is int or stock < 0 or stock > 1000000:
		return PackedFloat64Array()
	packet.append(stock as int)
	var shop := StoryFieldCamp.new(world.db, true)
	for kind in StoryFieldCamp.BUILDINGS:
		packet.append(shop.offers[kind])
	packet.append_array(
		PackedFloat64Array(
			[
				StoryFieldCamp.SIZE.x,
				StoryFieldCamp.SIZE.y,
				FieldWorks.DETOUR_MARGIN,
				rules.building_hp,
				rules.field_support_radius,
				rules.field_heal,
				rules.field_engine_repair,
				rules.field_powder_delivery,
				world.db.rules.economy.warehouse_powder,
				world.db.rules.economy.powder_shipment,
				StoryFieldCamp.BUILDINGS.find(preferred),
				(&"camp_works").hash()
			]
		)
	)
	if not config.has("inherited"):
		packet.append(0)
		return packet
	var front: Dictionary = config.inherited
	var layout: Variant = ExpeditionPlan.read(front.get("camp"), world.siege.fortress)
	if front.size() != 2 or layout == null or not front.get("camp_hp") is Dictionary:
		return PackedFloat64Array()
	var health: Dictionary = front.camp_hp
	var sites: Dictionary = layout
	if sites.size() != health.size():
		return PackedFloat64Array()
	var order := sites.keys() if player == null else player.field_camp.entries.keys()
	for kind: StringName in order:
		var hp: Variant = health.get(String(kind))
		if not hp is int or hp < 1 or hp > rules.building_hp:
			return PackedFloat64Array()
		var at: Vector2 = sites[kind]
		packet.append_array(
			PackedFloat64Array([StoryFieldCamp.BUILDINGS.find(kind), at.x, at.y, hp])
		)
	packet.append(sites.size())
	return packet


static func valid_offers(world: SimWorld, config: Dictionary, admitted: Array[StringName]) -> bool:
	if (
		(
			config.size()
			!= (
				3
				+ int(config.has("patrols"))
				+ int(config.has("policy"))
				+ int(config.has("inherited"))
				+ int(config.has("defender_powder"))
			)
		)
		or not config.get("inherited", {}) is Dictionary
		or not config.get("patrols", []) is Array
		or not config.get("gold") is int
		or not config.get("room") is int
		or config.gold < 0
		or config.gold > 1000000
		or config.room < 0
		or config.room > 128
		or not config.get("offers") is Array
	):
		return false
	var seen: Dictionary = {}
	for kind: Variant in config.offers:
		if not kind is StringName or kind not in admitted or seen.has(kind):
			return false
		if not StoryAssault.eligible(world.db.get_unit(kind as StringName)):
			return false
		seen[kind] = true
	return true


## A fresh reinforcement may have different stats than the veteran of the same
## kind already on the field. Reproduce StoryAssault._spawn for its template.
static func pack_offers(
	world: SimWorld,
	roster: Array,
	config: Dictionary,
	packet: PackedFloat64Array,
	shop: StoryAssault
) -> bool:
	var definitions: PackedFloat64Array = roster[0]
	var indexes: Dictionary = roster[2]
	var camp := StoryAssault.camp_area(world.siege.fortress)
	for kind: StringName in config.offers:
		var key := "%s:1" % kind if shop == null else "hire:%s" % kind
		var def := world.db.get_unit(kind)
		var price := def.cost_gold
		var offer_list: Array = config.offers
		var order := offer_list.find(kind)
		var damage := 0
		if not indexes.has(key):
			var shape := world.spawn_squad(kind, 1, camp.get_center(), Vector2.LEFT, 1)
			if shape == null:
				return false
			if shop != null:
				shape.stance = SimSquad.Stance.HOLD_GROUND
				CampWorks.harden(world, shape, shop.vigor, shop.escalation)
				price = shop.offers[kind]
				order = shop.offers.keys().find(kind)
				damage = shape.drill.damage_percent if shape.drill != null else 0
			var stats := SiegeSession._definition(shape, world.db)
			if stats.is_empty():
				return false
			indexes[key] = indexes.size()
			definitions.append_array(stats)
		packet.append_array(PackedFloat64Array([indexes[key], price, def.morale, order, damage]))
	roster[0] = definitions
	return true
