class_name SiegeEngineArt
extends RefCounted
## Siege engines from the side, the front and the back (tools/art/bake_siege_engines.py,
## docs/art/SIEGE_ENGINES.md). An engine turns to the wall it goes for: the western and the
## eastern one are seen from the side, the northern from behind it (front), the southern from
## the back. A sheet holds the rolling wheels, then the strike or the shot, then, for the
## throwers, the empty arm coming back.

enum View { SIDE, FRONT, BACK }

const ROOT := "res://assets/art/fortress/engines/"
const LADDER := preload(ROOT + "ladder.png")
const NAMES: Array[String] = ["side", "front", "back"]
const DENSITY: float = 2.5  ## sheet px per game px
const ROWS: int = 2
const ROLL: int = 4
const SWING: int = 8
const SPARE: int = 4
## A cell of the side view and one of the front and back views: width, height and how far the
## ground point under the engine stands above the bottom edge (game px).
const CELLS: Dictionary[StringName, Array] = {
	&"ram": [Vector3(166, 100, 32), Vector3(84, 126, 48)],
	&"ogre_ram": [Vector3(210, 126, 40), Vector3(108, 154, 60)],
	&"catapult": [Vector3(128, 108, 32), Vector3(84, 126, 40)],
	&"trebuchet": [Vector3(164, 146, 34), Vector3(92, 158, 44)],
	&"ballista": [Vector3(116, 92, 30), Vector3(100, 100, 36)],
	&"bombard": [Vector3(128, 86, 32), Vector3(84, 118, 42)],
	&"siege_tower": [Vector3(120, 148, 32), Vector3(90, 156, 38)],
	&"great_tower": [Vector3(160, 196, 42), Vector3(120, 206, 50)],
	&"wreck": [Vector3(150, 100, 32), Vector3(84, 126, 48)],
}
## Field px an engine rolls from one picture of its wheels to the next (they repeat after an
## eighth of a turn), by the radius of its wheels.
const WHEELS: Dictionary[StringName, float] = {
	&"trebuchet": 7.5, &"ballista": 9.5, &"bombard": 14.0, &"catapult": 9.0, &"great_tower": 14.0
}
## Where a missile leaves its engine: field px ahead of its middle, height.
const MUZZLES: Dictionary[StringName, Vector2] = {
	&"catapult": Vector2(33, 56),
	&"trebuchet": Vector2(18, 118),
	&"ballista": Vector2(31, 36),
	&"bombard": Vector2(49, 32),
}
const WORN := Color("b2a18d")
const RECOIL_TICKS: float = 14.0
## The ram's log goes back by 12 px and forward by 17 (MarchFortress.ram_shift).
const RAM_BACK: float = 12.0
const RAM_SWING: float = 29.0
const ARM_LOW: float = -0.22
const ARM_HIGH: float = -2.19

## Militia who push an engine and serve it: field px behind its middle and to its side.
const CREW: Array[Vector2] = [Vector2(47, -9), Vector2(50, 8), Vector2(58, 0)]
const CREW_SCALE: float = 0.47
const CREW_LEAN: float = 0.32
const CREW_ROOT := "res://assets/art/units/army/"

static var _sheets: Dictionary[String, Texture2D] = {}


## How an engine that works towards [param section] is seen, and whether mirrored: -1 for
## one that goes east.
static func view_of(wall: SiegeFortress, section: SiegeSegment) -> View:
	if section == null:
		return View.SIDE
	return view_facing(-wall.outward(section))


static func view_facing(ahead: Vector2) -> View:
	if absf(ahead.y) <= absf(ahead.x):
		return View.SIDE
	return View.FRONT if ahead.y > 0.0 else View.BACK


## Drawn over its ground point [param foot]; behind it stands or walks its crew.
static func paint(
	canvas: Node2D,
	machine: SiegeMachine,
	foot: Vector2,
	tick: int,
	view := View.SIDE,
	bearing := 1.0
) -> void:
	var kind := machine.profile.id
	if not CELLS.has(kind):
		kind = &"ram" if machine.profile.mode == &"ram" else &"catapult"
	if not machine.active():
		_cell(canvas, &"wreck", view, 0, foot, Color("a39a90"), bearing)
		return
	var tint := WORN if machine.hp * 2 < machine.max_hp else Color.WHITE
	# A crew stands behind its engine: above it on the screen when it comes down the field.
	if view == View.FRONT:
		_crew(canvas, machine, foot, tick, view, bearing)
	_cell(canvas, kind, view, frame(machine, tick), foot, tint, bearing)
	if view != View.FRONT:
		_crew(canvas, machine, foot, tick, view, bearing)


