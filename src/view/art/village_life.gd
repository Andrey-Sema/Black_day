class_name VillageLife
extends Node2D
## The villagers of the keep's village (0.20.0, CountrysideVillage) about their day: hoeing the
## gardens, working at the anvil, the oven, the vats and the sawhorse, drawing water at the
## well, haggling at the stall and the baker's window, chatting on the green, carrying
## sacks and firewood from cottage to cottage, praying at the chapel, and now and then one of
## them carrying the village's tax up the road to the keep. When the enemy comes everyone runs
## home and shuts the door: the street stays empty until the danger is over.
## Pure decoration: own dice, own clock; the battle scene only says how many are out and
## whether it is safe ([method show_folk]). Figures are TownsfolkArt's.

enum Chore { STROLL, GARDEN, WATER, TRADE, CHAT, CARRY, PRAY, TAX, HIDE, WORK }

## Most villagers out of doors at once, and the share of them out on an ordinary day.
const MAX_OUT: int = 20
const OUT_SHARE: float = 0.95
const WALK: float = 24.0
const RUN: float = 72.0
const STOP := Vector2(3.0, 9.0)
## Seconds between tax bearers going up to the keep.
const TAX_EVERY: float = 45.0
## An alley beside a cottage, from its foot: the way round it to the garden behind.
const ALLEY: float = -74.0
## A click in the village (poke): villagers out of doors this near come to see, and the
## nearest house's folk step out to join them (projected px, villagers).
const CURIOUS_RADIUS: float = 190.0
const CURIOUS_MOST: int = 5


## A villager: a walker with a home and an errand of the village's own.
class Villager:
	extends TownsfolkLayer.Walker
	var home: int = 0
	var doing: Chore = Chore.STROLL


var walkers: Array[Villager] = []
var _places: CountrysideVillage.Places
var _dice := RandomNumberGenerator.new()
var _wanted: int = 0
var _peaceful: bool = false
var _tax_clock: float = TAX_EVERY * 0.4
var _covers: Array[Rect2] = []


func _init() -> void:
	_dice.seed = 4021


## Takes the village laid out by CountrysideVillage (null: none).
func take(places: CountrysideVillage.Places) -> void:
	_places = places
	walkers.clear()
	_covers.clear()
	if places != null:
		for house in places.houses:
			_covers.append(CountrysideVillage.cover(house))
	queue_redraw()


## [param folk] villagers live in the village; in [param peaceful] times some are out and about,
## otherwise everyone runs indoors.
func show_folk(folk: int, peaceful: bool) -> void:
	_peaceful = peaceful
	var share := OUT_SHARE * (0.6 if _places != null and _places.plundered else 1.0)
	_wanted = clampi(roundi(folk * share), 0, MAX_OUT)


func _process(delta: float) -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_process(delta)
	DrawProbe.add(DrawProbe.Slot.VILLAGE, probe_at)


func _probe_process(delta: float) -> void:
	if _places == null or _places.homes.is_empty():
		return
	var step := minf(delta, 0.1)
	_populate()
	_tax_clock -= step
	if _tax_clock <= 0.0 and _peaceful:
		_tax_clock = TAX_EVERY * _dice.randf_range(0.8, 1.2)
		_send_tax()
	var left := false  # one pass, no closures: this runs every frame
	for walker in walkers:
		_advance(walker, step)
		left = left or walker.gone
	var before := walkers.size()
	if left:
		walkers = walkers.filter(func(walker: Villager) -> bool: return not walker.gone)
	if not walkers.is_empty() or before > 0:
		queue_redraw()


## Out of the doors one by one while it is safe; everyone home when it is not.
func _populate() -> void:
	var out := 0
	for walker in walkers:
		if walker.doing == Chore.HIDE:
			continue
		if not _peaceful or out >= _wanted:
			_hide(walker)
		else:
			out += 1
	if _peaceful and out < _wanted and _dice.randf() < 0.08:
		walkers.append(_born())


## A click at [param point] in peaceful times: the villagers nearby leave their chores and
## gather round it, and someone steps out of the nearest door. Returns whether anyone came.
func poke(point: Vector2) -> bool:
	if _places == null or _places.homes.is_empty() or not _peaceful:
		return false
	var came := 0
	for walker in walkers:
		if came >= CURIOUS_MOST or walker.doing in [Chore.HIDE, Chore.TAX]:
			continue
		if walker.pos.distance_to(point) <= CURIOUS_RADIUS:
			_gather(walker, point, came)
			came += 1
	var nearest := -1
	for i in _places.homes.size():
		var home := _places.homes[i]
		if (
			home.distance_to(point) <= CURIOUS_RADIUS
			and (nearest < 0 or home.distance_to(point) < _places.homes[nearest].distance_to(point))
		):
			nearest = i
	if nearest >= 0 and came < CURIOUS_MOST and walkers.size() < MAX_OUT + 2:
		var walker := _born()
		walker.home = nearest
		walker.pos = _places.homes[nearest]
		walkers.append(walker)
		_gather(walker, point, came)
		came += 1
	return came > 0


