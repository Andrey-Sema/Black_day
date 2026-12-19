extends SceneTree
## Inventory Act I authored starts and the bot's first morning without advancing a tick.
## Usage: godot --headless --path . -s res://tools/act1_features.gd
## Add --probe-native to attempt the exact native t0 owner for each sample; a successful
## t0 admission does not establish an entire scene, later days, or behavior after contact.
## The visual countryside (data/scenes.json) is not collision geometry.

const Bot = preload("res://tests/story_bot.gd")
const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const ACT: int = 1
const FIRST_GENERATION: int = 71000
const GATE_IDS: Dictionary[String, String] = {
	"day-camp configuration": "day1_camp_and_supplies",
	"courtyard purchases/layout": "courtyard_layout",
	"upgraded keep": "keep_rank",
	"damaged keep": "keep_health",
	"smithy armor": "supplies_armor",
	"books": "supplies_books",
	"doctrine": "supplies_doctrine",
	"bow school": "supplies_bow_school",
	"water without front": "water_requires_front",
}
const MORNING_ACTIONS: Array[String] = [
	"build:market",
	"build:house",
	"build:smithy",
	"build:war_school",
	"build:infirmary",
	"build:warehouse",
	"crew:smithy",
	"fort:repair",
	"fort:crossbow",
	"fort:cannon",
	"fort:power",
	"hire:archer",
	"hire:arquebusier",
	"stock:powder",
	"stock:metal",
	"stock:mana",
	"doctrine:war",
	"post:shooters",
]

var db: GameDB
var probe_native: bool = false
var morning_categories: bool = false
var capability_json: bool = false
var capability_cases: Array[Dictionary] = []
var defense_ids: PackedStringArray = []
var generation: int = FIRST_GENERATION
var blocker_scenes: Dictionary[String, PackedStringArray] = {}
var errors: PackedStringArray = []


func _initialize() -> void:
	probe_native = "--probe-native" in OS.get_cmdline_user_args()
	capability_json = "--capability-json" in OS.get_cmdline_user_args()
	morning_categories = capability_json or "--morning-categories" in OS.get_cmdline_user_args()
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		print("ERROR: GameDB failed validation; feature inventory is incomplete")
		quit(1)
		return
	if capability_json and probe_native:
		print("ERROR: --capability-json records the prefilter only; run --probe-native separately")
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
		if not db.story.is_assault(id):
			defense_ids.append(id)
		var authored := _sample(id, false)
		var prepared := _sample(id, true)
		if authored.is_empty() or prepared.is_empty():
			errors.append("scene %s could not be prepared" % id)
			continue
		var assault := db.story.is_assault(id)
		if capability_json:
			_capability_case(id, "assault" if assault else "defense", "authored", authored)
			if not assault:
				_capability_case(id, "defense", "bot", prepared)
		var active: Dictionary = authored if assault else prepared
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
	if morning_categories:
		_morning_report()
	if capability_json:
		_export_capabilities()
	print("\nTotal: %d Act I scenes; errors: %d" % [total, errors.size()])
	for issue: String in errors:
		print("ERROR: %s" % issue)
	quit(0 if errors.is_empty() and total == 12 else 1)


func _blocker_first(a: String, b: String) -> bool:
	var left: int = blocker_scenes[a].size()
	var right: int = blocker_scenes[b].size()
	return a < b if left == right else left > right


func _sample(id: String, prepared: bool) -> Dictionary:
	var state := _authored_state(id)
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
	var world := _start_world(state)
	if world == null:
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
	var result := {"features": "; ".join(features), "blockers": blockers, "native": native}
	if capability_json and not prepared and not state.story_assault:
		result["startup"] = _authored_startup(world)
	return result


## Inspect only source-side stages; reaching native_start_unverified is not admission.
func _authored_stage(world: SimWorld, ordinary_trial: bool) -> String:
	var config := Defense.configuration(world, ordinary_trial)
	if config.is_empty():
		return "defense_configuration"
	var template := SiegeSession.Ring.fresh(world.db, world.rng_seed, world.army_balance, config)
	if template == null:
		return "fortress_template"
	template.attacker_controlled = false
	template.siege_tuning = world.siege_tuning
	template.castle_balance = world.castle_balance
	var captured := SiegeSession.Roster.capture(world, template)
	if captured.is_empty():
		return "roster_capture"
	if Director.roster(world, template, captured.roster as Array).is_empty():
		return "director_roster"
	return "native_start_unverified"


