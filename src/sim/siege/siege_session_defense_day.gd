extends RefCounted
## Reconstruct only terminal inputs read by CampaignBattle.settle. The working
## world is private, never simulated or attached to the view. Campaign rules
## consume the original commander, roster, XP, intelligence and ledger code.


static func restore(world: SimWorld, r: Dictionary, kinds: Array[StringName]) -> bool:
	if not r.has("stations") or world.commander == null or world.commander.raid != r.raid:
		return false
	if r.has("barn_taken") != (world.siege.incidents.barn_gold > 0):
		return false
	# _fort has already restored terminal HP from r.walls. Validate the
	# eastern objective against that masonry, never against the entry state.
	if world.front != null and world.front.objective == "gates" and r.winner == 0:
		if not world.front.objective_met(world):
			return false
	var anchors: PackedVector2Array = r.anchors
	var stations: PackedInt64Array = r.stations
	var squads: PackedInt64Array = r.squads
	var wall := world.siege.fortress
	if stations.size() != anchors.size() or stations.size() * 5 != squads.size():
		return false
	for squad in world.squads:
		var index := squad.id - 1
		if index < 0 or index >= anchors.size() or not anchors[index].is_finite():
			return false
		var site := stations[index]
		if site < -1 or site >= wall.segments.size() + wall.ring.pieces.size():
			return false
		squad.anchor = anchors[index]
		squad.wall_section = site
	var graves: PackedVector2Array = r.graves
	var fallen: PackedInt64Array = r.fallen
	if graves.size() * 3 != fallen.size() or not world.corpses.is_empty():
		return false
	for i in graves.size():
		var kind := fallen[i * 3]
		var team := fallen[i * 3 + 1]
		var when := fallen[i * 3 + 2]
		if kind < 0 or kind >= kinds.size() or team not in [0, 1] or when < 1 or when > r.tick:
			return false
		var profile := world.db.get_unit(kinds[kind])
		world.corpses.append(SimCorpse.new(graves[i], profile, team, when))
	if not _shared_posts(world, r) or not _courtyard(world, r) or not _camp(world, r, kinds):
		return false
	if not SiegeSession.Defense.Orchard.Horde.restore_boss(world, r):
		return false
	world.supplies.mana = r.mana
	world.supplies.found_gold = r.found_gold
	if (world.opening != null) != r.has("opening_complete"):
		return false
	if world.opening != null:
		world.opening.complete = r.opening_complete
	world.siege.incidents.fallen = r.fallen_count
	world.siege.incidents.king_arrived = r.king_arrived
	world.siege.incidents.king_at = r.king_at
	if world.siege.incidents.barn_gold:
		if not r.get("barn_taken") is bool:
			return false
		world.siege.incidents.barn_taken = r.barn_taken
	world.siege.incidents.lost_squads = r.lost_squads
	world.siege.incidents.gate_broken = r.gate_broken
	# The masons' roll belongs to settlement, after the last combat RNG draw.
	world.rng.state = r.rng
	return true


## The immutable native receipt includes living positions, not only each squad's elevation.
## Rebuild just what CampaignCasualties uses to carry fit fighters' real seats across dawn.
static func _shared_posts(world: SimWorld, r: Dictionary) -> bool:
	var raw: Variant = r.get("shared_post_seats", PackedInt64Array())
	if not raw is PackedInt64Array:
		return false
	var rows: PackedInt64Array = raw
	if rows.size() % 2 or rows.size() > 2 * world.units.size():
		return false
	if not world.siege.shared_ranged_wall_slots:
		return rows.is_empty()
	for squad in world.squads:
		if squad.shares_wall_slots:
			squad.shares_wall_slots = false
			squad.wall_modules.clear()
			for member in squad.members:
				member.rampart_slot = Vector2.INF
	var wall := world.siege.fortress
	var claimed: Dictionary[int, bool] = {}
	var actors: Dictionary[int, bool] = {}
	for i in range(0, rows.size(), 2):
		var uid := rows[i]
		var seat := rows[i + 1]
		var member := world.get_unit(uid)
		if seat < 0 or claimed.has(seat) or actors.has(uid) or member == null or member.team != 0:
			return false
		var squad := world.get_squad(member.squad_id)
		var id := RangedWallSlots.module_of(seat)
		var module := wall.segment(id)
		if (
			squad == null
			or squad.wall_section < 0
			or not WallPlaces.eligible(module)
			or not wall.same_run(wall.segment(squad.wall_section), module)
			or not RangedWallSlots.eligible(squad.def)
		):
			return false
		if not squad.shares_wall_slots:
			squad.wall_modules.clear()
			squad.shares_wall_slots = true
		if not squad.wall_modules.has(id):
			squad.wall_modules.append(id)
		member.rampart_slot = RangedWallSlots.position(wall, seat)
		actors[uid] = true
		claimed[seat] = true
	for squad in world.squads:
		if squad.shares_wall_slots:
			for member in squad.members:
				if not actors.has(member.id):
					return false
	return true


