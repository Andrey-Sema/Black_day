extends RefCounted
## Day-one Horde routes. The raid roster and the drill regiments use different templates.
const TROOPS := [&"goblin_sapper", &"tunneler", &"war_captain"]


static func allowed(front: Battlefront, kind: StringName) -> bool:
	return (
		front != null and front.faction_id == "horde" and (kind in TROOPS or kind == &"orc_raider")
	)


static func profile(f: Battlefront, escalation: int) -> bool:
	if escalation == 31:
		return (
			f.terrain == "pass"
			and f.layout == "double"
			and f.weather == "clear"
			and f.objective == "boss"
			and f.boss
			and f.boss_kind == &"ogre_ram"
		)
	if escalation == 30:
		return (
			f.terrain == "plain"
			and f.layout == "double"
			and f.weather == "winter"
			and f.objective == "well"
		)
	if escalation == 28:
		return (
			f.terrain == "plain"
			and f.layout == "double"
			and f.weather == "wind"
			and f.objective == "gates"
		)
	if escalation == 27:
		return (
			f.terrain == "pass"
			and f.layout == "hill"
			and f.objective == "evacuate"
			and f.weather == "winter"
		)
	return (
		escalation in [26, 29]
		and f.terrain == "pass"
		and f.layout == "hill"
		and f.objective == "hold"
		and f.weather == ("fog" if escalation == 29 else "clear")
	)


static func officer_mode(level: int, slot: int) -> int:
	if level == 28 or (level == 29 and slot == 1) or (level == 31 and slot == 0):
		return 2
	return 1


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
	if w.commander.escalation in [28, 29, 31]:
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


## A unique objective, not every machine on the same section. The projected
## assets are already loaded; the battle renderer never deploys another ram.
static func project_boss(w: SimWorld, frame: Dictionary) -> bool:
	var f := w.front
	if f == null or f.objective != "boss" or f.boss_kind != &"ogre_ram":
		return not frame.has("boss_engine")
	if not frame.get("boss_engine") is int or frame.has("boss_squad"):
		return false
	var id: int = frame.boss_engine
	if frame.tick == 0:
		return id == -1 and f.boss_engine == -1
	if id <= 0 or (f.boss_engine != -1 and f.boss_engine != id):
		return false
	var machine := w.siege.get_machine(id)
	if machine == null or machine.profile.id != f.boss_kind:
		return false
	f.boss_engine = id
	return true


## CampWorks has restored the original sites in ID order. The boss is the
## very next deployment, before batteries, crews and any deception.
static func restore_boss(w: SimWorld, row: Dictionary) -> bool:
	var f := w.front
	if f == null or f.objective != "boss" or f.boss_kind != &"ogre_ram":
		return not row.has("boss_engine") and not row.has("boss_position")
	if not row.get("boss_engine") is PackedInt64Array or not row.get("boss_position") is Vector2:
		return false
	var ram: PackedInt64Array = row.boss_engine
	var position: Vector2 = row.boss_position
	var b := w.siege
	if ram.size() != 5 or not position.is_finite() or f.boss_engine != -1 or row.has("boss_fell"):
		return false
	var lane := ram[2]
	var hp := ram[3]
	var phase := ram[4]
	if (
		ram[0] != b.machines.size() + 1
		or ram[1] != f.boss_kind.hash()
		or lane < 0
		or lane >= b.fortress.segments.size()
		or hp < 0
		or (
			phase
			not in [
				SiegeMachine.State.APPROACH,
				SiegeMachine.State.WORK,
				SiegeMachine.State.SPENT,
				SiegeMachine.State.DESTROYED
			]
		)
		or (hp == 0) != (phase == SiegeMachine.State.DESTROYED)
		or (row.winner == 0 and phase < SiegeMachine.State.SPENT)
	):
		return false
	if phase == SiegeMachine.State.SPENT:
		for section: SiegeSegment in b.fortress.segments:
			if section.hp > 0:
				return false
	var definition: SiegeProfile = b.catalog.machines[f.boss_kind]
	if hp > (definition.hp * b.enemy_engine_hp_percent + 50) / 100:
		return false
	var machine := b.add_machine(f.boss_kind, lane, position, true)
	if machine.id != ram[0]:
		return false
	machine.hp = hp
	machine.state = phase as SiegeMachine.State
	f.boss_engine = machine.id
	return true
