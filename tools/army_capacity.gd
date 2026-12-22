extends SceneTree
## Army capacity survey (big garrison, docs/BALANCE.md): the scripted garrison StoryBot plays
## one Act 1 route in order through StoryProfile, as tools/story_chain.gd does, so the roster
## and gold carry between scenes. Every morning it prints the squad cap, the squads and fit
## soldiers the bot has after its purchases, the morning's gold, and the ceiling: the soldiers
## the keep could hold that morning if all its gold went into barracks, their upgrades and the
## cheapest soldiers (militia), up to the cap. A lost scene ends the route.
## Usage: godot --headless --path . -s res://tools/army_capacity.gd -- [--bot=veteran]
##   [--route=raven_keep,salt_road,...] (default: the main Act 1 route)
##   [--no-battles] (no battles: every day is counted won with no reward, for a quick look at
##   the caps; the gold column then lacks battle rewards)
##   [--keep-going] (a lost battle does not end the route: the day goes on from its morning
##   with no reward and no damage, and its row is marked; the scripted bot loses days a
##   player holds, and the table is about the limits, not about the bot)

const ROUTE: PackedStringArray = [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
]
## The cheapest soldiers for the ceiling: most soldiers a coin, no building needed.
const FILLER: StringName = &"militia"

var db: GameDB
var veteran: bool = false
var battles: bool = true
var keep_going: bool = false
var route: PackedStringArray = ROUTE
var _lost: PackedStringArray = []


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	# The bot fills the whole keep here; the story tests keep its old armies.
	StoryBot.big_garrison = true
	for arg in OS.get_cmdline_user_args():
		if arg == "--bot=veteran":
			veteran = true
		elif arg == "--no-battles":
			battles = false
		elif arg == "--keep-going":
			keep_going = true
		elif arg.begins_with("--route="):
			route = PackedStringArray(arg.trim_prefix("--route=").split(","))
	print(
		(
			"| Scene | Day | Cap | Cap (all barracks) | Squads | Soldiers | Gold at dawn"
			+ " | Gold after prep | Ceiling squads | Ceiling soldiers |"
		)
	)
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	_route()
	if not _lost.is_empty():
		print("Lost battles the route went past: %s" % ", ".join(_lost))
	quit()


func _route() -> void:
	var profile := StoryProfile.new()
	profile.name = "capacity"
	for id in route:
		if id not in profile.unlocked(db.story):
			print("%s is not unlocked after %s" % [id, ", ".join(profile.completed)])
			return
		profile.prepare(db, id)
		if not _play(profile):
			print("Lost %s on day %d (%s)" % [id, profile.battle.day, _phase(profile.battle)])
			return
		if not profile.record_victory(db):
			print("%s: the victory was not recorded" % id)
			return
		_between_scenes(profile)


func _between_scenes(profile: StoryProfile) -> void:
	var options := profile.research_options(db.story)
	if not options.is_empty():
		profile.research(db.story, str((options[0] as Dictionary)["id"]))
	if profile.completed.size() >= 4 and profile.specialty.is_empty():
		profile.specialize(db.story, "artillery")
	if not profile.relics.is_empty() and profile.equipped.is_empty():
		profile.equip(profile.relics[0])
	var bought := true
	while bought:
		bought = false
		for branch: String in ["garrison", "artillery", "masonry"]:
			bought = profile.upgrade_keep(db.rules.keep, db.story, branch) or bought


func _play(profile: StoryProfile) -> bool:
	var state := profile.battle
	while state.phase != CampaignState.Phase.VICTORY:
		var dawn := state.gold
		var ceiling := _ceiling(state)
		StoryBot.prepare(db, state, false, veteran)
		_row(state, dawn, ceiling)
		var morning := CampaignCodec.encode(state)
		if not battles:
			state.phase = CampaignState.Phase.NIGHT
		elif not CampaignBattle.begin(state, false) or not _battle(state):
			if not keep_going:
				return false
			state = _resume(profile, morning, "d%d" % state.day)
		if battles and CampaignBattle.raid_due(state):
			var evening := CampaignCodec.encode(state)
			if not CampaignBattle.begin(state, true) or not _battle(state):
				if not keep_going:
					return false
				state = _resume(profile, evening, "n%d" % state.day)
		state.ransom()
		if not state.advance():
			if not keep_going:
				return false
			print("| %s | d%d: no dawn from %s |" % [state.story_id, state.day, _phase(state)])
			state.phase = CampaignState.Phase.NIGHT
			if not state.advance():
				return false
	return true


static func _phase(state: CampaignState) -> String:
	return str(CampaignState.Phase.keys()[state.phase])


## After a lost battle (--keep-going): the campaign as it stood before it, at night.
func _resume(profile: StoryProfile, before: String, when: String) -> CampaignState:
	var state := CampaignCodec.decode(before, db)
	state.phase = CampaignState.Phase.NIGHT
	profile.battle = state
	_lost.append("%s %s" % [state.story_id, when])
	print("| %s | lost %s: no reward, the route goes on |" % [state.story_id, when])
	return state


func _battle(state: CampaignState) -> bool:
	var world := StoryBot.fight(db, state, veteran)
	if world.get_winner() != 0:
		return false
	return CampaignBattle.settle(state, world)


func _row(state: CampaignState, dawn: int, ceiling: Vector2i) -> void:
	print(
		(
			"| %s | %d | %d | %d | %d | %d | %d | %d | %d | %d |"
			% [
				state.story_id,
				state.day,
				state.squad_cap(),
				_full_cap(state),
				state.roster.size(),
				state.fit_count(),
				dawn,
				state.gold,
				ceiling.x,
				ceiling.y,
			]
		)
	)


## The cap with every barracks built and raised, on top of today's other slots.
func _full_cap(state: CampaignState) -> int:
	var economy := state.economy
	var missing := economy.max_barracks - state.building_count("barracks")
	var unraised := economy.max_barracks - BarracksUpgrade.raised(state)
	return (
		state.squad_cap()
		+ missing * economy.barracks_squads
		+ unraised * economy.barracks_upgrade_squads
	)


## Squads and fit soldiers on a copy of the morning when all its gold buys room and militia:
## a squad while there is room, else a barracks, else a barracks upgrade.
func _ceiling(state: CampaignState) -> Vector2i:
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if copy == null:
		return Vector2i(-1, -1)
	while true:
		if copy.roster.size() < copy.squad_cap():
			if not copy.hire(db, FILLER).is_empty():
				break
		elif copy.can_build("barracks") and copy.gold >= copy.building_price("barracks"):
			if not copy.build(db, "barracks").is_empty():
				break
		elif BarracksUpgrade.can_raise(copy) and copy.gold >= BarracksUpgrade.price(copy):
			if not BarracksUpgrade.raise(copy).is_empty():
				break
		else:
			break
	return Vector2i(copy.roster.size(), copy.fit_count())
