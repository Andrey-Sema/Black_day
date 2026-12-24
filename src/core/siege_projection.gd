# gdlint: disable=max-file-lines
extends RefCounted
## Read-side only: no calls to SimWorld.step, AI, hit or movement functions.
## Views retain their references. Additions and removals are applied at
## publication boundaries, not at each skipped simulation tick.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Walk = preload("res://src/core/siege_walk_route.gd")
const Castle = preload("res://src/sim/siege/siege_session_castle.gd")
const EFFECTS := [&"", &"tar", &"frost", &"fire"]
var _seen := 0
var _gift := 0  ## gold of the test mode already passed on to the world
var _full_yard := false
var _royal: Array[StringName] = [&"guard_pike", &"guard_pike", &"winged_hussar"]
var _profiles: Dictionary[int,StringName] = {}


func prepare(w: SimWorld) -> bool:
	_seen = w.squads.size()
	# The owner selects the courtyard packet shape from the initial world.
	# Later warehouse damage changes HP, not the shape of the native stream.
	_full_yard = (
		w.assault_player == null and w.commander != null and SiegeSession.Defense.Town.first(w)
	)
	if w.front != null and w.front.objective == "evacuate":
		_royal.push_front(&"refugees")
		_royal.push_front(&"refugees")
	for catalog: Dictionary in [w.siege.catalog.machines, w.siege.catalog.towers]:
		for key: StringName in catalog:
			if _profiles.has(key.hash()) and _profiles[key.hash()] != key:
				return false
			_profiles[key.hash()] = key
	return true


## New squads since the last frame, then the castle's record (CastleSiegeEvents), whose spawns
## the joins rebuild by id.
func _joins(w: SimWorld, types: Array[StringName], p: Dictionary) -> bool:
	var rows: PackedFloat64Array = p.roster
	var record: PackedInt64Array = p.get("castle", PackedInt64Array())
	var castle := Castle.spawned(record)
	if rows.size() < _seen * 4 or p.has("castle") != (w.siege.castle_events != null):
		return false
	for at in range(_seen * 4, rows.size(), 4):
		var kind := int(rows[at + 2])
		if kind < 0 or kind >= types.size() or int(rows[at]) != _seen + 1:
			return false
		if (
			Day._slot(
				w, _seen + 1, types[kind], int(rows[at + 1]), int(rows[at + 3]), _royal, castle
			)
			== null
		):
			return false
		_seen += 1
	return not p.has("castle") or Castle.mirror(w.siege.castle_events, record)


static func _actors(w: SimWorld, r: PackedFloat64Array) -> bool:
	var index := 0
	for u in w.units:
		if index >= r.size() or u.id != int(r[index]):
			u.hp = 0
			u.state = SimUnit.State.DEAD
			continue
		if u.squad_id != int(r[index + 1]) or u.team != int(r[index + 3]):
			return false
		u.hp = int(r[index + 4])
		u.max_hp = int(r[index + 5])
		var position := Vector2(r[index + 6], r[index + 7])
		var moved := position != u.pos
		u.pos = position
		var height := r[index + 8]
		# The z setter dirties the optional native target mirror. Height changes
		# still go through it even when the unit did not change XY cells.
		if height != u.z:
			u.z = height
		u.rampart_slot = u.pos if u.z > 0 and not u.def.flyer else Vector2.INF
		u.velocity = Vector2(r[index + 9], r[index + 10])
		u.state = int(r[index + 11]) as SimUnit.State
		u.target_id = int(r[index + 12])
		u.cooldown_ticks = int(r[index + 13])
		u.cursed_until = int(r[index + 14])
		u.withdrawing = r[index + 15] != 0
		u.slow_until = int(r[index + 16])
		u.slow_factor = r[index + 17]
		u.run_ticks = int(r[index + 18])
		u.still_ticks = int(r[index + 19])
		u.engaged_ticks = int(r[index + 20])
		u.prev_pos = Vector2(r[index + 21], r[index + 22])
		# This grid already holds the previous display position.
		if moved:
			w.grid.move(u)
		index += 23
	w._remove_dead()
	return index == r.size()