func _authored_startup(world: SimWorld) -> Dictionary:
	var d := world.commander
	return {
		"ordinary_false": _authored_stage(world, false),
		"ordinary_true": _authored_stage(world, true),
		"opening_with_ordinary": Defense._opening(d, world.opening, true),
		"veteran_contract": Defense._veteran(world),
		"difficulty": int(d.difficulty),
		"hard": d.hard,
		"escalation": d.escalation,
		"oaths": d.oaths,
		"west_front": d.west_front,
		"barn_gold": world.siege.incidents.barn_gold,
		"barn_bandits": world.siege.incidents.barn_bandits,
	}


func _authored_state(id: String) -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed = _predecessor(id)
	return profile.prepare(db, id)


func _start_world(state: CampaignState) -> SimWorld:
	if not CampaignBattle.begin(state, false):
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	return world if world != null and world.siege != null and world.tick == 0 else null


## Rebuild both arms from the authored morning; only one gets the chosen action.
## A shared prerequisite, such as a market for metal, is never attributed to that action.
func _morning_case(id: String, action: String) -> Dictionary:
	var baseline := _authored_state(id)
	var bought := _authored_state(id)
	if baseline == null or bought == null:
		return {"status": "error", "detail": "could not open authored morning"}
	var base_notice := _morning_prerequisites(baseline, action)
	var bought_notice := _morning_prerequisites(bought, action)
	if base_notice != bought_notice:
		return {"status": "error", "detail": "prerequisite differed between fresh states"}
	if not base_notice.is_empty():
		return {"status": "unavailable", "detail": "prerequisite: " + base_notice}
	var notice := _morning_action(bought, action)
	if not notice.is_empty():
		return {"status": "unavailable", "detail": notice}
	var gold_delta := bought.gold - baseline.gold
	var mana_delta := bought.mana - baseline.mana
	var hires_delta := bought.roster.size() - baseline.roster.size()
	var baseline_world := _start_world(baseline)
	var bought_world := _start_world(bought)
	if baseline_world == null or bought_world == null:
		return {"status": "error", "detail": "could not create both zero-tick worlds"}
	var old := _blockers(baseline_world, baseline)
	var current := _blockers(bought_world, bought)
	var added := PackedStringArray()
	var cleared := PackedStringArray()
	for blocker: String in current:
		if blocker not in old:
			added.append(blocker)
	for blocker: String in old:
		if blocker not in current:
			cleared.append(blocker)
	return {
		"status": "applied",
		"detail": "gold:%+d, mana:%+d, roster:%+d" % [gold_delta, mana_delta, hires_delta],
		"control": old,
		"current": current,
		"added": added,
		"cleared": cleared,
	}


func _morning_prerequisites(state: CampaignState, action: String) -> String:
	var buildings := PackedStringArray()
	var doctrine_cost := Doctrine.next_cost(db.rules.doctrine, state.doctrine, "war")
	var needs_crystals := action == "doctrine:war" and state.mana < doctrine_cost
	match action:
		"crew:smithy", "fort:cannon":
			buildings = PackedStringArray(["market", "smithy", "house"])
		"fort:crossbow", "stock:metal", "stock:mana":
			buildings = PackedStringArray(["market"])
		"hire:arquebusier":
			buildings = PackedStringArray(["war_school"])
	if needs_crystals:
		buildings.append("market")
	for kind: String in buildings:
		if state.building_count(kind) == 0:
			var notice := state.build(db, kind)
			if not notice.is_empty():
				return "%s: %s" % [kind, notice]
	var detail := state.stock("mana") if needs_crystals else ""
	if action == "fort:cannon" and not CampaignSmithy.staffed(state):
		detail = CampaignSmithy.crew(state, 1)
	if (
		detail.is_empty()
		and action in ["fort:crossbow", "fort:cannon"]
		and state.metal < state.town_rules.tower_metal
	):
		detail = state.stock("metal")
	return detail


func _morning_action(state: CampaignState, action: String) -> String:
	var parts := action.split(":", true, 1)
	var kind: String = parts[1]
	var notice := ""
	match parts[0]:
		"build":
			notice = state.build(db, kind)
		"hire":
			notice = state.hire(db, StringName(kind))
		"stock":
			notice = state.stock(kind)
		"doctrine":
			notice = Doctrine.buy(state, db, kind)
		"crew":
			notice = CampaignSmithy.crew(state, 1)
			if notice.is_empty():
				notice = CampaignSmithy.crew(state, 1)
		"fort":
			notice = _morning_fort(state, kind)
		"post":
			Bot.post_unassigned_shooters(db, state)
		_:
			notice = "unknown inventory action"
	return notice


