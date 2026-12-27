extends SceneTree
## No change to authored data or live admission conditions. A shadow classifier is
## checked against the actual configuration, and the owner is opened separately.
const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const GEN := 22000


func _init() -> void:
	var db := GameDB.load_default(20)
	var n := 0
	for id: String in db.story.order:
		if db.story.is_assault(id):
			continue
		if not _case(db, id):
			quit(1)
			return
		n += 1
	quit(0 if n == 52 else 2)


func _case(db: GameDB, id: String) -> bool:
	var profile := StoryProfile.new()
	for prior: String in db.story.order:
		if id in db.story.next_after(prior):
			profile.completed.append(prior)
			break
	var state := profile.prepare(db, id)
	if state == null or not CampaignBattle.begin(state, false):
		printerr("Cannot prepare ", id)
		return false
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var before := w.checksum()
	var owner := SiegeSession.start_defense(w, GEN)
	var accepted := owner != null and owner.step()
	var flags := _blockers(w)
	var config := Defense.configuration(w)
	if config.is_empty() == flags.is_empty():
		printerr("Classification differs on ", id, ": ", flags)
		return false
	var reached := "config" if config.is_empty() else ("step1" if accepted else "owner")
	print(
		(
			JSON
			. stringify(
				{
					"id": id,
					"front": w.front.faction_id if w.front != null else "",
					"layout": w.front.layout if w.front != null else "",
					"side": w.commander.west_front,
					"difficulty": w.commander.difficulty,
					"oaths": w.commander.oaths,
					"opening": w.opening.kind if w.opening != null else "",
					"first": flags[0] if not flags.is_empty() else "",
					"independent": flags,
					"stage": reached,
					"seed": w.rng_seed,
					"objective": w.front.objective if w.front != null else "",
					"boss": w.front.boss if w.front != null else false,
				}
			)
		)
	)
	var intact := w.tick == 0 and w.checksum() == before and w.validate().is_empty()
	if w.front == null or id in ["bracken_rise", "iron_pass"]:
		w.native = null
		w.soldier_batch = null
		w.grid.target_mirror = null
		w.step()
		var bought := {}
		for squad in w.squads:
			if squad.team == 1:
				bought[squad.def.id] = DataConvert.to_int(bought.get(squad.def.id, 0)) + 1
		print(
			(
				JSON
				. stringify(
					{
						"example": id,
						"tick": w.tick,
						"wave": w.commander.waves,
						"spawned": bought,
						"paid": w.commander.spent,
						"west_paid": w.commander.west_spent,
						"main_section": w.commander.main_section,
					}
				)
			)
		)
	return intact


func _blockers(w: SimWorld) -> PackedStringArray:
	var d := w.commander
	var s := w.siege
	var p := w.supplies
	var o := w.opening
	var flags := PackedStringArray()
	if w.front != null:
		flags.append("active_front")
	if w.water != null:
		flags.append("water")
	if w.bounds != w.db.siege.march_field(true, true):
		flags.append("bounds")
	if o == null:
		flags.append("missing_opening")
	if not d.west_front:
		flags.append("no_western_wave")
	if not s.machines.is_empty():
		flags.append("machines_at_deployment")
	if not Defense._day_camp(w):
		flags.append("day_camp")
	if (
		o != null
		and (
			o.kind != "reserve"
			or o.complete
			or o.held
			or o.blocked
			or o.escorted
			or o.reserve_count
		)
	):
		flags.append("opening_not_new_reserve")
	if (
		not s.fortress.west_march
		or not s.fortress.west_field
		or s.fortress.ring == null
		or s.ring_turrets == null
		or s.corners != null
	):
		flags.append("fortress_not_west_ring")
	if s.keep.level or not p.doctrine.is_empty() or not p.books.is_empty() or p.bow_school_stage:
		flags.append("campaign_upgrades")
	if not Defense._courtyard(w):
		flags.append("courtyard")
	return flags
