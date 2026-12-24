class_name SoldierViews
extends RefCounted
## Soldiers seen from the front and the back (docs/art/SOLDIER_VIEWS_TRIAL.md). A soldier who
## faces mostly up or down the field is drawn from his type's front or back view, when its art
## exists; otherwise, and for poses those views do not have (death, gallop, in the first ones
## also hit), from the side.
## View code only: it reads the world and never feeds the simulation.
##
## The views are extra rows of the type's atlas (ArmySpriteCatalog.render_texture), so one
## batch still draws all soldiers of a type in depth order. Both backends (GDScript and C++)
## select side frames as before; style() then moves the chosen soldiers to their view's rows
## and turns mirroring off. The only thing drawn between two regroups is the climb: see
## climb_row (GDScript glide) and climb_records (the C++ glide's buffers).

enum View { SIDE, FRONT, BACK }

## wanted(): no preference, keep the current view.
const KEEP: int = -1
## A side-drawn soldier wants the front or back when |y| / |x| of his heading reaches this
## (about 53 degrees from the horizontal)...
const ENTER_SLOPE: float = 1.33
## ...and one drawn so goes on until it falls below this (about 37 degrees): no flicker at
## the border.
const LEAVE_SLOPE: float = 0.75
## Ticks in a row a soldier must want another view before he turns, as for the side he faces.
const TURN_TICKS: int = SoldierFacing.TURN_TICKS
## The climbing row of a view atlas; rows 0-4 are SliceRig.Pose.IDLE to RELOAD.
const CLIMB_ROW: int = 5
## Its hit row, where it has one (Batch.view_hits).
const HIT_ROW: int = 6

## Packed state per soldier (see next()): this tick's and the last tick's, visible ones only.
var _state: Dictionary[int, int] = {}
var _before: Dictionary[int, int] = {}
var _world: SimWorld
var _tick: int = -1


## Where [param unit] looks on the field: at the foe he strikes or shoots, the way he walks,
## else his squad's front (the order SoldierFacing.wanted goes by).
static func heading(world: SimWorld, unit: SimUnit, squad: SimSquad) -> Vector2:
	if unit.state == SimUnit.State.ATTACKING and unit.target_id >= 0:
		var target := world.get_unit(unit.target_id)
		if target != null:
			var gap := target.pos - unit.pos
			if gap.length() > SoldierFacing.TARGET_DEADZONE:
				return gap
	if unit.velocity.length() > unit.def.speed * SoldierFacing.WALK_SHARE:
		return unit.velocity
	return squad.facing if squad != null else Vector2.ZERO


## The View a soldier drawn as [param current] wants when heading [param toward] (KEEP: none).
## +y is down the screen, toward the camera: the front.
static func wanted(toward: Vector2, current: int) -> int:
	if toward == Vector2.ZERO:
		return KEEP
	var vertical := View.FRONT if toward.y > 0.0 else View.BACK
	var slope := LEAVE_SLOPE if current == vertical else ENTER_SLOPE
	return vertical if absf(toward.y) >= absf(toward.x) * slope else View.SIDE


## The packed state of a soldier seen for the first time.
static func start(wanted_view: int) -> int:
	return maxi(wanted_view, View.SIDE)


## The packed state after a tick in which the soldier wanted [param wanted_view]: the drawn
## view, the other view he has wanted (bits 2-3) and for how many ticks (from bit 4), with no
## tick wanting his own view between them (KEEP keeps the count).
static func next(state: int, wanted_view: int) -> int:
	var drawn := view_of(state)
	if wanted_view == KEEP:
		return state
	if wanted_view == drawn:
		return drawn
	var count := (state >> 4) + 1 if (state >> 2) & 3 == wanted_view else 1
	if count >= TURN_TICKS:
		return wanted_view
	return drawn | (wanted_view << 2) | (count << 4)


static func view_of(state: int) -> int:
	return state & 3


## After a regroup: gives the soldiers of types with view art their view's frames, unmirrored.
## Batches without it are not touched.
func style(world: SimWorld, batches: Array[SoldierArt.Batch]) -> void:
	for batch: SoldierArt.Batch in batches:
		if batch.view_rows == ArmySpriteCatalog.NO_VIEWS:
			continue
		_turn_to(world)
		var count := batch.ids.size()
		batch.views.resize(count)
		for i in count:
			var view := _view(world, batch.units[i])
			var frame := batch.frames[i]
			var tile := roundi(frame.r * 255.0)
			var pose := tile / SliceRig.FRAMES
			var alternate := pose == batch.attack2_row
			if alternate:
				pose = SliceRig.Pose.ATTACK
			# A view the type lacks, or a pose no view has: the side view as selected.
			if view != View.SIDE:
				if pose == SliceRig.Pose.HIT and batch.view_hits[view - 1] > 0:
					pose = HIT_ROW
				elif batch.view_rows[view - 1] < 0 or pose > SliceRig.Pose.RELOAD:
					view = View.SIDE
			batch.views[i] = view
			if view == View.SIDE:
				continue
			var row := batch.view_rows[view - 1] + pose
			if alternate and batch.view_attack2[view - 1] >= 0:
				row = batch.view_attack2[view - 1]
			frame.r = float(row * SliceRig.FRAMES + tile % SliceRig.FRAMES) / 255.0
			batch.frames[i] = frame
			batch.facings[i] = 1.0


## The atlas row soldier [param i] of [param batch] climbs a ladder with.
static func climb_row(batch: SoldierArt.Batch, i: int) -> int:
	if i >= batch.views.size() or batch.views[i] == View.SIDE:
		return SliceRig.Pose.WALK
	return batch.view_rows[batch.views[i] - 1] + CLIMB_ROW


## The C++ glide draws every climber with the side walk frames. A soldier in a front or back
## view has such a frame only for that reason, so his record moves on to the climb row. True
## when [param batch]'s buffer changed and needs an upload.
static func climb_records(batch: SoldierArt.Batch, tick: int) -> bool:
	var changed := false
	var placed := mini(batch.count - batch.body_count, batch.views.size())
	var walk := SliceRig.Pose.WALK * SliceRig.FRAMES
	for i in placed:
		if batch.views[i] == View.SIDE:
			continue
		# Custom data red: the frame tile (SoldierArt._place).
		var at := (batch.body_count + i) * SoldierArt.STRIDE + 8
		var tile := roundi(batch.buffer[at] * 255.0)
		if tile < walk or tile >= walk + SliceRig.FRAMES:
			continue
		var step := (tick / 2) % SliceRig.FRAMES
		batch.buffer[at] = float(climb_row(batch, i) * SliceRig.FRAMES + step) / 255.0
		changed = true
	return changed


## Once per tick: last tick's states become the ones to turn from.
func _turn_to(world: SimWorld) -> void:
	if world == _world and world.tick == _tick:
		return
	var spare := _before
	_before = _state
	_state = spare
	_state.clear()
	if world != _world:
		_before.clear()
	_world = world
	_tick = world.tick


func _view(world: SimWorld, unit: SimUnit) -> int:
	var state: int = _state.get(unit.id, KEEP)
	if state == KEEP:
		var previous: int = _before.get(unit.id, KEEP)
		var toward := heading(world, unit, world.get_squad(unit.squad_id))
		if previous == KEEP:
			state = start(wanted(toward, View.SIDE))
		else:
			state = next(previous, wanted(toward, view_of(previous)))
		_state[unit.id] = state
	return view_of(state)
