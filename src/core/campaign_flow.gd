class_name CampaignFlow
extends RefCounted

const PHASE := CampaignState.Phase

const WORKSHOP_ACTIONS: Array[String] = [
	"promote",
	"school_research",
	"captain_train",
	"captain_hire",
	"captain_assign",
	"captain_study",
	"captain_doctrine",
	"captain_equipment_buy",
	"captain_equipment_craft",
	"captain_equipment_equip",
	"captain_equipment_honor",
]

var test_daily_gold: bool = false
var trial: bool = false  ## the author's test mode (docs/TEST_MODE.md)
var gameplay_recording: GameplayRecording

var state: CampaignState
var requests: Array[PackedStringArray] = []
var db: GameDB
var notice: String = ""
## How many times process() changed the campaign (CampaignPanel.refresh_if_due).
var changes: int = 0
var retry: String = ""
## Roster ids to select once the preparation world is rebuilt (a new hire, posted squads).
var focus: PackedInt32Array = []
## Hiring one after another: the kind whose card was picked last ("" when done). The first right
## click places the new squad, every further one hires another there (stop_recruiting ends it).
var recruiting: StringName = &""
var _recruit: int = -1  ## roster id of the last squad hired that way
var _recruits: PackedInt32Array = []  ## all of them since the card was picked
var _recruit_waits: bool = false  ## it has no place chosen by the player yet


func reset(database: GameDB, seed_id: int, menu: CommanderMenu) -> void:
	db = database
	state = CampaignState.start(db, seed_id, menu.difficulty, menu.oaths)
	requests.clear()
	retry = ""
	notice = ""
	fund_test_dawn(state)


func fund_test_dawn(campaign: CampaignState) -> void:
	if test_daily_gold:
		CampaignLedger.grant_test_dawn(campaign)
	if trial:
		CampaignLedger.mark_trial(campaign)


func checkpoint_path() -> String:
	if trial:
		return "user://trial-checkpoint.json"
	return "user://test-daily-gold-checkpoint.json" if test_daily_gold else CampaignFile.PATH


func receive(action: String, argument: String) -> void:
	var request := PackedStringArray([action, argument])
	if action in WORKSHOP_ACTIONS or action == "stage_expedition":
		request.append(_workshop_context())
	requests.append(request)


## A click belongs to the preparations that were visible when it was queued. Day changes
## and restore/scene switches must not spend gold from a different set of preparations.
func _workshop_context() -> String:
	if state == null:
		return ""
	return "%d/%d/%d" % [state.get_instance_id(), state.day, state.phase]


## Show the map directly on capture; no need to construct another full enemy castle.
func needs_scenario(map_open: bool) -> bool:
	return state.phase != PHASE.DEFEAT and not (map_open and state.story_assault)


func process(world: SimWorld, menu: CommanderMenu, live: SimRunner.Live = null) -> bool:
	if world.cpp_generation != 0 and (live == null or not live.stopped.is_empty()):
		return false
	var day_before := state.day
	var changed := (
		live.settle(state, world) if live != null else CampaignBattle.settle(state, world)
	)
	if changed:
		notice = ""
		if (
			state.story_assault
			and world.assault_player != null
			and world.assault_player.director != null
		):
			if state.day > day_before:
				fund_test_dawn(state)
			# A release in the last combat frame cannot launch tomorrow's assault.
			requests.clear()
			return true
		if (
			state.phase == PHASE.NIGHT
			and state.day == state.duration
			and not state.story_id.is_empty()
		):
			state.advance()
	var queue := requests
	requests = []
	for request in queue:
		if (
			(request[0] in WORKSHOP_ACTIONS or request[0] == "stage_expedition")
			and (request.size() != 3 or request[2] != _workshop_context())
		):
			if notice.is_empty():
				notice = (
					"Preparations changed. Choose the formation again."
					if request[0] == "stage_expedition"
					else "Preparations changed. Choose the workshop action again."
				)
			continue
		var before := _recording_preparation()
		var stocks := CampaignTrace.stocks(state)
		var applied := false
		match request[0]:
			"stage_expedition":
				applied = _expedition_stage(request[1])
			"build_expedition":
				applied = _expedition_build(world, request[1])
			"trial_gold", "trial_stocks", "trial_heal", "trial_skip":
				notice = TrialPowers.apply(state, request[0], request[1].to_int())
				applied = not notice.is_empty()
			"refund_expedition":
				notice = ExpeditionPlan.refund(state, world, StringName(request[1]))
				applied = notice.is_empty()
			_:
				applied = _apply(request[0], request[1], menu)
		CampaignTrace.action(state, request[0], request[1], applied, notice, stocks)
		if not before.is_empty():
			gameplay_recording.prepared(state, request[0], request[1], before)
		changed = applied or changed
	if changed:
		changes += 1
	return changed


