class_name OrderMonkey
extends RefCounted
## Plays a castle's battle giving seeded random orders, sensible and absurd ones alike: dead
## squads, enemies, places off the map, several orders in one pause. Nothing a player clicks
## may stop the C++ owner. tests/sim/test_order_monkey.gd plays a few seeds, the wide sweep is
## tools/order_monkey.gd.

const KINDS: PackedStringArray = [
	"move",
	"form_line",
	"form_line",
	"attack",
	"attack_move",
	"retreat",
	"sortie",
	"set_formation",
	"set_stance",
	"set_fire_mode",
	"hero",
	"siege",
	"siege",
	"siege",
	"battery_focus",
]
## Every siege action a battle allows, and a few it must refuse.
const WORKS: PackedInt32Array = [0, 1, 2, 3, 4, 4, 4, 5, 6, 7, 8, 9, 10, 14, 17, 24, 26, 27, 99]
const CROWDS: PackedInt32Array = [1, 1, 2, 5, 30, 500]
const ORDERS: PackedInt32Array = [0, 1, 2, 12]
const STEPS: PackedInt32Array = [1, 1, 4, 16]
const ODD_IDS: PackedInt64Array = [-1, 0, 1, 99999, -9223372036854775807, 9223372036854775807]

var world: SimWorld
var runner: SimRunner
var state: CampaignState
var replay: Replay
var taken: Array[SimCommand] = []
var given: int = 0
var after_step: Callable = Callable()  ## called with the world after every step
var _rng := RandomNumberGenerator.new()


