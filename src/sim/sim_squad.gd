class_name SimSquad
extends RefCounted
## A squad: the unit you hire, select and command (Total War style). Members keep slots in
## ranks around [member anchor] (centre of the front rank) facing [member facing].
## When members die the remaining ones close ranks: slots are assigned by list index.

enum Order { NONE, MOVE, ATTACK, ATTACK_MOVE, RETREAT }
enum Mode { ADVANCE, ENGAGE, HOLD, BRACE, RETREAT }
enum Stance { AGGRESSIVE, DEFENSIVE, HOLD_GROUND }
enum FireMode { AT_WILL, VOLLEY, HOLD_FIRE }

const SPACING_FACTOR: float = 2.4  ## distance between files/ranks in body radii

var id: int
var team: int
## Garrison of the landmark: player orders must never leave this post.
var autonomous_guard: bool = false
var def: UnitDef
var members: Array[SimUnit] = []
var anchor: Vector2:
	set(value):
		anchor = value
		if anchor_grid != null:
			# The grid goes with its world; a squad kept after that just stops reporting.
			var grid := anchor_grid.get_ref() as SquadGrid
			if grid != null:
				grid.move(self)
var prev_anchor: Vector2
var facing: Vector2  ## unit vector, the direction the front rank looks at
## Facing the squad is still wheeling towards (SquadAI.MAX_TURN a tick); zero when none.
var turn_to: Vector2 = Vector2.ZERO
var order: Order = Order.NONE
var order_point: Vector2 = Vector2.ZERO
var order_facing: Vector2 = Vector2.RIGHT
var order_target_id: int = -1
var order_prioritize_keep: bool
var order_queue: Array[SquadOrder] = []
var mode: Mode = Mode.ADVANCE
var stance: Stance = Stance.DEFENSIVE
var fire_mode: FireMode = FireMode.AT_WILL
var has_hold_point: bool = false
var formation: FormationDef.Kind = FormationDef.Kind.TIGHT
var speed_factor: float = 1.0
var projectile_damage_factor: float = 1.0
var target_squad_id: int = -1
## Owned by SquadGrid: the world's grid of anchors, held weakly (the grid holds the squad).
var anchor_grid: WeakRef = null
var anchor_cell: int = -1  ## owned by SquadGrid
var support_ready: int = 0
var ability_ready: int = 0  ## boss ability cooldown (dragon breath)
var enraged: bool = false  ## boss below its enrage threshold
var guard_until: int = 0
var rally_until: int = 0
var hero_level: int = 1
var hero_gear: int = 0
## Path a veteran hero chose (HeroProgress.Mastery).
var hero_mastery: int = 0
var veteran_grade: int = 0
## Lasting drill (tiltyard, school, the attackers' tents), null for most squads.
var drill: SquadDrill = null
var initial_members: int
var resolve: int = 100
## Ferdinand's emergency guard has no morale or combat withdrawal.
var morale_immune: bool = false
var shock: int = 0
var routed: bool = false
## Rally bookkeeping (BattleMorale): calm ticks gathered while routed, rallies so far, the
## tick it broke, whether it broke for good (it then never rallies), and the wall section the
## squad held when it broke (-1: none), where it returns after rallying.
var rally_calm: int = 0
var rallies: int = 0
var routed_at: int = 0
var broken: bool = false
var post_section: int = -1
var post_point: Vector2 = Vector2.ZERO
## Garrison response (GarrisonWatch): tick from which the squad may act on an engine again.
var engine_ready: int = 0
## A hero of its side stands near (Leadership.led, refreshed on every morale check): its
## soldiers strike harder in melee.
var led: bool = false
## Mage surge (Arcana.surge): tick of the next surge (0: not scheduled yet) and the tick the
## current one ends.
var surge_at: int = 0
var surge_until: int = 0
var tunnel_ready: int = 0
var tunnel_open: bool = false
var assault_lane: int = -1
## Attackers: this squad cuts its own way through the player's field works instead of going
## round them (0.21.0): a second front whose way round would file through the main front's gap.
var cut_through: bool = false
## Attackers: the squad's place in its wave's formation (AttackPlan): x how far behind the
## front row, y how far across the field from the middle of its lane.
var lane_offset: Vector2 = Vector2.ZERO
var wall_section: int = -1
var rampart_reach: float = 0.0
## Original keep only. Complete set of masonry modules reserved by this formation.
var wall_modules := PackedInt32Array()
var shares_wall_slots: bool = false
## Exclusive corridor and translation in progress; empty when the formation stands still.
var wall_walk_path := PackedInt32Array()
var wall_walk_target := -1
var wall_walk_end := Vector2.ZERO
var wall_since: int = 0
## Which of its section's places (SiegeBattle.wall_place) the squad holds on the wall walk.
var wall_place: int = 0
## Most files the squad may form (0: as many as its ranks need). On a wall walk it is the
## files that fit the section's length (SiegeBattle.mount): bigger squads stand in more ranks
## instead of spilling past the section's ends.
var file_cap: int = 0
## Interactively ordered files on the ground. Wall assignment temporarily overrides this.
var front_files: int = 0
## Closest spacing of files and ranks (px; 0: the formation's own). A squad on the wall stands
## in close order so its ranks fit between the parapets (0.18.0).
var spacing_cap: float = 0.0
## Ticks the squad has waited for its stragglers (SquadAI.move_anchor) since they last kept up.
var straggler_wait: int = 0
## Jammed in a friendly crowd (CrowdSqueeze): ticks its soldiers have stood far from their
## slots with no foe about, and whether they now slip through the crowd to get there.
var squeeze_ticks: int = 0
var squeezing: bool = false
## Tick until which the squad does not squeeze again (its last squeeze's end and rest).
var squeeze_rest: int = 0
var climb_machine: int = -1
## Id of the ladder this squad carries to the wall (LadderCrew.attach), or -1. While
## carrying, the crew walks the ladder in and is harder to bring down (LadderCrew.damage).
var carried_engine: int = -1
## Travel progress (SquadAI): the closest the anchor came to its order point and the ticks
## since it last got closer. A squad that makes no headway gives up the order.
var stall_best: float = INF
var stall_ticks: int = 0
## Best remaining distance to each route corner since making progress on the actual order.
var stall_route: Dictionary[Vector2, float] = {}
var ally_side := Vector2.INF
var ally_exit := Vector2.INF
var siege_detour_lane: int = -1
var siege_detour_until: int = 0
var climb_at: int = 0
## Forced march: an attacker coming in from the field edge moves [member march_speed] times
## faster until its anchor reaches [member march_x], its place in the wave.
## Cycle charge (SquadAI): ticks the squad has been locked in melee, and while
## [member recharge_until] lies ahead it rides clear to [member recharge_point].
var melee_ticks: int = 0
var recharge_until: int = 0
var recharge_point: Vector2 = Vector2.ZERO
## Battle chatter (BattleTalk): when the squad may speak again, heart (temporary resolve from
## words, capped), how many words reached it lately (heat) and until when, its stage of
## self-awareness, what it already talked about, and the bookkeeping of strange moments.
var talk_ready: int = 0
var heart: int = 0
var talk_heat: int = 0
var heat_until: int = 0
var awareness: int = 0
var immortal: bool = false
var talk_flags: int = 0
var order_count: int = 0
var order_since: int = 0
var idle_since: int = 0
var kills_recent: int = 0
var kills_since: int = 0
var losses_recent: int = 0
var losses_since: int = 0
var survivor_since: int = 0
## Last tick the squad broke or lost a leader nearby (breaks off its conversations).
var alarm_tick: int = 0
## Enemy captains: the escort squad marching with this captain (-1: none), and which of the
## captain looks (by faction) the view paints for the captain and his escort.
var escort_id: int = -1
var look: int = 0
var march_x: float = 0.0
var march_speed: float = 1.0
var king_destination := Vector2.INF
var assault_marker := Vector2.INF
var king_rally_until: int = 0
var retarget_phase: int = 0