func _morning_fort(state: CampaignState, kind: String) -> String:
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var section: int = wall.gate_index
	var action := SiegeCommand.Action.BUILD_TOWER
	var profile: StringName = StringName(kind)
	match kind:
		"repair":
			action = SiegeCommand.Action.REPAIR
			section -= wall.lane_stride
			profile = &""
		"power":
			action = SiegeCommand.Action.UPGRADE_POWER
			profile = &""
		"crossbow":
			section -= wall.lane_stride
	return CampaignFort.change(state, db, action, section, profile)


func _morning_report() -> void:
	print("\nMorning actions (no ticks; listed defense prefilters only; native not probed):")
	print("| Scene | Action | Status | Control | After | New | Cleared | Detail |")
	print("|---|---|---|---|---|---|---|---|")
	for id: String in defense_ids:
		for action: String in MORNING_ACTIONS:
			var data := _morning_case(id, action)
			var status: String = data["status"]
			var detail: String = data["detail"]
			if capability_json:
				_capability_case(id, "defense", action, data)
			if status == "error":
				errors.append("%s %s: %s" % [id, action, detail])
			print(
				(
					"| %s | %s | %s | %s | %s | %s | %s | %s |"
					% [
						id,
						action,
						status,
						_show_blockers(data, "control"),
						_show_blockers(data, "current"),
						_show_blockers(data, "added"),
						_show_blockers(data, "cleared"),
						detail.replace("|", "/")
					]
				)
			)


## Stable diagnostic IDs and evidence only. No reply from this subset means "unverified",
## including assaults, whose admission conditions are not tested here.
func _capability_case(scene: String, mode: String, preparation: String, data: Dictionary) -> void:
	var key := "blockers" if data.has("blockers") else "current"
	var gate_ids := _gate_ids(data, key)
	var sample_status: String = data.get("status", "sampled")
	(
		capability_cases
		. append(
			{
				"scene": scene,
				"mode": mode,
				"preparation": preparation,
				"sample_status": sample_status,
				"assessment":
				"rejected_by_listed_prefilter" if not gate_ids.is_empty() else "unverified",
				"gate_ids": gate_ids,
				"control_gate_ids": _gate_ids(data, "control"),
				"introduced_gate_ids": _gate_ids(data, "added"),
				"cleared_gate_ids": _gate_ids(data, "cleared"),
				"detail": data.get("detail", ""),
				"startup": data.get("startup", {}),
			}
		)
	)


func _gate_ids(data: Dictionary, key: String) -> PackedStringArray:
	var names: PackedStringArray = data.get(key, PackedStringArray())
	var ids := PackedStringArray()
	for cause: String in names:
		if not GATE_IDS.has(cause):
			errors.append("no stable ID for listed prefilter: " + cause)
			continue
		ids.append(GATE_IDS[cause])
	ids.sort()
	return ids


func _export_capabilities() -> void:
	var reason_rows: Array[Dictionary] = []
	for description: String in GATE_IDS:
		var gate_id: String = GATE_IDS[description]
		var scenes := PackedStringArray()
		var bot_scenes := PackedStringArray()
		var observed_additions := {}
		for item: Dictionary in capability_cases:
			var scene: String = item["scene"]
			var preparation: String = item["preparation"]
			if gate_id in item["gate_ids"] and scene not in scenes:
				scenes.append(scene)
			if preparation == "bot" and gate_id in item["gate_ids"] and scene not in bot_scenes:
				bot_scenes.append(scene)
			if gate_id in item["introduced_gate_ids"]:
				var action_scenes: PackedStringArray = observed_additions.get(
					preparation, PackedStringArray()
				)
				if scene not in action_scenes:
					action_scenes.append(scene)
				observed_additions[preparation] = action_scenes
		if scenes.is_empty():
			continue
		(
			reason_rows
			. append(
				{
					"id": gate_id,
					"description": description,
					"scene_count": scenes.size(),
					"scenes": scenes,
					"bot_scenes": bot_scenes,
					"introduced_by_action": observed_additions,
				}
			)
		)
	reason_rows.sort_custom(_reason_first)
	var report := {
		"schema": 1,
		"scope": "act1_day1_defense_prefilter_subset",
		"ticks": 0,
		"native_probed": false,
		"cases": capability_cases,
		"ranked_gates": reason_rows,
		"errors": errors,
	}
	print("ACT1_CAPABILITY_JSON=" + JSON.stringify(report))


func _reason_first(a: Dictionary, b: Dictionary) -> bool:
	var left: int = a["scene_count"]
	var right: int = b["scene_count"]
	return str(a["id"]) < str(b["id"]) if left == right else left > right


func _show_blockers(data: Dictionary, key: String) -> String:
	if not data.has(key):
		return "unknown"
	var causes: PackedStringArray = data[key]
	return "none listed" if causes.is_empty() else ", ".join(causes)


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
	if world.supplies.armor != 0 and not Town.first(world):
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
