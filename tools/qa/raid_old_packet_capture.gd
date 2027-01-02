extends SceneTree
## Raw ordinary Raid packet from the real bootstrap templates of a verified night.
## Run on ABI98 and candidate; output canonical bytes hashes, not a mock battle.
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const SOURCE := "res://tests/sim/fixtures/salt_road_d2_night.json"


class Packet:
	extends RefCounted
	var defs := PackedFloat64Array()
	var quote := PackedFloat64Array()

	func raid_hires(
		_generation: int, definitions: PackedFloat64Array, offers: PackedFloat64Array
	) -> bool:
		defs = definitions.duplicate()
		quote = offers.duplicate()
		return true


func _initialize() -> void:
	var bad := 0
	for rank: int in [0, 2]:
		var row := _capture(rank)
		print("OLD_RAID_PACKET ", JSON.stringify(row))
		if row.get("status") != "passed":
			bad += 1
	quit(0 if bad == 0 else 1)


# gdlint: disable=max-returns
func _capture(rank: int) -> Dictionary:
	var result := {"rank": rank, "status": "failed"}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(SOURCE), db, false, true)
	if state == null or not state.verified:
		return result
	for i in rank:
		if not state.build(db, "castle").is_empty():
			return result
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, true):
		return result
	var source := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var kernel := SiegeSession._open()
	var works := SiegeSession.Defense.configuration(source, true)
	var templates := SiegeSession.Ring.fresh(source.db, source.rng_seed, source.army_balance, works)
	if kernel == null or works.is_empty() or templates == null:
		return result
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	templates.siege.tower_rate = source.siege.tower_rate
	var captured := SiegeSession.Roster.capture(source, templates)
	if captured.is_empty():
		return result
	var extra := Director.roster(source, templates, captured.roster as Array)
	if extra.is_empty():
		return result
	captured["wave_templates"] = extra
	var owner := SiegeSession._launch(
		kernel, templates, 304001, source.siege.assault_end, works, captured, source
	)
	if owner == null:
		return result
	var packet := Packet.new()
	owner._native = packet
	if not Raid.configure(owner, source, templates, captured.roster as Array):
		return result
	if packet.defs.is_empty() or packet.quote.is_empty():
		return result
	result["definitions_len"] = packet.defs.size()
	result["quote_len"] = packet.quote.size()
	result["definitions_sha256"] = _sha(packet.defs.to_byte_array())
	result["quote_sha256"] = _sha(packet.quote.to_byte_array())
	result["old_quotes"] = owner._quotes
	result["status"] = "passed"
	return result


static func _sha(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK or hash.update(data) != OK:
		return ""
	return hash.finish().hex_encode()
