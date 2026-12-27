extends RefCounted
## Cold start only. Capture the actual deployment after SideStats, promotions,
## camp drill and wall placement. Never replay purchases or run AI to rebuild it.
## A refusal doesn't touch either the live world or the native owner.
const VERSION := 5
## The stance column of a defender that starts holding ground in Mode.HOLD.
const HOLDING: int = 3
## Defenders, not player offers.
const GUARDS: Array[StringName] = [
	&"imperial_guard",
	&"orc_raider",
	&"goblin_sapper",
	&"tunneler",
	&"bone_guard",
	&"wight",
	&"grave_pike",
	&"necromancer"
]


static func capture(world: SimWorld, templates: SimWorld) -> Dictionary:
	if (
		world == null
		or templates == null
		or world == templates
		or world.db != templates.db
		or not templates.squads.is_empty()
		or not templates.units.is_empty()
		or world.siege == null
		or world.tick != 0
		or world.squads.is_empty()
		or world.units.is_empty()
		or world.units.size() > SiegeSession.MAX_UNITS
		or not world._pending.is_empty()
		or not world.projectiles.active.is_empty()
		or not world.validate().is_empty()
	):
		SiegeRefusal.no("roster: the world is not fresh")
		return {}
	var rows: Array = []
	var garrison: Array = []
	var actors := PackedFloat64Array()
	var initial := PackedFloat64Array([VERSION, world.squads.size(), world.units.size()])
	var definitions := PackedFloat64Array()
	var indexes := {}
	var stats: Dictionary = {}
	var next := 0
	for s in world.squads:
		var patrol := (
			world.assault_player != null
			and world.assault_player.director != null
			and world.assault_player.director.patrols.has(rows.size() + 1)
		)
		# The castle's gate guard (KeepDefense) holds its post on its own duty.
		var guard := s.autonomous_guard and world.siege.keep.defense != null
		if (
			not _ready_squad(s, rows.size() + 1, patrol, guard, _holding(s, world))
			or not _hero_gear_fits(s, world)
			or not _hero_mastery_fits(s, world)
			or world.get_squad(s.id) != s
		):
			SiegeRefusal.no("roster: %s (squad %d) is not ready" % [s.def.id, s.id])
			return {}
		if (
			s.drill != null
			and s.drill.resolve < 0
			and not (
				world.commander != null
				and (world.commander.camp_day >= 2 or world.commander.raid)
				and s.team == 0
				and world.supplies != null
				and world.supplies.hungry
			)
		):
			SiegeRefusal.no("roster: %s (squad %d) starts below its resolve" % [s.def.id, s.id])
			return {}
		var kind := s.def.id
		if not (
			kind in SiegeSession.ADMITTED
			or (
				kind == PlayerCaptainDeployment.UNIT
				and world.supplies != null
				and world.supplies.officer_matches.values().has(s.id)
			)
			or (kind in GUARDS and s.team == 0 and world.assault_player != null)
			or kind in SiegeSession.Care.ROLES.slice(1)
			or kind in SiegeSession.Magic.ROLES.slice(1)
		):
			SiegeRefusal.no("roster: %s has no place in the core" % kind)
			return {}
		var definition := SiegeSession._definition(s, world.db)
		if SiegeRefusal.hit(definition.is_empty(), "a rule of %s" % kind):
			return {}
		# Wall spacing belongs to the deployment, not the immutable troop type.
		definition[22] = s.ground_front_spacing()
		var key := "%s:%d" % [kind, s.team]
		if stats.has(key) and stats[key] != definition:
			# A promoted unit must not overwrite the stats of another unit of the same kind.
			key += "#%d" % s.id
		if not indexes.has(key):
			var shape := templates.spawn_squad(
				kind, s.team, templates.bounds.get_center(), s.facing, 1
			)
			if shape == null or shape.members.is_empty():
				SiegeRefusal.no("roster: no template for %s" % kind)
				return {}
			shape.def = s.def
			shape.members[0].def = s.def
			shape.members[0].max_hp = s.members[0].max_hp
			shape.members[0].hp = shape.members[0].max_hp
			stats[key] = definition
			indexes[key] = indexes.size()
			definitions.append_array(definition)
		actors.append_array(
			PackedFloat64Array([indexes[key], s.anchor.x, s.anchor.y, s.members.size()])
		)
		rows.append([kind, s.team, s.anchor, s.members.size()])
		if s.wall_section >= 0:
			garrison.append([s.id, s.wall_section])
		_deploy(initial, s, world)
		for u in s.members:
			if (
				not _ready_actor(u, s, next + 1)
				or next >= world.units.size()
				or world.units[next] != u
				or world.get_unit(u.id) != u
				or s.members[u.slot_index] != u
				or world.clamp_to_field(u.pos) != u.pos
			):
				SiegeRefusal.no("roster: a soldier of %s (squad %d) is out of place" % [kind, s.id])
				return {}
			initial.append_array(PackedFloat64Array([u.id, u.pos.x, u.pos.y, u.z, u.hp, u.max_hp]))
			next += 1
	if not _relief(world, templates, initial, indexes):
		SiegeRefusal.no("roster: the relief at the gates")
		return {}
	if next != world.units.size() or not _turrets(world, templates, initial, definitions, indexes):
		SiegeRefusal.no("roster: the towers of the castle")
		return {}
	return {
		"roster": [definitions, actors, indexes],
		"spawns": rows,
		"garrison": garrison,
		"initial": initial
	}