func _expedition_stage(argument: String) -> bool:
	var applied := ExpeditionEngineStage.prepare(state, db, DataConvert.parse_json(argument))
	if applied.is_empty():
		notice = ExpeditionEngineStage.REFUSED
		return false
	focus = applied["posts"]
	var engines: int = applied["engines"]
	notice = ExpeditionEngineStage.READY % [focus.size(), engines]
	return true


func _expedition_build(world: SimWorld, argument: String) -> bool:
	var cells := argument.split(" ", false)
	if cells.size() != 3 or not cells[1].is_valid_float() or not cells[2].is_valid_float():
		notice = "Build inside your expedition camp."
		return false
	var kind := StringName(cells[0])
	var point := Vector2(cells[1].to_float(), cells[2].to_float())
	notice = ExpeditionPlan.buy(state, world, kind, point)
	return notice.is_empty()


func _apply(action: String, argument: String, menu: CommanderMenu) -> bool:
	if (
		state.story_assault
		and (
			action
			in [
				"repair_all",
				"fortify",
				"prepare",
				"build",
				"barracks_upgrade",
				"refill",
				"crew",
				"promote",
				"treat",
				"school_research",
				"smithy_crew",
				"repair_gate",
				"stall",
				"market_preorder",
				"ransom",
				"load"
			]
		)
	):
		return false
	return _dispatch(action, argument, menu)


func _dispatch(action: String, argument: String, menu: CommanderMenu) -> bool:
	match action:
		"advance":
			return _advance(menu)
		"load", "retry":
			return _restore(action)
		"hire", "hire_at", "post", "post_line", "post_wall", "compact_wall", "repeat_hires":
			return _deploy(action, argument)
		"repair_all", "fortify", "prepare":
			notice = _work(action)
			return state.can_manage()
		"dismiss":
			notice = "" if state.dismiss(argument.to_int()) else "Choose a squad to dismiss."
		"build":
			notice = state.build(db, argument)
		"barracks_upgrade":
			notice = BarracksUpgrade.raise(state)
		"refill":
			notice = Settlement.refill(state, db, argument.to_int())
		"crew":
			notice = Settlement.crew(state, argument.to_int())
		"promote":
			var choice := argument.split(" ", false)
			if choice.size() != 2 or not choice[0].is_valid_int():
				notice = "Choose a fit squad."
			else:
				notice = Tiltyard.promote(state, db, choice[0].to_int(), StringName(choice[1]))
		"treat":
			var order := argument.split(" ", false)
			if order.size() != 2:
				notice = "This squad has no wounded."
			else:
				notice = Clinic.treat(state, db, order[0].to_int(), order[1].to_int())
		"school_research":
			notice = (
				BowSchool.upgrade(state, argument.to_int())
				if argument.is_valid_int()
				else "Research the previous stage first."
			)
		"captain_train", "captain_hire", "captain_assign", "captain_study", "captain_doctrine":
			notice = _officer_action(action, argument)
		"captain_equipment_buy", "captain_equipment_craft":
			notice = _equipment_action(action, argument)
		"captain_equipment_equip", "captain_equipment_honor":
			notice = _equipment_action(action, argument)
		"smithy_crew":
			notice = CampaignSmithy.crew(state, argument.to_int())
		"repair_gate":
			notice = CampaignEvents.repair_gate(state)
		"gear":
			var parts := argument.split(" ")
			if parts.size() != 2:
				notice = "Choose a hero and an item."
			else:
				notice = HeroProgress.equip(state, parts[0].to_int(), parts[1].to_int(), db)
		"mastery":
			var choice := argument.split(" ")
			if choice.size() != 2:
				notice = "Choose a hero and a path."
			else:
				notice = HeroProgress.choose_mastery(state, choice[0].to_int(), choice[1], db)
		"banner":
			if state.can_manage():
				state.heraldry = clampi(argument.to_int(), 0, 3)
				notice = ""
		"stock":
			notice = state.stock(argument)
		"doctrine":
			notice = Doctrine.buy(state, db, argument)
		"stall":
			notice = TownLife.buy_named(state, argument)
		"market_preorder":
			notice = TownLife.reserve_stall(state, argument)
		"ransom":
			notice = "Ransom paid · +%d gold" % state.ransom()
		_:
			return false
	return state.can_manage() and notice.is_empty()