# Subticks (SimSchedule, SquadCadence.act). What the squad last decided to walk towards, replayed
# on the ticks it does not rethink: a fixed point, or the squad [member intent_follow] (its
# anchor, or with [member intent_contact] its nearest soldier), recomputed every tick.
var intent_moves: bool = false
var intent_point: Vector2 = Vector2.ZERO
var intent_stop: float = 0.0
var intent_speed: float = 1.0
var intent_face: bool = false
var intent_travel: bool = false
var intent_follow: int = -1
var intent_contact: bool = false
## Rethink on the next tick whatever the cadence (orders, fresh contact, arrival).
var think_now: bool = true
## Tick until which the squad counts as in contact (SquadCadence.note_contact).
var contact_until: int = -1
## True while SquadAI.think runs for this squad: its anchor moves are remembered as intent.
var deciding: bool = false
## SimWorld.squad_passes and the tick of the last decision, -1 before the first one.
var thought_pass: int = -1
var thought_tick: int = -1
## The last decision ran a special path (siege task, director, keep duty) that is redone on
## every tick: those paths count and step on their own.
var thinks_every_tick: bool = true
## SimWorld.unit_passes of the last update of the soldiers, -1 before the first: after a doze
## their counters catch up with the passes slept through (SquadCadence.soldiers).
var updated_pass: int = -1
## Every soldier stood idle in place at the last full update of the members (SimWorld.step):
## while nothing calls the squad, it dozes (SimSchedule.doze).
var settled: bool = false