## A rank-2 castle's gate swordsmen (SiegeKeep.raise) start holding ground in Mode.HOLD;
## their stance column is HOLDING, which the owner reads as that start.
static func _holding(s: SimSquad, world: SimWorld) -> bool:
	return (
		s.team == 0
		and world.siege.keep.level >= 2
		and s.def.id == &"swordsman"
		and s.stance == SimSquad.Stance.HOLD_GROUND
		and s.mode == SimSquad.Mode.HOLD
	)


static func _deploy(out: PackedFloat64Array, s: SimSquad, world: SimWorld) -> void:
	var d := s.drill if s.drill else SquadDrill.new()
	out.append_array(
		PackedFloat64Array(
			[
				s.id,
				s.facing.x,
				s.facing.y,
				HOLDING if _holding(s, world) else s.stance,
				s.wall_section,
				s.wall_modules.size(),
				s.file_cap + int(s.shares_wall_slots),
				s.spacing(),
				s.rampart_reach,
				s.def.morale,
				s.resolve,
				d.damage_percent,
				d.flat_damage,
				d.guard_percent,
				d.armor,
				d.aim_percent,
				d.crit,
				d.powder_save,
				d.school_crit,
				d.shot_percent,
				d.kill_gold,
				d.extra_reach,
				d.undead_ward,
				HeroProgress.bonus(world, s.members[0]),
				(
					d.resolve
					+ (
						world.db.rules.heroes.veteran_resolve
						if (
							s.def.has_tag(&"hero")
							and s.hero_level >= world.db.rules.heroes.veteran_level
							and s.hero_mastery != HeroProgress.Mastery.INSPIRING
						)
						else 0
					)
				),
				d.steady,
				s.veteran_grade,
				s.veteran_grade * world.db.rules.morale.veteran_support,
				_aura(world, s),
				_aura_reach(world, s)
			]
		)
	)
	for piece in s.wall_modules:
		out.append(piece)


## The resolve the hero's level lends to squads in reach (a paragon lends more).
static func _aura(world: SimWorld, s: SimSquad) -> int:
	if not s.def.has_tag(&"hero"):
		return 0
	var paragon := HeroProgress.aura_bonus(world.db.rules.progress, s.hero_level)
	var taught := DoctrineDrill.aura(world, s)
	return Leadership.aura_of(world.db.rules.heroes, s) + paragon + taught


## Its reach, in percent of the common one.
static func _aura_reach(world: SimWorld, s: SimSquad) -> int:
	var rules := world.db.rules.progress
	var paragon := s.def.has_tag(&"hero") and s.hero_level >= rules.paragon_level
	return rules.paragon_range_percent if paragon else 100