func _equipment_action(action: String, argument: String) -> String:
	var equipment := state.captains.equipment
	var fields := argument.split(" ", false)
	match action:
		"captain_equipment_buy":
			if fields.size() == 2 and fields[0].is_valid_int():
				return equipment.buy(state, db, fields[0].to_int(), StringName(fields[1]))
		"captain_equipment_craft":
			return equipment.craft(state, db, StringName(argument))
		"captain_equipment_equip":
			if fields.size() == 3 and fields[0].is_valid_int() and fields[2].is_valid_int():
				return equipment.equip(
					state, db, fields[0].to_int(), StringName(fields[1]), fields[2].to_int()
				)
		"captain_equipment_honor":
			return equipment.learn_honor(state, db)
	return "Choose an offered item."


func _officer_action(action: String, argument: String) -> String:
	var fields := argument.split(" ", false)
	if fields.is_empty() or not fields[0].is_valid_int():
		return "Choose a squad or an officer."
	var id := fields[0].to_int()
	if fields.size() == 1:
		if action == "captain_train":
			return state.captains.train(state, db, id)
		if action == "captain_hire":
			return state.captains.hire(state, db, id)
	var notice_text := "Choose a squad or an officer."
	if fields.size() == 2:
		match action:
			"captain_assign":
				if fields[1].is_valid_int():
					notice_text = state.captains.assign(state, db, id, fields[1].to_int())
			"captain_study":
				notice_text = state.captains.study(state, db, id, StringName(fields[1]))
			"captain_doctrine":
				var doctrine := &"" if fields[1] == "0" else StringName(fields[1])
				notice_text = state.captains.select_doctrine(state, id, doctrine)
	return notice_text


## Keep work between battles: repair everything, fortify as before, or both and rehire.
func _work(action: String) -> String:
	match action:
		"repair_all":
			return CampaignFort.repair_all(state, db)
		"fortify":
			return CampaignFort.rebuild(state, db)
	return "\n".join(CampaignPrep.morning(state, db))


## Hires squads (a single hire is then selected for placement) or posts squads
## ("x y id id ..." on ground, "x y x y id id ..." along a line, "section 0 id id ..." for an
## explicit wall).
func _deploy(action: String, argument: String) -> bool:
	if action == "repeat_hires":
		notice = state.repeat_hires(db)
		return state.can_manage()
	if action == "hire":
		return _hire(StringName(argument))
	if action == "hire_at":
		var order := argument.split(" ", false, 1)
		if order.size() != 2 or not _hire(StringName(order[0])):
			return false
		_deploy("post_wall" if order[1].ends_with(" wall") else "post", _hired_place(order[1]))
		return true
	var values := argument.split(" ", false)
	var first := 4 if action == "post_line" else 2
	if values.size() <= first:
		return false
	var ids := PackedInt32Array()
	for index in range(first, values.size()):
		ids.append(values[index].to_int())
	var point := Vector2(values[0].to_float(), values[1].to_float())
	var section := values[0].to_int() if action in ["post_wall", "compact_wall"] else -1
	if action == "post_line":
		var end := Vector2(values[2].to_float(), values[3].to_float())
		notice = CampaignDeployment.post_line(state, db, ids, point, end)
	else:
		notice = CampaignDeployment.post(state, db, ids, point, section, action == "compact_wall")
	focus = ids
	if notice.is_empty() and _recruit in ids and not recruiting.is_empty():
		_recruit_waits = false
		notice = "Right-click again to hire another such squad here. Left-click to finish."
	return state.can_manage()


