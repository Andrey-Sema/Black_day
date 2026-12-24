class_name FirstSight
extends PanelContainer
## Hints at first sight (0.18.0): the first time a battle shows a new threat (a ram, ladders,
## miners, siege engines, flyers, mages, an enemy captain or boss, the undead, the enemy
## camp) or the player's own champion, a card says what it is and how to meet it, and the
## battle pauses until the player closes it. Each hint shows once (GameOptions.seen_hints);
## the options can switch them off or show them again. Reads the world only once per tick, in
## the frame after collect() (BattleHud.update_guide).

signal pause_requested(paused: bool)

## [id, title, text]. The detector for each id is _present().
## A hint may come a quarter of a second late: no need to look the field over on every tick.
const EVERY_TICKS: int = 5
const HINTS: Array[Array] = [
	[
		"ram",
		"Battering ram",
		(
			"A ram breaks the gate. Stakes and pits in front of the gate slow it, cannon and "
			+ "mortar towers smash it, and a sortie can burn it."
		)
	],
	[
		"ladder",
		"Ladders",
		(
			"Ladders put soldiers straight onto the wall. Keep foot soldiers on the sections they"
			+ " lean on; towers shoot the climbers."
		)
	],
	[
		"siege_tower",
		"Siege tower",
		(
			"A siege tower rolls up to the wall and unloads a whole squad on top. Break it with "
			+ "cannons before it arrives."
		)
	],
	[
		"engine",
		"Siege engines",
		(
			"Catapults, trebuchets and bombards hit your towers and walls from afar. Cavalry on a"
			+ " sortie or long-range towers stop them."
		)
	],
	[
		"miner",
		"Miners",
		(
			"Miners dig under the wall and bring a section down. Kill them before they reach it; "
			+ "mines and pits in front help."
		)
	],
	[
		"flyer",
		"Flyers",
		(
			"Flying creatures cross the wall as if it were not there. Shooters and arrow towers "
			+ "bring them down; keep some inside the keep."
		)
	],
	[
		"mage",
		"Enemy mages",
		(
			"Enemy mages hit hard from behind their lines. Every mage and flyer slain drops mana "
			+ "crystals for your doctrines."
		)
	],
	[
		"captain",
		"Enemy captain",
		(
			"An enemy captain leads a retinue and steadies the squads around him. Killing him "
			+ "shakes his whole wing."
		)
	],
	[
		"boss",
		"A boss",
		(
			"A boss is worth a whole wave: strong, frightening and enraged when wounded. Meet him"
			+ " with your hero and your best squads."
		)
	],
	[
		"undead",
		"The undead",
		(
			"The undead frighten the living. Heroes, banners and sanctuaries help squads hold "
			+ "their nerve better."
		)
	],
	[
		"camp",
		"The enemy camp",
		(
			"The attackers raised a camp: tents drill their squads and send free ones. Burning a "
			+ "tent weakens them and pays gold."
		)
	],
	[
		"champion",
		"Your hero",
		(
			"Your hero is a champion: he shrugs off most blows, sweeps the soldiers around him "
			+ "and stands up to cavalry. Use his ability when it is ready."
		)
	],
]

var options: GameOptions
## Headless runs (tests, tools) drive whole battles and must not stall on a paused hint; a test
## of the hints themselves switches this on.
var headless: bool = DisplayServer.get_name() == "headless"
## Hints waiting while another is shown (ids).
var queue: PackedStringArray = []
var current: String = ""
var _title := Label.new()
var _text := Label.new()
var _close := Button.new()
var _last_tick: int = -EVERY_TICKS
var _world: SimWorld
## Screen point of what the hint on screen is about, or (-1, -1) (BattleHud sets it).
var _target := Vector2(-1, -1)
var _pulse: float = 0.0


func _init() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("26221c")
	style.border_color = Color("f2c94c")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(14)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(460, 0)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", Color("f2c94c"))
	body.add_child(_title)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = 430
	body.add_child(_text)
	_close.text = "Got it"
	_close.pressed.connect(dismiss)
	body.add_child(_close)
	visible = false