static func _ready_squad(s: SimSquad, id: int, patrol: bool, guard := false, held := false) -> bool:
	var stance := SimSquad.Stance.AGGRESSIVE if patrol else SimSquad.Stance.HOLD_GROUND
	if (
		s == null
		or s.def == null
		or s.id != id
		or s.team not in [0, 1]
		or s.members.is_empty()
		or s.members.size() > s.def.squad_size
		or s.members.size() != s.initial_members
		or s.retarget_phase != s.id % SquadAI.RETARGET_PERIOD
		or not s.anchor.is_finite()
		or s.prev_anchor != s.anchor
		or not s.facing.is_normalized()
		or not s.formation_cache_valid()
		or not s.order_is_valid()
		or not s.tactics_are_valid()
		or s.formation != FormationDef.Kind.TIGHT
		or s.front_files != 0
		or s.march_speed != 1.0
		or s.stance != (SimSquad.Stance.DEFENSIVE if guard else stance)
		or s.mode != (SimSquad.Mode.HOLD if guard or held else SimSquad.Mode.ADVANCE)
		or s.order != SimSquad.Order.NONE
		or s.fire_mode != SimSquad.FireMode.AT_WILL
		or s.has_hold_point
		or s.turn_to != Vector2.ZERO
		or not s.order_queue.is_empty()
		or s.target_squad_id != -1
		or s.order_target_id != -1
		or s.autonomous_guard != guard
		or s.contact_until != -1
		or s.settled
		or s.deciding
		or not s.think_now
		or s.thought_pass != -1
		or s.thought_tick != -1
		or s.updated_pass != -1
		or s.straggler_wait
		or s.squeezing
		or s.squeeze_ticks
		or s.squeeze_rest
	):
		return false
	if (
		s.wall_section < -1
		or (s.wall_section < 0) != s.wall_modules.is_empty()
		or s.wall_walk_target != -1
		or not s.wall_walk_path.is_empty()
		or s.wall_since
		or s.wall_place
		or s.post_section != -1
		or s.climb_machine != -1
		or s.carried_engine != -1
		or s.climb_at
		or s.melee_ticks
		or s.recharge_until
		or s.engine_ready
		or s.tunnel_ready
		or s.tunnel_open
		or s.led
		or s.guard_until
		or s.support_ready
		or s.ability_ready
		or s.enraged
		or s.surge_at
		or s.surge_until
		or s.immortal
		or s.broken
		or s.routed
		or s.rally_until
		or s.rally_calm
		or s.rallies
		or s.shock
		or s.routed_at
		or s.morale_immune
		or s.hero_level < 1
		or s.hero_level > 1 and not s.def.has_tag(&"hero")
		or s.veteran_grade not in [0, 1, 2, 3]
	):
		return false
	# drill.resolve travels in the VETERAN column (BattleMorale adds it to the bonus either way);
	# a book's steadiness travels in its own column. Town.configure_work sends what makes the
	# garrison fearless and its blows on engines heavier.
	return s.team == 0 or s.drill == null or not (s.drill.fearless or s.drill.engine_percent)


## The captain's sword travels in HERO_BONUS. His command seal changes only Rally's
## cooldown, and Town._append_rally carries that value for a single defending captain.
## A different hero, expedition, or old packet without a town still has no seal contract.
static func _hero_gear_fits(s: SimSquad, world: SimWorld) -> bool:
	if s.hero_gear == HeroProgress.Gear.NONE:
		return true
	if s.def.id != &"captain" or not s.def.has_tag(&"hero"):
		return false
	if s.hero_gear == HeroProgress.Gear.SWORD:
		return true
	if (
		s.hero_gear != HeroProgress.Gear.SEAL
		or s.team != 0
		or s.def.has_tag(&"hero_smite")
		or s.def.has_tag(&"hero_guard")
		or world.assault_player != null
		or world.commander == null
		or world.supplies == null
		or not SiegeSession.Defense.Town.first(world)
	):
		return false
	var captains := 0
	for squad in world.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			captains += 1
	return captains == 1


## Inspiring uses the existing captain's VETERAN and AURA fields, including the
## loss of his own veteran resolve. Other paths and leader types need their own
## admission evidence; no ability or progression rule is installed here.
static func _hero_mastery_fits(s: SimSquad, world: SimWorld) -> bool:
	if s.hero_mastery == HeroProgress.Mastery.UNDECIDED:
		return true
	if (
		s.hero_mastery != HeroProgress.Mastery.INSPIRING
		or s.def.id != &"captain"
		or not s.def.has_tag(&"hero")
		or s.hero_level < world.db.rules.heroes.veteran_level
		or s.hero_level > HeroProgress.MAX_LEVEL
		or s.team != 0
		or world.assault_player != null
		or world.commander == null
		or world.supplies == null
		or not world.supplies.deployment.values().has(s.id)
	):
		return false
	var captains := 0
	for squad in world.squads:
		if squad.team == 0 and squad.def.id == &"captain":
			captains += 1
	return captains == 1


