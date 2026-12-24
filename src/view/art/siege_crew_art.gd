class_name SiegeCrewArt
extends RefCounted
## The men of a siege engine: rondashiers without sword and buckler (docs/art/SIEGE_ENGINES.md).
## They push at the bar behind it on the march; at work each follows a part tied to the
## engine's own reload: wind the winch, bring the stone, sponge and ram the bore, touch it off.

enum Act { PUSH, CRANK, HAUL, CARRY, MATCH, RAM, WALK, STAND }

const SCALE: float = 0.47
## The bar the crew pushes stands this far behind the middle of its engine (field px;
## push_bar in tools/art/bake_siege_engines.py).
const BARS: Dictionary[StringName, float] = {
	&"ram": 52.0,
	&"ogre_ram": 63.0,
	&"catapult": 48.0,
	&"trebuchet": 53.0,
	&"ballista": 44.0,
	&"bombard": 53.0,
	&"siege_tower": 35.0,
	&"great_tower": 47.0,
}
## How far behind the bar a man stands to have his hands on it, by view.
const REACH: Array[float] = [18.0, 4.0, 7.0]
## Field px a man walks from one picture to the next.
const STRIDE: float = 5.0
const SHADOW := Color(0.09, 0.1, 0.07, 0.3)
## A man's part: from this share of the reload on he does [Act] at a place (field px behind
## the bar, to the side), facing ahead (1) or back (-1). Walking and carrying bring him to the
## place of the next line. The last line runs on into the first.
const PARTS: Dictionary[StringName, Array] = {
	&"lob":
	[
		[[0.0, Act.STAND, -12, 24, 1], [0.1, Act.CRANK, -12, 24, 1], [0.8, Act.HAUL, -4, 24, 1]],
		[
			[0.0, Act.STAND, -12, -24, 1],
			[0.1, Act.CRANK, -12, -24, 1],
			[0.8, Act.STAND, -12, -24, 1]
		],
		[
			[0.0, Act.WALK, 26, 8, -1],
			[0.18, Act.STAND, 48, 14, -1],
			[0.36, Act.CARRY, 48, 14, 1],
			[0.62, Act.STAND, 10, 4, 1],
			[0.78, Act.WALK, 10, 4, -1],
			[0.92, Act.STAND, 26, 8, 1]
		],
	],
	&"bolt":
	[
		[[0.0, Act.STAND, 6, 13, 1], [0.08, Act.CRANK, 6, 13, 1], [0.74, Act.STAND, 6, 13, 1]],
		[[0.0, Act.STAND, 6, -13, 1], [0.08, Act.CRANK, 6, -13, 1], [0.74, Act.STAND, 6, -13, 1]],
	],
	&"ball":
	[
		[[0.0, Act.STAND, -12, 24, 1], [0.84, Act.MATCH, -12, 24, 1]],
		[
			[0.0, Act.STAND, 4, -24, 1],
			[0.06, Act.WALK, 4, -24, 1],
			[0.24, Act.RAM, -137, -4, -1],
			[0.7, Act.WALK, -137, -4, -1],
			[0.88, Act.STAND, 4, -24, 1]
		],
		[
			[0.0, Act.WALK, 8, 22, -1],
			[0.12, Act.STAND, 34, 24, -1],
			[0.2, Act.CARRY, 34, 24, 1],
			[0.44, Act.STAND, -118, 20, 1],
			[0.5, Act.WALK, -118, 20, -1],
			[0.7, Act.STAND, 8, 22, 1]
		],
	],
}

## The attackers' cloth, as the soldiers wear it.
static var cloth := Heraldry.CLOTH[1]
static var _sheets: Dictionary[String, Texture2D] = {}


## One man as drawn: his picture and where he stands, from the ground point of his engine.
class Man:
	extends RefCounted

	var act := Act.STAND
	var frame: int = 0
	var at := Vector2.ZERO  ## projected
	var view := SiegeEngineArt.View.SIDE
	var mirrored: bool = false
	var far: bool = false  ## behind the engine on the screen


## The attackers' colour, told by SoldierArt with their palette; returns it.
static func dyed(color: Color) -> Color:
	cloth = color
	return color


