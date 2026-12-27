class_name SimWorld
extends RefCounted
## Deterministic fixed-tick battle state and update (see tests/sim/test_determinism.gd).
## Rules: no Node, no Input, no Time, no autoloads, no float time accumulators.

const TICK_RATE: int = 20
const GRID_CELL: float = 64.0
const MAX_CORPSES: int = 800
const NO_WINNER: int = -1
const DRAW: int = -2
const MAX_DIAGNOSTICS: int = 200
const ROUT_VICTORY_TICKS: int = TICK_RATE * 5  ## all fighting squads fleeing

var tick: int = 0
var cpp_owner: SiegeSession
var cpp_generation: int = 0
var cpp_ticks: int = 0
var cpp_failed: bool = false
var rng_seed: int
var bounds: Rect2  ## x: along the battlefield, y: depth
var db: GameDB
var siege: SiegeBattle
var attacker_controlled: bool = false
var assault_player: StoryAssault
var opening: StoryOpening
var allied_walkaround: bool = true
var trial: bool = false  ## the author's test mode (TestCommand), fixed by the replay setup
var side_defs: Dictionary[String, UnitDef] = {}  ## SideStats.def_for, by id/side
var army_gear: Dictionary[StringName, int] = {}  ## ArmyGear: the officers' gear, by arm and stat
var front: Battlefront
var water: FrontWater
var commander: AssaultDirector
var camp: EnemyCamp  ## the attackers' field camp, null without one
var morale: BattleMorale
var supplies: BattleSupplies
var talk: BattleTalk
var squads: Array[SimSquad] = []  ## in creation order (deterministic iteration)
var units: Array[SimUnit] = []  ## alive soldiers in creation order
var events: Array[SimEvent] = []  ## produced by the last step(), read by views
var corpses: Array[SimCorpse] = []
var projectiles: ProjectilePool = ProjectilePool.new()
var grid: SpatialHash  ## built in _init over the field (dense cells there)
var squad_grid: SquadGrid  ## squad anchors, for the squad target search
var rng: RandomNumberGenerator = RandomNumberGenerator.new()  ## the ONLY randomness source
var max_body_radius: float = 0.0  ## largest body actually spawned; safe query bound
var max_radius: float = 0.0  ## largest body radius in the data, pads spatial queries
var aim_lead: bool = true  ## shooters lead moving targets (switchable for tests)
var native: NativeBridge = NativeBridge.create()  ## optional kernels (docs/CPP_MODULES.md)
var siege_soldiers: SiegeSoldiers
var siege_squads: SiegeSquads
var soldier_batch: SoldierBatch  ## squads' soldiers in C++ (null: UnitAI for every soldier)
var diagnostics: PackedStringArray = []  ## recoverable problems drained by the view
var captain_squads: Array[SimSquad] = []
var player_captain_fell: bool = false
var leader_squads: Array[SimSquad] = []
var fit_cache: Dictionary = {}
var army_balance: bool = false  ## enabled only by a recorded gameplay setup
var castle_balance: bool = false  ## marker restoring current castle rules
var siege_tuning: bool = false  ## current stats and siege rules, fixed by the replay setup

## Battle updates so far (a siege night skips them); used by the SimSchedule subtick counters.
var squad_passes: int = 0
var unit_passes: int = 0
var wake_all: bool = false  ## Command this tick: all squads decide afresh.

var _units_by_id: Dictionary[int, SimUnit] = {}
var _squads_by_id: Dictionary[int, SimSquad] = {}
var _blue_squads: Array[SimSquad] = []
var _red_squads: Array[SimSquad] = []
var _other_squads: int = 0
var _next_unit_id: int = 1
var _next_squad_id: int = 1
var _next_projectile_id: int = 1
var _pending: Array[SimCommand] = []
var _taken: int = 0  ## orders taken so far (SimCommand.queued_order)
var _team_advance: Dictionary[int, float] = {}
## Team -> tick since which all its fighting squads are routed (see routed_for()).
var _routed_since: Dictionary[int, int] = {}
var _query: Array[SimUnit] = []  ## scratch buffers, reused to avoid allocations every tick
var _pushes: Array[Vector2] = []