static func _squads(w: SimWorld, r: PackedFloat64Array) -> bool:
	if r.size() != 26 * w.squads.size():
		return false
	var at := 0
	for s in w.squads:
		if int(r[at]) != s.id:
			return false
		s.anchor = Vector2(r[at + 1], r[at + 2])
		s.prev_anchor = Vector2(r[at + 3], r[at + 4])
		s.facing = Vector2(r[at + 5], r[at + 6])
		s.wall_section = int(r[at + 7])
		s.mode = int(r[at + 8]) as SimSquad.Mode
		s.target_squad_id = int(r[at + 9])
		s.fire_mode = int(r[at + 10]) as SimSquad.FireMode
		s.routed = r[at + 11] != 0
		s.resolve = int(r[at + 12])
		s.shock = int(r[at + 13])
		s.guard_until = int(r[at + 14])
		s.support_ready = int(r[at + 15])
		s.surge_until = int(r[at + 16])
		s.melee_ticks = int(r[at + 17])
		s.recharge_until = int(r[at + 18])
		s.climb_machine = int(r[at + 19])
		s.climb_at = int(r[at + 20])
		s.wall_since = int(r[at + 21])
		s.engine_ready = int(r[at + 22])
		s.rallies = int(r[at + 23])
		s.rally_until = int(r[at + 24])
		s.wall_place = int(r[at + 25])
		s.order_queue.clear()
		s.front_files = 0
		s.order = SimSquad.Order.NONE
		s.order_target_id = -1
		if s.formation != FormationDef.Kind.TIGHT:
			s.set_formation(FormationDef.Kind.TIGHT, w.db.formations[FormationDef.Kind.TIGHT])
		s.order_prioritize_keep = false
		s.refresh_formation()
		s.wall_modules.clear()
		s.shares_wall_slots = false
		WallPlaces.cancel_walk(s)
		at += 26
	return true


static func _postures(
	w: SimWorld, posture: PackedFloat64Array, pending: PackedFloat64Array
) -> bool:
	for at in range(0, posture.size(), 3):
		var s := w.get_squad(int(posture[at]))
		if s == null:
			return false
		s.stance = int(posture[at + 1]) as SimSquad.Stance
		s.has_hold_point = posture[at + 2] != 0
	for at in range(0, pending.size(), 8):
		var s := w.get_squad(int(pending[at]))
		if s == null:
			return false
		var order := SquadOrder.new(
			int(pending[at + 1]) as SimSquad.Order,
			Vector2(pending[at + 2], pending[at + 3]),
			Vector2(pending[at + 4], pending[at + 5]),
			int(pending[at + 6])
		)
		order.prioritize_keep = pending[at + 7] != 0
		s.order_queue.append(order)
	return true


static func _orders(w: SimWorld, r: PackedFloat64Array, status: PackedFloat64Array) -> bool:
	for at in range(0, status.size(), 3):
		var squad := w.get_squad(int(status[at]))
		var layout := int(status[at + 1]) as FormationDef.Kind
		if squad == null or not w.db.formations.has(layout):
			return false
		squad.set_formation(layout, w.db.formations[layout])
		squad.order_target_id = int(status[at + 2])
	for at in range(0, r.size(), 7):
		var s := w.get_squad(int(r[at]))
		if s == null:
			return false
		s.order = int(r[at + 1]) as SimSquad.Order
		s.order_point = Vector2(r[at + 2], r[at + 3])
		s.order_facing = Vector2(r[at + 4], r[at + 5])
		s.order_prioritize_keep = r[at + 6] != 0
	return true


func _assets(s: SiegeBattle, r: PackedFloat64Array) -> bool:
	for at in range(0, r.size(), 17):
		var id := int(r[at])
		var m := s.get_machine(id)
		var pos := Vector2(r[at + 3], r[at + 4])
		if m == null:
			var kind := _profiles.get(int(r[at + 1]), &"") as StringName
			if not s.catalog.machines.has(kind):
				return false
			m = s.add_machine(kind, int(r[at + 2]), pos)
		if m == null or m.id != id or m.profile.id.hash() != int(r[at + 1]):
			return false
		m.target_section = int(r[at + 2])
		m.pos = pos
		m.state = int(r[at + 5]) as SiegeMachine.State
		m.hp = int(r[at + 6])
		m.ready_at = int(r[at + 7])
		m.heat_until = int(r[at + 8])
		m.shots = int(r[at + 9])
		m.slow_until = int(r[at + 10])
		m.marked_until = int(r[at + 11])
		m.player_ordered = r[at + 12] != 0
		m.bearers = int(r[at + 13])
		m.moved_at = int(r[at + 14])
		m.aim_site = int(r[at + 15])
		m.aim_moves = int(r[at + 16])
	return true


