extends RefCounted
## First immutable proposal for the already supported authored expedition. The descriptor
## is not a signature: a diagnostic replay is still diagnostic, and BattleSave signs the
## enclosing replay/campaign. No geometry is imported and no legacy recipe is rewritten.

const KEY := "realized_expedition_v1"
## A separately marked compatibility path for the existing legacy expedition map.
## Ordinary legacy proposals without new equipment retain their exact encoding.
const VEST_KEY := "expedition_vest_v1"
const SOURCE := &"realized_expedition_source"
const AWARENESS := &"realized_expedition_awareness"
const VERSION := 1
const Geometry = preload("res://src/sim/story/story_world_geometry.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")


static func _canonical(value: Variant) -> String:
	# Use the exact JSON precision of Replay.to_json/BattleSave.write. A resolved
	# placement may contain fractional coordinates; the saved representation is authoritative.
	return JSON.stringify(JSON.parse_string(JSON.stringify(value)), "", true)


static func _digest(value: Variant) -> String:
	return _canonical(value).sha256_text()


static func _settings(replay: Replay) -> Dictionary:
	var raw: Variant = replay.setup.get("campaign")
	return raw as Dictionary if raw is Dictionary else {}


static func _proposal(replay: Replay) -> String:
	var setup := replay.setup.duplicate(true)
	var settings: Dictionary = setup.get("campaign", {})
	settings.erase(KEY)
	settings.erase(VEST_KEY)
	# The menu can explicitly turn awareness off after scenario() builds its replay.
	# This one typed option is bound separately to the canonical owner and the signed save.
	setup.erase("awareness")
	return _digest({"setup": setup, "seed": replay.rng_seed, "setup_id": replay.setup_id})


## Static physical geometry, not building HP, damage or home keep rank. The actual t0
## world and full layout are compared separately at admission.
static func _topology(wall: SiegeFortress) -> String:
	if wall == null or wall.ring == null:
		return ""
	var r := wall.ring
	var rows: Array = []
	for s: SiegeSegment in wall.segments + r.pieces:
		var center := wall.center(s)
		rows.append([s.index, s.band.x, s.band.y, s.gate, center.x, center.y])
	var masonry: Array = []
	for s: Rect2 in r.bastion_blocks:
		masonry.append([s.position.x, s.position.y, s.size.x, s.size.y])
	var field := wall.field
	return _digest(
		{
			"field": [field.position.x, field.position.y, field.size.x, field.size.y],
			"shape": r.shape_id,
			"west": wall.west_field,
			"half_width": wall.half_width,
			"opening": wall.gate_half_opening,
			"span": r.module_span,
			"rear": r.rear_x,
			"north": r.north_y,
			"south": r.south_y,
			"rows": rows,
			"masonry": masonry,
			"seats": Array(r.seats),
			"salient": Array(r.salient),
		}
	)


static func _template(db: GameDB) -> String:
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	return _topology(wall) if Geometry.matches(wall, db.siege, 0, true) else ""


## Include other route nodes/stages too: a withdrawal may calculate the next day's purse.
## The two separate strategic defence missions cannot affect an ordinary/road assault.
## Exclude only that exact alternate path; unknown or route-overlapping declarations fail closed.
static func _author(catalog: StoryCatalog) -> String:
	var nodes := catalog.nodes
	if not catalog.strategic_sieges.is_empty():
		if (
			not catalog.errors.is_empty()
			or catalog.strategic_sieges != [StoryCatalog.FIRST_WOYENS, StoryCatalog.SECOND_WOYENS]
		):
			return ""
		nodes = catalog.nodes.duplicate()
		for id: String in catalog.strategic_sieges:
			if (
				not nodes.has(id)
				or id in catalog.prologue
				or id in catalog.order
				or catalog.stages.has(id)
				or id in [catalog.start, catalog.finale]
				or nodes[id].get("id") != id
				or catalog.is_assault(id)
				or catalog.refusable(id)
				or catalog.castle(id) != catalog.castle(StoryCatalog.LEGACY_WOYENS)
				or DataConvert.to_int(nodes[id].get("days")) != 3
				or not catalog._woyens_calendar(id)
			):
				return ""
			nodes.erase(id)
	return _digest(
		{
			"nodes": nodes,
			"order": catalog.order,
			"stages": catalog.stages,
			"start": catalog.start,
			"finale": catalog.finale,
			"prologue": catalog.prologue,
			"research": catalog.research,
			"relics": catalog.relics,
			"specialties": catalog.specialties,
			"opponents": Array(catalog.act_opponents)
		}
	)


