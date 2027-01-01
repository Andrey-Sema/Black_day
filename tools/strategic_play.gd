extends Node
## Plays the written strategic chapter (data/strategy.json) from its first place to its goal
## without orders in battle: the army only stands where the morning put it. Prints one line a
## battle and one a level. A smoke run and rough numbers, not a verdict on the balance.
## godot --headless --path . res://tools/strategic_play.tscn

const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const RUN := "tool_strategic_play"
const MAX_STEPS := 40
const MAX_BATTLE_STEPS := 300
const SOUTH_FORK := "river_mill"


func _ready() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(db)
	var ok := chapter.valid()
	for error in chapter.errors:
		print(error)
	var south := "--route=south" in OS.get_cmdline_user_args()
	if ok:
		for level: int in [-1, 0, 1]:
			ok = _play(chapter, level, south) and ok
	get_tree().quit(0 if ok else 1)


func _play(chapter: StrategicChapter, level: int, south: bool) -> bool:
	var slot := "%s_%d" % ["south" if south else "level", level + 1]
	var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var campaign := StrategicCampaign.begin(chapter, RUN, slot)
	if campaign == null:
		print("STRATEGIC level=%d not opened" % level)
		return false
	campaign.challenge = level
	var via_mills := south and SOUTH_FORK in chapter.places()
	for i in MAX_STEPS:
		if campaign.at_goal():
			break
		var here := str(campaign.snapshot.turn.position(chapter.army).get("node", ""))
		if here == SOUTH_FORK:
			via_mills = false
		if campaign.snapshot.pending_request() != null:
			if not _battle(campaign, level):
				return false
		elif not campaign.road_encounter().is_empty():
			# The smoke follows the same offered decision as the map. An unfought
			# authored operation on the route cannot be skipped by this choice.
			var contact := campaign.road_encounter()
			if not campaign.choose_road_encounter(
				str(contact["enemy"]), DataConvert.to_int(contact["at_half"]), "bypass"
			):
				print("STRATEGIC contact refused: %s" % campaign.problem)
				return false
			print("STRATEGIC contact level=%d choice=bypass %s" % [level, JSON.stringify(contact)])
		elif (
			campaign.snapshot.turn.is_marching(chapter.army)
			or campaign.march(SOUTH_FORK if via_mills else chapter.goal)
		):
			campaign.advance(StrategicTurn.WEEK_MINUTES)
		else:
			print("STRATEGIC level=%d stopped: %s" % [level, campaign.problem])
			return false
	print(
		(
			"STRATEGIC level=%d goal=%s day=%d gold=%d men=%d"
			% [
				level,
				campaign.at_goal(),
				campaign.snapshot.turn.day(),
				campaign.gold(),
				_men(campaign)
			]
		)
	)
	return campaign.at_goal()


func _battle(campaign: StrategicCampaign, level: int) -> bool:
	var mission := campaign.snapshot.pending_request().mission_id
	var before := _men(campaign)
	var offer := campaign.retinue_offer()
	if DataConvert.to_bool(offer.get("enabled")):
		if not DataConvert.to_bool(offer.get("can_prepare")):
			# Recover only through the same actually funded field-replenishment action.
			if not campaign.recruit():
				print(
					(
						"STRATEGIC level=%d %s no deployable retinue: %s"
						% [level, mission, campaign.problem]
					)
				)
				return false
			offer = campaign.retinue_offer()
		var contribution: Dictionary = offer.get("defaults", {})
		if not campaign.configure_retinue(
			PackedInt32Array(contribution.get("deployed", []) as Array),
			PackedInt32Array(contribution.get("reserve", []) as Array),
			DataConvert.to_int(contribution.get("gold")),
			DataConvert.to_int(contribution.get("powder")),
			str(contribution.get("source", ""))
		):
			print("STRATEGIC level=%d %s retinue refused: %s" % [level, mission, campaign.problem])
			return false
		print(
			(
				"STRATEGIC contribution level=%d mission=%s %s"
				% [level, mission, JSON.stringify(contribution)]
			)
		)
	if not campaign.fight(1):
		print("STRATEGIC level=%d %s not admitted: %s" % [level, mission, campaign.problem])
		return false
	for i in MAX_BATTLE_STEPS:
		if campaign.battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		campaign.battle.step(StoryOperationBattle.MAX_STEP)
	if not campaign.conclude():
		print("STRATEGIC level=%d %s no verdict: %s" % [level, mission, campaign.problem])
		return false
	if campaign.has_pending_defeat():
		var quote := campaign.defeat_quote()
		if quote.is_empty() or not campaign.retreat(str(quote.get("token", ""))):
			print("STRATEGIC level=%d %s retreat refused: %s" % [level, mission, campaign.problem])
			return false
	var last := campaign.snapshot.receipt
	print(
		(
			"STRATEGIC level=%d %s=%s ticks=%d men=%d->%d"
			% [level, mission, last.ending, last.ticks, before, _men(campaign)]
		)
	)
	return true


## Everyone of the army, fit and wounded.
func _men(campaign: StrategicCampaign) -> int:
	var roster: StrategicArmyRoster = campaign.snapshot.estate.rosters.get(campaign.chapter.army)
	var count := 0
	if roster != null:
		for squad in roster.squads():
			count += DataConvert.to_int(squad["fit"]) + (squad["wounded"] as Array).size()
	return count