static func _fort(s: SiegeBattle, p: Dictionary) -> bool:
	var walls: PackedFloat64Array = p.sections
	for at in range(0, walls.size(), 5):
		var segment := s.fortress.segment(int(walls[at]))
		if segment == null:
			return false
		segment.hp = int(walls[at + 1])
		segment.heat_until = int(walls[at + 2])
		segment.captured = walls[at + 3] != 0
	if not SiegeSession.Field.project(s.works, p):
		return false
	var towers: PackedFloat64Array = p.towers
	for at in range(0, towers.size(), 10):
		var site := int(towers[at])
		var tower := SiegeSession.Towers.tower_of(s, site)
		if tower == null:
			if towers[at + 2] == 0.0 and site < 0 and site > RingTurrets.FIRST_SITE:
				continue  # a field tower that fell on an earlier tick
			return false
		tower.hp = int(towers[at + 2])
		tower.ready_at = int(towers[at + 3])
		tower.heat_until = int(towers[at + 4])
		tower.struck_until = int(towers[at + 5])
		tower.aim = int(towers[at + 6])
	SiegeSession.Towers.clear_fallen(s.works)
	var traps: PackedFloat64Array = p.traps
	for at in range(0, traps.size(), 4):
		var trap := SiegeSession.Towers.trap_of(s, int(traps[at]))
		if trap == null:
			return false
		trap.hp = int(traps[at + 1])
		trap.spent = trap.hp == 0
		trap.ready_at = int(traps[at + 2])
		trap.heat_until = int(traps[at + 3])
	s.keep.hp = p.keep_hp
	s.keep.held_ticks = p.held
	s.powder_hp = p.warehouse
	s.powder_heat = p.heat
	return true


func _salvos(siege: SiegeBattle, r: PackedFloat64Array) -> void:
	siege.shots.clear()
	for at in range(0, r.size(), 22):
		var shot := SiegeShot.new(
			int(r[at]) as SiegeShot.Target,
			int(r[at + 1]),
			Vector2(r[at + 2], r[at + 3]),
			Vector2(r[at + 4], r[at + 5]),
			int(r[at + 6]),
			int(r[at + 7] - r[at + 6]),
			int(r[at + 17])
		)
		shot.section = int(r[at + 8])
		shot.target_id = int(r[at + 9])
		shot.radius = r[at + 10]
		shot.lob = r[at + 11] != 0
		shot.arrow = r[at + 12] != 0
		shot.effect = EFFECTS[int(r[at + 13])]
		shot.elevation = r[at + 14]
		shot.look = _profiles.get(int(r[at + 15]), &"")
		shot.weapon_side = r[at + 16]
		shot.bounces = r[at + 18] != 0
		shot.skewer = r[at + 19] != 0
		shot.skewer_from = Vector2(r[at + 20], r[at + 21])
		siege.shots.append(shot)


static func _arrows(w: SimWorld, types: Array[StringName], r: PackedFloat64Array) -> void:
	w.projectiles.expire(2147483647)
	for at in range(0, r.size(), 14):
		var arrow := w.projectiles.acquire()
		arrow.id = int(r[at])
		arrow.source_id = int(r[at + 1])
		arrow.team = int(r[at + 2])
		arrow.kind = int(r[at + 3]) as UnitDef.Projectile
		arrow.launch_tick = int(r[at + 4])
		arrow.arrive_tick = int(r[at + 5])
		arrow.origin = Vector2(r[at + 6], r[at + 7])
		arrow.target = Vector2(r[at + 8], r[at + 9])
		arrow.origin_height = r[at + 10]
		arrow.target_height = r[at + 11]
		arrow.arc_height = r[at + 12]
		var type := int(r[at + 13])
		if type >= 0 and type < types.size():
			arrow.shooter_def = w.db.get_unit(types[type])