static func _outer_fits(replay: Replay) -> bool:
	var layout: Variant = replay.setup.get("layout")
	if (
		replay.setup_id != "story_assault"
		or not replay.setup.get("story_assault") is bool
		or not DataConvert.to_bool(replay.setup["story_assault"])
		or not replay.setup.get("expedition_field_v1") is bool
		or not DataConvert.to_bool(replay.setup["expedition_field_v1"])
		or not replay.setup.get("raid") is bool
		or DataConvert.to_bool(replay.setup["raid"])
		or not layout is String
		or str(layout) != "march"
	):
		return false
	for key: String in [
		"water", "terrain", "weather", "faction", "objective", "boss", "boss_id", Geometry.KEY
	]:
		if replay.setup.has(key):
			return false
	return true


## A claimed new expedition must not be reinterpreted as a legacy defense, field or preview.
static func route_valid(replay: Replay) -> bool:
	var config := _settings(replay)
	if not config.has(KEY) and not config.has(VEST_KEY):
		return true
	return (
		not (config.has(KEY) and config.has(VEST_KEY))
		and _outer_fits(replay)
		and not replay.setup.has("expedition_preparing")
	)


static func _identity(replay: Replay, db: GameDB) -> Dictionary:
	var config := _settings(replay)
	if not _outer_fits(replay):
		return {}
	var mission: Variant = config.get("mission")
	if not mission is String or db.story == null or not db.story.is_assault(str(mission)):
		return {}
	var row: Dictionary = db.story.nodes[str(mission)]
	if (
		not config.has(Geometry.KEY)
		or not config.get(StoryCatalog.EXPEDITION_CONTRACT) is bool
		or not DataConvert.to_bool(config[StoryCatalog.EXPEDITION_CONTRACT])
		or not Geometry.valid(config[Geometry.KEY], db.siege, true)
		or not Geometry.authored(row, db.siege, true)
		or not StoryCatalog.expedition_geometry_supported(row)
		or not StoryCatalog.expedition_front_supported(config)
		or not row.has(Geometry.KEY)
		or config.has("water")
	):
		return {}
	var raw_day: Variant = config.get("day")
	var day := SquadCommand.read_int(raw_day)
	if (
		not (raw_day is int or raw_day is float)
		or (replay.setup.has("awareness") and not replay.setup["awareness"] is bool)
		or (
			replay.setup.has("expedition_preparing")
			and not replay.setup["expedition_preparing"] is bool
		)
	):
		return {}
	if day < 1 or day > CampaignState.MAX_DAYS:
		return {}
	var topology := _template(db)
	var author := _author(db.story)
	if topology.is_empty() or author.is_empty():
		return {}
	return {
		"version": VERSION,
		"mission": mission,
		"day": day,
		"phase":
		(
			CampaignState.Phase.MORNING
			if DataConvert.to_bool(replay.setup.get("expedition_preparing"))
			else CampaignState.Phase.ASSAULT
		),
		"seed": replay.rng_seed,
		"field": Geometry.ASSAULT_FIELD,
		"shape": 0,
		"topology": topology,
		"author": author,
		"proposal": _proposal(replay),
	}