func _init(p_db: GameDB, p_seed: int, p_bounds: Rect2) -> void:
	db = p_db
	rng_seed = p_seed
	bounds = p_bounds
	grid = SpatialHash.new(GRID_CELL, p_bounds)
	grid.target_mirror = TargetMirror.create(GRID_CELL, SoldierBatch.enabled)
	soldier_batch = SoldierBatch.create(grid.target_mirror)
	squad_grid = SquadGrid.new(p_bounds)
	rng.seed = p_seed
	for def: UnitDef in db.units.values():
		max_radius = maxf(max_radius, def.radius)


## Hires a squad of [param def_id]; null and a diagnostic for unknown types.
func spawn_squad(
	def_id: StringName, team: int, anchor: Vector2, facing: Vector2, member_limit: int = -1
) -> SimSquad:
	if not db.has_unit(def_id):
		report("spawn: unknown unit id '%s'" % def_id)
		return null
	var def := SideStats.def_for(self, db.get_unit(def_id), team)
	max_body_radius = maxf(max_body_radius, def.radius)
	var spawn := clamp_to_field(anchor)
	if water != null and not def.flyer:
		spawn = water.dry(spawn, def.radius)
	var squad := SimSquad.new(_next_squad_id, team, def, spawn, facing)
	_next_squad_id += 1
	squad.retarget_phase = squad.id % SquadAI.RETARGET_PERIOD
	if get_team_advance(team) != 0.0:
		squad.stance = SimSquad.Stance.AGGRESSIVE
	SideStats.train(self, squad)
	squad.initial_members = (
		def.squad_size if member_limit < 0 else clampi(member_limit, 1, def.squad_size)
	)
	for i in squad.initial_members:
		var unit := SimUnit.new(_next_unit_id, def, team, squad.anchor)
		_next_unit_id += 1
		unit.squad_id = squad.id
		unit.slot_index = i
		unit.retarget_phase = unit.id % UnitAI.RETARGET_PERIOD
		squad.members.append(unit)
	var formation: FormationDef = db.formations.get(FormationDef.Kind.TIGHT)
	squad.set_formation(FormationDef.Kind.TIGHT, formation)
	for unit in squad.members:
		unit.pos = clamp_to_field(squad.slot_position(unit.slot_index))
		if water != null and not def.flyer:
			unit.pos = water.step(squad.anchor, unit.pos, def.radius)
		unit.prev_pos = unit.pos
		units.append(unit)
		_units_by_id[unit.id] = unit
		grid.insert(unit)
	squads.append(squad)
	_squads_by_id[squad.id] = squad
	squad_grid.insert(squad)
	if def.has_tag(&"captain"):
		captain_squads.append(squad)
	if def.has_tag(&"hero") or def.has_tag(&"boss"):
		leader_squads.append(squad)
	if team == 0:
		_blue_squads.append(squad)
	elif team == 1:
		_red_squads.append(squad)
	else:
		_other_squads += 1
	return squad


func get_unit(id: int) -> SimUnit:
	if _units_by_id.has(id):
		return _units_by_id[id]
	return null


func get_squad(id: int) -> SimSquad:
	if _squads_by_id.has(id):
		return _squads_by_id[id]
	return null


## Common targeting path keeps allied formations out of the scan.
func opposing_squads(team: int) -> Array[SimSquad]:
	if (
		_other_squads > 0
		or (_blue_squads.size() + _red_squads.size() != squads.size())
		or (team != 0 and team != 1)
	):
		return squads
	return _red_squads if team == 0 else _blue_squads


## Same-team formations in creation order for local waiting queues.
func allied_squads(team: int) -> Array[SimSquad]:
	if _blue_squads.size() + _red_squads.size() != squads.size() or (team != 0 and team != 1):
		return squads
	return _blue_squads if team == 0 else _red_squads


## Direction along x in which squads of [param team] advance when idle: +1, -1 or 0 (hold).
func set_team_advance(team: int, direction: float) -> void:
	_team_advance[team] = signf(direction)
	for squad in squads:
		if squad.team == team:
			squad.stance = (
				SimSquad.Stance.DEFENSIVE
				if is_zero_approx(direction)
				else SimSquad.Stance.AGGRESSIVE
			)


func get_team_advance(team: int) -> float:
	return _team_advance.get(team, 0.0)


