class_name StoryFieldCamp
extends RefCounted
## Player logistics for a single expedition day. The effects are local and the purse is
## shared with recruitment and siege engines. These works never become enemy or keep works.

const BUILDINGS: Array[StringName] = [&"barracks", &"infirmary", &"workshop", &"warehouse"]
const SIZE := Vector2(96.0, 84.0)
const TITLES := {
	&"barracks": "Barracks",
	&"infirmary": "Infirmary",
	&"workshop": "Workshop",
	&"warehouse": "Powder depot",
}

var offers: Dictionary[StringName, int] = {}
var entries: Dictionary[StringName, SiegeMachine] = {}
var inherited: Array[StringName] = []
var spent: int
var powder_left: int
var _near: Array[SimUnit] = []


func _init(db: GameDB, enabled: bool) -> void:
	if not enabled:
		return
	var prices := db.rules.economy.building_cost
	for kind in BUILDINGS:
		var catalog_key := "smithy" if kind == &"workshop" else String(kind)
		offers[kind] = prices[catalog_key]


static func title(kind: StringName) -> String:
	return str(TITLES.get(kind, ""))


static func zone(world: SimWorld) -> Rect2:
	return StoryAssault.camp_area(world.siege.fortress)


static func footprint(point: Vector2) -> Rect2:
	return Rect2(point - SIZE * 0.5, SIZE)


func blocker(world: SimWorld, kind: StringName, point: Vector2) -> String:
	if not offers.has(kind):
		return "Unknown camp building."
	if entries.has(kind):
		return "This camp building was already bought today."
	if offers[kind] > world.assault_player.gold_left():
		return "Not enough gold for this camp building."
	if not point.is_finite() or not zone(world).encloses(footprint(point)):
		return "Build inside your expedition camp."
	return "The site is occupied." if not _clear(world, point) else ""


func _clear(world: SimWorld, point: Vector2) -> bool:
	var area := footprint(point).grow(FieldWorks.DETOUR_MARGIN)
	for machine in world.siege.machines:
		if machine.active() and area.intersects(footprint(machine.pos)):
			return false
	# Query locally; members of big squads can span several grid cells.
	_near.clear()
	world.grid.query_radius(point, area.size.length() * 0.5 + world.max_body_radius, _near)
	for unit in _near:
		if unit.is_alive() and unit.z == 0.0 and area.grow(unit.def.radius).has_point(unit.pos):
			return false
	return true


func build(world: SimWorld, kind: StringName, point: Vector2) -> void:
	place_prepaid(world, kind, point)
	var price: int = offers[kind]
	spent += price
	world.assault_player.spent += price
	world.siege.message("Camp built: %s", [title(kind)])


## Places a paid morning site at tick zero, without affecting the battle's ledger.
func place_prepaid(world: SimWorld, kind: StringName, point: Vector2) -> void:
	var wall := world.siege.fortress
	var work := world.siege.add_machine(&"camp_works", wall.section_at(point.y).index, point)
	work.expedition_work = kind
	work.max_hp = world.db.rules.camp.building_hp
	work.hp = work.max_hp
	entries[kind] = work
	if kind == &"warehouse":
		powder_left = world.db.rules.economy.powder_shipment


func at(kind: StringName) -> Vector2:
	var work: SiegeMachine = entries.get(kind)
	return work.pos if work != null and work.active() else Vector2.INF


## Nonblocking support works: the muster search never spawns a new squad inside one.
func covers(point: Vector2, radius: float) -> bool:
	for work: SiegeMachine in entries.values():
		if work.active() and footprint(work.pos).grow(radius).has_point(point):
			return true
	return false


func update(world: SimWorld) -> void:
	if entries.is_empty():
		return
	var rules := world.db.rules.camp
	if world.tick % rules.infirmary_ticks != 0:
		return
	var reach_sq := float(rules.field_support_radius) ** 2
	var clinic := at(&"infirmary")
	if clinic.is_finite():
		_near.clear()
		world.grid.query_radius(clinic, float(rules.field_support_radius), _near)
		for unit in _near:
			if (
				unit.team == 1
				and unit.is_alive()
				and unit.z == 0.0
				and unit.engaged_ticks == 0
				and clinic.distance_squared_to(unit.pos) <= reach_sq
			):
				unit.hp = mini(unit.max_hp, unit.hp + rules.field_heal)
	var workshop := at(&"workshop")
	if workshop.is_finite():
		for engine in world.siege.machines:
			if (
				engine.active()
				and engine.profile.mode != &"camp"
				and engine.state != SiegeMachine.State.ACCESS
				and not engine.player_ordered
				and workshop.distance_squared_to(engine.pos) <= reach_sq
			):
				engine.hp = mini(engine.max_hp, engine.hp + rules.field_engine_repair)
	if powder_left > 0 and at(&"warehouse").is_finite():
		var cap := world.db.rules.economy.warehouse_powder
		var give := mini(
			powder_left, mini(rules.field_powder_delivery, cap - world.supplies.powder)
		)
		if give > 0:
			world.supplies.powder += give
			powder_left -= give


func checksum() -> int:
	var ids := PackedInt32Array()
	for kind in BUILDINGS:
		var work: SiegeMachine = entries.get(kind)
		if work != null:
			ids.append(work.id)
	return hash([ids, spent, powder_left])