## The cell of [param machine]'s sheet at [param tick].
static func frame(machine: SiegeMachine, tick: int) -> int:
	if machine.state == SiegeMachine.State.ACCESS:
		return ROLL + SWING - 1
	if machine.state != SiegeMachine.State.WORK:
		var step := WHEELS.get(machine.profile.id, 10.0) as float * PI / 4.0 / ROLL
		return posmod(floori((machine.pos.x + machine.pos.y) / step), ROLL)
	return ROLL + _strike(machine, tick)


static func _strike(machine: SiegeMachine, tick: int) -> int:
	var phase := 1.0 - clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	var age := work_age(machine, tick)
	match machine.profile.mode:
		&"ram":
			var shift := MarchFortress.ram_shift(machine, tick)
			return _pose((RAM_BACK - shift) / RAM_SWING)
		&"lob":
			var up := (arm_angle(machine, tick) - ARM_LOW) / (ARM_HIGH - ARM_LOW)
			if age == 0:
				return SWING - 1
			if age > 0 and phase < 0.6:
				return SWING + clampi(roundi((1.0 - up) * SPARE), 0, SPARE - 1)
			return mini(_pose(up), SWING - 2)
		&"bolt":
			# Loosed, wound back over the first part of the reload, then it lies ready.
			return SWING - 1 if age == 0 else roundi(6.0 * smoothstep(0.08, 0.72, phase))
		&"ball":
			return 0 if age < 0 or age >= RECOIL_TICKS else 1 + int(age * 7 / RECOIL_TICKS)
		&"access":
			return _pose(smoothstep(0.3, 1.0, phase))
	return 0


static func _pose(share: float) -> int:
	return clampi(roundi(share * (SWING - 1)), 0, SWING - 1)


static func sheet(kind: StringName, view: View) -> Texture2D:
	var path := ROOT + "%s_%s.png" % [kind, NAMES[view]]
	if not _sheets.has(path):
		_sheets[path] = load(path) as Texture2D
	return _sheets[path]


static func cell(kind: StringName, view: View) -> Vector3:
	return CELLS[kind][mini(view, 1)]


static func _cell(
	canvas: Node2D,
	kind: StringName,
	view: View,
	index: int,
	foot: Vector2,
	tint: Color,
	bearing: float
) -> void:
	var texture := sheet(kind, view)
	var box := cell(kind, view)
	var size := Vector2(box.x, box.y)
	var columns := maxi(1, roundi(texture.get_width() / (size.x * DENSITY)))
	var at := Vector2(index % columns, index / columns)
	var mirrored := view == View.SIDE and bearing < 0.0
	canvas.draw_set_transform(foot, 0.0, Vector2(-1.0 if mirrored else 1.0, 1.0))
	canvas.draw_texture_rect_region(
		texture,
		Rect2(-size * Vector2(0.5, 1.0) + Vector2(0.0, box.z), size),
		Rect2(at * size * DENSITY, size * DENSITY),
		tint
	)
	canvas.draw_set_transform(Vector2.ZERO)


## The men behind it: they lean into the frame on the march and stand by while it works.
static func _crew(
	canvas: Node2D, machine: SiegeMachine, foot: Vector2, tick: int, view: View, bearing: float
) -> void:
	if machine.state == SiegeMachine.State.ACCESS:
		return  # they are on their way up
	var walking := machine.state == SiegeMachine.State.APPROACH
	var pose: int = SliceRig.Pose.WALK if walking else SliceRig.Pose.READY
	var box := ArmySpriteCatalog.CELL
	var atlas := crew_atlas(view)
	var hands := 2 if machine.profile.mode in [&"ram", &"access"] else 3
	for i in hands:
		var step := ((tick + machine.id * 5) / 3 + i * 3) % SliceRig.FRAMES if walking else 0
		var post := CREW[i]
		if view != View.SIDE:
			post.x *= 0.9
		var at := foot + BattleSpace.project(_turned(-post, view, bearing))
		var lean := CREW_LEAN if walking else CREW_LEAN * 0.4
		var side := -CREW_SCALE * bearing if view == View.SIDE else CREW_SCALE
		canvas.draw_set_transform(
			at, -lean * bearing if view == View.SIDE else 0.0, Vector2(side, CREW_SCALE)
		)
		canvas.draw_texture_rect_region(
			atlas, Rect2(-ArmySpriteCatalog.FOOT, box), Rect2(Vector2(step, pose) * box, box)
		)
	canvas.draw_set_transform(Vector2.ZERO)