## Validates and schedules a command. Malformed commands are rejected (false + diagnostic);
## a command for a past tick is moved to the next tick instead of being lost.
func queue_command(cmd: SimCommand) -> bool:
	if cmd == null:
		report("rejected null command")
		return false
	if assault_player != null and cmd is SquadCommand:
		for id in (cmd as SquadCommand).squad_ids:
			var squad := get_squad(id)
			if squad != null and squad.team != 1:
				return false
	var problem := cmd.validate(self)
	if problem != "":
		report("rejected %s command: %s" % [cmd.get_kind(), problem])
		return false
	if cmd.tick <= tick:
		report("late %s command for tick %d moved to %d" % [cmd.get_kind(), cmd.tick, tick + 1])
		cmd.tick = tick + 1
	cmd.queued_at = tick
	cmd.queued_order = _taken
	_taken += 1
	_pending.append(cmd)
	return true


func report(message: String) -> void:
	if diagnostics.size() < MAX_DIAGNOSTICS:
		diagnostics.append("tick %d: %s" % [tick, message])


## Returns and clears the collected diagnostics.
func drain_diagnostics() -> PackedStringArray:
	var out := diagnostics
	diagnostics = PackedStringArray()
	return out


func clamp_to_field(point: Vector2) -> Vector2:
	return point.clamp(bounds.position, bounds.end)


func next_projectile_id() -> int:
	_next_projectile_id += 1
	return _next_projectile_id - 1


func add_corpse(corpse: SimCorpse) -> void:
	corpses.append(corpse)
	if corpses.size() > MAX_CORPSES:
		corpses.pop_front()


func alive_count(team: int) -> int:
	var count := 0
	for unit in units:
		if unit.team == team:
			count += 1
	return count


func get_winner() -> int:
	if siege != null:
		return siege.winner
	if player_captain_fell:
		return 1
	var teams: Dictionary[int, bool] = {}
	for unit in units:
		teams[unit.team] = true
	if teams.is_empty():
		return DRAW
	if teams.size() == 1:
		return teams.keys()[0]
	for team: int in teams:
		if routed_for(team, ROUT_VICTORY_TICKS) and teams.size() == 2:
			return 1 - team if team in [0, 1] else NO_WINNER
	return NO_WINNER


## True if all combat squads of [param team] routed for at least [param ticks].
func routed_for(team: int, ticks: int) -> bool:
	return _routed_since.has(team) and tick - _routed_since[team] >= ticks


## Optional diagnostic observer: the clock and measurements live outside the simulation.
## Receives phase names after the corresponding work has been executed.
func step(probe: Callable = Callable()) -> void:
	if cpp_generation != 0:
		return  # presentation-only, the native owner advances this battle
	var profiling := probe.is_valid()
	tick += 1
	events.clear()
	_apply_commands()
	if profiling:
		probe.call(&"commands")
	if siege != null and siege.phase != SiegeBattle.Phase.ASSAULT:
		siege.advance_night(self)
		if profiling:
			probe.call(&"night")
		return
	if commander != null:
		commander.update(self)
	if assault_player != null and assault_player.garrison_response != null:
		assault_player.garrison_response.update(self)
	if front != null:
		front.update(self)
		BossTactics.update(self)
	if siege != null:
		Misfortune.update(self)
	if morale != null:
		morale.update(self)
		BattleMorale.track_routs(self, _routed_since)
	for unit in units:
		unit.prev_pos = unit.pos
	if profiling:
		probe.call(&"director")
	if siege != null and soldier_batch != null and SiegeSquads.enabled and SiegeSoldiers.enabled:
		siege_squads = SiegeSquads.attach(self)
	squad_passes += 1
	for squad in squads:
		Arcana.surge(self, squad)
		Arcana.heal(self, squad)
		HolyOrders.patriarch_heal(self, squad)
		FieldMedic.treat(self, squad)
		SquadCadence.update(self, squad)
	wake_all = false
	if profiling:
		probe.call(&"squad_ai")
	unit_passes += 1
	for squad in squads:
		var marching := (
			squad.king_destination.is_finite()
			or squad.marching_without_combat()
			or (siege != null and siege.tasks.has(squad.id))
		)
		if not SquadCadence.soldiers(self, squad, _query, marching):
			continue
		if not marching and not squad.routed and squad.fire_mode == SimSquad.FireMode.VOLLEY:
			UnitAI.fire_volley(self, squad)
	if profiling:
		probe.call(&"unit_ai")
	Combat.resolve_impacts(self, _query)
	if profiling:
		probe.call(&"impacts")
	Movement.separate_bodies(self, _pushes, _query)
	Movement.update_motion_counters(self)
	if profiling:
		probe.call(&"movement")
	if siege != null:
		siege.step(self)
		if profiling:
			probe.call(&"siege")
	if morale != null:
		BattleMorale.leader_losses(self)
	if talk != null:
		talk.update(self)
	_remove_dead()
	if opening != null:
		opening.update(self)
	if siege != null:
		siege.finish_assault_tick(self)
	if talk != null and not talk.finished and (siege != null or tick % TICK_RATE == 0):
		var winner := get_winner()
		if winner != NO_WINNER:
			talk.finish(self, winner)

	if profiling:
		probe.call(&"cleanup")


