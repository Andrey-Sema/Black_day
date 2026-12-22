extends RefCounted
## An opt-in first-day defender. The native owner is already running when this reads the
## projection. It sends only ordinary UI commands and records only commands the owner accepts.

const PULSE_TICKS: int = SimWorld.TICK_RATE
const RESERVE_LIMIT: int = 2
const CounterBattery = preload("res://tools/act1_counter_battery.gd")
const HeroScreen = preload("res://tools/act1_hero_screen.gd")

var hero_screen: HeroScreen
var accepted: int = 0
var counter_battery: bool = true
var fieldcraft_only: bool = false
var _replay: Replay
var _closed: Dictionary[int, bool] = {}
var _shooters: Dictionary[int, bool] = {}
var _posts: Dictionary[int, bool] = {}
var _reserve: Dictionary[int, int] = {}


func _init(replay: Replay) -> void:
	_replay = replay


func act(runner: SimRunner) -> bool:
	var world := runner.world
	if runner.live == null or world.siege == null or world.assault_player != null:
		return false
	if hero_screen != null:
		var cmd := hero_screen.order(world)
		if cmd != null and _submit(runner, cmd):
			hero_screen.accepted(cmd, world.tick)
			return true
	if (
		not fieldcraft_only
		and (_close_gate(runner) or _post_shooter(runner) or _cover_passage(runner))
	):
		return true
	var turn := CounterBattery.order(world) if counter_battery else null
	return turn != null and _submit(runner, turn)


## Preserve the established campaign cadence. Only an actual emergency
## hero movement owns the entire pulse; a new aiming opportunity does not.
func campaign_pulse(runner: SimRunner, campaign: CampaignDay) -> bool:
	if hero_screen == null:
		return campaign.act(runner)
	if hero_screen.acted_at(runner.world.tick):
		return true
	return campaign.act(runner, hero_screen.protected_gate())


func _submit(runner: SimRunner, command: SimCommand) -> bool:
	if not command.validate(runner.world).is_empty() or not runner.queue_command(command):
		return false
	_replay.record(command)
	accepted += 1
	return true


func _close_gate(runner: SimRunner) -> bool:
	var world := runner.world
	for gate in world.siege.fortress.gates:
		if hero_screen != null and gate.index == hero_screen.protected_gate():
			_closed.erase(gate.index)
			continue
		if gate.hp <= 0 or gate.captured or not gate.leaves_open or _closed.has(gate.index):
			continue
		_closed[gate.index] = true
		var order := SiegeCommand.create(world.tick + 1, SiegeCommand.Action.CLOSE_GATE, gate.index)
		if _submit(runner, order):
			return true
	return false


func _post_shooter(runner: SimRunner) -> bool:
	var world := runner.world
	var wall := world.siege.fortress
	var keep := world.siege.keep.point
	var gate := _passage(wall, keep)
	for squad in world.allied_squads(0):
		if not _available(squad) or not squad.def.is_ranged() or _shooters.has(squad.id):
			continue
		var post := _post_at(wall, gate, keep)
		if post == null:
			return false
		_shooters[squad.id] = true
		var order := SiegeCommand.create(
			world.tick + 1, SiegeCommand.Action.MOUNT, post.index, PackedInt32Array([squad.id])
		)
		if _submit(runner, order):
			_posts[post.index] = true
			return true
	return false


func _post_at(wall: SiegeFortress, gate: SiegeSegment, keep: Vector2) -> SiegeSegment:
	var best: SiegeSegment
	var distance := INF
	for section in _sections(wall):
		if (
			section.gate
			or section.captured
			or section.hp <= 0
			or _posts.has(section.index)
			or not wall.same_run(section, gate)
		):
			continue
		var gap := wall.center(section).distance_squared_to(keep)
		if gap < distance:
			best = section
			distance = gap
	return best