static func crew_atlas(view: View) -> Texture2D:
	var path := CREW_ROOT + "unit_militia_atlas.png"
	if view != View.SIDE:
		path = CREW_ROOT + "views/unit_militia_%s_atlas.png" % NAMES[view]
	if not _sheets.has(path):
		_sheets[path] = load(path) as Texture2D
	return _sheets[path]


## [param local] (ahead, to its side) of an engine seen in [param view], in field px.
static func _turned(local: Vector2, view: View, bearing: float) -> Vector2:
	match view:
		View.FRONT:
			return Vector2(local.y, local.x)
		View.BACK:
			return Vector2(local.y, -local.x)
	return Vector2(-local.x * bearing, local.y)


## Where the shot of an engine of [param kind] that stands on the ground point leaves it.
static func muzzle(kind: StringName, view: View, bearing: float) -> Vector2:
	var out: Vector2 = MUZZLES.get(kind, Vector2.ZERO)
	return BattleSpace.project(_turned(Vector2(out.x, 0.0), view, bearing), out.y)


## How far [param machine] stands off [param gate], on whichever side of the castle it is.
static func off_wall(wall: SiegeFortress, gate: SiegeSegment, machine: SiegeMachine) -> float:
	return absf((machine.pos - wall.center(gate)).dot(wall.outward(gate)))


static func label_lift(machine: SiegeMachine) -> float:
	match machine.profile.mode:
		&"lob":
			return 92.0 if machine.profile.id == &"trebuchet" else 60.0
		&"access":
			return 0.0 if machine.profile.id == &"ladder" else 108.0
		&"ball", &"bolt", &"ram":
			return 42.0
	return 0.0


static func work_age(machine: SiegeMachine, tick: int) -> int:
	if machine.state != SiegeMachine.State.WORK or machine.shots == 0:
		return -1
	return tick - (machine.ready_at - machine.profile.period)


static func arm_angle(machine: SiegeMachine, tick: int) -> float:
	if machine.state != SiegeMachine.State.WORK:
		return -0.50
	var age := work_age(machine, tick)
	if age >= 0 and age < 11:
		return lerpf(ARM_HIGH, -0.50, smoothstep(0.0, 11.0, float(age)))
	var phase := 1.0 - clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	var load := lerpf(-0.50, ARM_LOW, smoothstep(0.22, 0.80, phase))
	return lerpf(load, ARM_HIGH, smoothstep(0.88, 1.0, phase))


## A ladder on its crew's shoulders, or leaning on the wall.
static func ladder(
	canvas: Node2D,
	wall: SiegeFortress,
	machine: SiegeMachine,
	section: SiegeSegment,
	point: Vector2,
	bearing: float
) -> void:
	var top := point + Vector2(-20.0 * bearing, -17.0)
	var active := machine.state == SiegeMachine.State.ACCESS
	if machine.carried():
		# Shouldered by its crew: level, at shoulder height, from the front rank backwards.
		point += Vector2(-22.0 * bearing, -30.0)
		top = point + Vector2(66.0 * bearing, -6.0)
	elif active and section != null:
		top = BattleSpace.project(wall.center(section), wall.height)
	var direction := top - point
	var width := 12.0
	canvas.draw_set_transform(point, direction.angle() + PI * 0.5)
	canvas.draw_texture_rect(
		LADDER, Rect2(-width * 0.5, -direction.length(), width, direction.length()), false
	)
	canvas.draw_set_transform(Vector2.ZERO)