static func _courtyard(world: SimWorld, r: Dictionary) -> bool:
	var rows := world.siege.works.buildings
	var targets := world.siege.incidents.buildings
	var hp: PackedInt64Array = r.yard
	var disabled: PackedInt64Array = r.sabotage
	if hp.size() != 2 * rows.size():
		return false
	for i in rows.size():
		var b := rows[i]
		if hp[2 * i] != targets.find(b.kind) or hp[2 * i + 1] < 0 or hp[2 * i + 1] > b.max_hp:
			return false
		b.hp = hp[2 * i + 1]
	for name in disabled:
		if name < 0 or name >= targets.size() or targets[name] in world.siege.incidents.sabotaged:
			return false
		world.siege.incidents.sabotaged.append(targets[name])
	return true


## Shared validation for render snapshots and final campaign receipts.
## Recovery means taint can decrease; a poisoned well is terminal.
static func restore_well(world: SimWorld, row: Dictionary) -> bool:
	var f := world.front
	if f == null or f.objective != "well":
		return (
			not row.has("well_taint") and not row.has("well_lost") and _restore_summons(world, row)
		)
	var limit := f.front_rules.well_poison_ticks
	if (
		not row.get("well_taint") is int
		or not row.get("well_lost") is bool
		or row.well_taint < 0
		or row.well_taint > limit
		or row.well_lost != (row.well_taint == limit)
		or (row.well_lost and row.get("winner") != 1)
		or (f.well_lost and not row.well_lost)
	):
		return false
	if not _restore_summons(world, row):
		return false
	f.well_taint = row.well_taint
	f.well_lost = row.well_lost
	return true


static func _restore_summons(world: SimWorld, row: Dictionary) -> bool:
	var f := world.front
	if f != null and f.faction_id == "undead":
		if (
			not row.get("raised") is int
			or row.raised < f.raised
			or row.raised > f.raise_limit(world)
		):
			return false
		f.raised = row.raised
	elif row.has("raised"):
		return false
	return true