static func stamp(state: CampaignState, db: GameDB, replay: Replay) -> void:
	if db == null or not state.story_assault or state.phase != CampaignState.Phase.ASSAULT:
		return
	if _settings(replay).has(Geometry.KEY):
		# An explicit but invalid recipe remains invalid; do not silently emit an old replay.
		_settings(replay)[KEY] = _identity(replay, db)
	elif state_has_vest(state):
		# Bind new legacy equipment to its actual source, never merely a matching seed.
		_settings(replay)[VEST_KEY] = _vest_identity(replay, db)


static func state_has_vest(state: CampaignState) -> bool:
	if state == null or not state.story_assault:
		return false
	for row: Dictionary in state.roster:
		if (
			DataConvert.to_int(row.get("fit")) > 0
			and DataConvert.to_int(row.get("gear")) == HeroProgress.Gear.VEST
		):
			return true
	return false


## No new field topology: authorize only the legacy, already supported expedition
## family. Unlike the explicit-map descriptor, its topology is compared at source
## binding, not assumed to have a chosen shape number.
static func _vest_identity(replay: Replay, db: GameDB) -> Dictionary:
	var config := _settings(replay)
	if (
		not _outer_fits(replay)
		or replay.setup.has("expedition_preparing")
		or config.has(Geometry.KEY)
		or config.has(KEY)
		or (replay.setup.has("awareness") and not replay.setup["awareness"] is bool)
	):
		return {}
	var mission: Variant = config.get("mission")
	if not mission is String or db.story == null or not db.story.is_assault(str(mission)):
		return {}
	var row: Dictionary = db.story.nodes[str(mission)]
	if (
		row.has(Geometry.KEY)
		or not StoryCatalog.expedition_geometry_supported(row)
		or not StoryCatalog.expedition_front_supported(config)
		or config.has("water")
		or not config.get("roster") is Array
	):
		return {}
	var found := false
	for raw: Variant in config["roster"]:
		if not raw is Dictionary:
			return {}
		var troop: Dictionary = raw
		if SquadCommand.read_int(troop.get("gear", 0)) != HeroProgress.Gear.VEST:
			continue
		if SquadCommand.read_int(troop.get("fit")) <= 0:
			continue
		if found or troop.get("kind") != "captain" or SquadCommand.read_int(troop.get("fit")) != 1:
			return {}
		found = true
	var day := SquadCommand.read_int(config.get("day"))
	var author := _author(db.story)
	if not found or day < 1 or day > CampaignState.MAX_DAYS or author.is_empty():
		return {}
	return {
		"version": VERSION,
		"mission": mission,
		"day": day,
		"phase": CampaignState.Phase.ASSAULT,
		"seed": replay.rng_seed,
		"author": author,
		"proposal": _proposal(replay),
	}


## Preserve the W6 plain explicit parser and the W5/legacy absence path exactly. A new
## descriptor, however, is checked strictly against the actual explicit proposal.
static func accepts_map(db: GameDB, replay: Replay) -> bool:
	var config := _settings(replay)
	if config.has(VEST_KEY):
		var claimed: Variant = config[VEST_KEY]
		var expected_vest := _vest_identity(replay, db)
		return (
			claimed is Dictionary
			and not expected_vest.is_empty()
			and _canonical(claimed) == _canonical(expected_vest)
		)
	if (
		config.has(Geometry.KEY)
		and (
			not DataConvert.to_bool(config.get(StoryCatalog.EXPEDITION_CONTRACT))
			or not Geometry.valid(config[Geometry.KEY], db.siege, true)
		)
	):
		return false
	if not config.has(KEY):
		return true
	var raw: Variant = config[KEY]
	if not raw is Dictionary:
		return false
	var expected := _identity(replay, db)
	return not expected.is_empty() and _canonical(raw) == _canonical(expected)


