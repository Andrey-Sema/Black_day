class_name StoryOperationEvacuated
extends RefCounted
## Immutable opening evidence from a terminal, checked C++ scripted evacuation.
## A normal CampaignState settlement may restore wounded who stayed at the castle;
## the road instead receives only the positive-health slots in the AWAY receipt.
## The native rule marks every person left at the castle with zero receipt HP.
## Cargo is only the strategic load assigned to existing scripted resident companies;
## the castle's remaining purse and warehouse are not evidence of transport.

const VERSION := 2
const DOMAIN := "black-day.evacuation-opening.v2:"
const MISSION := StoryOperationCargo.MISSION
const SECOND_MISSION := StoryOperationCargo.SECOND_MISSION
const META := &"strategic_evacuated"
const MAX_BYTES := 256 * 1024
const ARMY := "evacuation"
const STRIDE := 4
const SQUAD_STRIDE := 5

var mission_id: String
var source_day: int
var ticks: int
var proof: String
var people: int
var civilians: int
var officers: Array[Dictionary] = []
var gold: int
var powder: int
var cargo: Dictionary = {}
var _roster: StrategicArmyRoster
var _payload: String
var _seal: String


## Call only after native receipt shape, ownership and all terminal projections
## have passed SiegeSessionDay's existing checks. Does not consume a result or
## change the normal campaign, its army or its gold book.
static func capture(
	state: CampaignState, world: SimWorld, raw: Dictionary, kinds: Array[StringName], claim: String
) -> StoryOperationEvacuated:
	if not _terminal(state, world, raw, claim):
		return null
	var rows := _survivors(state, world, raw, kinds)
	if rows.is_empty():
		return null
	var report: PackedInt64Array = raw["script"]
	if world.siege.scripted.cargo != StoryOperationCargo.load_of(state.evacuation_cargo):
		return null
	var freight := StoryOperationCargo.receipt(world, raw, kinds)
	if freight.is_empty():
		return null
	var payload := {
		"mission": state.story_id,
		"day": state.day,
		"ticks": raw["tick"],
		"proof": claim,
		"people": report[1],
		"civilians": rows["civilians"],
		"officers": rows["officers"],
		"roster": rows["roster"],
		"gold": freight["gold"]["delivered"],
		"powder": freight["powder"]["delivered"],
		"cargo": freight,
	}
	var encoded := JSON.stringify(payload)
	return read(
		{"version": VERSION, "payload": encoded, "seal": Seal.signature_of(DOMAIN + encoded)}
	)


static func _terminal(
	state: CampaignState, world: SimWorld, raw: Dictionary, claim: String
) -> bool:
	if (
		state == null
		or not StoryOperationCargo.is_mission(state.story_id)
		or state.day != state.duration
	):
		return false
	var report := raw.get("script") as PackedInt64Array
	return (
		world != null
		and world.supplies != null
		and raw.get("winner") == 0
		and report.size() == 10
		and report[0] == ScriptedBattle.Outcome.AWAY
		and report[1] > 0
		and report[1] <= report[2]
		and report[5] == 1
		and report[8] > 0
		and (state.story_id != SECOND_MISSION or _second_threshold(world, report))
		and StoryOperationResult.valid_proof(claim)
		and claim.begins_with("defense-v")
	)


## The new full-army operation permits earlier AWAY, but only at the exact
## authored share of actual residents and soldiers. Never infer it from an
## outcome label or a receipt's independently modified share.
static func _second_threshold(world: SimWorld, report: PackedInt64Array) -> bool:
	if world.siege == null or world.siege.scripted == null:
		return false
	var share := world.siege.scripted.share
	return report[3] == share and report[1] * 100 >= report[2] * share


static func _survivors(
	state: CampaignState, world: SimWorld, raw: Dictionary, kinds: Array[StringName]
) -> Dictionary:
	var rows: Array[Dictionary] = []
	var native_rows := {}
	var next_id := state.next_id
	for original: Dictionary in state.roster:
		var native_id: int = world.supplies.deployment.get(DataConvert.to_int(original["id"]), 0)
		if native_id > 0:
			native_rows[native_id] = original
	var native_officers := {}
	for id: int in world.supplies.officer_matches:
		native_officers[world.supplies.officer_matches[id]] = id
	var squads: PackedInt64Array = raw["squads"]
	var troops: PackedInt64Array = raw["troops"]
	var local := {"civilians": 0, "officers": [] as Array[Dictionary]}
	var cursor := 0
	for i in range(0, squads.size(), SQUAD_STRIDE):
		var count := squads[i + 1]
		var native_id := 1 + i / SQUAD_STRIDE
		var kind := kinds[troops[cursor + 1]]
		if squads[i] == 0:
			var info := _health(troops, cursor, count, bool(squads[i + 2]))
			var survived: int = info[0] + info[1]
			if survived > 0:
				if world.db.get_unit(kind).civilian:
					local["civilians"] += survived
				elif native_officers.has(native_id):
					var officer := _officer(
						state, DataConvert.to_int(native_officers[native_id]), info
					)
					if officer.is_empty():
						return {}
					var officers_out: Array[Dictionary] = local["officers"]
					officers_out.append(officer)
				else:
					var row := _row(
						native_rows.get(native_id, {}) as Dictionary, next_id, kind, info
					)
					if not native_rows.has(native_id):
						next_id += 1  # genuine additional native company, not a replacement hire
					rows.append(row)
		cursor += count * STRIDE
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	var roster := StrategicArmyRoster.read(
		{
			"v": StrategicArmyRoster.VERSION,
			"army": ARMY,
			"day": 1,
			"next_id": next_id,
			"squads": rows
		}
	)
	if roster == null:
		return {}
	local["roster"] = roster.write()
	return local


