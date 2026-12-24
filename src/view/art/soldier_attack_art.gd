class_name SoldierAttackArt
extends RefCounted
## Visual-only counters. The world and RNG are read-only, even during silent restore.

const OFFICER_PATTERN := "121222121221112212112211"
const TROOP_PATTERNS: Array[String] = ["211222111212122", "111212221212212", "221221222111212"]

var officers: Dictionary[int, StringName] = {}
var cultures := PackedStringArray(["", ""])
var _next: Dictionary[int, int] = {}
var _seed: int


## Act I currently has placeholder human foes ("Local Lord", no faction key).
## The narrative canon identifies the invasion as Sarven; this is only a visual
## selection for that campaign. Other factions and standalone battles keep
## their original art. In an offensive scene the player is team 1.
static func battle_cultures(world: SimWorld, replay: Replay) -> PackedStringArray:
	var result := PackedStringArray(["", ""])
	if world == null or world.db == null or world.db.story == null:
		return result
	var setup: Dictionary = replay.setup.get("campaign", {})
	var mission := str(setup.get("mission", ""))
	var row: Dictionary = world.db.story.nodes.get(mission, {})
	if row.is_empty() or DataConvert.to_int(row.get("act")) != 1:
		return result
	var player := 1 if world.attacker_controlled else 0
	result[player] = "erenwald"
	if str(row.get("faction", "")) in ["", "sarven"]:
		result[1 - player] = "sarven"
	return result


func culture_model(def: UnitDef, team: int) -> StringName:
	if team < 0 or team >= cultures.size() or cultures[team].is_empty():
		return ArmySpriteCatalog.model(def)
	return ArmySpriteCatalog.faction_model(def, cultures[team])


func has_cultures() -> bool:
	return not cultures[0].is_empty() or not cultures[1].is_empty()


static func bind(world: SimWorld, replay: Replay) -> SoldierAttackArt:
	var result := SoldierAttackArt.new()
	result._seed = replay.rng_seed
	result.cultures = battle_cultures(world, replay)
	if world.supplies == null or world.supplies.officer_matches.is_empty():
		return result
	var setup: Dictionary = replay.setup.get("campaign", {})
	var records: Array = setup.get(PlayerCaptainDeployment.KEY, [])
	for row: Dictionary in records:
		var officer_id := PlayerCaptain.whole(row.get("id"))
		var figure_id: int = world.supplies.officer_matches.get(officer_id, -1)
		var figure := world.get_squad(figure_id)
		if figure == null or figure.members.size() != 1:
			continue
		var kind := StringName(str(row.get("kind", "")))
		var episcopal := DataConvert.to_bool(row.get("episcopal"))
		result.officers[figure.members[0].id] = ArmySpriteCatalog.officer_model(kind, episcopal)
	return result


static func is_attack(event: SimEvent) -> bool:
	return event.type == SimEvent.Type.SWING or event.type == SimEvent.Type.FIRE


func pattern_for(squad_id: int) -> String:
	return TROOP_PATTERNS[posmod(hash([_seed, squad_id]), TROOP_PATTERNS.size())]


## Every actual attack advances the same actor's chosen sequence, whether or not this actor
## is visible. No additional combat event is generated and no pose duration is changed.
func next(world: SimWorld, actor_id: int) -> bool:
	var pattern := OFFICER_PATTERN
	if officers.has(actor_id):
		var model: StringName = officers[actor_id]
		if model == &"captain" or ArmySpriteCatalog.attack2_row(model) < 0:
			return false
	else:
		if world == null or not ArmySpriteCatalog.troops_have_attack2():
			return false
		var actor := world.get_unit(actor_id)
		if actor == null or actor.def.has_tag(&"flyer"):
			return false
		var model := actor_model(actor, world.get_squad(actor.squad_id))
		if ArmySpriteCatalog.attack2_row(model) < 0:
			return false
		pattern = pattern_for(actor.squad_id)
	var at: int = _next.get(actor_id, 0)
	_next[actor_id] = (at + 1) % pattern.length()
	return pattern[at] == "2"


## Only counted events are recovered. Restoring never animates or sounds the old blows.
func recover(world: SimWorld, messages: Array[SimEvent]) -> void:
	for event in messages:
		if is_attack(event):
			next(world, event.source_id)


static func individual_look(def: UnitDef) -> bool:
	return def.id == PlayerCaptainDeployment.UNIT or def.has_tag(&"captain")


func actor_model(actor: SimUnit, squad: SimSquad) -> StringName:
	if actor.def.id == PlayerCaptainDeployment.UNIT:
		return officers.get(actor.id, &"captain")
	if actor.def.has_tag(&"captain") and squad != null and squad.look > 0:
		return ArmySpriteCatalog.captain_model(actor.def, squad.look)
	return culture_model(actor.def, actor.team)


## Both rendering backends transfer the same cosmetic changes after frame selection.
## Only paired alternate atlases or visible officers participate in this pass.
func style(batches: Array[SoldierArt.Batch], alternate: Dictionary[int, int], wound: int) -> void:
	if alternate.is_empty() and officers.is_empty():
		return
	for batch: SoldierArt.Batch in batches:
		if batch.attack2_row < 0 and not batch.officer:
			continue
		for i in batch.ids.size():
			var unit := batch.units[i]
			if batch.officer and unit.withdrawing and unit.hp * 100 <= unit.max_hp * wound:
				batch.frames[i] = SoldierArt._frame(
					SliceRig.Pose.DEATH, SliceRig.FRAMES - 1, unit.team
				)
				continue
			if batch.attack2_row >= 0 and alternate.has(unit.id):
				var frame := batch.frames[i]
				var tile := roundi(frame.r * 255.0)
				if tile / SliceRig.FRAMES == SliceRig.Pose.ATTACK:
					frame.r = (
						float(batch.attack2_row * SliceRig.FRAMES + tile % SliceRig.FRAMES) / 255.0
					)
					batch.frames[i] = frame


## Keep the usual attack/HIT timer ownership; only the attack row is cosmetic.
func animate(art: SoldierArt, messages: Array[SimEvent], tick: int, world: SimWorld) -> void:
	SoldierArt._expire(art.flashes, tick)
	SoldierArt._expire(art.strikes, tick)
	SoldierArt._expire(art._alt_strikes, tick)
	for event in messages:
		if SoldierAttackArt.is_attack(event):
			# A strike owns the pose until it finishes. A hit must not jump to the first
			# recoil tile halfway through a swing or muzzle animation.
			var id := event.source_id
			var alternate := id >= 0 and next(world, id)
			if id >= 0 and not art.strikes.has(id):
				art.flashes.erase(id)
				art.strikes[id] = tick + SoldierArt.ATTACK_TICKS
				if alternate:
					art._alt_strikes[id] = art.strikes[id]
		elif event.type == SimEvent.Type.HIT:
			# Do not keep restarting recoil when several projectiles hit in succession.
			var id := event.target_id
			if id >= 0 and not art.strikes.has(id) and not art.flashes.has(id):
				art.flashes[id] = tick + SoldierArt.HIT_TICKS
