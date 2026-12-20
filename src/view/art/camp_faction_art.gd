class_name CampFactionArt
extends RefCounted
## Scene-local dress, not a new simulation faction. Only these two authored camps are opted in.

enum Kit { LEGACY, ERENWALD, SARVEN }

const ROOT := "res://assets/art/fortress/camp/factions/"
const BODY_WIDTH: int = 320
const ART_WIDTH: float = 112.0
const BODY_PAD := Vector2i(2, 2)
const FRAME_TICKS: int = 5  ## Four visual poses per second at the current simulation rate.
const RAVEN := "raven_keep"
const RIDGE := "ridge_pass"
const KINDS: Array[StringName] = [
	&"barracks", &"smithy", &"warehouse", &"infirmary", &"market", &"guild"
]

static var _atlases: Dictionary[int, Texture2D] = {}
static var _dress_atlases: Dictionary[int, Texture2D] = {}
static var _bodies: Dictionary[int, Dictionary] = {}


static func scene_kit(mission: String, world: SimWorld) -> Kit:
	if world == null or world.siege == null:
		return Kit.LEGACY
	if mission == RIDGE and world.attacker_controlled and world.assault_player != null:
		if world.assault_player.field_camp != null:
			return Kit.ERENWALD
	# BD-C15: the Union attacks in the opening act. Raven's shipped human director has no
	# Battlefront row. Do not relabel barons in other missions or explicit nonhuman fronts here.
	if (
		mission == RAVEN
		and world.assault_player == null
		and world.commander != null
		and not world.commander.endless
		and world.camp != null
		and (world.front == null or CampArt.faction_for(world) == "barons")
	):
		return Kit.SARVEN
	return Kit.LEGACY


static func kind_for(kit: Kit, machine: SiegeMachine, enemy_kind: String) -> StringName:
	if not machine.active() or machine.profile.id != &"camp_works":
		return &""
	if kit == Kit.ERENWALD and machine.expedition_work != &"":
		if machine.expedition_work == &"workshop":
			return &"smithy"
		if machine.expedition_work in KINDS:
			return machine.expedition_work
	if kit == Kit.SARVEN and machine.expedition_work == &"":
		var kind := StringName(enemy_kind)
		if kind in KINDS:
			return kind
	return &""


static func texture(kit: Kit, kind: StringName) -> Texture2D:
	var index := KINDS.find(kind)
	if kit == Kit.LEGACY or index < 0:
		return null
	if not _bodies.has(kit):
		_bodies[kit] = {}
	var family: Dictionary = _bodies[kit]
	if not family.has(kind):
		if not _atlases.has(kit):
			_atlases[kit] = load(_path(kit, "_bodies.png")) as Texture2D
		var atlas := AtlasTexture.new()
		atlas.atlas = _atlases[kit]
		var stride := CampFactionLayout.BODY_STRIDE
		var origin := Vector2i(index % 3, index / 3) * stride + BODY_PAD
		atlas.region = Rect2i(origin, Vector2i(BODY_WIDTH, CampFactionLayout.BODY_HEIGHTS[index]))
		atlas.filter_clip = true
		family[kind] = atlas
	return family[kind] as Texture2D


static func top(kit: Kit, kind: StringName) -> float:
	var i := KINDS.find(kind)
	if i < 0 or kit == Kit.LEGACY:
		return 0.0
	var tops := (
		CampFactionLayout.ERENWALD_TOPS if kit == Kit.ERENWALD else CampFactionLayout.SARVEN_TOPS
	)
	return float(tops[i])


static func layers(kit: Kit, kind: StringName) -> Array:
	if kit == Kit.LEGACY:
		return []
	var table := (
		CampFactionLayout.ERENWALD_LAYERS
		if kit == Kit.ERENWALD
		else CampFactionLayout.SARVEN_LAYERS
	)
	return table.get(kind, [])


static func frame_at(tick: int, count: int, phase: int, machine_id: int, asleep: bool) -> int:
	if asleep:
		return posmod(phase, count)
	return posmod(tick / FRAME_TICKS + phase + machine_id % 3, count)


static func dress(
	canvas: Node2D,
	kit: Kit,
	kind: StringName,
	foot: Vector2,
	light: Color,
	tick: int,
	machine_id: int,
	asleep: bool
) -> void:
	var found := layers(kit, kind)
	if found.is_empty():
		return
	if not _dress_atlases.has(kit):
		_dress_atlases[kit] = load(_path(kit, "_dress.png")) as Texture2D
	var atlas: Texture2D = _dress_atlases[kit]
	for layer: Array in found:
		if asleep and (layer[7] as bool):
			continue  # A night raid does not find off-duty traders upright at their stalls.
		var source: Rect2i = layer[0]
		var stride: int = layer[1]
		var pivot: Vector2 = layer[2]
		var shift: Vector2 = layer[3]
		var density: float = layer[4]
		var count: int = layer[5]
		var phase: int = layer[6]
		source.position.x += stride * frame_at(tick, count, phase, machine_id, asleep)
		var at := foot + shift
		if CitadelBuildings.shadows != null:
			var figure: bool = layer[7]
			CitadelBuildings.shadows.ellipse(
				at, 3.8 if figure else 5.0, Color(0.14, 0.16, 0.12, 0.31), 0.26
			)
		var area := Rect2(at - pivot / density, Vector2(source.size) / density)
		canvas.draw_texture_rect_region(atlas, area, source, Color(light, 1.0), false, true)


static func _path(kit: Kit, suffix: String) -> String:
	return ROOT + ("erenwald" if kit == Kit.ERENWALD else "sarven") + suffix
