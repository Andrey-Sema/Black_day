extends RefCounted
## One authored configuration packet per battle. No predicted wounds, choices
## of patients or fleeing orders cross the ABI during the simulation.

const ROLES: Array[StringName] = [&"", &"medic", &"standard", &"drummer", &"captain"]


## Keep existing packets and receipts intact. Bootstrap is still private here;
## no display binding or worker sees an owner until Rally is negotiated.
static func configure_rally(w: SimWorld, kernel: Object, imported: bool) -> bool:
	if (
		not imported
		or (w.commander == null and w.assault_player == null)
		or w.siege.ring_turrets == null
		or w.siege.ring_turrets.act_id not in [1, 2, 3]
	):
		return true
	var captain: SimSquad
	var attacking := w.assault_player != null
	var team := 1 if attacking else 0
	for squad in w.squads:
		if squad.team != team or not squad.def.has_tag(&"hero"):
			continue
		if captain != null or not HeroCommand.is_captain_rally(squad.def):
			return false
		captain = squad
	if captain == null:
		return true
	# A future admission expansion with extra rallies needs its own parity check.
	if (attacking and w.camp != null) or (not attacking and Misfortune.has_building(w, "barracks")):
		return false
	if (
		not kernel.has_method(&"captain_rally_version")
		or kernel.call(&"captain_rally_version") != 2
		or not kernel.has_method(&"configure_captain_rally")
	):
		return false
	var rules := w.db.rules.heroes
	return (
		kernel.call(
			&"configure_captain_rally",
			captain.id,
			HeroCommand.cooldown_ticks(w, captain),
			rules.guard_ticks,
			rules.reach
		)
		as bool
	)


static func encode(
	w: SimWorld, spawns: Array, works: Dictionary, leader_chain := false, dark := false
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
	values.append(r.misfortune.omen_dark_chance if dark else r.misfortune.omen_chance)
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