## Looks at [param world] once per tick while a battle is [param active] and queues the
## hints for what appears for the first time.
func watch(world: SimWorld, active: bool) -> void:
	if world != _world:
		reset()  # a new battle: nothing of the last one waits
		_world = world
	if world == null or not active or options == null or not options.battle_hints or headless:
		return
	if world.attacker_controlled or absi(world.tick - _last_tick) < EVERY_TICKS:
		return
	_last_tick = world.tick
	for entry: Array in HINTS:
		var id := str(entry[0])
		if id in options.seen_hints or id in queue or id == current:
			continue
		if _present(world, id):
			queue.append(id)
	if current.is_empty() and not queue.is_empty():
		_show(queue[0])
		queue.remove_at(0)


## Points the hint's arrow at [param target] (a screen point; x < 0 hides the arrow).
func point_at(target: Vector2, delta: float) -> void:
	_pulse += delta
	_target = target if visible else -Vector2.ONE
	queue_redraw()


func pointer_reservations() -> Array[Rect2]:
	if _target.x < 0.0 or not is_visible_in_tree():
		return []
	var start := Vector2(size.x * 0.5, size.y)
	return Tutorial.pointer_areas(get_global_transform_with_canvas(), start, _target)


func _draw() -> void:
	if _target.x < 0.0:
		return
	var point := get_global_transform_with_canvas().affine_inverse() * _target
	Tutorial.draw_pointer(self, Vector2(size.x * 0.5, size.y), point, _pulse)


## Closes the hint on screen (it is remembered as seen) and shows the next or resumes.
func dismiss() -> void:
	if current.is_empty():
		return
	if current not in options.seen_hints:
		options.seen_hints.append(current)
		if DisplayServer.get_name() != "headless":
			options.save_local()
	current = ""
	visible = false
	if not queue.is_empty():
		var next := queue[0]
		queue.remove_at(0)
		_show(next)
		return
	pause_requested.emit(false)


## Forgets what is on screen and waiting (a new battle).
func reset() -> void:
	queue.clear()
	if not current.is_empty():
		current = ""
		visible = false
		pause_requested.emit(false)
	_last_tick = -EVERY_TICKS


static func text_of(id: String) -> Array[String]:
	for entry: Array in HINTS:
		if str(entry[0]) == id:
			return [str(entry[1]), str(entry[2])]
	return ["", ""]


func _show(id: String) -> void:
	current = id
	var words := text_of(id)
	_title.text = tr(words[0])
	_text.text = tr(words[1])
	_close.text = tr("Got it")
	visible = true
	pause_requested.emit(true)


static func _present(world: SimWorld, id: String) -> bool:
	if id == "camp":
		return world.camp != null and world.camp.opened and not world.camp.tents.is_empty()
	return subject(world, id) != null


## What the hint [param id] is about in [param world] (its arrow points there): a SimUnit,
## a SiegeMachine (rams, engines, the camp's tents), a SimSquad (a captain) or null.
static func subject(world: SimWorld, id: String) -> Object:
	match id:
		"ram", "ladder", "siege_tower", "engine", "miner":
			return _machine(world, id)
		"camp":
			if world.camp == null or world.siege == null:
				return null
			for machine in world.siege.machines:
				if machine.id in world.camp.tent_ids and machine.hp > 0:
					return machine
			return null
		"captain":
			for squad in world.captain_squads:
				if squad.team == 1 and not squad.members.is_empty():
					return squad
			return null
	# By squads: everyone in one is of the same kind, and a battle has thousands of soldiers.
	for squad in world.squads:
		if squad.members.is_empty() or not _shows(squad, id):
			continue
		for unit in squad.members:
			if unit.is_alive():
				return unit
	return null


static func _shows(squad: SimSquad, id: String) -> bool:
	if id == "champion":
		return squad.team == 0 and squad.def.champion
	if squad.team != 1:
		return false
	match id:
		"flyer":
			return squad.def.flyer
		"mage", "boss", "undead":
			return squad.def.has_tag(StringName(id))
	return false


static func _machine(world: SimWorld, id: String) -> SiegeMachine:
	if world.siege == null:
		return null
	var kinds: Array[StringName] = []
	match id:
		"ram":
			kinds = [&"ram", &"ogre_ram", &"petardier", &"barrel_raider"]
		"ladder":
			kinds = [&"ladder"]
		"siege_tower":
			kinds = [&"siege_tower", &"great_tower"]
		"engine":
			kinds = [&"catapult", &"trebuchet", &"ballista", &"bombard"]
		"miner":
			kinds = [&"miner"]
	for machine in world.siege.machines:
		if machine.active() and machine.profile.id in kinds:
			return machine
	return null