func _resources(w: SimWorld, p: Dictionary) -> void:
	var gift := DataConvert.to_int(p.get("trial_purse")) - _gift
	if gift > 0:
		_gift += gift
		if w.assault_player != null:
			w.assault_player.starting_gold += gift
		elif w.supplies != null:
			w.supplies.starting_gold += gift
	if w.supplies != null:
		w.supplies.powder = p.powder
		w.supplies.powder_spent = p.powder_spent
		w.supplies.warehouse_lost = p.warehouse_lost
		w.supplies.kills = p.kills
		w.supplies.bounty = p.bounty
		w.supplies.crystals = p.crystals
		w.supplies.shooter_gold = p.shooter_gold
	if w.assault_player == null:
		return
	var e := w.assault_player
	e.spent = p.spent
	e.engine_purchases = p.purchases
	e.defender_powder = p.defender_powder
	e.field_camp.spent = p.camp_spent
	e.field_camp.powder_left = p.camp_stock
	var ids: PackedInt64Array = p.camp_ids
	for i in ids.size():
		if ids[i] <= 0:
			continue
		var m := w.siege.get_machine(ids[i])
		if m != null:
			var k := StoryFieldCamp.BUILDINGS[i]
			e.field_camp.entries[k] = m
			m.expedition_work = k


## One row per living tunneling squad, in the same order as the projected army.
static func _tunnels(w: SimWorld, p: Dictionary) -> bool:
	if not p.get("tunnels") is PackedInt32Array:
		return false
	var rows: PackedInt32Array = p.tunnels
	var at := 0
	for squad in w.squads:
		if not squad.def.burrower:
			continue
		if squad.team != 1 or at + 4 > rows.size() or rows[at] != squad.id:
			return false
		var lane := rows[at + 1]
		var ready := rows[at + 2]
		if (
			lane < 0
			or w.siege.fortress.segment(lane) == null
			or ready < 0
			or ready > (p.tick as int) + w.front.front_rules.tunnel_ticks
			or rows[at + 3] not in [0, 1]
		):
			return false
		if rows[at + 3] == 1 and (ready == 0 or ready > (p.tick as int)):
			return false
		squad.assault_lane = lane
		squad.tunnel_ready = ready
		squad.tunnel_open = bool(rows[at + 3])
		at += 4
	return at == rows.size()