# Formation cache, rebuilt by refresh_formation() whenever facing or membership changes.
# slot_position() is called for every soldier every tick, so it must stay cheap.
var _files: int = 1
var _right: Vector2 = Vector2.DOWN
var _spacing: float = 1.0
var _spacing_factor: float = 1.0


func _init(p_id: int, p_team: int, p_def: UnitDef, p_anchor: Vector2, p_facing: Vector2) -> void:
	id = p_id
	team = p_team
	def = p_def
	anchor = p_anchor
	prev_anchor = p_anchor
	facing = p_facing.normalized()


## Speed multiplier for this tick: formation pace, times the forced march while it lasts.
func pace() -> float:
	return speed_factor * march_speed


func is_alive() -> bool:
	return not members.is_empty()


func spacing() -> float:
	return _spacing


func files() -> int:
	var count := maxi(1, ceili(float(members.size()) / float(maxi(1, def.ranks))))
	if file_cap > 0:
		return mini(count, file_cap)
	return mini(front_files, maxi(1, members.size())) if front_files > 0 else count


## Files of this squad that fit along [param length] px (bodies at both ends included).
func files_along(length: float) -> int:
	var gap := _wanted_spacing()
	return maxi(1, floori(maxf(0.0, length - 2.0 * def.radius) / maxf(1.0, gap)) + 1)


func width() -> float:
	return float(_files) * _spacing


## The anchor is at the front. Depth includes the bodies behind and across it.
func back_extent() -> float:
	return float((members.size() - 1) / _files) * _spacing + def.radius


func set_formation(kind: FormationDef.Kind, settings: FormationDef) -> void:
	formation = kind
	_spacing_factor = settings.spacing if settings != null else 1.0
	speed_factor = settings.speed if settings != null else 1.0
	projectile_damage_factor = settings.projectile_damage if settings != null else 1.0
	refresh_formation()


## Must be called after changing [member facing] or [member members].
func refresh_formation() -> void:
	_files = files()
	_right = Vector2(-facing.y, facing.x)
	_spacing = _wanted_spacing()


func formation_cache_valid() -> bool:
	return (
		_files == files()
		and _right.is_equal_approx(Vector2(-facing.y, facing.x))
		and is_equal_approx(_spacing, _wanted_spacing())
	)


## Ground spacing of a custom frontage, including when the squad is still on a wall.
func ground_front_spacing() -> float:
	return maxf(def.radius * SPACING_FACTOR * _spacing_factor, def.radius * 2.0)


func _wanted_spacing() -> float:
	var own := def.radius * SPACING_FACTOR * _spacing_factor
	if front_files > 0 and wall_section < 0:
		own = ground_front_spacing()
	return minf(own, spacing_cap) if spacing_cap > 0.0 else own