func _hire(kind: StringName) -> bool:
	notice = state.hire(db, kind)
	if not notice.is_empty():
		return false
	if recruiting != kind:
		stop_recruiting()
	recruiting = kind
	_recruit = state.next_id - 1
	_recruits.append(_recruit)
	_recruit_waits = true
	focus = PackedInt32Array([_recruit])
	notice = "Right-click where the new squad should stand."
	return true


func _hired_place(place: String) -> String:
	return "%s %d" % [place.trim_suffix(" wall"), _recruit]


func stop_recruiting() -> void:
	recruiting = &""
	_recruit = -1
	_recruits.clear()
	_recruit_waits = false


## True only for work already applied to the fort. A refused order still updates notice.
## MOUNT queues deployment for process(), which owns its subsequent rebuild.
func fortify(world: SimWorld, command: SiegeCommand) -> bool:
	var before := _recording_preparation()
	var applied := _apply_fortification(world, command)
	# MOUNT is deferred to post_wall with roster ids; do not count the intent twice.
	if not before.is_empty() and command.operation != SiegeCommand.Action.MOUNT:
		gameplay_recording.prepared(state, "fortification", command.to_dict(), before)
	return applied


func _recording_preparation() -> Dictionary:
	return {} if gameplay_recording == null else gameplay_recording.snapshot_preparation(state)


func _apply_fortification(world: SimWorld, command: SiegeCommand) -> bool:
	if state.story_assault:
		return false
	if command.operation == SiegeCommand.Action.BUILD_BUILDING:
		notice = state.build(db, String(command.profile), command.point)
	elif command.operation == SiegeCommand.Action.AIM_TOWER:
		var site := command.spot
		notice = CampaignTowerAim.turn(state, db, command.profile, site, command.point)
	elif command.operation == SiegeCommand.Action.DEMOLISH:
		var before := state.gold
		if command.profile == SiegeCommand.DEMOLISH_FIELD_WALL:
			notice = CampaignDemolition.field_wall(state, db, command.point)
		elif command.profile == SiegeCommand.DEMOLISH_RAMPART:
			notice = CampaignDemolition.rampart(state, db, world, command.target)
		else:
			notice = (
				CampaignDemolition.work(state, db, command.point)
				if command.point.is_finite()
				else CampaignDemolition.wall_tower(state, db, command.target, command.spot)
			)
		if notice.is_empty():
			var delta := state.gold - before
			notice = (
				"Ruins cleared for %d gold." % -delta
				if delta < 0
				else "Demolished: %d gold came back." % delta
			)
			return true
	elif command.operation != SiegeCommand.Action.MOUNT:
		if command.operation == SiegeCommand.Action.BUILD_WALL_TOWER:
			notice = WallTowerWorks.blocker(world.siege, command.target, command.profile, world)
			if not notice.is_empty():
				return false
		notice = CampaignFort.change(
			state,
			db,
			command.operation,
			command.target,
			command.profile,
			command.spot,
			command.point
		)
	else:
		if world.siege == null:
			return false
		var section := world.siege.fortress.segment(command.target)
		if section != null:
			post(world, command.squad_ids, world.siege.fortress.center(section), section.index)
		return false
	return notice.is_empty()