static func _defense(w: SimWorld, p: Dictionary, full_yard: bool) -> bool:
	if not p.get("gates") is PackedInt64Array or w.commander == null:
		return false
	if w.front != null and w.front.faction_id == "horde" and not _tunnels(w, p):
		return false
	if not SiegeSession.Defense.Town.project(w, p, full_yard):
		return false
	if not SiegeSession.Defense.Orchard.Horde.project_boss(w, p):
		return false
	if w.front != null and not p.get("general_fell") is bool:
		return false
	w.player_captain_fell = p.get("general_fell", false)
	var caps: PackedInt64Array = p.engine_caps
	if caps.size() != w.siege.machines.size():
		return false
	w.siege.catapult_quota.fielded = 0
	for i in caps.size():
		var m := w.siege.machines[i]
		if caps[i] <= 0 or m.hp < 0 or m.hp > caps[i]:
			return false
		m.max_hp = caps[i]
		w.siege.catapult_quota.count(m.profile.id)
	var gates: PackedInt64Array = p.gates
	if gates.size() != 3 * w.siege.fortress.all_gates.size():
		return false
	for at in range(0, gates.size(), 3):
		var gate := w.siege.fortress.segment(gates[at])
		if gate == null or not gate.gate:
			return false
		gate.leaves_open = bool(gates[at + 1])
		gate.grate_raised = bool(gates[at + 2])
	var d := w.commander
	d.budget = p.budget
	d.waves = p.waves
	d.next_wave = p.next_wave
	d.spent = p.spent
	d.west_spent = p.west_spent
	d.main_section = p.main_section
	d.smoke_until = p.smoke_until
	d.smoke = p.smoke
	d.raid_smoke_squad = p.smoke_squad
	w.siege.crown_reserves_left = p.reserves
	w.supplies.mana = p.mana
	w.supplies.found_gold = p.found_gold
	if (
		(w.front != null and w.front.objective == "commander")
		or SiegeSession.Defense.Baron.leader(w.front)
	):
		if not p.get("boss_squad") is int or not p.get("boss_enraged") is bool:
			return false
		if (p.boss_squad <= 0) != (p.tick == 0):
			return false
		w.front.boss_squad = p.boss_squad
		var boss := w.get_squad(w.front.boss_squad)
		if boss != null:
			if boss.def.id != w.front.boss_kind or boss.team != 1:
				return false
			boss.enraged = p.boss_enraged
	if w.front != null and (w.front.objective == "well" or w.front.faction_id == "undead"):
		var lost := w.front.well_lost
		if not Day.DefenseDay.restore_well(w, p):
			return false
		if not lost and w.front.well_lost:
			w.siege.message("The well is poisoned")
	var evacuation := w.front != null and w.front.objective == "evacuate"
	if evacuation:
		if (
			not p.get("evacuated") is int
			or p.evacuated < w.front.evacuated
			or p.evacuated > 2 * w.db.get_unit(&"refugees").squad_size
		):
			return false
		w.front.evac_started = p.tick > 0
		w.front.evacuated = p.evacuated
	var incident := w.siege.incidents
	incident.fallen = p.fallen
	incident.lost_squads = p.lost
	incident.king_at = p.king_at
	if incident.barn_gold:
		if not p.get("barn_taken") is bool:
			return false
		incident.barn_taken = p.barn_taken
	var war := (
		d.escalation == 9
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and w.front == null
		and not incident.barn_gold
	)
	war = war or (evacuation and w.front.faction_id == "barons")
	var typed_officer := Director.typed_barn_officer(w)
	var officer_kind := -1
	if typed_officer:
		if not p.get("single_captain_kind") is int or p.single_captain_kind not in [-1, 0, 1, 2]:
			return false
		officer_kind = p.single_captain_kind
		war = officer_kind == 1
	var pair := d.hard and w.front == null and d.escalation in [12, 13]
	var company := SiegeSession.Defense.Orchard.company_profile(w)
	var tracked := (
		pair or company or (w.front != null and w.front.terrain == "port" and d.escalation == 18)
	)
	if war or tracked or (incident.barn_gold and not incident.barn_bandits):
		if (
			not p.get("drill_planned") is bool
			or not p.get("captain_id") is int
			or not p.get("escort_id") is int
		):
			return false
		if tracked or (d.difficulty == AssaultDirector.Difficulty.VETERAN and w.front == null):
			if (
				not p.get("ruse_at") is int
				or not p.get("ruse_gold") is int
				or not p.get("reserve_ruse") is bool
			):
				return false
			d.ruses.reserve_gold = p.ruse_gold
			d.ruses.reserve_at = p.ruse_at
			d.ruses.kind = (AssaultRuses.Kind.RESERVE if p.reserve_ruse else AssaultRuses.Kind.NONE)
			if p.has("split_target"):
				if (
					(
						not tracked
						and (d.oaths != AssaultDirector.Oath.DOUBLE_FRONT or p.reserve_ruse)
					)
					or (tracked and not p.get("ruse_wheel") is bool)
					or not p.split_target is int
					or (p.split_target < 0 and not p.reserve_ruse)
					or p.split_target >= w.siege.fortress.segments.size()
					or not p.get("split_turned") is bool
					or not p.get("split_squads") is PackedInt32Array
					or not p.get("split_engines") is PackedInt32Array
				):
					return false
				if not p.reserve_ruse:
					d.ruses.kind = (
						AssaultRuses.Kind.WHEEL
						if tracked and p.ruse_wheel
						else AssaultRuses.Kind.SPLIT
					)
					d.ruses.origin = d.main_section
					d.ruses.target = p.split_target
					d.ruses.turned = p.split_turned
				d.ruses.squads = p.split_squads
				d.ruses.machines = p.split_engines
			elif tracked or d.oaths == AssaultDirector.Oath.DOUBLE_FRONT:
				# A later wave can roll NONE; never re-display a prior split order.
				d.ruses.turned = true
				d.ruses.squads.clear()
				d.ruses.machines.clear()
		if not p.get("shield_planned", false) is bool:
			return false
		var shield: bool = p.get("shield_planned", false)
		if (
			typed_officer
			and (
				p.drill_planned != (officer_kind == 0)
				or shield != (officer_kind == 2)
				or p.has("war_cry_ready") != (officer_kind == 1)
				or (officer_kind < 0 and (p.captain_id != -1 or p.escort_id != -1))
			)
		):
			return false
		if war:
			if (
				shield
				or p.drill_planned
				or not p.get("war_cry_ready") is int
				or p.war_cry_ready < 0
			):
				return false
		elif shield and p.drill_planned:
			return false
		var kind := &"shield_captain" if shield else &"drill_captain"
		if war:
			kind = &"war_captain"
		if (war or shield or p.drill_planned) and p.tick > 0:
			d.captain_assault = 0
			d.captain_kinds.assign([kind])
			d.captain_waves = PackedInt32Array([0])
		if pair:
			if (
				shield
				or not p.drill_planned
				or not p.get("war_id") is int
				or not p.get("war_first") is bool
				or not p.get("war_escort") is int
				or not p.get("war_cry_ready") is int
				or p.war_cry_ready < 0
			):
				return false
			if p.tick > 0:
				var pair_kinds: Array[StringName] = [&"drill_captain", &"war_captain"]
				if p.war_first:
					pair_kinds.reverse()
				d.captain_kinds.assign(pair_kinds)
				d.captain_waves = PackedInt32Array([0, 0])
			if p.war_id > 0:
				var officer := w.get_squad(p.war_id as int)
				var escort := w.get_squad(p.war_escort as int)
				if officer != null:
					if officer.def.id != &"war_captain" or officer.team != 1:
						return false
					officer.ability_ready = p.war_cry_ready
					officer.escort_id = p.war_escort
					officer.look = EnemyCaptains.faction_look(w)
				if escort != null:
					if escort.team != 1 or escort.def.id != &"swordsman":
						return false
					escort.look = EnemyCaptains.faction_look(w)
		if company:
			if not SiegeSession.Defense.Orchard.project(w, p):
				return false
		elif p.captain_id > 0:
			var captain := w.get_squad(p.captain_id as int)
			var guard := w.get_squad(p.escort_id as int)
			if captain != null:
				if captain.def.id != kind or captain.team != 1:
					return false
				if war:
					captain.ability_ready = p.war_cry_ready
				captain.escort_id = p.escort_id
				captain.look = EnemyCaptains.faction_look(w)
			if guard != null:
				if guard.def.id != &"swordsman" or guard.team != 1:
					return false
				guard.look = EnemyCaptains.faction_look(w)
	incident.king_arrived = p.king_arrived
	incident.gate_broken = p.gate_broken
	if w.opening != null:
		w.opening.complete = p.opening_complete
		w.opening.held = p.opening_held
		w.opening.blocked = p.opening_blocked
		w.opening.escorted = p.opening_escorted
		if p.has("opening_point"):  # the escort's convoy on the road
			w.opening.point = p.opening_point
	return true