func issue(next: SquadOrder, queued: bool) -> void:
	if not queued:
		order_queue.clear()
	elif order != Order.NONE or not order_queue.is_empty():
		order_queue.append(next)
		return
	_start_order(next)


func start_queued_order() -> void:
	if order == Order.NONE and not order_queue.is_empty():
		var next: SquadOrder = order_queue.pop_front()
		_start_order(next)


func _start_order(next: SquadOrder) -> void:
	if next.front_files > 0:
		front_files = next.front_files
		refresh_formation()
	stall_best = INF
	stall_ticks = 0
	stall_route.clear()
	AlliedWalkaround.clear(self)
	think_now = true
	order = next.kind
	order_point = next.point
	order_facing = next.facing
	order_target_id = next.target_id
	order_prioritize_keep = next.prioritize_keep
	target_squad_id = -1


func marching_without_combat() -> bool:
	return order == Order.MOVE or order == Order.RETREAT or mode == Mode.RETREAT


func occupies_wall(index: int) -> bool:
	return index >= 0 and (wall_section == index or wall_modules.has(index))


func has_rampart_positions() -> bool:
	return not members.is_empty() and members[0].rampart_slot.is_finite()


func finish_order() -> void:
	AlliedWalkaround.clear(self)
	think_now = true
	order = Order.NONE
	order_target_id = -1
	order_prioritize_keep = false
	target_squad_id = -1


func tactics_are_valid() -> bool:
	return (
		stance >= Stance.AGGRESSIVE
		and stance <= Stance.HOLD_GROUND
		and fire_mode >= FireMode.AT_WILL
		and fire_mode <= FireMode.HOLD_FIRE
		and formation >= FormationDef.Kind.TIGHT
		and formation <= FormationDef.Kind.TURTLE
		and is_finite(speed_factor)
		and speed_factor > 0.0
		and projectile_damage_factor > 0.0
		and projectile_damage_factor <= 1.0
	)


func order_is_valid() -> bool:
	return (
		order >= Order.NONE
		and order <= Order.RETREAT
		and order_point.is_finite()
		and (not order_prioritize_keep or order == Order.ATTACK_MOVE)
		and order_facing.is_finite()
		and is_equal_approx(order_facing.length_squared(), 1.0)
		and (order_target_id > 0 if order == Order.ATTACK else order_target_id == -1)
	)


func planning_position(queued: bool) -> Vector2:
	if queued and not order_queue.is_empty():
		return order_queue.back().point
	if queued and order != Order.NONE:
		return order_point
	return anchor


## World position of the slot with [param index] in the current (possibly thinned) formation.
## Files and the left-to-right axis slot_position lays the ranks out with (SoldierBatch).
func slot_files() -> int:
	return _files


func slot_right() -> Vector2:
	return _right


func slot_position(index: int) -> Vector2:
	if wall_section >= 0 and index >= 0 and index < members.size():
		var position := members[index].rampart_slot
		if position.is_finite():
			return position
	var rank := index / _files
	var file := index % _files
	var lateral := (float(file) - float(_files - 1) * 0.5) * _spacing
	return anchor + _right * lateral - facing * (float(rank) * _spacing)


## Average distance of members to their slots: how scattered the formation is.
func cohesion_error() -> float:
	if members.is_empty():
		return 0.0
	var total := 0.0
	var active := 0
	for member in members:
		if not member.withdrawing:
			active += 1
			total += member.pos.distance_to(slot_position(member.slot_index))
	return total / float(maxi(1, active))


func anchor_velocity(tick_rate: int) -> Vector2:
	return (anchor - prev_anchor) * float(tick_rate)


## Only ranged squads actually installed on a wall get its extra firing reach.
func rampart_bonus() -> float:
	return rampart_reach if wall_section >= 0 and def.is_ranged() else 0.0


## Weapon reach including the ranged school and rampart height.
func attack_range() -> float:
	return def.attack_range + (drill.extra_reach if drill != null else 0) + rampart_bonus()
