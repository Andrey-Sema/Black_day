extends SceneTree
## Fortification probe: the survey garrison (StoryBot) plays story scenes and spends the gold
## it has left after its morning on one extra purchase. Comparing purchases shows which
## towers, upgrades and traps change the outcome (docs/BALANCE.md, "Башни и ловушки").
## Usage: godot --headless -s res://tools/fort_probe.gd -- --buy=tower:watch:2
##   --buy=none | tower:KIND:N | trap:KIND:N | upgrade:power:N | upgrade:range:N
##   (upgrades go to the bow tower of the starting keep; towers and traps go to the free
##   sections nearest the gate), --challenge=1 (hard), --every=3 (every third scene).

var db: GameDB
var buy: PackedStringArray = ["none"]
var spent: int = 0
var survivors: int = 0
var walls: float = 0.0
var battles: int = 0


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var challenge := 1
	var every := 3
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--buy="):
			buy = arg.trim_prefix("--buy=").split(":")
		elif arg.begins_with("--challenge="):
			challenge = arg.trim_prefix("--challenge=").to_int()
		elif arg.begins_with("--every="):
			every = maxi(1, arg.trim_prefix("--every=").to_int())
	var held := 0
	var played := 0
	for index in range(0, db.story.order.size(), every):
		played += 1
		if _scene(db.story.order[index], challenge):
			held += 1
	var fights := maxi(1, battles)
	print(
		(
			"| %s | %d/%d | %.1f | %d%% | %d |"
			% [
				":".join(buy),
				held,
				played,
				float(survivors) / fights,
				roundi(walls * 100.0 / fights),
				spent / fights
			]
		)
	)
	quit()


func _scene(id: String, challenge: int) -> bool:
	var row := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	state.challenge = challenge
	while state.phase != CampaignState.Phase.VICTORY:
		StoryBot.prepare(db, state)
		var before := state.gold
		_purchase(state)
		spent += before - state.gold
		if not CampaignBattle.begin(state, false) or not _battle(state):
			return false
		if CampaignBattle.raid_due(state):
			if not CampaignBattle.begin(state, true) or not _battle(state):
				return false
		state.ransom()
		if not state.advance():
			return false
	return true


func _battle(state: CampaignState) -> bool:
	var world := StoryBot.fight(db, state)
	battles += 1
	for unit in world.units:
		if unit.team == 0 and unit.is_alive():
			survivors += 1
	var total := 0
	var left := 0
	for section in world.siege.fortress.segments:
		total += section.max_hp
		left += section.hp
	walls += float(left) / maxf(1.0, float(total))
	if world.get_winner() != 0:
		return false
	return CampaignBattle.settle(state, world)


func _purchase(state: CampaignState) -> void:
	if buy.size() < 3:
		return
	var kind := StringName(buy[1])
	var count := buy[2].to_int()
	var gate := (state.fort["walls"] as Array).size() / 2
	var order: Array[int] = [gate]
	for step in range(1, gate + 1):
		order.append(gate - step)
		order.append(gate + step)
	match buy[0]:
		"tower":
			_place(state, order, SiegeCommand.Action.BUILD_TOWER, kind, count)
		"trap":
			_place(state, order, SiegeCommand.Action.BUILD_TRAP, kind, count)
		"upgrade":
			var action := SiegeCommand.Action.UPGRADE_POWER
			if kind == &"range":
				action = SiegeCommand.Action.UPGRADE_RANGE
			var bow := _bow_site(state)
			if bow < 0:
				return
			var section := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
			var index := section.section_at(bow).index
			for i in count:
				CampaignFort.change(state, db, action, index, &"", bow)


func _place(
	state: CampaignState,
	order: Array[int],
	action: SiegeCommand.Action,
	kind: StringName,
	count: int
) -> void:
	var placed := 0
	for section in order:
		if placed >= count:
			return
		var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
		var middle := SiegeBattle.default_site(wall.segments[section])
		var band := wall.segments[section].band
		var depth := roundi((band.y - band.x) * 0.35)
		var sites: Array[int] = [middle, middle - depth, middle + depth]
		if action == SiegeCommand.Action.BUILD_TRAP:
			sites = [-1]
		for site in sites:
			if CampaignFort.change(state, db, action, section, kind, site).is_empty():
				placed += 1
				break


func _bow_site(state: CampaignState) -> int:
	var towers: Dictionary = state.fort.get("towers", {})
	for key: String in towers:
		var row: Dictionary = towers[key]
		if str(row.get("kind")) == "arrow":
			return DataConvert.to_int(row.get("site"))
	return -1