static func _ready_actor(u: SimUnit, s: SimSquad, id: int) -> bool:
	return (
		u != null
		and u.id == id
		and u.def == s.def
		and u.team == s.team
		and u.squad_id == s.id
		and u.slot_index >= 0
		and u.slot_index < s.members.size()
		and u.retarget_phase == u.id % UnitAI.RETARGET_PERIOD
		and u.is_alive()
		and u.hp > 0
		and u.hp <= u.max_hp
		and u.max_hp == s.members[0].max_hp
		and u.pos == u.prev_pos
		and u.pos.is_finite()
		and u.velocity == Vector2.ZERO
		and (u.rampart_slot == u.pos if s.wall_section >= 0 else u.rampart_slot == Vector2.INF)
		and u.state == SimUnit.State.IDLE
		and u.target_id == -1
		and not u.withdrawing
		and not u.cooldown_ticks
		and not u.cursed_until
		and not u.slow_until
		and u.slow_factor == 1.0
		and not u.run_ticks
		and not u.still_ticks
		and not u.engaged_ticks
		and not u.blocked_ticks
		and not u.squeezing
		and u.push_carry == Vector2.ZERO
		and u.push_later == Vector2.ZERO
		and u.push_last == Vector2.ZERO
		and u.shoved == Vector2.ZERO
	)


## Ring turrets have no squads. They use the defending side's effective archer
## profile and consume the same battle RNG as every other projectile.
static func _turrets(
	w: SimWorld,
	templates: SimWorld,
	out: PackedFloat64Array,
	definitions: PackedFloat64Array,
	indexes: Dictionary
) -> bool:
	var works := w.siege.works
	var turrets := w.siege.ring_turrets
	if turrets == null:
		out.append(0)
		return works.ring_towers.is_empty() and works.standing_ring == 0
	# Four corner towers and two to every gatehouse.
	if (
		turrets.towers != works.ring_towers
		or turrets.towers.size() != 4 + 2 * w.siege.fortress.gates.size()
	):
		return false
	# The keep's archer, then those at the windows of the great and of the small towers.
	var archers: Array[UnitDef] = []
	for size: String in ["", "great", "small"]:
		var shape := templates.spawn_squad(
			CornerWatch.SHOOTER, 0, templates.bounds.get_center(), Vector2.RIGHT, 1
		)
		if shape == null:
			return false
		if not size.is_empty():
			shape.def = RingTurrets.shooter(w.siege.catalog, shape.def, size == "great")
		var stats := SiegeSession._definition(shape, w.db)
		if stats.is_empty():
			return false
		archers.append(shape.def)
		definitions.append_array(stats)
	var court := w.siege.fortress.courtyard_bounds()
	var look := (&"ring_turret").hash()
	out.append_array(
		PackedFloat64Array(
			[
				turrets.towers.size(),
				indexes.size(),
				SquadAI.RETARGET_PERIOD,
				w.siege.catalog.number("corner_archer_height"),
				w.siege.catalog.number("corner_window_reach"),
				CornerWatch.WINDOW_SPREAD,
				CornerWatch.WINDOW_STEP,
				court.position.x,
				court.position.y,
				court.size.x,
				court.size.y,
				look >> 16,
				look & 65535
			]
		)
	)
	indexes["window:keep"] = indexes.size()
	indexes["window:great"] = indexes.size()
	indexes["window:small"] = indexes.size()
	var standing := 0
	for i in turrets.towers.size():
		var t := turrets.towers[i]
		var great := turrets.great(t)
		var def := archers[1 if great else 2]
		if (
			not t.ring_turret
			or t.site != RingTurrets.FIRST_SITE - i
			or t.aim
			or t.struck_until
			or t.sabotaged_until
			or t.heat_until
			or t.ready_at
			or t.ring_court != court
			or t.profile.id != &"ring_turret"
			or t.profile.period != def.attack_interval_ticks
			or t.profile.damage != def.damage
			or t.profile.reach != def.attack_range
			or not t.facing().is_normalized()
			or not t.ground.is_finite()
			or not is_equal_approx(t.profile.arc_cos, -0.0001)
		):
			return false
		standing += int(turrets.stands(i))
		out.append_array(
			PackedFloat64Array(
				[
					t.section,
					t.ground.x,
					t.ground.y,
					t.facing().x,
					t.facing().y,
					t.hp,
					t.max_hp(w.siege.catalog),
					int(t.ring_masked),
					t.ring_width,
					int(great)
				]
			)
		)
	out.append(turrets.flanks.size())
	for t in turrets.flanks:
		var row: Array[float] = [t.section, t.ground.x, t.ground.y, t.facing().x, t.facing().y]
		row.append(float(turrets.great(t)))
		out.append_array(PackedFloat64Array(row))
	out.append(turrets.guards.size())
	for guard in turrets.guards:
		out.append_array(PackedFloat64Array([guard.at.x, guard.at.y, float(guard.great)]))
	return standing == works.standing_ring