## Capture the proposal identity at construction, including old explicit shape0 replays.
## This does not grant the unsigned replay permission to settle a campaign.
static func publish(world: SimWorld, replay: Replay) -> SimWorld:
	var config := _settings(replay)
	if config.has(VEST_KEY):
		var vest := _vest_identity(replay, world.db)
		if vest.is_empty() or _topology(world.siege.fortress).is_empty():
			world.siege = null
			world.report("invalid expedition vest proposal")
			return world
		world.set_meta(SOURCE, _canonical(vest))
		world.set_meta(AWARENESS, DataConvert.to_bool(replay.setup.get("awareness", true)))
		return world
	if not config.has(Geometry.KEY):
		return world
	var spec := _identity(replay, world.db)
	# Keep legacy explicitly-authored map decoding when it carries no v1 realized descriptor.
	if spec.is_empty() and not config.has(KEY):
		return world
	if spec.is_empty() or _topology(world.siege.fortress) != spec["topology"]:
		world.siege = null
		world.report("invalid realized expedition topology")
		return world
	world.set_meta(SOURCE, _canonical(spec))
	world.set_meta(AWARENESS, DataConvert.to_bool(replay.setup.get("awareness", true)))
	return world


static func needs_binding(state: CampaignState, db: GameDB, source: SimWorld) -> bool:
	if not state.story_assault:
		return false
	var current: Dictionary = db.story.nodes.get(state.story_id, {}) if db.story != null else {}
	return (
		current.has(Geometry.KEY)
		or state_has_vest(state)
		or (
			source != null
			and (
				source.has_meta(SOURCE)
				or source.squads.any(
					func(s: SimSquad) -> bool: return s.hero_gear == HeroProgress.Gear.VEST
				)
			)
		)
	)


## Preserve the one explicit gameplay option chosen by the view after scenario creation.
## Never take roster, gold, geometry or other rule values from the source.
static func bind_awareness(source: SimWorld, proposal: Replay) -> bool:
	if source == null or not source.has_meta(AWARENESS):
		return false
	var value: Variant = source.get_meta(AWARENESS)
	if (
		not value is bool
		or (source.talk != null and source.talk.awareness_effects != DataConvert.to_bool(value))
	):
		return false
	if not DataConvert.to_bool(value):
		proposal.setup["awareness"] = false
	return true


## The matching native owner is created from the actual campaign proposal. The view/source
## must match that proposal, even when two otherwise legal campaigns share the same seed.
static func same_source(source: SimWorld, expected: SimWorld) -> bool:
	if (
		source == null
		or expected == null
		or source.siege == null
		or expected.siege == null
		or source.tick != 0
		or source.cpp_generation != 0
		or source.cpp_failed
		or not source._pending.is_empty()
		or not source.projectiles.active.is_empty()
		or not source.has_meta(SOURCE)
		or not expected.has_meta(SOURCE)
		or not source.get_meta(SOURCE) is String
		or not expected.get_meta(SOURCE) is String
		or str(source.get_meta(SOURCE)) != str(expected.get_meta(SOURCE))
		or not source.validate().is_empty()
		or not expected.validate().is_empty()
		or _topology(source.siege.fortress) != _topology(expected.siege.fortress)
		or SiegeLayout.capture(source.siege) != SiegeLayout.capture(expected.siege)
	):
		return false
	var checked := Checked.new()
	return checked.capture(source, 1) == checked.capture(expected, 1)


## Do not expand catalog independence until the campaign itself binds frozen mission rules.
## Refuse a new descriptor's changed author row before deriving any new simulation.
static func still_authored(db: GameDB, frozen: Replay) -> bool:
	var config := _settings(frozen)
	var raw: Variant = config.get(KEY, config.get(VEST_KEY))
	if not raw is Dictionary:
		return false
	var mission: Variant = config.get("mission")
	if not mission is String or db.story == null or not db.story.nodes.has(str(mission)):
		return false
	var author := _author(db.story)
	return not author.is_empty() and author == str((raw as Dictionary).get("author"))


static func canonical_source(source: SimWorld, db: GameDB, proposal: Replay) -> SimWorld:
	if not bind_awareness(source, proposal):
		return null
	var expected := BattleSetup.from_replay(db, proposal)
	return expected if same_source(source, expected) else null