## Hash of everything that matters. Equal checksums == identical battles.
func checksum() -> int:
	var data := PackedInt64Array([tick, _next_unit_id, _next_projectile_id, units.size()])
	for unit in units:
		data.append(unit.id)
		data.append(unit.hp)
		data.append(roundi(unit.pos.x * 100.0))
		data.append(roundi(unit.pos.y * 100.0))
		data.append(unit.state)
		data.append(unit.target_id)
		data.append(unit.cooldown_ticks)
		data.append(unit.cursed_until)
		if morale != null:
			data.append(int(unit.withdrawing))
	for squad in squads:
		data.append(roundi(squad.anchor.x * 100.0))
		data.append(roundi(squad.anchor.y * 100.0))
		data.append(squad.mode)
		if front != null:
			data.append(squad.tunnel_ready)
			data.append(int(squad.tunnel_open))
		data.append(squad.id)
		data.append(
			hash(
				[
					squad.support_ready,
					squad.guard_until,
					squad.rally_until,
					squad.hero_level,
					squad.hero_gear,
					squad.hero_mastery,
					squad.veteran_grade,
					squad.ability_ready,
					squad.enraged,
					squad.rally_calm,
					squad.rallies,
					squad.post_section,
					squad.post_point,
					squad.engine_ready,
					squad.melee_ticks,
					squad.recharge_until,
					squad.escort_id,
					squad.heart,
					squad.awareness,
					squad.talk_ready,
					squad.king_destination,
					squad.king_rally_until
				]
			)
		)
		if morale != null:
			data.append_array(
				PackedInt64Array(
					[squad.resolve, squad.shock, int(squad.routed), squad.assault_lane]
				)
			)
		data.append(squad.stance)
		data.append(squad.fire_mode)
		data.append(squad.formation)
		if squad.ally_exit.is_finite():
			data.append(hash([squad.ally_side, squad.ally_exit]))
		if squad.siege_detour_lane >= 0:
			data.append(squad.siege_detour_lane)
			data.append(squad.siege_detour_until)
		if squad.front_files > 0:
			data.append(squad.front_files)
		if squad.cut_through:
			data.append(-7)
		data.append(hash(squad.speed_factor))
		data.append(hash(squad.march_speed))
		if squad.assault_marker.is_finite():
			data.append(hash(squad.assault_marker))
		if squad.drill != null:
			data.append(squad.drill.checksum())
		data.append(hash(squad.projectile_damage_factor))
		data.append(hash(squad.facing))
		data.append(squad.target_squad_id)
		data.append(int(squad.has_hold_point))
		data.append(SquadOrder.checksum_kind(squad.order, squad.order_prioritize_keep))
		data.append(squad.order_target_id)
		data.append(hash(squad.order_point))
		data.append(hash(squad.order_facing))
		data.append(squad.order_queue.size())
		for queued in squad.order_queue:
			data.append(SquadOrder.checksum_kind(queued.kind, queued.prioritize_keep))
			data.append(queued.target_id)
			data.append(hash(queued.point))
			data.append(hash(queued.facing))
			if queued.front_files > 0:
				data.append(queued.front_files)
	for projectile in projectiles.active:
		data.append(projectile.id)
		data.append(projectile.arrive_tick)
		data.append(projectile.checksum_target())
	if siege != null:
		data.append(SiegeAudit.checksum(self))
	if commander != null:
		data.append(
			hash(
				[
					commander.spent,
					commander.waves,
					commander.next_wave,
					commander.smoke,
					commander.smoke_until,
					commander.feint_squad,
					commander.feint_until
				]
			)
		)
		if commander.budget_ceiling >= 0:
			data.append(commander.budget)
			data.append(commander.budget_ceiling ^ -int(commander.west_raid))
	if morale != null:
		data.append(hash(morale.escaped))
	if supplies != null:
		data.append(supplies.checksum())
	if talk != null:
		data.append(talk.checksum())
	if commander != null and commander.camp != null:
		data.append(commander.camp.checksum())
	if commander != null:
		data.append(commander.ruses.checksum())
		if commander.raid_smoke_squad >= 0:
			data.append(commander.raid_smoke_squad)
		if (
			not commander.recent_lane_losses.is_empty()
			and commander.recent_lane_losses.count(0) < commander.recent_lane_losses.size()
		):
			data.append(hash(commander.recent_lane_losses))
	if camp != null:
		data.append(camp.checksum())
	if front != null:
		data.append(front.checksum())
	if attacker_controlled:
		data.append(1)
	if assault_player != null:
		data.append(assault_player.checksum(self))
		if not assault_player.field_camp.entries.is_empty():
			data.append(assault_player.field_camp.checksum())
	if opening != null:
		data.append(opening.checksum())
	return hash(data)