func _gather(walker: Villager, point: Vector2, place: int) -> void:
	var around := Vector2(cos(place * 1.9), sin(place * 1.9) * 0.4) * (18.0 + place * 4.0)
	walker.doing = Chore.CHAT
	walker.speed = WALK * 1.6
	walker.path = _route(walker.pos, point + around, _part(walker))
	walker.wait = _dice.randf_range(STOP.x, STOP.y)


func _born() -> Villager:
	var walker := Villager.new()
	walker.clothes = TownsfolkLayer.CLOTHES[_dice.randi() % TownsfolkLayer.CLOTHES.size()]
	walker.skin = TownsfolkLayer.SKIN[_dice.randi() % TownsfolkLayer.SKIN.size()]
	walker.hood = _dice.randf() < 0.45
	walker.variant = TownsfolkArt.pick(_dice, false)
	walker.home = _dice.randi() % _places.homes.size()
	walker.pos = _places.homes[walker.home] + Vector2(_dice.randf_range(-4.0, 4.0), 0.0)
	walker.wait = _dice.randf_range(0.3, 2.0)
	return walker


func _part(walker: Villager) -> int:
	return _places.home_parts[walker.home]


## Runs home and goes in.
func _hide(walker: Villager) -> void:
	walker.doing = Chore.HIDE
	walker.speed = RUN * _dice.randf_range(0.85, 1.1)
	walker.load = 0
	walker.wait = 0.0
	walker.path = _route(walker.pos, _places.homes[walker.home], _part(walker))


## Someone on the street not busy with anything takes the village's tax up to the keep.
func _send_tax() -> void:
	if _places.to_keep.is_empty():
		return
	for walker in walkers:
		var idle := walker.path.is_empty() and walker.doing != Chore.HIDE
		if idle and _part(walker) == 0:
			walker.doing = Chore.TAX
			walker.load = 1  # the purse
			walker.speed = WALK
			walker.path = _route(walker.pos, _places.to_keep[0], 0)
			walker.path.append_array(_places.to_keep)
			return


func _advance(walker: Villager, delta: float) -> void:
	walker.clock += delta
	if not walker.path.is_empty():
		var target := walker.path[0]
		var offset := target - walker.pos
		var stride := walker.speed * delta
		if absf(offset.x) > 0.5:
			walker.facing = signf(offset.x)
		walker.step += delta * walker.speed * 0.32
		if offset.length() <= stride:
			walker.pos = target
			walker.path.remove_at(0)
			if walker.path.is_empty():
				_arrive(walker)
		else:
			walker.pos += offset / offset.length() * stride
		return
	walker.wait -= delta
	if walker.wait <= 0.0:
		_next_errand(walker)


func _arrive(walker: Villager) -> void:
	var doing := walker.doing
	if doing == Chore.HIDE:
		walker.gone = true
		return
	walker.wait = _dice.randf_range(STOP.x, STOP.y)
	match doing:
		Chore.WATER:
			walker.load = 2
		Chore.TRADE:
			walker.load = 3 if _dice.randf() < 0.6 else 1
		Chore.CARRY:
			walker.load = 0
		Chore.TAX:
			walker.load = 0  # handed over at the keep: back home
			walker.doing = Chore.STROLL
			var back := _places.to_keep.duplicate()
			back.reverse()
			back.append_array(_route(back[back.size() - 1], _places.homes[walker.home], 0))
			walker.path = back
			walker.wait = 0.0


## What the villager does next, kept to its own part of the village.
func _next_errand(walker: Villager) -> void:
	var part := _part(walker)
	walker.speed = WALK * _dice.randf_range(0.85, 1.15)
	var roll := _dice.randf()
	var goal := walker.pos
	var doing := Chore.STROLL
	var gardens := _in_part(_places.gardens, _places.garden_parts, part)
	var on_street := part == 0
	var works := _in_part(_places.works, _places.work_parts, part)
	var shops := _places.shops.duplicate()
	if _places.stall.is_finite():
		shops.append(_places.stall)
	if roll < 0.26 and not gardens.is_empty():
		doing = Chore.GARDEN
		goal = gardens[_dice.randi() % gardens.size()] + Vector2(_dice.randf_range(-30, 30), 0)
	elif roll < 0.38 and not works.is_empty():
		doing = Chore.WORK
		goal = works[_dice.randi() % works.size()] + Vector2(_dice.randf_range(-3, 3), 0)
	elif roll < 0.46 and on_street and _places.well.is_finite():
		doing = Chore.WATER
		goal = _places.well
	elif roll < 0.55 and on_street and not shops.is_empty():
		doing = Chore.TRADE
		goal = shops[_dice.randi() % shops.size()]
		goal += Vector2(_dice.randf_range(-10.0, 10.0), _dice.randf_range(2, 6))
	elif roll < 0.6 and on_street and _places.chapel.is_finite():
		doing = Chore.PRAY
		goal = _places.chapel
	elif roll < 0.76:
		doing = Chore.CHAT
		goal = _meeting_point(walker, part)
	elif roll < 0.88:
		doing = Chore.CARRY
		walker.load = 1
		var homes := _in_part(_places.homes, _places.home_parts, part)
		goal = homes[_dice.randi() % homes.size()]
	else:
		var homes := _in_part(_places.homes, _places.home_parts, part)
		goal = homes[_dice.randi() % homes.size()] + Vector2(_dice.randf_range(-20, 20), 8.0)
	walker.doing = doing
	if doing not in [Chore.WATER, Chore.TRADE, Chore.CARRY]:
		walker.load = 0
	walker.path = _route(walker.pos, goal, part)