## Asks to post the squads [param squad_ids] of the preparation [param world] at [param point].
func post(
	world: SimWorld,
	squad_ids: PackedInt32Array,
	point: Vector2,
	section: int = -1,
	compact := false
) -> void:
	if world.supplies == null:
		return
	var argument := "%d 0" % section if section >= 0 else "%.1f %.1f" % [point.x, point.y]
	var action := "compact_wall" if compact else ("post_wall" if section >= 0 else "post")
	var listed := _roster_ids(world, squad_ids)
	# The world on the screen may still select an earlier recruit: a fast series of clicks.
	if not recruiting.is_empty() and listed.strip_edges().to_int() in _recruits:
		if not _recruit_waits:
			receive("hire_at", "%s %s%s" % [recruiting, argument, " wall" if section >= 0 else ""])
			return
		listed = " %d" % _recruit
	receive(action, argument + listed)


## Asks to post them along the line from [param from] to [param to].
func post_line(world: SimWorld, squad_ids: PackedInt32Array, from: Vector2, to: Vector2) -> void:
	if world.supplies != null:
		var line := "%.1f %.1f %.1f %.1f" % [from.x, from.y, to.x, to.y]
		receive("post_line", line + _roster_ids(world, squad_ids))


static func _roster_ids(world: SimWorld, squad_ids: PackedInt32Array) -> String:
	var listed := ""
	for roster_id: int in world.supplies.deployment:
		if world.supplies.deployment[roster_id] in squad_ids:
			listed += " %d" % roster_id
	return listed


## Squad ids in [param world] of the roster squads waiting in [member focus]; clears it.
func take_focus(world: SimWorld) -> PackedInt32Array:
	var squads := PackedInt32Array()
	if world.supplies != null:
		for roster_id in focus:
			if world.supplies.deployment.has(roster_id):
				squads.append(world.supplies.deployment[roster_id])
	focus = PackedInt32Array()
	return squads


func _restore(action: String) -> bool:
	if state.has_trial(CampaignState.Trial.IRONMAN):
		notice = "Challenge: no second chances, the campaign cannot be reloaded."
		return false
	var checkpoint := action == "load"
	var restored := (
		CampaignFile.load_checkpoint(db, checkpoint_path())
		if checkpoint
		else CampaignCodec.decode(retry, db)
	)
	if restored == null:
		CampaignTrace.unread("checkpoint" if checkpoint else "morning")
		notice = "No readable checkpoint." if checkpoint else "No morning preparations to restore."
		return false
	state = restored
	notice = "Checkpoint loaded." if checkpoint else "Morning preparations restored."
	return true


func _advance(menu: CommanderMenu) -> bool:
	notice = ""
	if state.phase == PHASE.MORNING and SceneCalendar.quiet(state):
		SceneCalendar.rest(state)
	if state.phase == PHASE.MORNING:
		if state.fit_count() == 0:
			notice = "Hire a fit squad before starting the battle."
			return false
		if state.day == 1 and state.story_id.is_empty():
			state.difficulty = menu.difficulty
			state.oaths = menu.oaths
			state.trials = menu.trials
		retry = CampaignCodec.encode(state)
		return CampaignBattle.begin(state, false)
	if state.phase != PHASE.NIGHT:
		return false
	if CampaignBattle.raid_due(state):
		return CampaignBattle.begin(state, true)
	state.advance()
	if state.phase == PHASE.MORNING:
		if state.story_assault:
			StoryAssault.fund(state, db)
		else:
			LimitsReset.dawn(state, db)
			Doctrine.grant(state, db)
			var arrived := CampaignEvents.arrive(state, db)
			if not arrived.is_empty():
				state.summary += "\n" + arrived
	fund_test_dawn(state)
	if state.phase == PHASE.VICTORY and state.story_id.is_empty():
		PlatformProgress.record_campaign(state)
	if not state.story_id.is_empty():
		return true
	var error := CampaignFile.save(state, checkpoint_path())
	notice = "Day saved." if error == OK else "Checkpoint write failed (%s)." % error_string(error)
	return true
