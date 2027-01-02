extends RefCounted
## One authored configuration packet per battle. No predicted wounds, choices
## of patients or fleeing orders cross the ABI during the simulation.

const ROLES: Array[StringName] = [&"", &"medic", &"standard", &"drummer", &"captain"]


static func encode(
	w: SimWorld,
	spawns: Array,
	works: Dictionary,
	leader_chain := false,
	dark := false,
	omen_factor := 1.0,
	taught := 0
) -> PackedFloat64Array:
	var enabled: Variant = works.get("morale", false)
	var injuries: Variant = works.get("wounds", [])
	if not enabled is bool or not injuries is Array:
		return PackedFloat64Array()
	if not enabled:
		for row: Array in spawns:
			if row[0] in ROLES or row[0] in [&"necromancer", &"tunneler"]:
				return PackedFloat64Array()
		return PackedFloat64Array([0]) if (injuries as Array).is_empty() else PackedFloat64Array()
	var r := w.db.rules
	var values := PackedFloat64Array(
		[
			1,
			r.morale.check_ticks,
			r.morale.base,
			r.morale.support_range,
			r.morale.wound_percent,
			r.morale.loss_weight,
			r.morale.wound_penalty,
			r.morale.pressure_cap,
			r.morale.support_cap,
			r.morale.shock_decay,
			r.morale.rout_resolve,
			r.morale.rally_support,
			r.morale.hero_support,
			r.morale.banner_support,
			r.morale.drum_support,
			r.morale.drum_range,
			r.morale.flank_range,
			r.morale.flank_pressure,
			r.morale.attacker_resolve_percent,
			r.troops.rally_ticks,
			r.troops.rally_distance,
			r.troops.rally_support_pace,
			r.troops.rally_grace_ticks,
			r.troops.rally_limit,
			r.troops.rally_attackers,
			r.troops.attacker_rally_percent,
			r.troops.broken_resolve,
			r.troops.medic_interval_ticks,
			r.troops.medic_range,
			r.troops.medic_heal,
			r.tactics.leader_loss_range,
			r.tactics.leader_loss_shock,
			r.tactics.leader_kill_relief,
			r.heroes.legend_aura_range,
			r.heroes.command_damage_percent,
			r.heroes.command_resolve,
			r.traits.barons_pay_ticks,
			r.traits.barons_pay_resolve,
			r.tactics.weakened_pull,
			r.tactics.routed_push,
			r.tactics.guard_reach,
			r.tactics.guard_threat,
			r.tactics.wild_pace,
			SimWorld.ROUT_VICTORY_TICKS,
			int(w.front != null and w.front.faction_id == "barons"),
			spawns.size()
		]
	)
	for row: Array in spawns:
		var kind: StringName = row[0]
		values.append(maxi(0, ROLES.find(kind)))
		values.append(w.db.get_unit(kind).morale)
	# _deployment has built exactly one stats entry per (type, side).
	values.append(w.squads.size())
	for source in w.squads:
		values.append(source.def.bonus_vs.get(&"specialist", 1.0) as float)
		for target in w.squads:
			values.append(TargetChoice.fit_pair(w, source.def, target.def).x)
	values.append(r.heroes.champion_ward_percent)
	values.append(r.heroes.champion_cleave_targets)
	values.append(r.heroes.champion_cleave_percent)
	values.append(r.heroes.champion_cleave_reach)
	values.append(taught)  # the doctrine's wider sweep (Noble House)
	# The keep's guild shaves the defenders' ill omen (Misfortune.chance).
	values.append(
		(r.misfortune.omen_dark_chance if dark else r.misfortune.omen_chance) * omen_factor
	)
	values.append(r.misfortune.omen_shock)
	values.append(r.combat.volley_shock)
	values.append(r.combat.volley_shock_cap)
	values.append(r.morale.undead_fear_pressure)
	values.append(r.morale.fear_pressure)
	if leader_chain:
		# One extra scalar; a stale owner refuses the odd-length care tail.
		values.append(r.captains.chain_share)
	if w.front != null:
		var front := w.front.front_rules
		var can_raise: bool = not w.squads.is_empty() and w.squads[-1].def.id == &"risen"
		values.append_array(
			PackedFloat64Array(
				[
					front.tunnel_ticks,
					front.raise_range,
					front.raise_cooldown_ticks,
					w.front.raise_limit(w),
					int(can_raise),
					w.db.get_unit(&"risen").morale
				]
			)
		)
	for entry: Variant in injuries:
		if not entry is Array or (entry as Array).size() != 2:
			return PackedFloat64Array()
		var pair: Array = entry
		if not pair[0] is int or not pair[1] is int:
			return PackedFloat64Array()
		values.append(float(pair[0] as int))
		values.append(float(pair[1] as int))
	return values


## Extends the original authored matchup square in native type-ID order. The dormant
## corner archer has a fixed slot; the sorted raid offers follow in quote order, then the
## types a rank-2 castle spawns (siege_session_castle.gd).
static func raid_matchups(
	world: SimWorld,
	kinds: Array[StringName],
	quotes: Dictionary[StringName, int],
	written := false,
	specialists := 0
) -> PackedFloat64Array:
	var base := kinds.find(&"")
	var first := base + 1
	var ordinary := quotes.size() - specialists
	var special_start := kinds.size() - specialists
	if (
		base <= 0
		or first >= kinds.size()
		or kinds.count(&"") != 1
		or quotes.size() > kinds.size() - first
		or specialists < 0
		or specialists > 1
		or ordinary < 0
		or world.squads.size() != kinds.size() - 1
	):
		return PackedFloat64Array()
	var defs: Array[UnitDef] = []
	for i in base:
		var shape := world.squads[i]
		if shape.def.id != kinds[i]:
			return PackedFloat64Array()
		defs.append(shape.def)
	defs.append(world.db.get_unit(CornerWatch.SHOOTER))
	for i in range(first, kinds.size()):
		var kind := kinds[i]
		# Raid.configure appends the same garrison templates as the native offers.
		var shape := world.squads[i - 1]
		var quote := -1
		if i - first < ordinary:
			quote = i - first
		elif i >= special_start:
			quote = ordinary + i - special_start
		if (
			shape.team != int(written and i == special_start - 1)  # original written general
			or shape.def.id != kind
			or (quote >= 0 and quotes.get(kind, -1) != quote)
			or (i >= special_start and kind != &"medic")
		):
			return PackedFloat64Array()
		defs.append(shape.def)
	var values := PackedFloat64Array()
	for i in defs.size():
		for j in range(base if i < base else 0, defs.size()):
			values.append(TargetChoice.fit_pair(world, defs[i], defs[j]).x)
	return values
