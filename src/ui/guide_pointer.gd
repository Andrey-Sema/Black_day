class_name GuidePointer
extends RefCounted
## Where the tutorial's arrow and the hints' arrows point on screen: a button, a soldier, the
## gate, a machine. Built once a frame from the battle's drawing (BattleHud.update_guide).

const NONE := Vector2(-1, -1)
## Above a soldier's head.
const HEAD := Vector2(0.0, -24.0)
## Up from a tower's foot to its body.
const TOWER_TOP := Vector2(0.0, -40.0)

var _world: SimWorld
var _drawn: Dictionary[int, Vector2]
var _canvas: Transform2D


func _init(world: SimWorld, drawn: Dictionary[int, Vector2], canvas: Transform2D) -> void:
	_world = world
	_drawn = drawn
	_canvas = canvas


## The player's champion (alive), or null.
static func hero(world: SimWorld) -> SimUnit:
	for unit in world.units:
		if unit.team == 0 and unit.def.champion and unit.is_alive():
			return unit
	return null


## True when [param squad] is the player's and its champion is alive.
static func has_champion(squad: SimSquad) -> bool:
	if squad.team != 0:
		return false
	for unit in squad.members:
		if unit.def.champion and unit.is_alive():
			return true
	return false


## The player's first standing tower that fires into a sector (wall towers by site, then field
## towers), or null.
static func sector_tower(world: SimWorld) -> SiegeTower:
	if world.siege == null:
		return null
	var sites: Array = world.siege.towers.keys()
	sites.sort()
	for site: int in sites:
		var tower: SiegeTower = world.siege.towers[site]
		if tower.sector() and tower.hp > 0:
			return tower
	for tower in world.siege.works.towers:
		if tower.sector() and tower.hp > 0:
			return tower
	return null


## The point for the tutorial's current step ([param guide]) on [param hud].
func step(guide: Tutorial, hud: BattleHud) -> Vector2:
	var fact := guide.waiting_for()
	var button := ""
	match fact:
		"hired":
			button = "hire"
		"doctrines":
			button = "doctrines"
		"assault":
			button = "advance"
	if not button.is_empty():
		var shown: Button = hud.campaign_panel.action_buttons.get(button)
		if shown != null and shown.is_visible_in_tree():
			return shown.get_global_rect().get_center()
		return hud.bar.tab_center(&"army") if fact == "hired" else NONE
	var point := NONE
	match fact:
		"selected":
			var player := 1 if _world.attacker_controlled else 0
			for unit in _world.units:
				if unit.team == player and _drawn.has(unit.id):
					point = unit_point(unit)
					break
		"hero":
			point = unit_point(hero(_world))
		"tab":
			point = hud.bar.tab_center(StringName(str(guide.wanted())))
		"popup":
			var wall := _world.siege.fortress
			var gate := wall.segments[wall.gate_index]
			point = _canvas * BattleSpace.project(wall.center(gate), wall.height)
		"aimed":
			point = hud.tower_popup.aim_center()
			var tower := sector_tower(_world)
			if point.x < 0.0 and tower != null:
				var siege := _world.siege
				var foot := (
					FieldWorksArt.tower_foot(siege, tower)
					if tower.on_field()
					else MarchFortress.tower_foot(siege, tower.site)
				)
				point = _canvas * (foot + TOWER_TOP)
		"seen":
			var rect := hud.stats_panel.get_global_rect()
			point = Vector2(rect.position.x, rect.get_center().y)
		"formation":
			point = hud.panel.button_center(&"formation_line")
		"commands":
			if hud.side_menu.is_visible_in_tree():
				var menu := hud.side_menu.get_global_rect()
				point = Vector2(menu.position.x, menu.get_center().y)
	return point


## The point for the hint [param id] on screen (FirstSight): the hero, the ram, the tent.
func hint(id: String) -> Vector2:
	if id.is_empty() or _world == null:
		return NONE
	var thing := FirstSight.subject(_world, id)
	if thing is SimSquad:
		var members := (thing as SimSquad).members
		thing = members[0] if not members.is_empty() else null
	if thing is SimUnit:
		return unit_point(thing as SimUnit)
	if thing is SiegeMachine:
		return _canvas * (BattleSpace.project((thing as SiegeMachine).pos) - Vector2(0.0, 10.0))
	return NONE


## Above [param unit] as drawn (its simulated place if it is not drawn), or NONE.
func unit_point(unit: SimUnit) -> Vector2:
	if unit == null:
		return NONE
	if _drawn.has(unit.id):
		return _canvas * (_drawn[unit.id] + HEAD)
	return _canvas * (BattleSpace.project(unit.pos) + HEAD)
