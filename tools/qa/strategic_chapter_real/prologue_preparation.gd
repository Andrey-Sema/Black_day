# gdlint: disable=max-returns
extends RefCounted
## Developer-only, paid morning strategy for the authentic prologue probe.
const Defense = preload("res://tools/act1_defense_bot.gd")
const Positions = preload("res://tools/act1_bot_positions.gd")
const Garrison = preload("res://tools/act1_garrison.gd")

var db: GameDB
var battery_ready := false
var _profile: String
var _report: Callable


func _init(database: GameDB, profile: String, report: Callable) -> void:
	db = database
	_profile = profile
	_report = report


func prepare(s: CampaignState) -> void:
	# Paid morning planner, public campaign commands and existing legal helpers.
	# A wider initial coverage matters because actual enemy columns arrive on 3 sides.
	StoryBot.big_garrison = true
	if _profile == "battery":
		_prepare_battery(s)
		return
	StoryBot.prepare(db, s, true)
	var fort := StoryBot._fortress(db, s)
	var reserve := maxi(400, TownLife.food_cost(s) + s.economy.repair_cost)
	if s.day == 1:
		for side: Vector2 in [Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var gate: SiegeSegment
			for g: SiegeSegment in fort.all_gates:
				if fort.outward(g).dot(side) > 0.8:
					gate = g
					break
			if gate == null:
				continue
			var candidates: Array[SiegeSegment] = []
			for piece: SiegeSegment in Defense.CampaignDay._sections(fort):
				if (
					not piece.gate
					and not piece.closed
					and not piece.bare
					and fort.same_run(piece, gate)
				):
					candidates.append(piece)
			candidates.sort_custom(
				func(a: SiegeSegment, b: SiegeSegment) -> bool:
					return (
						fort.center(a).distance_squared_to(fort.center(gate))
						< fort.center(b).distance_squared_to(fort.center(gate))
					)
			)
			var added := 0
			for piece: SiegeSegment in candidates:
				var kind := &"cannon" if side == Vector2.RIGHT else &"crossbow"
				if _profile == "battery" and side != Vector2.RIGHT:
					kind = &"ballista"
				var notice := StoryBot.buy_tower(db, s, piece.index, kind, reserve)
				if notice.is_empty():
					added += 1
					CampaignFort.change(s, db, SiegeCommand.Action.UPGRADE_POWER, piece.index, &"")
					_report.call(
						"BUY_SIDE",
						{
							"side": str(side),
							"section": piece.index,
							"kind": str(kind),
							"gold": s.gold
						}
					)
				if added >= 2:
					break
		# Full ordinary paid surplus garrison, not a granted test purse.
		StoryBot.spend_rest(db, s, reserve)
	elif SceneCalendar.quiet(s):
		if s.gold >= reserve + s.building_price("warehouse") and s.can_build("warehouse"):
			s.build(db, "warehouse")
		VeteranCampaignBot.prepare(db, s)
	else:
		VeteranCampaignBot.prepare(db, s)
	StoryBot.post_unassigned_shooters(db, s)
	Positions.fill_wall_posts(db, s)
	Positions.protect_general(db, s)
	# Keep some troops in the courtyard; existing helper sets only legally posted shooters.


## Independent second player strategy, paid through the ordinary campaign.
## Non-powder weapons, real castle geometry, actual close-range reserve.
func _prepare_battery(s: CampaignState) -> void:
	var reserve := maxi(650, TownLife.food_cost(s) + s.economy.repair_cost)
	if not s.working("market") and s.can_build("market"):
		s.build(db, "market")
	StoryBot.staff_smithy(db, s, reserve)
	if s.day > 1:
		CampaignFort.repair_all(s, db)
		VeteranCampaignBot.prepare(db, s)
		Garrison.rebuild(db, s, reserve)
		Garrison.fill(s, reserve)
		Positions.fill_wall_posts(db, s)
		Positions.protect_general(db, s)
		return
	for kind: String in ["war_school", "warehouse", "infirmary", "castle"]:
		if StoryBot._affords(s, kind, 3500):
			s.build(db, kind)
	# Exact saved geometry: not StoryBot's unshaped initial fortress preview.
	var saved := CampaignBuildings.ready_fort(s, db)
	var preview := CampaignFort.saved_battle(db, saved)
	CampaignFort.restore(preview, saved)
	var fort := preview.fortress
	var gates: Array = []
	for gate: SiegeSegment in fort.all_gates:
		gates.append([gate.index, str(fort.center(gate)), str(fort.outward(gate))])
	_report.call(
		"FORT_GEOMETRY",
		{"gates": gates, "court": str(fort.courtyard_bounds()), "keep": str(preview.keep.point)}
	)
	# Two main-front gates, broad non-powder batteries. Only actually accepted sites count.
	var front := fort.all_gates.filter(
		func(g: SiegeSegment) -> bool: return fort.outward(g).dot(Vector2.RIGHT) > 0.8
	)
	var paid := 0
	for gate: SiegeSegment in front:
		var candidates: Array[SiegeSegment] = []
		for piece: SiegeSegment in fort.segments:
			if not piece.gate and not piece.closed and not piece.bare and piece.hp > 0:
				candidates.append(piece)
		candidates.sort_custom(
			func(a: SiegeSegment, b: SiegeSegment) -> bool:
				return (
					fort.center(a).distance_squared_to(fort.center(gate))
					< fort.center(b).distance_squared_to(fort.center(gate))
				)
		)
		var added := 0
		for piece: SiegeSegment in candidates:
			var kind := &"catapult" if added == 0 else &"ballista"
			if StoryBot.buy_tower(db, s, piece.index, kind, 3100).is_empty():
				added += 1
				paid += 1
				# Range to reach the actual enemy artillery, not more consumption.
				CampaignFort.change(s, db, SiegeCommand.Action.UPGRADE_RANGE, piece.index, &"")
				_report.call(
					"BUY_BATTERY", {"site": piece.index, "kind": str(kind), "gold": s.gold}
				)
			if added >= 2:
				break
	# North/south allow lawful ground towers, not arbitrary wall attachments.
	for side: Vector2 in [Vector2.UP, Vector2.DOWN]:
		var done := false
		for gate: SiegeSegment in fort.all_gates:
			if fort.outward(gate).dot(side) < 0.8:
				continue
			for offset: float in [-180.0, 180.0, 300.0, -300.0, 0.0]:
				if s.gold < 3000 + s.stock_price("metal") + db.siege.towers[&"catapult"].cost:
					break
				var safe := fort.courtyard_bounds().grow(-140.0)
				var at := (
					(fort.center(gate) - side * 175.0 + side.orthogonal() * offset)
					. clamp(safe.position, safe.end)
					. round()
				)
				if not fort.courtyard_bounds().has_point(at):
					continue
				if s.metal < s.town_rules.tower_metal:
					s.stock("metal")
				var notice := CampaignFort.change(
					s, db, SiegeCommand.Action.BUILD_TOWER, -1, &"catapult", -1, at
				)
				if notice.is_empty():
					paid += 1
					done = true
					CampaignFort.change(s, db, SiegeCommand.Action.UPGRADE_RANGE, -1, &"", -1, at)
					_report.call("BUY_GROUND", {"gate": gate.index, "at": str(at), "gold": s.gold})
					break
				_report.call(
					"GROUND_REFUSED", {"gate": gate.index, "at": str(at), "problem": notice}
				)
			if done:
				break
	# Gate flanks and the actual magazine. No additional powder-dependent hires.
	Garrison.fill(s, 2500)
	# Maintain a substantive melee reserve and nonpowder ranged complements;
	# any locked unit falls back to legal ordinary hires, not an extra roster grant.
	var hired := {}
	for i in 40:
		var melee := 0
		var ranged := 0
		for row: Dictionary in s.roster:
			var defn := db.get_unit(StringName(str(row["kind"])))
			if defn.is_ranged():
				ranged += DataConvert.to_int(row["fit"])
			elif not defn.has_tag(&"hero"):
				melee += DataConvert.to_int(row["fit"])
		if s.gold <= reserve + 100:
			break
		if s.roster.size() >= s.squad_cap():
			if StoryBot._affords(s, "barracks", reserve + 400):
				if not s.build(db, "barracks").is_empty():
					break
			else:
				break
		var choices: Array = (
			[&"swordsman", &"pikeman", &"spearman", &"militia"]
			if melee * 100 < ranged * 100
			else [&"crossbowman", &"archer", &"slinger"]
		)
		var bought := false
		for kind: StringName in choices:
			if s.gold < reserve + s.hire_price(db.get_unit(kind)):
				continue
			if s.hire(db, kind).is_empty():
				hired[str(kind)] = DataConvert.to_int(hired.get(str(kind), 0)) + 1
				bought = true
				break
		if not bought:
			break
	Positions.fill_wall_posts(db, s)
	Positions.protect_general(db, s)
	var defenders := PackedInt32Array()
	var counts := {}
	for row: Dictionary in s.roster:
		var kind := StringName(str(row["kind"]))
		var defn := db.get_unit(kind)
		counts[str(kind)] = (
			DataConvert.to_int(counts.get(str(kind), 0)) + DataConvert.to_int(row["fit"])
		)
		if not defn.is_ranged() and not defn.has_tag(&"hero"):
			defenders.append(DataConvert.to_int(row["id"]))
	# Guard the actual keep, not only the gate; maintain a broad formation.
	var court := fort.courtyard_bounds().grow(-75)
	var center := (preview.keep.point + Vector2(135, 0)).clamp(court.position, court.end)
	if not defenders.is_empty():
		CampaignDeployment.post_line(
			s,
			db,
			defenders,
			(center - Vector2(0, 220)).clamp(court.position, court.end),
			(center + Vector2(0, 220)).clamp(court.position, court.end)
		)
	battery_ready = true
	_report.call(
		"BATTERY_PREP",
		{
			"paid_towers": paid,
			"hired": hired,
			"roster": counts,
			"guard": defenders.size(),
			"gold": s.gold,
			"powder": s.powder
		}
	)