static func _health(troops: PackedInt64Array, cursor: int, count: int, routed: bool) -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0]  # fit, wounded, last hp, cap
	for i in count:
		var at := cursor + i * STRIDE
		var hp := troops[at + 2]
		var cap := troops[at + 3]
		if hp <= 0:
			continue
		out[1 if CampaignCasualties.battle_unfit(routed, hp, cap) else 0] += 1
		out[2] = hp
		out[3] = cap
	return out


static func _row(
	original: Dictionary, next_id: int, kind: StringName, info: Array[int]
) -> Dictionary:
	var options := {}
	for key: String in StrategicArmyRoster.OPTIONS:
		if original.has(key):
			options[key] = original[key]
	# Local campaign wounds have no transporter; only wounded living exit slots
	# are carried. Reuse the existing no-clinic two-day recovery convention.
	var dates: Array[int] = []
	dates.resize(info[1])
	dates.fill(2 if kind == &"captain" else 3)
	return {
		"id": DataConvert.to_int(original.get("id"), next_id),
		"kind": String(kind),
		"fit": info[0],
		"wounded": dates,
		"xp": original.get("xp", 0),
		"gear": original.get("gear", 0),
		"options": options,
	}


static func _officer(state: CampaignState, id: int, info: Array[int]) -> Dictionary:
	var officer: PlayerCaptain = state.captains.owned.get(id)
	if officer == null or info[0] + info[1] != 1:
		return {}
	return {
		"id": id,
		"kind": String(officer.kind),
		"hp": info[2],
		"cap": info[3],
		"wounded": info[1] == 1
	}


func roster_for(army_id: String) -> StrategicArmyRoster:
	if _roster == null or not StoryCatalog.valid_id(army_id):
		return null
	var row := _roster.write()
	row["army"] = army_id
	return StrategicArmyRoster.read(row)


func write() -> Dictionary:
	return {"version": VERSION, "payload": _payload, "seal": _seal}


static func read(raw: Variant) -> StoryOperationEvacuated:
	if not raw is Dictionary:
		return null
	var envelope: Dictionary = raw
	var payload: Variant = envelope.get("payload")
	if (
		envelope.size() != 3
		or SquadCommand.read_int(envelope.get("version")) != VERSION
		or not payload is String
		or (payload as String).to_utf8_buffer().size() > MAX_BYTES
		or not Seal.verify(DOMAIN + str(payload), envelope.get("seal"))
	):
		return null
	var row: Variant = DataConvert.parse_json(str(payload))
	if not row is Dictionary:
		return null
	var manifest := _decode(row as Dictionary)
	if manifest != null:
		manifest._payload = payload
		manifest._seal = envelope["seal"]
	return manifest


static func _decode(row: Dictionary) -> StoryOperationEvacuated:
	if (
		row.size() != 11
		or not row.get("mission") is String
		or not StoryOperationCargo.is_mission(str(row["mission"]))
		or not row.get("proof") is String
	):
		return null
	var manifest := StoryOperationEvacuated.new()
	manifest.mission_id = str(row["mission"])
	manifest.proof = row["proof"]
	manifest.source_day = SquadCommand.read_int(row.get("day"))
	manifest.ticks = SquadCommand.read_int(row.get("ticks"))
	manifest.people = SquadCommand.read_int(row.get("people"))
	manifest.civilians = SquadCommand.read_int(row.get("civilians"))
	manifest.gold = SquadCommand.read_int(row.get("gold"))
	manifest.powder = SquadCommand.read_int(row.get("powder"))
	manifest._roster = StrategicArmyRoster.read(row.get("roster"))
	manifest.cargo = StoryOperationCargo.read_receipt(row.get("cargo"))
	if (
		manifest.source_day < 1
		or (manifest.mission_id == SECOND_MISSION and manifest.source_day != 3)
		or manifest.ticks < 1
		or manifest.people <= 0
		or manifest.civilians < 0
		or manifest.cargo.is_empty()
		or manifest.gold != DataConvert.to_int(manifest.cargo["gold"]["delivered"])
		or manifest.powder != DataConvert.to_int(manifest.cargo["powder"]["delivered"])
		or not StoryOperationResult.valid_proof(manifest.proof)
		or not manifest.proof.begins_with("defense-v")
		or manifest._roster == null
		or manifest._roster.army_id() != ARMY
		or manifest._roster.day() != 1
		or not manifest._officers(row.get("officers"))
	):
		return null
	var cargo_people := (
		DataConvert.to_int(manifest.cargo["gold"]["survived"])
		+ DataConvert.to_int(manifest.cargo["powder"]["survived"])
	)
	if cargo_people > manifest.civilians:
		return null
	var counted := manifest.civilians + manifest.officers.size()
	for squad: Dictionary in manifest._roster.squads():
		counted += DataConvert.to_int(squad["fit"]) + (squad["wounded"] as Array).size()
	return manifest if counted == manifest.people else null


func _officers(raw: Variant) -> bool:
	if not raw is Array or (raw as Array).size() > StrategicArmyRoster.MAX_SQUADS:
		return false
	var used := {}
	for value: Variant in raw:
		if not value is Dictionary:
			return false
		var row: Dictionary = value
		var id := SquadCommand.read_int(row.get("id"))
		var hp := SquadCommand.read_int(row.get("hp"))
		var cap := SquadCommand.read_int(row.get("cap"))
		if (
			row.size() != 5
			or id <= 0
			or used.has(id)
			or hp <= 0
			or hp > cap
			or not row.get("kind") is String
			or not StoryCatalog.valid_id(str(row["kind"]))
			or not row.get("wounded") is bool
		):
			return false
		used[id] = true
		officers.append(row.duplicate(true))
	return true