func project(w: SimWorld, types: Array[StringName], p: Dictionary) -> bool:
	if p.is_empty() or not _joins(w, types, p):
		return false
	if (
		not _actors(w, p.actors as PackedFloat64Array)
		or not _squads(w, p.squads as PackedFloat64Array)
		or not _postures(w, p.postures as PackedFloat64Array, p.pending as PackedFloat64Array)
		or not _orders(w, p.intents as PackedFloat64Array, p.stances as PackedFloat64Array)
		or (
			p.has("frontages")
			and not preload("res://src/core/siege_frontage.gd").apply(w, p.frontages)
		)
	):
		return false
	var modules: PackedFloat64Array = p.modules
	for i in range(0, modules.size(), 2):
		var s := w.get_squad(int(modules[i]))
		var part := int(modules[i + 1])
		s.shares_wall_slots = s.shares_wall_slots or part < 0
		s.wall_modules.append(-part - 1 if part < 0 else part)
	var paths: PackedFloat64Array = p.path
	for i in range(0, paths.size(), 2):
		w.get_squad(int(paths[i])).wall_walk_path.append(int(paths[i + 1]))
	if (
		(p.has("wall_walks") and not Walk.apply(w, p.wall_walks as PackedFloat64Array))
		or not _assets(w.siege, p.machines as PackedFloat64Array)
		or not _fort(w.siege, p)
	):
		return false
	if w.assault_player == null and not _defense(w, p, _full_yard):
		return false
	_resources(w, p)
	_arrows(w, types, p.projectiles as PackedFloat64Array)
	_salvos(w.siege, p.salvos as PackedFloat64Array)
	var bodies: PackedFloat64Array = p.corpses
	w.corpses.clear()
	for at in range(0, bodies.size(), 5):
		var type := int(bodies[at])
		if type < 0 or type >= types.size():
			return false
		w.corpses.append(
			SimCorpse.new(
				Vector2(bodies[at + 3], bodies[at + 4]),
				w.db.get_unit(types[type]),
				int(bodies[at + 1]),
				int(bodies[at + 2])
			)
		)
	w.tick = p.tick
	w.siege.winner = p.winner
	if w.siege.winner != SimWorld.NO_WINNER:
		w.siege.phase = SiegeBattle.Phase.FINISHED
	return true