static func _camp(world: SimWorld, r: Dictionary, kinds: Array[StringName]) -> bool:
	if not restore_well(world, r):
		return false
	var camp := world.camp
	var tents: PackedInt64Array = r.tents
	var buildings: PackedInt64Array = r.buildings
	var hp: PackedInt64Array = r.camp_health
	var evacuation := world.front != null and world.front.objective == "evacuate"
	if evacuation != r.has("evacuated"):
		return false
	if evacuation:
		if (
			not r.evacuated is int
			or r.evacuated < 0
			or r.evacuated > world.db.get_unit(&"refugees").squad_size * 2
			or (r.winner == 0 and r.evacuated < world.front.front_rules.evacuate_required)
		):
			return false
		world.front.evac_started = true
		world.front.evacuated = r.evacuated
	var sortie := world.front != null and world.front.objective == "sortie"
	var marshal := (
		(world.front != null and world.front.objective == "commander")
		or SiegeSession.Defense.Baron.leader(world.front)
	)
	if sortie != r.has("sortie_hp") or marshal != r.has("boss_squad"):
		return false
	if marshal:
		if (
			not r.boss_squad is int
			or not r.get("boss_fell") is bool
			or r.boss_squad <= 0
			or r.boss_squad > (r.stations as PackedInt64Array).size()
			or (r.winner == 0 and not r.boss_fell)
		):
			return false
		# _army has already rebuilt all late arrivals and removed the dead.
		# Validate identity in the receipt, not by the remaining squad count.
		var slot: int = ((r.boss_squad as int) - 1) * 5
		var squads: PackedInt64Array = r.squads
		if squads[slot] != 1 or squads[slot + 1] != 1:
			return false
		var troops: PackedInt64Array = r.troops
		var leaders := 0
		for i in range(0, troops.size(), 4):
			if kinds[troops[i + 1]] != world.front.boss_kind:
				continue
			if troops[i] != r.boss_squad or (troops[i + 2] == 0) != r.boss_fell:
				return false
			leaders += 1
		if leaders != 1 or (world.get_squad(r.boss_squad as int) == null) != r.boss_fell:
			return false
		world.front.boss_squad = r.boss_squad
	if sortie:
		var objective := world.siege.get_machine(world.front.camp_id)
		if (
			objective == null
			or not r.sortie_hp is int
			or r.sortie_hp < 0
			or r.sortie_hp > objective.max_hp
			# A surviving objective makes a sortie hold impossible.
			or (r.winner == 0 and r.sortie_hp > 0)
		):
			return false
		objective.hp = r.sortie_hp
		if not objective.hp:
			objective.state = SiegeMachine.State.DESTROYED
	if world.commander.raid:
		# The night inherits the actual camp layout and purchases from the
		# day checkpoint. It neither buys nor pitches the structures twice.
		if camp == null or not camp.asleep or hp.size() != world.siege.machines.size():
			return false
		for i in hp.size():
			var m := world.siege.machines[i]
			if hp[i] < 0 or hp[i] > m.max_hp:
				return false
			m.hp = hp[i]
		return true
	if (
		camp == null
		or camp.pitched()
		or r.camp_day != world.commander.camp_day
		or camp.day >= r.camp_day
		or camp.tents.size() > tents.size() / 3
		or camp.buildings.size() > buildings.size()
		or camp.stakes > r.stakes
		or tents.size() % 3
		or hp.size() != tents.size() / 3 + buildings.size()
		or r.stakes < 0
		or r.stakes > EnemyCamp.MAX_STAKES
	):
		return false
	# A new dawn can upgrade surviving tents, but never reorder or sell
	# them. Validate the inherited prefix before rebuilding the private map.
	for i in camp.tents.size():
		var old := camp.tents[i]
		if (
			EnemyCamp.BRANCHES.find(StringName(str(old["branch"]))) != tents[i * 3]
			or DataConvert.to_int(old["level"]) > tents[i * 3 + 1]
			or DataConvert.to_int(old["spent"]) > tents[i * 3 + 2]
		):
			return false
	for i in camp.buildings.size():
		if EnemyCamp.BUILDINGS.find(camp.buildings[i]) != buildings[i]:
			return false
	camp.tents.clear()
	camp.buildings.clear()
	for i in range(0, tents.size(), 3):
		var branch := tents[i]
		if (
			branch < 0
			or branch >= EnemyCamp.BRANCHES.size()
			or tents[i + 1] < 1
			or tents[i + 1] > 3
			or tents[i + 2] < 0
		):
			return false
		camp.tents.append(
			{
				"branch": String(EnemyCamp.BRANCHES[branch]),
				"level": tents[i + 1],
				"spent": tents[i + 2]
			}
		)
	for kind in buildings:
		if kind < 0 or kind >= EnemyCamp.BUILDINGS.size():
			return false
		camp.buildings.append(EnemyCamp.BUILDINGS[kind])
	camp.day = r.camp_day
	camp.stakes = r.stakes
	camp.opened = true
	CampWorks.pitch(world, camp, world.db.rules.camp)
	var sites := camp.tent_ids + camp.building_ids
	for i in sites.size():
		var machine := world.siege.get_machine(sites[i])
		if machine == null or hp[i] < 0 or hp[i] > machine.max_hp:
			return false
		machine.hp = hp[i]
	return true