## Invariant check, run every tick in tests and debug builds. Returns problems found.
func validate() -> PackedStringArray:
	return WorldValidation.check(self)


func _apply_commands() -> void:
	if _pending.is_empty():
		return
	var later: Array[SimCommand] = []
	for cmd in _pending:
		if cmd.tick == tick:
			cmd.apply(self)
			wake_all = true
			if talk != null:
				_heard_order(cmd)
		else:
			later.append(cmd)
	_pending = later


## Chatter about an order just applied: dithering, falling back.
func _heard_order(cmd: SimCommand) -> void:
	var ids := PackedInt32Array()
	if cmd is SquadCommand:
		ids = (cmd as SquadCommand).squad_ids
	elif cmd is SiegeCommand:
		ids = (cmd as SiegeCommand).squad_ids
	talk.on_orders(self, ids)
	if cmd is RetreatCommand and not ids.is_empty():
		talk.note(get_squad(ids[0]), &"retreat")


## Removes the dead; surviving members close ranks (slots re-assigned in order).
func _remove_dead() -> void:
	for index in units.size():
		if not units[index].is_alive():
			_compact_units(index)
			return


func _compact_units(first: int) -> void:
	var affected: Dictionary[int, bool] = {}
	var write := first
	for read in range(first, units.size()):
		var unit := units[read]
		if unit.is_alive():
			units[write] = unit
			write += 1
		else:
			affected[unit.squad_id] = true
			grid.remove(unit)
			_units_by_id.erase(unit.id)
			if (
				not attacker_controlled
				and unit.team == 0
				and unit.state == SimUnit.State.DEAD
				and unit.def.id == &"captain"
			):
				player_captain_fell = true
	units.resize(write)
	var kept := 0
	for squad in squads:
		if affected.has(squad.id):
			_close_ranks(squad)
		if squad.is_alive():
			squads[kept] = squad
			kept += 1
		else:
			_squads_by_id.erase(squad.id)
			squad_grid.remove(squad)
			captain_squads.erase(squad)
			leader_squads.erase(squad)
			if squad.team == 0:
				_blue_squads.erase(squad)
			elif squad.team == 1:
				_red_squads.erase(squad)
			else:
				_other_squads -= 1
			if siege != null:
				siege.tasks.erase(squad.id)
	squads.resize(kept)


static func _close_ranks(squad: SimSquad) -> void:
	var write := 0
	for unit in squad.members:
		if unit.is_alive():
			unit.slot_index = write
			squad.members[write] = unit
			write += 1
	squad.members.resize(write)
	squad.refresh_formation()
