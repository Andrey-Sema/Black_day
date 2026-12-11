extends SceneTree
## Dev: how the enemy's daylight gold actually splits between the eastern and the western
## column in story defense (rules: director.west_front_share_percent). No garrison bot: the
## walls stand undefended, so this measures the purse and the hiring, not who wins.
##   godot --headless --path . -s res://tools/front_share_survey.gd -- \
##       [--stories=raven_keep,last_ember] [--days=1,5] [--ticks=6000]
## Per scene and day: the day's budgets (east, west), what each column spent (the camp's
## purchases count to the east), the gold of the squads that entered on each side (free tent
## and mercenary squads included) and the western share of both.

var db: GameDB
var ticks := 6000


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var stories: Array[String] = []
	var days: Array[int] = [1]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--stories="):
			for part in arg.trim_prefix("--stories=").split(","):
				stories.append(part)
		elif arg.begins_with("--days="):
			days.clear()
			for part in arg.trim_prefix("--days=").split(","):
				days.append(part.to_int())
		elif arg.begins_with("--ticks="):
			ticks = arg.trim_prefix("--ticks=").to_int()
	if stories.is_empty():
		stories = ["raven_keep", "white_mill", "ash_citadel", "sable_ford", "last_ember"]
	print(
		(
			"scene | day | east budget | west budget | east spent | west spent"
			+ " | east squads gold | west squads gold | west share spent | west share squads"
		)
	)
	var west_total := 0
	var all_total := 0
	for id in stories:
		for day in days:
			var row := _survey(id, day)
			if row.is_empty():
				continue
			print(" | ".join(row.map(func(v: Variant) -> String: return str(v))))
			west_total += DataConvert.to_int(row[7])
			all_total += DataConvert.to_int(row[6]) + DataConvert.to_int(row[7])
	if all_total > 0:
		print("overall western share of entered squads: %d%%" % (west_total * 100 / all_total))
	quit(0)


func _survey(id: String, day: int) -> Array:
	var node: Dictionary = db.story.nodes.get(id, {})
	if node.is_empty():
		return []
	var state := CampaignState.start(
		db,
		DataConvert.to_int(node["seed"]),
		DataConvert.to_int(node["difficulty"]),
		DataConvert.to_int(node["oaths"])
	)
	state.story_id = id
	StoryAssault.bind_state(state, db)
	if state.story_assault:
		return []
	state.fort["west_field"] = true
	state.fort[CampaignFort.CASTLE] = DataConvert.to_int(node["act"], 1)
	CampaignFort.refit(state, db)
	state.duration = maxi(day, DataConvert.to_int(node["days"]))
	state.day = day
	if not CampaignBattle.begin(state, false):
		return []
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world == null or world.siege == null:
		return []
	var director := world.commander
	var east_budget := director.budget
	var west_budget := director.west_budget
	var seen: Dictionary[int, bool] = {}
	for squad in world.squads:
		seen[squad.id] = true  # the garrison and anything placed before the first tick
	var gold: Array[int] = [0, 0]
	var wall := world.siege.fortress
	for i in ticks:
		world.step()
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		for squad in world.squads:
			if seen.has(squad.id):
				continue
			seen[squad.id] = true
			if squad.team != 1:
				continue
			var west := wall.west_section(squad.assault_lane) or squad.anchor.x < wall.ring.rear_x
			gold[1 if west else 0] += (
				squad.def.cost_gold * squad.members.size() / maxi(1, squad.def.squad_size)
			)
	var camp_spent := world.camp.spent if world.camp != null else 0
	var east_spent := director.spent + camp_spent
	var spent_total := maxi(1, east_spent + director.west_spent)
	var squads_total := maxi(1, gold[0] + gold[1])
	return [
		id,
		day,
		east_budget,
		west_budget,
		east_spent,
		director.west_spent,
		gold[0],
		gold[1],
		"%d%%" % (director.west_spent * 100 / spent_total),
		"%d%%" % (gold[1] * 100 / squads_total),
	]
