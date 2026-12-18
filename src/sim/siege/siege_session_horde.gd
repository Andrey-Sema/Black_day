extends RefCounted
## Dawn Outwork and Ashwatch Pass. The raid roster and the drill regiments use different templates.
const TROOPS := [&"goblin_sapper", &"tunneler", &"war_captain"]


static func allowed(front: Battlefront, kind: StringName) -> bool:
	return (
		front != null and front.faction_id == "horde" and (kind in TROOPS or kind == &"orc_raider")
	)


static func fits(w: SimWorld) -> bool:
	var f := w.front
	return (
		not f.raised
		and f.faction["line"] == "orc_raider"
		and f.faction["screen"] == "orc_raider"
		and f.faction["brace"] == "tunneler"
		and f.faction["flank"] == "tunneler"
		and f.faction["special"] == "goblin_sapper"
		and f.faction["engine"] == "ogre_ram"
		and EnemyCaptains.faction_captains(w) == [&"war_captain", &"war_captain", &"shield_captain"]
		and EnemyCaptains.faction_row(w)["retinue"] == "orc_raider"
	)


static func append(w: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
	var c := w.db.rules.captains
	var officer := w.db.get_unit(&"war_captain")
	var traits := w.db.rules.traits
	out.append_array(
		PackedFloat64Array(
			[
				troops.find(&"wight"),
				w.db.get_unit(&"wight").cost_gold,
				troops.find(&"war_captain"),
				officer.cost_gold,
				c.cry_shock,
				c.cry_cooldown_ticks,
				officer.charge_bonus
			]
		)
	)
	if w.commander.escalation == 29:
		out.append(troops.find(&"shield_captain"))
		out.append(w.db.get_unit(&"shield_captain").cost_gold)
	out.append_array(
		PackedFloat64Array(
			[
				w.front.front_rules.tunnel_ticks,
				traits.horde_frenzy_hp_percent,
				traits.horde_frenzy_speed
			]
		)
	)
