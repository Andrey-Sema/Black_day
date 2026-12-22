extends SceneTree
## Inventory Act I authored starts and the bot's first morning without advancing a tick.
## Usage: godot --headless --path . -s res://tools/act1_features.gd
## Add --probe-native to attempt the exact native t0 owner for each sample; a successful
## t0 admission does not establish an entire scene, later days, or behavior after contact.
## The visual countryside (data/scenes.json) is not collision geometry.

const Bot = preload("res://tests/story_bot.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const ACT: int = 1
const FIRST_GENERATION: int = 71000

var db: GameDB
var probe_native: bool = false
var generation: int = FIRST_GENERATION
var blocker_scenes: Dictionary[String, PackedStringArray] = {}
var errors: PackedStringArray = []


func _initialize() -> void:
	probe_native = "--probe-native" in OS.get_cmdline_user_args()
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		print("ERROR: GameDB failed validation; feature inventory is incomplete")
		quit(1)
		return
	if probe_native and not NativeBridge.available():
		print("ERROR: --probe-native requested but native library is unavailable")
		quit(1)
		return
	print("Act I feature inventory: authored day 1 and bot morning; no ticks executed")
	print("Native probe: %s" % ("t0 only; not a scene proof" if probe_native else "not requested"))
	print("| Scene | Mode/days | Authored day 1 | Bot morning | Defense blockers | C++ t0 |")
	print("|---|---|---|---|---|---|")
	var total := 0
	for id: String in db.story.order:
		var node: Dictionary = db.story.nodes[id]
		if DataConvert.to_int(node.get("act", 1)) != ACT:
			continue
		total += 1
		var authored := _sample(id, false)
		var prepared := _sample(id, true)
		if authored.is_empty() or prepared.is_empty():
			errors.append("scene %s could not be prepared" % id)
			continue
		var active: Dictionary = prepared if not db.story.is_assault(id) else authored
		var blockers: PackedStringArray = active["blockers"]
		for blocker: String in blockers:
			if not blocker_scenes.has(blocker):
				blocker_scenes[blocker] = PackedStringArray()
			var scenes: PackedStringArray = blocker_scenes[blocker]
			if id not in scenes:
				scenes.append(id)
			blocker_scenes[blocker] = scenes
		var shown := ", ".join(blockers) if not blockers.is_empty() else "none in listed checks"
		print(
			(
				"| %s | %s / %d | %s | %s | %s | %s |"
				% [
					id,
					"assault" if db.story.is_assault(id) else "defense",
					DataConvert.to_int(node.get("days")),
					authored["features"],
					prepared["features"] if not db.story.is_assault(id) else "not run for assault",
					shown,
					active["native"]
				]
			)
		)
	print("\nDefinite blockers among sampled prepared day-one defenses (descending):")
	var keys: Array[String] = []
	keys.assign(blocker_scenes.keys())
	keys.sort_custom(_blocker_first)
	for key: String in keys:
		var scenes: PackedStringArray = blocker_scenes[key]
		print("- %d scenes: %s — %s" % [scenes.size(), key, ", ".join(scenes)])
	_capability_notes()
	print("\nTotal: %d Act I scenes; errors: %d" % [total, errors.size()])
	for issue: String in errors:
		print("ERROR: %s" % issue)
	quit(0 if errors.is_empty() and total == 12 else 1)


func _blocker_first(a: String, b: String) -> bool:
	var left: int = blocker_scenes[a].size()
	var right: int = blocker_scenes[b].size()
	return a < b if left == right else left > right


func _sample(id: String, prepared: bool) -> Dictionary:
	var profile := StoryProfile.new()
	profile.completed = _predecessor(id)
	var state := profile.prepare(db, id)
	if state == null:
		return {}
	var before_roster: int = state.roster.size()
	var before_gold: int = state.gold
	var before_ledger: int = state.ledger.entries.size()
	if prepared and not state.story_assault:
		Bot.prepare(db, state)
	var bought: Array[String] = []
	if state.roster.size() != before_roster:
		bought.append("hire:%+d" % (state.roster.size() - before_roster))
	if state.gold != before_gold:
		bought.append("gold:%+d" % (state.gold - before_gold))
	var payment_reasons := PackedStringArray()
	for row: Dictionary in state.ledger.entries.slice(before_ledger):
		var reason := str(row.get("reason", ""))
		if DataConvert.to_int(row.get("amount")) < 0 and reason not in payment_reasons:
			payment_reasons.append(reason)
	if not payment_reasons.is_empty():
		payment_reasons.sort()
		bought.append("paid_actions:" + ",".join(payment_reasons))
	var building_names: Array[String] = []
	for name: Variant in state.buildings.keys():
		var count := state.building_count(str(name))
		if count > 0:
			building_names.append("%s:%d" % [str(name), count])
	building_names.sort()
	if not building_names.is_empty():
		bought.append("buildings:" + ",".join(building_names))
	if not CampaignBattle.begin(state, false):
		return {}
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world == null or world.siege == null or world.tick != 0:
		return {}
	var features := _features(world, state)
	var authored_opening: Variant = db.story.nodes[id].get("opening")
	if authored_opening is Dictionary:
		features.append("authored_opening:" + str((authored_opening as Dictionary).get("kind", "")))
	if prepared and not bought.is_empty():
		features.append_array(bought)
	var blockers := _blockers(world, state)
	if not prepared and not blockers.is_empty():
		features.append("prefilter_fail:" + ",".join(blockers))
	var native := "not probed"
	if probe_native:
		generation += 1
		var runner := SimRunner.new(world, false)
		var ok := (
			runner.begin_assault(state, generation)
			if state.story_assault
			else runner.begin_defense(state, generation)
		)
		native = "admitted t0" if ok else "refused t0"
	return {"features": "; ".join(features), "blockers": blockers, "native": native}


func _features(world: SimWorld, state: CampaignState) -> PackedStringArray:
	var out := PackedStringArray()
	var siege := world.siege
	out.append("walls:%d" % siege.fortress.segments.size())
	out.append("gates:%d" % siege.fortress.gates.size())
	out.append("towers:%d" % siege.towers.size())
	var trap_kinds: PackedStringArray = []
	for trap: SiegeTrap in siege.traps.values():
		var kind := str(trap.profile.mode)
		if kind not in trap_kinds:
			trap_kinds.append(kind)
	trap_kinds.sort()
	if not trap_kinds.is_empty():
		out.append("traps:" + ",".join(trap_kinds))
	if world.front != null:
		out.append("terrain:%s/%s" % [world.front.terrain, world.front.layout])
		out.append("objective:" + world.front.objective)
	if world.water != null:
		out.append("collision_water:%d" % world.water.areas.size())
	if world.opening != null:
		out.append("opening:" + world.opening.kind)
	var roster_kinds := PackedStringArray()
	for squad: SimSquad in world.squads:
		var kind := str(squad.def.id)
		if kind not in roster_kinds:
			roster_kinds.append(kind)
	roster_kinds.sort()
	out.append("initial_squads:" + ",".join(roster_kinds))
	var heroes := PackedStringArray()
	for squad: SimSquad in world.squads:
		if squad.def.has_tag(&"hero") and str(squad.def.id) not in heroes:
			heroes.append(str(squad.def.id))
	if not heroes.is_empty():
		heroes.sort()
		out.append("heroes:" + ",".join(heroes))
	if state.building_count("infirmary") > 0:
		out.append("infirmary:built")
	if not state.story_assault and state.duration > 2:
		out.append("later_raid:possible")
	elif not state.story_assault and state.duration > 1:
		if (state.oaths & AssaultDirector.Oath.NIGHT_RAIDS) != 0:
			out.append("later_raid:oath")
	return out


func _blockers(world: SimWorld, state: CampaignState) -> PackedStringArray:
	var out := PackedStringArray()
	if state.story_assault:
		return out
	if not Defense._day_camp(world):
		out.append("day-camp configuration")
	if not Town.courtyard(world):
		out.append("courtyard purchases/layout")
	if world.siege.keep.level != 0:
		out.append("upgraded keep")
	if world.siege.keep.hp != world.siege.keep.max_hp:
		out.append("damaged keep")
	if world.supplies.armor != 0:
		out.append("smithy armor")
	if not world.supplies.books.is_empty():
		out.append("books")
	if not world.supplies.doctrine.is_empty():
		out.append("doctrine")
	if world.supplies.bow_school_stage != 0:
		out.append("bow school")
	if world.water != null and world.front == null:
		out.append("water without front")
	return out


func _predecessor(id: String) -> PackedStringArray:
	for candidate: String in db.story.order:
		if id in db.story.next_after(candidate):
			return PackedStringArray([candidate])
	return PackedStringArray()


## Feature-level support cannot be inferred solely from a scene's t0 admission. These
## conservative categories describe the current adapter contract, not battle results.
func _capability_notes() -> void:
	print("\nFeature support in current native adapter (scope is limited):")
	print(
		"- Walls/gates/towers and traps: conditional; defense validates exact geometry and state."
	)
	print("- Moat: a trap mode; support depends on the native trap and matching setup.")
	print(
		"- Ford/water: conditional front support; absent front/water is not evidence for later days."
	)
	print("- Bridge artwork in scenes.json is view-only, not proof of a collision bridge.")
	print("- Raids: defense admission has a constrained first-night contract, not all nights.")
	print("- Convoys/openings: constrained; authored opening may appear on a later day.")
	print("- Sappers, captains and heroes: roster and command capabilities are distinct.")
	print("- Infirmary and morning purchases: prep is data/state; battle import is conditional.")
	print("- A listed prefilter failure independently prevents defense admission for this sample.")
	print("- No prefilter failure does NOT prove native admission or feature-complete gameplay.")