## Everyone who serves [param machine] at [param tick].
static func men(
	machine: SiegeMachine, tick: int, view: SiegeEngineArt.View, bearing: float
) -> Array[Man]:
	var crew: Array[Man] = []
	if machine.state == SiegeMachine.State.ACCESS:
		return crew  # they are on their way up
	var bar: float = BARS.get(machine.profile.id, 48.0)
	var mode := machine.profile.mode
	var hold := bar + REACH[view]
	if machine.state != SiegeMachine.State.WORK or not PARTS.has(mode):
		var working := machine.state == SiegeMachine.State.WORK
		var act := Act.HAUL if working and mode == &"ram" else Act.PUSH
		for i in 2:
			var step := 0
			if act == Act.HAUL:
				# The log goes back as they haul on its ropes and forward as they let go.
				var back := MarchFortress.ram_shift(machine, tick) / SiegeEngineArt.RAM_BACK
				step = roundi(3.0 * clampf(back, 0.0, 1.0))
			elif not working:
				step = _stride(machine.pos, view, bearing) + i * 3
			crew.append(_man(act, step, Vector2(hold, 9.0 - 18.0 * i), 1, view, bearing))
		if mode in [&"lob", &"ball"]:
			var step := _stride(machine.pos, view, bearing) + 1
			crew.append(_man(Act.CARRY, step, Vector2(hold + 30.0, 4.0), 1, view, bearing))
		return crew
	var phase := 1.0 - clampf(float(machine.ready_at - tick) / machine.profile.period, 0.0, 1.0)
	for i in (PARTS[mode] as Array).size():
		crew.append(_part(PARTS[mode][i] as Array, phase, bar, tick + i * 7, view, bearing))
	return crew


static func _part(
	lines: Array, phase: float, bar: float, tick: int, view: SiegeEngineArt.View, bearing: float
) -> Man:
	var now := 0
	for i in lines.size():
		if phase >= (lines[i] as Array)[0]:
			now = i
	var line := lines[now] as Array
	var act: Act = line[1]
	var post := Vector2(line[2] as float, line[3] as float)
	var frame := tick / 3
	if act in [Act.WALK, Act.CARRY]:
		var next := lines[(now + 1) % lines.size()] as Array
		var until: float = next[0] if now + 1 < lines.size() else 1.0
		var goal := Vector2(next[2] as float, next[3] as float)
		var share := clampf(inverse_lerp(line[0] as float, until, phase), 0.0, 1.0)
		frame = floori(post.distance_to(goal) * share / STRIDE)
		post = post.lerp(goal, share)
	elif act == Act.MATCH:
		frame = roundi(3.0 * inverse_lerp(line[0] as float, 1.0, phase))
	elif act == Act.STAND:
		frame = tick / 8
	return _man(act, frame, Vector2(bar + post.x, post.y), line[4] as int, view, bearing)


static func _man(
	act: Act, frame: int, post: Vector2, faces: int, view: SiegeEngineArt.View, bearing: float
) -> Man:
	var man := Man.new()
	man.act = act
	man.frame = posmod(frame, SliceRig.FRAMES)
	man.at = BattleSpace.project(SiegeEngineArt.turned(Vector2(-post.x, post.y), view, bearing))
	man.view = view
	man.far = man.at.y < 0.0
	if view == SiegeEngineArt.View.SIDE:
		man.mirrored = bearing * faces > 0.0  # the sheet looks right, a western engine left
	elif faces < 0:
		man.view = (
			SiegeEngineArt.View.BACK
			if view == SiegeEngineArt.View.FRONT
			else SiegeEngineArt.View.FRONT
		)
	return man


## The picture of the stride follows the ground covered: a halted engine's crew stands still.
static func _stride(at: Vector2, view: SiegeEngineArt.View, bearing: float) -> int:
	return floori(at.dot(SiegeEngineArt.turned(Vector2.RIGHT, view, bearing)) / STRIDE)


## Those of [param crew] who stand on the [param far] side of their engine, or the others.
static func paint(canvas: Node2D, crew: Array[Man], foot: Vector2, far: bool) -> void:
	var box := ArmySpriteCatalog.CELL
	for man in crew:
		if man.far != far:
			continue
		var at := foot + man.at
		canvas.draw_set_transform(at, 0.0, Vector2(1.0, 0.4))
		canvas.draw_circle(Vector2.ZERO, 9.0, SHADOW)
		var side := -SCALE if man.mirrored else SCALE
		canvas.draw_set_transform(at, 0.0, Vector2(side, SCALE))
		var area := Rect2(-ArmySpriteCatalog.FOOT, box)
		var atlas := sheet(man.view)
		for layer in 2:
			var row := man.act + layer * Act.size()
			canvas.draw_texture_rect_region(
				atlas,
				area,
				Rect2(Vector2(man.frame, row) * box, box),
				cloth if layer == 1 else Color.WHITE
			)
	canvas.draw_set_transform(Vector2.ZERO)


static func sheet(view: SiegeEngineArt.View) -> Texture2D:
	var path := SiegeEngineArt.ROOT + "crew_%s.png" % SiegeEngineArt.NAMES[view]
	if not _sheets.has(path):
		_sheets[path] = load(path) as Texture2D
	return _sheets[path]