func _cover_passage(runner: SimRunner) -> bool:
	var world := runner.world
	var wall := world.siege.fortress
	var passage := _passage(wall, world.siege.keep.point)
	var court := wall.courtyard_bounds()
	var used := 0
	for squad in world.allied_squads(0):
		if not _available(squad) or squad.def.is_ranged() or squad.def.has_tag(&"hero"):
			continue
		used += 1
		if used > RESERVE_LIMIT:
			break
		if _reserve.get(squad.id, -1) == passage.index:
			continue
		_reserve[squad.id] = passage.index
		var point := wall.face(passage, 0, 4.0 * squad.def.radius)
		var flank := (passage.band.y - passage.band.x) * (0.5 if used == 1 else -0.5)
		point += wall.outward(passage).orthogonal() * flank
		point.x = clampf(point.x, court.position.x + 1.0, court.end.x - 1.0)
		point.y = clampf(point.y, court.position.y + 1.0, court.end.y - 1.0)
		point = point.round()
		if squad.anchor.distance_squared_to(point) <= 1.0:
			continue
		var order := MoveCommand.create(world.tick + 1, PackedInt32Array([squad.id]), point)
		if _submit(runner, order):
			return true
	return false


## Defend an open approach first; otherwise use the gate closest to the keep.
func _passage(wall: SiegeFortress, keep: Vector2) -> SiegeSegment:
	var best := wall.segments[wall.gate_index]
	var distance := INF
	var is_open := false
	for section in _sections(wall):
		var open := section.passable() or section.captured
		if (not open and not section.gate) or (is_open and not open):
			continue
		var gap := wall.center(section).distance_squared_to(keep)
		if (open and not is_open) or gap < distance:
			best = section
			distance = gap
			is_open = open
	return best


func _sections(wall: SiegeFortress) -> Array[SiegeSegment]:
	var sections: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.west_field and wall.ring != null:
		sections.append_array(wall.ring.pieces)
	return sections


func _available(squad: SimSquad) -> bool:
	return (
		squad.is_alive()
		and squad.wall_section < 0
		and not squad.routed
		and not squad.autonomous_guard
		and not squad.def.civilian
	)


