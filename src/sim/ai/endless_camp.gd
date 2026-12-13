class_name EndlessCamp
extends RefCounted
## Rounds and the war chest of the endless siege (AssaultDirector.camp). Waves come in rounds
## of rules.director.endless_round_waves; once a round's attackers are gone (or after
## endless_clear_ticks at most) a truce of endless_truce_ticks follows, in which the garrison
## repairs the walls, hires and dismisses squads with the war chest (EndlessCommand). Kills
## fill the chest like campaign loot (economy.loot_per_kill + economy.kill_bounty).

enum Stage { WAVES, CLEARING, TRUCE }

var rules: RulesCatalog.Director
var economy: RulesCatalog.Economy
var stage: Stage = Stage.WAVES
## The war chest, masked in memory (GuardedInt): a forged chest also fails the battle's
## re-play (BattleWitness).
var gold: int:
	get:
		return _gold.value()
	set(amount):
		_gold.store(amount)
## Rounds held so far (each one pays endless_round_gold at its truce).
var rounds: int = 0
## CLEARING: tick the truce starts even with attackers left; TRUCE: tick it ends.
var stage_end: int = 0
## Squads hired so far: spreads the newcomers over the courtyard.
var hired: int = 0
var powder: int = 0
## Total spoils this round; old recordings also use it to enforce their round allowance.
var round_spoils: int = 0
var siege_tuning: bool
var castle_balance: bool

var _gold := GuardedInt.new()


func _init(
	p_rules: RulesCatalog.Director, p_economy: RulesCatalog.Economy, p_siege_tuning: bool = false
) -> void:
	siege_tuning = p_siege_tuning
	rules = p_rules
	economy = p_economy
	gold = mini(rules.endless_start_gold, economy.gold_limit)
	powder = mini(economy.start_powder, economy.base_powder)


func enable_castle_balance() -> void:
	if not castle_balance:
		castle_balance = true
		earn(400)


func in_truce() -> bool:
	return stage == Stage.TRUCE


## Ticks left of the running truce (0 outside one).
func truce_left(tick: int) -> int:
	return maxi(0, stage_end - tick) if stage == Stage.TRUCE else 0


func earn(amount: int) -> int:
	var added := clampi(amount, 0, economy.gold_limit - gold)
	gold += added
	return added


func spend_powder(amount: int) -> bool:
	if powder < amount:
		return false
	powder -= amount
	return true


func can_buy_powder() -> bool:
	return gold >= economy.powder_price and powder < economy.base_powder


func buy_powder() -> void:
	if can_buy_powder():
		gold -= economy.powder_price
		powder = mini(economy.base_powder, powder + economy.powder_shipment)


func earn_spoils(amount: int) -> int:
	var credit := amount if siege_tuning else mini(amount, rules.endless_spoils_cap - round_spoils)
	var added := earn(credit)
	round_spoils += added
	return added


## Gold for an enemy [param def] killed by the garrison.
func record_kill(def: UnitDef) -> void:
	var bounty := economy.kill_bounty
	var loot := roundi(economy.loot_per_kill)
	if not bounty.is_empty():
		loot += bounty[clampi(def.tier - 1, 0, bounty.size() - 1)]
	if siege_tuning:
		loot += economy.battle_kill_gold_add
	earn_spoils(loot)


func repair_price() -> int:
	return CampaignFort.repair_base(economy, siege_tuning)


func wall_repair_price() -> int:
	return CampaignFort.wall_repair_price(economy, siege_tuning, castle_balance)


## Called by the director after it sends wave [param waves]: the last wave of a round starts
## waiting for the field to clear.
func wave_sent(tick: int, waves: int) -> void:
	if waves % rules.endless_round_waves == 0:
		stage = Stage.CLEARING
		stage_end = tick + rules.endless_clear_ticks


## Advances the rounds; true while waves may come.
func update(world: SimWorld) -> bool:
	match stage:
		Stage.CLEARING:
			var gone := world.alive_count(1) == 0
			gone = gone or world.routed_for(1, SimWorld.ROUT_VICTORY_TICKS)
			var clear := gone and world.siege.active_engine_count() == 0
			if gone and not clear:
				_abandon_engines(world)  # no one left to work them
				clear = true
			if clear or world.tick >= stage_end:
				_open_truce(world)
			return false
		Stage.TRUCE:
			if world.tick < stage_end:
				if world.siege.night_repair_enabled() and world.tick % SimWorld.TICK_RATE == 0:
					EndlessCommand.repair_all(world, self)
				return false
			stage = Stage.WAVES
			round_spoils = 0
			AssaultDirector.announce(world, "The truce is over: the next round begins")
	return true


## Ends the truce now (the player is ready).
func end_truce(tick: int) -> void:
	if stage == Stage.TRUCE:
		stage_end = tick


static func _abandon_engines(world: SimWorld) -> void:
	for machine in world.siege.machines:
		if machine.active() and machine.profile.mode != &"camp":
			machine.state = SiegeMachine.State.SPENT


func _open_truce(world: SimWorld) -> void:
	_abandon_engines(world)  # the truce holds: nothing keeps battering the walls
	stage = Stage.TRUCE
	stage_end = world.tick + rules.endless_truce_ticks
	rounds += 1
	earn(rules.endless_round_gold)
	AssaultDirector.announce(
		world,
		"Truce: %d s to repair the walls and hire troops · %d gold",
		[rules.endless_truce_ticks / SimWorld.TICK_RATE, gold]
	)


## Most defender squads the garrison may field (the campaign's full barracks).
func squad_limit() -> int:
	return economy.squad_cap + economy.barracks_squads * economy.max_barracks


## Refund for dismissing [param squad]: half its price for the soldiers still standing.
static func refund(squad: SimSquad) -> int:
	var standing := 0
	for unit in squad.members:
		standing += int(unit.is_alive())
	return squad.def.cost_gold * standing / maxi(1, squad.def.squad_size) / 2


## Where the next hired squad musters: in the courtyard behind the gate, spread out.
func muster_point(world: SimWorld) -> Vector2:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var depth := 150.0 + float(hired % 3) * 70.0
	var side := float((hired / 3) % 5 - 2) * 70.0
	return world.clamp_to_field(wall.face(gate, 0, depth) + Vector2(0.0, side))


func checksum() -> int:
	return hash([stage, gold, rounds, stage_end, hired, powder, round_spoils])
