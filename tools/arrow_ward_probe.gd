extends SceneTree
## Arrow ward probe (0.15.0): equal-gold archers shoot for 40 s at a target army that stands
## its ground, once with the ward switched off (factor 1.0) and once with the rules value.
## Prints the share of the target's health the arrows took and the archers' result in a
## head-on fight (balance matrix style, row = archers). Same seeds for both runs.
## Usage: godot --headless -s res://tools/arrow_ward_probe.gd -- --gold=1000 --seeds=4

const TARGETS: Array[StringName] = [
	&"militia",
	&"swordsman",
	&"rondashier",
	&"pavise",
	&"greatsword",
	&"halberdier",
	&"swordmaster",
	&"guard_pike",
	&"gendarme",
	&"winged_hussar",
	&"bone_guard",
	&"imperial_guard",
	&"troll",
	&"hill_giant",
	&"orc_raider",
]

var mean_hit: float = 0.0


func _initialize() -> void:
	var gold := 1000
	var seeds := 4
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--gold="):
			gold = arg.trim_prefix("--gold=").to_int()
		elif arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ward := db.rules.combat.arrow_ward_factor
	print(
		(
			(
				"| Target | tags | hit, no ward | hit, ward | HP taken, no ward | HP taken, ward %.2f"
				+ " | archers win, no ward | archers win, ward |"
			)
			% ward
		)
	)
	print("|---|---|---:|---:|---:|---:|---:|---:|")
	for target in TARGETS:
		var def := db.get_unit(target)
		var protected := def.has_tag(&"armored") or def.has_tag(&"shield")
		db.rules.combat.arrow_ward_factor = 1.0
		var bare := _volley_share(db, target, gold, seeds)
		var bare_hit := mean_hit
		var bare_wins := _duel(db, target, gold, seeds)
		db.rules.combat.arrow_ward_factor = ward
		var warded := _volley_share(db, target, gold, seeds)
		var warded_hit := mean_hit
		var warded_wins := _duel(db, target, gold, seeds)
		print(
			(
				"| %s | %s | %.2f | %.2f | %d%% | %d%% | %d%% | %d%% |"
				% [
					target,
					"ward" if protected else "-",
					bare_hit,
					warded_hit,
					roundi(bare * 100.0),
					roundi(warded * 100.0),
					roundi(bare_wins * 100.0),
					roundi(warded_wins * 100.0)
				]
			)
		)
	quit()


## Share of the target army's health equal-gold archers take in 40 s while it holds.
func _volley_share(db: GameDB, target: StringName, gold: int, seeds: int) -> float:
	var total := 0.0
	var hits := 0
	var dealt := 0
	for rng_seed in seeds:
		var world := BattleSetup.open_field(
			db,
			rng_seed,
			BattleSetup.army_for_gold(db, &"archer", gold),
			BattleSetup.army_for_gold(db, target, gold),
			380.0
		)
		world.morale = BattleMorale.new()
		world.set_team_advance(0, 0.0)
		world.set_team_advance(1, 0.0)
		for squad in world.squads:
			if squad.team == 1:
				squad.stance = SimSquad.Stance.HOLD_GROUND
		var full := _health(world, 1)
		for i in SimWorld.TICK_RATE * 40:
			world.step()
			for event in world.events:
				if event.type == SimEvent.Type.HIT and event.ranged and not event.critical:
					hits += 1
					dealt += event.amount
		total += 1.0 - float(_health(world, 1)) / float(maxi(1, full))
	mean_hit = float(dealt) / maxi(1, hits)
	return total / seeds


## Archers' wins (draws count half) in a head-on equal-gold battle.
func _duel(db: GameDB, target: StringName, gold: int, seeds: int) -> float:
	var wins := 0.0
	for rng_seed in seeds:
		var world := BattleSetup.open_field(
			db,
			rng_seed,
			BattleSetup.army_for_gold(db, &"archer", gold),
			BattleSetup.army_for_gold(db, target, gold),
			1200.0
		)
		world.morale = BattleMorale.new()
		while world.get_winner() == SimWorld.NO_WINNER and world.tick < SimWorld.TICK_RATE * 240:
			world.step()
		var winner := world.get_winner()
		if winner == 0:
			wins += 1.0
		elif winner != 1:
			wins += 0.5
	return wins / seeds


func _health(world: SimWorld, team: int) -> int:
	var total := 0
	for unit in world.units:
		if unit.team == team:
			total += unit.hp
	return total