## Opens [param scene] with [param men] more soldiers; false when there is no such battle.
func open(db: GameDB, scene: String, seed_value: int, men: int = 0) -> bool:
	_rng.seed = seed_value
	state = TrialPowers.open_scene(db, scene, StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	state.earn(CampaignLedger.TRIAL_REASON, 900000)
	_hire(db, men)
	var night := _rng.randi() % 3 == 0
	if night:
		state.phase = CampaignState.Phase.NIGHT
	if not CampaignBattle.begin(state, night):
		state.phase = CampaignState.Phase.MORNING
		if not CampaignBattle.begin(state, false):
			return false
	replay = CampaignBattle.scenario(state, db)
	world = BattleSetup.from_replay(db, replay)
	runner = SimRunner.new(world, false)
	return _begin(runner, 5)


## Plays up to [param ticks]; returns what went wrong, or "".
func play(ticks: int) -> String:
	while world.tick < ticks and runner.live.winner == SimWorld.NO_WINNER:
		for i in ORDERS[_rng.randi() % ORDERS.size()]:
			var order := _order()
			given += 1
			if order != null and runner.queue_command(order):
				taken.append(order)
		runner.start(STEPS[_rng.randi() % STEPS.size()])
		runner.collect()
		if not runner.live.stopped.is_empty():
			return runner.live.stopped
		if runner.live.dropped > 0:
			return "orders taken back: %s" % runner.live.last_drop
		if after_step.is_valid():
			after_step.call(world)
		for unit in world.units:
			if not unit.pos.is_finite():
				return "soldier %d has no place at tick %d" % [unit.id, world.tick]
	return ""


## Loads the battle as a saved one: the same orders must lead to the same battle.
func reloads(db: GameDB) -> bool:
	replay.commands.assign(taken)
	var text := JSON.stringify(replay.to_dict())
	var saved := Replay.from_dict(DataConvert.parse_json(text) as Dictionary)
	var other := BattleSetup.from_replay(db, saved)
	var next := SimRunner.new(other, false)
	return (
		_begin(next, 6)
		and next.live.restore(
			other, world.tick, BattleWitness.taken_orders(saved), BattleSave.Proof.claim(world)
		)
	)


func _begin(owner: SimRunner, generation: int) -> bool:
	if state.story_assault:
		return owner.begin_assault(state, generation)
	return owner.begin_defense(state, generation)


func _hire(db: GameDB, men: int) -> void:
	var offers: Array[UnitDef] = []
	for kind: StringName in db.units:
		if db.get_unit(kind).is_player_offer():
			offers.append(db.get_unit(kind))
	while state.can_build("barracks") and state.squad_cap() * 8 < men:
		state.build(db, "barracks")
	var hired := 0
	while hired < men and state.roster.size() < state.squad_cap():
		var def := offers[_rng.randi() % offers.size()]
		state.reinforce(def)
		hired += def.squad_size


func _place() -> Array:
	match _rng.randi() % 30:
		0:
			return [INF, 0.0]
		1:
			return [NAN, NAN]
		2:
			return [1e38, -1e38]
	return [_rng.randf_range(-50, world.siege.fortress.x + 900), _rng.randf_range(-50, 2300)]


func _id_of(ids: PackedInt32Array) -> int:
	if ids.is_empty() or _rng.randi() % 20 == 0:
		return ODD_IDS[_rng.randi() % ODD_IDS.size()]
	return ids[_rng.randi() % ids.size()]


## Hires, engines and camp buildings of an expedition.
func _storm_order() -> SimCommand:
	var assault := world.assault_player
	var tick := world.tick + 1
	var machines := world.siege.machines
	var engine := _rng.randi() % 30 if machines.is_empty() else 0
	if not machines.is_empty():
		engine = machines[_rng.randi() % machines.size()].id
	var spot := _place()
	var x: float = spot[0]
	var y: float = spot[1]
	match _rng.randi() % 5:
		0:
			return AssaultPlayerCommand.order_engine(tick, engine, _rng.randi() % 40 - 1)
		1:
			return AssaultPlayerCommand.hold_engine(tick, engine)
		2:
			return AssaultPlayerCommand.hire(tick, _any(assault.offers.keys()))
		3:
			return AssaultPlayerCommand.hire_engine(tick, _any(assault.engine_offers.keys()))
	return AssaultPlayerCommand.build_camp(tick, _any(StoryFieldCamp.BUILDINGS), Vector2(x, y))


func _any(names: Array) -> StringName:
	return &"nobody" if names.is_empty() else StringName(str(names[_rng.randi() % names.size()]))


func _order() -> SimCommand:
	if world.assault_player != null and _rng.randi() % 3 == 0:
		return _storm_order()
	var own := PackedInt32Array()
	var foes := PackedInt32Array()
	for squad in world.squads:
		if not squad.is_alive():
			continue
		if squad.team == int(world.attacker_controlled):
			own.append(squad.id)
		else:
			foes.append(squad.id)
	var ids := {}
	for i in mini(CROWDS[_rng.randi() % CROWDS.size()], own.size()):
		ids[_id_of(own)] = true
	var data := {
		"type": KINDS[_rng.randi() % KINDS.size()],
		"tick": world.tick + 1,
		"squad_ids": ids.keys(),
		"squad_id": _id_of(own),
		"target_id": _id_of(foes),
		"queued": _rng.randi() % 4 == 0,
		"resize": _rng.randi() % 3 == 0,
		"amount": 1,
		"site": _rng.randi() % 40,
		"engine": 1 + _rng.randi() % 30,
		"point": _place(),
		"start": _place(),
		"end": _place(),
		"rally": _place(),
	}
	for key: String in ["formation", "stance", "fire_mode", "arrangement"]:
		data[key] = _rng.randi() % 5 - 1
	if data["type"] == "siege":
		_make_siege_order(data, ids.keys())
	return SimCommand.from_dict(data)


func _make_siege_order(data: Dictionary, ids: Array) -> void:
	if _rng.randi() % 8 > 0:
		data.erase("point")
	data["operation"] = WORKS[_rng.randi() % WORKS.size()]
	data["squad_ids"] = ids.slice(0, 1 + _rng.randi() % 2)
	var machines := world.siege.machines
	if _rng.randi() % 2 == 0 and not machines.is_empty():
		data["target"] = machines[_rng.randi() % machines.size()].id
	else:
		data["target"] = _rng.randi() % 70