static func _in_part(
	points: PackedVector2Array, parts: PackedInt32Array, part: int
) -> PackedVector2Array:
	var found := PackedVector2Array()
	for i in points.size():
		if parts[i] == part:
			found.append(points[i])
	return found


## Beside another villager standing about, or on the green.
func _meeting_point(walker: Villager, part: int) -> Vector2:
	for other in walkers:
		if other == walker or not other.path.is_empty() or _part(other) != part:
			continue
		if other.doing in [Chore.HIDE, Chore.GARDEN, Chore.TAX]:
			continue
		return other.pos + Vector2(16.0 * (1.0 if _dice.randf() < 0.5 else -1.0), 2.0)
	if part == 0 and _places.green.is_finite():
		return _places.green + Vector2(_dice.randf_range(-16.0, 16.0), _dice.randf_range(-4, 4))
	var homes := _in_part(_places.homes, _places.home_parts, part)
	return homes[_dice.randi() % homes.size()] + Vector2(30.0, 14.0)


## The way from [param from] to [param to]: out to the road (or the hamlet's lane), round a
## cottage by its alley when the place is behind one, along the road, and in.
func _route(from: Vector2, to: Vector2, part: int) -> PackedVector2Array:
	var path := PackedVector2Array()
	var start_lane := _places.lane_at(part, from.x)
	var end_lane := _places.lane_at(part, to.x)
	var jitter := _dice.randf_range(-3.0, 3.0)
	if _behind(from, part):
		path.append(Vector2(from.x + ALLEY, from.y))
		path.append(Vector2(from.x + ALLEY, start_lane + jitter))
	elif absf(from.y - start_lane) > 6.0:
		path.append(Vector2(from.x, start_lane + jitter))
	# Along the road in short legs, so walkers follow its bends.
	var x := path[path.size() - 1].x if not path.is_empty() else from.x
	var goal_x := to.x + (ALLEY if _behind(to, part) else 0.0)
	var legs := int(absf(goal_x - x) / 90.0)
	for i in legs:
		var along := lerpf(x, goal_x, float(i + 1) / float(legs + 1))
		path.append(Vector2(along, _places.lane_at(part, along) + jitter))
	path.append(Vector2(goal_x, end_lane + jitter))
	if _behind(to, part):
		path.append(Vector2(goal_x, to.y))
	path.append(to)
	return path


## Whether [param point] is behind the cottage row (a garden), seen from the road.
func _behind(point: Vector2, part: int) -> bool:
	var lane := _places.lane_at(part, point.x)
	if part == 2:
		return point.y > lane + 70.0
	if part == 1:
		return point.y < lane - 80.0
	return point.y < lane - 90.0 or point.y > lane + 50.0  # the south row's doors face away


func _draw() -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.VILLAGE, probe_at)


func _probe_draw() -> void:
	if _places == null or walkers.is_empty():
		return
	# A figure behind a cottage is drawn first, then the cottage over it again.
	var order: Array = []
	order.append_array(walkers)
	for i in _covers.size():
		var house := _places.houses[i]
		for walker in walkers:
			var figure := Rect2(walker.pos - Vector2(6.0, 34.0), Vector2(12.0, 34.0))
			if walker.pos.y < house.foot.y and _covers[i].intersects(figure):
				order.append(house)
				break
	order.sort_custom(func(a: Variant, b: Variant) -> bool: return _depth(a) < _depth(b))
	for thing: Variant in order:
		if thing is CountrysideLayout.Item:
			var house: CountrysideLayout.Item = thing
			var kit := EnvironmentKit.sheet(house.sheet)
			if kit != null:
				EnvironmentKit.stamp(self, kit, house.cell, house.foot, house.size, house.tint)
		else:
			var walker: Villager = thing
			TownsfolkArt.figure(self, walker.pos, walker.facing, walker.step, _pose(walker), walker)


static func _depth(thing: Variant) -> float:
	if thing is CountrysideLayout.Item:
		return (thing as CountrysideLayout.Item).foot.y
	return (thing as Villager).pos.y


func _pose(walker: Villager) -> int:
	if not walker.path.is_empty():
		return TownsfolkArt.Pose.RUN if walker.speed > WALK * 1.6 else TownsfolkArt.Pose.WALK
	match walker.doing:
		Chore.GARDEN, Chore.WORK:
			return TownsfolkArt.Pose.WORK
		Chore.TRADE, Chore.CHAT:
			return TownsfolkArt.Pose.TALK
		Chore.PRAY:
			return TownsfolkArt.Pose.PRAY
	return TownsfolkArt.Pose.STAND