class CampaignDay:
	extends RefCounted
	## Tool player for Act I's ordinary defenses. The simulation owns every battle decision.

	const PULSE_TICKS: int = SimWorld.TICK_RATE
	const MELEE: Array[StringName] = [&"pikeman", &"swordsman", &"militia"]
	const SHOOTERS: Array[StringName] = [&"arquebusier", &"archer"]

	var _replay: Replay
	var _tuning: ActOneBotRules
	var _ordered: Dictionary[int, int] = {}

	func _init(replay: Replay) -> void:
		_replay = replay

	static func handles(id: String) -> bool:
		return id in ["salt_road"]

	## The first morning stays identical. On later days prioritize real damage from the previous
	## wave before the stock bot spends its discretionary gold.
	static func prepare(db: GameDB, state: CampaignState) -> void:
		# Traitors' damage keeps the gate open in every later battle until it is mended.
		if state.gate_broken and not state.story_assault:
			CampaignEvents.repair_gate(state)
		if not handles(state.story_id) or state.day <= 1 or state.story_assault:
			StoryBot.prepare(db, state)
			return
		var assessment := _assess(db, state)
		if assessment.is_empty():
			print("Act I bot: native wave forecast unavailable; using standard preparation.")
			StoryBot.prepare(db, state)
			return
		if not DataConvert.to_bool(assessment["threat"]):
			StoryBot.prepare(db, state)
			return
		var damage := exposed_sections(_morning(db, state))
		StoryBot.prepare(db, state, true)
		_repair(db, state, damage)
		_fill_reserves(db, state)
		var target := (
			damage[0].index if not damage.is_empty() else DataConvert.to_int(assessment["lane"])
		)
		_fortify(db, state, target)
		_hire(db, state, SHOOTERS)
		StoryBot.spend_rest(db, state)
		StoryBot.post_unassigned_shooters(db, state)

	## Forecast one wave on a cloned campaign and the real C++ owner. A failed forecast does
	## not spend money or claim that the incoming battle is admitted.
	static func _assess(db: GameDB, state: CampaignState) -> Dictionary:
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		if copy == null or not CampaignBattle.begin(copy, false):
			return {}
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
		var runner := SimRunner.new(world, false)
		if not runner.begin_defense(copy, 1):
			return {}
		runner.start(1)
		runner.collect()
		if runner.last_tick_count != 1 or not runner.live.stopped.is_empty():
			return {}
		var attack := 0
		var defense := 0
		var enemy_ranged := 0
		var enemy_melee := 0
		var friendly_ranged := 0
		var friendly_melee := 0
		var towers := 0
		for squad in world.squads:
			if squad.def.civilian:
				continue
			var weight := db.rules.act1_bot.ranged_weight_percent if squad.def.is_ranged() else 100
			var strength := squad.members.size() * weight
			if squad.team == 1:
				attack += strength
				if squad.def.is_ranged():
					enemy_ranged += squad.members.size()
				else:
					enemy_melee += squad.members.size()
			elif squad.team == 0:
				defense += strength
				if squad.def.is_ranged():
					friendly_ranged += squad.members.size()
				else:
					friendly_melee += squad.members.size()
		for tower: SiegeTower in world.siege.towers.values():
			if tower.hp > 0:
				towers += 1
				defense += db.rules.act1_bot.tower_soldiers * 100
		if world.siege.ring_turrets != null:
			for tower in world.siege.ring_turrets.towers:
				if tower.hp > 0 and not tower.ring_masked:
					towers += 1
					defense += db.rules.act1_bot.tower_soldiers * 100
		var weakest := 100
		for section in _sections(world.siege.fortress):
			if not section.dismantled and section.max_hp > 0:
				weakest = mini(weakest, section.hp * 100 / section.max_hp)
		var threatened := (
			attack * 100 > defense * db.rules.act1_bot.threat_threshold_percent
			or weakest <= db.rules.act1_bot.weak_wall_percent
		)
		return {
			"threat": threatened,
			"lane": world.commander.main_section,
			"enemy_melee": enemy_melee,
			"enemy_ranged": enemy_ranged,
			"friendly_melee": friendly_melee,
			"friendly_ranged": friendly_ranged,
			"towers": towers,
			"weakest_percent": weakest,
		}

	static func _morning(db: GameDB, state: CampaignState) -> SiegeBattle:
		var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
		CampaignFort.restore(siege, state.fort)
		return siege

	static func exposed_sections(previous: SiegeBattle) -> Array[SiegeSegment]:
		var out: Array[SiegeSegment] = []
		for section in _sections(previous.fortress):
			if not section.dismantled and previous.needs_repair(section):
				out.append(section)
		out.sort_custom(
			func(a: SiegeSegment, b: SiegeSegment) -> bool:
				var lhs := a.hp * b.max_hp
				var rhs := b.hp * a.max_hp
				if lhs != rhs:
					return lhs < rhs
				if a.gate != b.gate:
					return a.gate
				return a.index < b.index
		)
		return out

	static func _repair(db: GameDB, state: CampaignState, damage: Array[SiegeSegment]) -> void:
		for i in mini(db.rules.act1_bot.repair_limit, damage.size()):
			for attempt in db.rules.act1_bot.repair_limit:
				var siege := _morning(db, state)
				var section := siege.fortress.segment(damage[i].index)
				if section == null or not siege.needs_repair(section):
					break
				if (
					state.gold
					< (
						db.rules.act1_bot.reserve_gold
						+ CampaignTowerRepair.section_price(state, siege, section)
					)
				):
					break
				var result := CampaignFort.change(
					state, db, SiegeCommand.Action.REPAIR, section.index, &""
				)
				if not result.is_empty():
					break

	static func _reserves(db: GameDB, state: CampaignState) -> int:
		var n := 0
		for row in state.roster:
			var def := db.get_unit(StringName(str(row["kind"])))
			if (
				not def.is_ranged()
				and def.has_tag(&"infantry")
				and not def.has_tag(&"hero")
				and (
					DataConvert.to_int(row["fit"]) * 100
					>= def.squad_size * db.rules.act1_bot.minimum_fit_percent
				)
			):
				n += 1
		return n

	static func _fill_reserves(db: GameDB, state: CampaignState) -> void:
		while _reserves(db, state) < db.rules.act1_bot.min_reserves:
			if not _hire(db, state, MELEE):
				break

	static func _hire(db: GameDB, state: CampaignState, choices: Array[StringName]) -> bool:
		for kind: StringName in choices:
			if state.gold < state.hire_price(db.get_unit(kind)) + db.rules.act1_bot.reserve_gold:
				continue
			if state.hire(db, kind).is_empty():
				return true
		return false

	static func _fortify(db: GameDB, state: CampaignState, section_id: int) -> void:
		var wall := _morning(db, state).fortress
		var threat := wall.segment(section_id)
		if threat == null:
			return
		for section in _posts(wall, threat, db.rules.act1_bot.post_radius):
			if (
				StoryBot
				. buy_tower(db, state, section.index, &"crossbow", db.rules.act1_bot.reserve_gold)
				. is_empty()
			):
				return

	func act(runner: SimRunner, protected_gate: int = -1) -> bool:
		var w := runner.world
		_tuning = w.db.rules.act1_bot
		if runner.live == null or w.siege == null or w.assault_player != null:
			return false
		if w.commander == null or w.commander.raid:
			return false
		var threat := _pressure(w)
		if threat == null:
			return false
		return (
			(threat.index != protected_gate and _close(runner, threat))
			or _withdraw(runner, threat)
			or _sortie(runner, threat)
			or _post(runner, threat)
		)

	func _submit(runner: SimRunner, command: SimCommand, squad: SimSquad = null) -> bool:
		# Native rejects abort the order, not the battle. Never journal a refused command.
		if runner.live == null or not runner.queue_command(command):
			return false
		_replay.record(command)
		if squad != null:
			_ordered[squad.id] = runner.world.tick
		return true

	static func _pressure(w: SimWorld) -> SiegeSegment:
		var wall := w.siege.fortress
		var enemies := w.allied_squads(1)
		var best: SiegeSegment
		var high := 0
		for section in _sections(wall):
			var at := wall.center(section)
			var pressure := 0
			for enemy in enemies:
				if (
					enemy.is_alive()
					and not enemy.routed
					and (
						enemy.anchor.distance_to(at)
						<= w.db.rules.act1_bot.pressure_radius * _width(section)
					)
				):
					pressure += enemy.members.size()
			var risk := 1
			if section.captured or section.passable():
				risk = w.db.rules.act1_bot.breach_weight
			elif section.state() == SiegeSegment.State.CRITICAL:
				risk = w.db.rules.act1_bot.critical_weight
			var score := pressure * risk
			if score > high:
				best = section
				high = score
		return best

	func _close(runner: SimRunner, threat: SiegeSegment) -> bool:
		if not threat.gate or threat.hp <= 0 or not threat.leaves_open or threat.captured:
			return false
		var order := SiegeCommand.create(
			runner.world.tick + 1, SiegeCommand.Action.CLOSE_GATE, threat.index
		)
		return _submit(runner, order)

	func _withdraw(runner: SimRunner, threat: SiegeSegment) -> bool:
		if not threat.captured and not threat.passable():
			return false
		var w := runner.world
		var wall := w.siege.fortress
		for squad in w.allied_squads(0):
			if not _available(squad, w.tick):
				continue
			var on_wall := squad.wall_section == threat.index
			var exposed := (
				squad.wall_section < 0
				and squad.members.size() * 100 < squad.initial_members * _tuning.minimum_fit_percent
				and (
					squad.anchor.distance_to(wall.center(threat))
					<= _tuning.retreat_radius * _width(threat)
				)
			)
			if not on_wall and not exposed:
				continue
			var point := _inside(wall, threat, squad.def.radius * _tuning.retreat_padding)
			if squad.anchor.distance_squared_to(point) <= _tuning.minimum_move_distance:
				continue
			var ids := PackedInt32Array([squad.id])
			# Native dismount uses MOVE; RETREAT itself is a ground order.
			var order: SimCommand
			if on_wall:
				order = MoveCommand.create(w.tick + 1, ids, point)
			else:
				order = RetreatCommand.create(w.tick + 1, ids, point)
			if _submit(runner, order, squad):
				return true
		return false

	func _sortie(runner: SimRunner, threat: SiegeSegment) -> bool:
		if not threat.captured and not threat.passable():
			return false
		var w := runner.world
		var wall := w.siege.fortress
		var court := wall.courtyard_bounds()
		var intruder := _intruder(w, threat, court)
		if intruder == null:
			return false
		for squad in w.allied_squads(0):
			if (
				not _available(squad, w.tick)
				or squad.wall_section >= 0
				or squad.order != SimSquad.Order.NONE
				or squad.def.is_ranged()
				or squad.def.has_tag(&"hero")
				or squad.members.size() * 100 < squad.initial_members * _tuning.minimum_fit_percent
				or not court.has_point(squad.anchor)
			):
				continue
			var safe := court.grow(-_tuning.safe_padding * squad.def.radius)
			var order := SortieCommand.from_rally(
				w.tick + 1,
				PackedInt32Array([squad.id]),
				_inside(wall, threat, squad.def.radius * _tuning.sortie_padding),
				intruder.anchor.clamp(safe.position, safe.end),
				FormationPlan.Arrangement.LINE,
				false
			)
			if _submit(runner, order, squad):
				return true
		return false

	static func _intruder(w: SimWorld, threat: SiegeSegment, court: Rect2) -> SimSquad:
		var at := w.siege.fortress.center(threat)
		var distance := pow(w.db.rules.act1_bot.intruder_radius * _width(threat), 2.0)
		var closest: SimSquad
		for enemy in w.allied_squads(1):
			if (
				not enemy.is_alive()
				or enemy.routed
				or enemy.wall_section >= 0
				or not court.has_point(enemy.anchor)
			):
				continue
			var gap := enemy.anchor.distance_squared_to(at)
			if gap < distance:
				closest = enemy
				distance = gap
		return closest

	func _post(runner: SimRunner, threat: SiegeSegment) -> bool:
		var w := runner.world
		var posts := _posts(w.siege.fortress, threat, w.db.rules.act1_bot.post_radius)
		var occupied: Dictionary[int, bool] = {}
		for squad in w.allied_squads(0):
			if squad.is_alive() and squad.wall_section >= 0:
				occupied[squad.wall_section] = true
		for squad in w.allied_squads(0):
			if (
				not _available(squad, w.tick)
				or squad.wall_section >= 0
				or squad.order != SimSquad.Order.NONE
				or not squad.def.is_ranged()
				or not squad.def.has_tag(&"infantry")
			):
				continue
			for section in posts:
				if occupied.has(section.index):
					continue
				var order := SiegeCommand.create(
					w.tick + 1,
					SiegeCommand.Action.MOUNT,
					section.index,
					PackedInt32Array([squad.id])
				)
				if _submit(runner, order, squad):
					return true
		return false

	func _available(squad: SimSquad, tick: int) -> bool:
		return (
			squad.is_alive()
			and not squad.routed
			and not squad.autonomous_guard
			and not squad.def.civilian
			and squad.climb_machine < 0
			and (
				tick - DataConvert.to_int(_ordered.get(squad.id, -_tuning.order_cooldown_ticks))
				>= _tuning.order_cooldown_ticks
			)
		)

	static func _inside(wall: SiegeFortress, section: SiegeSegment, padding: float) -> Vector2:
		var court := wall.courtyard_bounds().grow(-padding * 0.5)
		return wall.face(section, 0, padding).clamp(court.position, court.end).round()

	static func _posts(
		wall: SiegeFortress, threat: SiegeSegment, radius: float
	) -> Array[SiegeSegment]:
		var at := wall.center(threat)
		var choices: Array[SiegeSegment] = []
		for section in _sections(wall):
			if (
				section.hp > 0
				and not section.captured
				and not section.gate
				and section.state() != SiegeSegment.State.CRITICAL
				and wall.same_run(threat, section)
				and wall.center(section).distance_to(at) <= radius * _width(threat)
			):
				choices.append(section)
		choices.sort_custom(
			func(a: SiegeSegment, b: SiegeSegment) -> bool:
				var da := wall.center(a).distance_squared_to(at)
				var dbb := wall.center(b).distance_squared_to(at)
				return a.index < b.index if is_equal_approx(da, dbb) else da < dbb
		)
		return choices

	static func _width(section: SiegeSegment) -> float:
		return section.band.y - section.band.x

	static func _sections(wall: SiegeFortress) -> Array[SiegeSegment]:
		var sections: Array[SiegeSegment] = wall.segments.duplicate()
		if wall.west_field and wall.ring != null:
			sections.append_array(wall.ring.pieces)
		return sections