## Import the authored *requests* paid for at setup. At the deadline the owner
## must choose free modules/ground from the then-current occupancy.
static func _relief(
	w: SimWorld, templates: SimWorld, out: PackedFloat64Array, indexes: Dictionary
) -> bool:
	var task := w.opening
	if task == null or w.commander != null:
		out.append_array(PackedFloat64Array([0, 0]))
		return true
	if (
		task.kind != "relief"
		or task.complete
		or task.deadline != task.needed
		or task._relief.size() > task.reserve_count
		or task.reserve_count not in range(1, 4)
		or w.assault_player == null
		or w.assault_player.director == null
	):
		return false
	var director := w.assault_player.director
	if director.patrols.size() < w.db.rules.director.expedition_sortie[director.policy]:
		return false
	var wall := w.siege.fortress
	var step := ExpeditionDirector.STEP
	out.append_array(PackedFloat64Array([task.deadline, task._relief.size()]))
	for i in task._relief:
		var kind := task._relief[i]
		var key := "%s:0" % kind
		if (
			i < 2
			or i >= 2 + task.reserve_count
			or not indexes.has(key)
			or (kind not in SiegeSession.ADMITTED and kind not in GUARDS)
		):
			return false
		var type: int = indexes[key]
		var def := templates.squads[type].def
		if (
			w.side_defs.get("%s/0" % kind) != def
			or def.flyer
			or (def.is_ranged() and def.has_tag(&"cavalry"))
		):
			return false
		var lane := director._lane(wall, i)
		var at := wall.face(wall.segments[lane], 0, step * (1 + i / 8))
		if (
			director.policy in [ExpeditionDirector.Plan.RESERVE, ExpeditionDirector.Plan.REDOUBT]
			and i % 2 == 0
		):
			at = w.siege.keep.point + Vector2(step * (1 + i / 8), step * (i % 8 - 3) * 0.5)
		out.append_array(PackedFloat64Array([type, lane, at.x, at.y, def.morale]))
	return true


static func append_reinforcements(
	world: SimWorld, samples: SimWorld, defs: PackedFloat64Array, out: PackedFloat64Array
) -> bool:
	# Relief is a fresh, full-strength levy, not a copy of a veteran
	# or hungry squad that happened to be present at dawn.
	for kind: StringName in [&"guard_pike", &"winged_hussar"]:
		var s := samples.spawn_squad(kind, 0, samples.bounds.get_center(), Vector2.RIGHT, 1)
		if s == null:
			return false
		var stats := SiegeSession._definition(s, world.db)
		if stats.is_empty():
			return false
		defs.append_array(stats)
		out.append_array(PackedFloat64Array([samples.squads.size() - 1, s.def.morale]))
	if world.front != null and world.front.objective == "evacuate":
		if not SiegeSession.Defense.append_refugees(world, samples, defs, out):
			return false
	if world.front != null and world.front.faction_id == "undead":
		# The last troop row precedes the window emitter appended by the ring.
		var risen := samples.spawn_squad(&"risen", 1, samples.bounds.get_center(), Vector2.LEFT, 1)
		if risen == null:
			return false
		var extra := SiegeSession._definition(risen, world.db)
		if extra.is_empty():
			return false
		defs.append_array(extra)
	return true
