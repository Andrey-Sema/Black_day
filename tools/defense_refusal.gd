extends RefCounted
## Names the first reason the C++ owner refuses a rebuilt defense day, before any tick
## (tools/defense_admission.gd). Walks the same chain as SiegeSessionDay.begin and
## SiegeSession._begin_defense: the town check, Defense.configuration (with its _night and
## _day_camp parts), Ring.fresh, Roster.capture, the director's roster, the encoders, the
## core's bootstrap, the raid hire and finally the runner's t0 snapshot.
## The configuration terms below mirror siege_session_defense.gd in its order. If the mirror
## and the real configuration disagree, the row says so ("configuration: unnamed term"), so a
## drifted mirror shows up in the table instead of naming a wrong reason.
## Tool only: nothing here is used by the game or the tests' admission paths.

const Defense = preload("res://src/sim/siege/siege_session_defense.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Baron = preload("res://src/sim/siege/siege_session_baron.gd")
const Quay = preload("res://src/sim/siege/siege_session_quay.gd")
const Orchard = preload("res://src/sim/siege/siege_session_orchard.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Raid = preload("res://src/sim/siege/siege_session_raid_hire.gd")
const Keep = preload("res://src/sim/siege/siege_session_keep.gd")
const Castle = preload("res://src/sim/siege/siege_session_castle.gd")

## Collect every refusing term instead of stopping at the first (terms()).
static var _all := false
static var _hits := PackedStringArray()
static var _prefix := ""


## Forwards the core's bootstrap and remembers that it was reached, so a refusal by the
## GDScript encoders inside SiegeSession._launch is told apart from a refusal by the core.
class Probe:
	extends RefCounted
	var kernel: Object
	var reached := false

	func _init(p_kernel: Object) -> void:
		kernel = p_kernel

	@warning_ignore("unsafe_method_access")
	func bootstrap(...args: Array) -> bool:
		reached = true
		return kernel.callv(&"bootstrap", args)

	@warning_ignore("unsafe_method_access")
	func field_walls(data: PackedFloat64Array) -> bool:
		return kernel.call(&"field_walls", data)

	@warning_ignore("unsafe_method_access")
	func player_officers(generation: int, packet: PackedFloat64Array) -> bool:
		return kernel.call(&"player_officers", generation, packet)


## Empty when the day is admitted; otherwise the first refusing stage and term.
static func first(state: CampaignState, db: GameDB, generation: int) -> String:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if w == null or w.siege == null or w.commander == null:
		return "no siege world"
	if Town.first(w) and not Town.campaign(state, w):
		var bought := town_campaign(state, w)
		return "SiegeSessionDay.begin: Town.campaign: " + bought
	return stage(w, generation)


## The same for a battle rebuilt from a report (its replay's setup), without the campaign.
static func stage(w: SimWorld, generation: int) -> String:
	var kernel := SiegeSession._open()
	if kernel == null:
		return "core: no library of this owner version"
	var works := Defense.configuration(w, true)
	if works.is_empty():
		var term := configuration(w)
		return "configuration: " + (term if not term.is_empty() else "unnamed term")
	var templates := SiegeSession.Ring.fresh(w.db, w.rng_seed, w.army_balance, works)
	if templates == null:
		return "Ring.fresh"
	templates.attacker_controlled = false
	templates.siege_tuning = w.siege_tuning
	templates.castle_balance = w.castle_balance
	var captured := SiegeSession.Roster.capture(w, templates)
	if captured.is_empty():
		return "Roster.capture"
	var extra := Director.roster(w, templates, captured.roster as Array)
	if extra.is_empty():
		return "director roster (wave templates)"
	captured["wave_templates"] = extra
	var probe := Probe.new(kernel)
	var s := SiegeSession._launch(
		probe, templates, generation, w.siege.assault_end, works, captured, w
	)
	if s == null:
		return "core: bootstrap" if probe.reached else "SiegeSession._launch encoders"
	s._native = kernel
	if not Raid.configure(s, w, templates, captured.roster as Array):
		return "raid hire configure"
	if not Keep.configure(kernel, generation, w, s._types):
		return "core: keep defense"
	if not Castle.configure(s, w, templates, captured.roster as Array):
		return "castle events configure (rank 2)"
	if not Town.configure_work(kernel, generation, w):
		return "core: the quarry's crew or the mercenaries"
	if not preload("res://src/sim/siege/siege_session_escort.gd").configure(kernel, generation, w):
		return "core: escort opening"
	if not s._quotes.is_empty() or w.siege.castle_events != null:
		var factors := SiegeSession.Care.raid_matchups(templates, s._types, s._quotes)
		if factors.is_empty() or not kernel.call(&"raid_matchups", generation, factors):
			return "core: raid matchups"
	return ""


## Every term that refuses the day: the courtyard's campaign check and all of
## Defense.configuration, for planning which mechanics stand behind the first one.
static func terms(state: CampaignState, db: GameDB) -> PackedStringArray:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if w == null or w.siege == null or w.commander == null:
		return PackedStringArray(["no siege world"])
	_all = true
	_hits = PackedStringArray()
	if Town.first(w):
		_part("Town.campaign: ", town_campaign.bind(state, w))
	configuration(w)
	var out := _hits
	_all = false
	_hits = PackedStringArray()
	return out


## The first term of Defense.configuration(w, true) that refuses, by its source text.
static func configuration(w: SimWorld) -> String:
	var shape := _first(
		[
			["w.tick", w.tick != 0],
			["w.attacker_controlled", w.attacker_controlled],
			["w.assault_player", w.assault_player != null],
			["w.supplies", w.supplies == null],
			["w.morale", w.morale == null],
			["w.camp", w.camp == null],
		]
	)
	if not shape.is_empty():
		return shape
	var d := w.commander
	var s := w.siege
	var p := w.supplies
	var term := _first(
		[
			["w.front (no trial front fits)", w.front != null and not _trial_front(w)],
			["w.water without a front", w.front == null and w.water != null],
			["not w.army_balance", not w.army_balance],
			["not w.siege_tuning", not w.siege_tuning],
			["not w.castle_balance", not w.castle_balance],
			["w.corpses", not w.corpses.is_empty()],
			["w.projectiles", not w.projectiles.active.is_empty()],
			["w.bounds", w.bounds != w.db.siege.march_field(true, true)],
		]
	)
	if term.is_empty():
		term = _part("_night: ", night.bind(w)) if d.raid else _day(w)
	if not term.is_empty():
		return term
	term = _first(
		[
			["d.endless", d.endless],
			["d.hard", d.hard and not _hard_trial(w)],
			["d.west_raid != d.raid", d.west_raid != d.raid],
			["d.waves", d.waves != 0],
			["d.spent", d.spent != 0],
			["d.west_spent", d.west_spent != 0],
			["d.next_wave != 1", d.next_wave != 1],
			["d.recent_lane_losses", not d.recent_lane_losses.is_empty()],
			["d.smoke_until", d.smoke_until != 0],
			["d.feint_until", d.feint_until != 0],
			[
				"d.escalation with a reserve opening or raid",
				d.escalation and (d.raid or (w.opening != null and w.opening.kind != "escort"))
			],
			["s.phase", s.phase != SiegeBattle.Phase.ASSAULT],
			["s.winner", s.winner != SimWorld.NO_WINNER],
			["not s.fortress.west_march", not s.fortress.west_march],
			["not s.fortress.west_field", not s.fortress.west_field],
			["s.fortress.ring", s.fortress.ring == null],
			["s.ring_turrets", s.ring_turrets == null],
			["s.corners", s.corners != null],
			["s.incidents", s.incidents == null],
		]
	)
	if not term.is_empty():
		return term
	var yard := "" if Town.courtyard(w) else _part("Town.courtyard: ", courtyard.bind(w))
	term = _first(
		[
			["s.tasks", not s.tasks.is_empty()],
			["s.shots", not s.shots.is_empty()],
			["s.gate_sealed", s.gate_sealed],
			[
				"s.tower_damage outside the campaign range",
				not Defense.Doctrines.tower_damage_fits(s)
			],
			[
				"doctrine durability is not applied to the fort",
				not Defense.Doctrines.fortification_fits(w)
			],
			["s.engine_rate", s.engine_rate != 0],
			["s.powder_heat", s.powder_heat != 0],
			["Keep.fits (castle rank %d)" % s.keep.level, not Keep.fits(w)],
			["s.keep.held_ticks", s.keep.held_ticks != 0],
			["not s.night_repair_enabled()", not s.night_repair_enabled()],
			["p.armor and not Town.first(w)", p.armor != 0 and not Town.first(w)],
			["p.powder_spent", p.powder_spent != 0],
			["p.warehouse_lost", p.warehouse_lost],
			["p.kills", p.kills != 0],
			["p.bounty", p.bounty != 0],
			["p.crystals", p.crystals != 0],
			["p.shooter_gold", p.shooter_gold != 0],
			["p.doctrine " + _doctrine(p.doctrine), not _doctrine(p.doctrine).is_empty()],
			[yard, not yard.is_empty()],
			["p.found_gold", p.found_gold != 0],
			["w.camp.opened", w.camp.opened],
		]
	)
	return term if not term.is_empty() else _pieces(w)


static func _trial_front(w: SimWorld) -> bool:
	return (
		Defense._empire_sortie(w)
		or Defense._empire_marshal(w)
		or Baron.fits(w)
		or Orchard.Horde.bank(w)
		or Defense._evacuation(w)
		or Orchard.fits(w)
		or Quay.fits(w)
	)


static func _hard_trial(w: SimWorld) -> bool:
	return (
		Town.Hard.fits(w)
		or Defense._veteran(w)
		or Town.Hard.night(w)
		or (w.front != null and (Orchard.fits(w) or Quay.fits(w)))
	)


static func _day(w: SimWorld) -> String:
	var d := w.commander
	var term := _first(
		[
			["not d.west_front", not d.west_front],
			[
				"machines on a day without a front",
				w.front == null and not w.siege.machines.is_empty()
			],
		]
	)
	if term.is_empty():
		term = _part("_day_camp: ", day_camp.bind(w))
	if term.is_empty() and w.front == null:
		var opening := (
			Defense._opening(d, w.opening, true)
			or Town.Hard.fits(w)
			or Defense._veteran(w)
			or Defense.Escort.fits(w)
		)
		term = _first([["_opening (and not _veteran or an escort)", not opening]])
	return term


## The first refusing term of Defense._day_camp.
static func day_camp(w: SimWorld) -> String:
	var d := w.commander
	var p := w.supplies
	var c := w.camp
	var term := _first(
		[
			["c.asleep", c.asleep],
			["c.spent", c.spent != 0],
			["c.tent_ids", not c.tent_ids.is_empty()],
			["c.building_ids", not c.building_ids.is_empty()],
		]
	)
	if term.is_empty() and d.camp_day == 1:
		var store := p.buildings == PackedStringArray(["warehouse"])
		term = _first(
			[
				["p.hungry", p.hungry],
				["p.buildings (no courtyard, not only the store)", not Town.first(w) and not store],
				["c.buildings", not c.buildings.is_empty()],
				["c.tents", not c.tents.is_empty()],
			]
		)
	elif term.is_empty():
		term = _first(
			[
				["d.camp_day < 2", d.camp_day < 2],
				["d.intel", d.intel == null],
			]
		)
		if term.is_empty():
			term = _first(
				[
					["d.intel.lanes", d.intel.lanes.size() != w.siege.fortress.segments.size()],
					[
						"d.difficulty",
						(
							d.difficulty != 0
							and (d.difficulty != AssaultDirector.Difficulty.VETERAN or d.hard)
							and not Town.Hard.fits(w)
						)
					],
					["c.day", c.day != d.camp_day - 1],
					[
						"p.buildings (no courtyard)",
						not p.buildings.is_empty() and not Town.first(w)
					],
					["EnemyCamp.valid", not EnemyCamp.valid(c.write(w))],
				]
			)
	return term


## The first refusing term of Defense._night.
static func night(w: SimWorld) -> String:
	var camp := w.camp
	var d := w.commander
	var term := _first(
		[
			["d.camp_day != 1", d.camp_day != 1],
			["_night_stock", not Defense._night_stock(w)],
			["w.opening", w.opening != null],
			["not camp.asleep", not camp.asleep],
			["d.west_front", d.west_front],
			["d.wave_count != 1", d.wave_count != 1],
			["d.raid_smoke_squad", d.raid_smoke_squad != -1],
			["d.vigor_level >= 0", d.vigor_level >= 0],
			[
				"oaths other than night raids",
				not Town.Hard.night(w) and (d.oaths & ~AssaultDirector.Oath.NIGHT_RAIDS) != 0
			],
			[
				"d.difficulty",
				(
					not Town.Hard.night(w)
					and d.difficulty != 0
					and (d.hard or d.difficulty != AssaultDirector.Difficulty.VETERAN)
				)
			],
			[
				"machines != tents + camp buildings",
				w.siege.machines.size() != camp.tents.size() + camp.buildings.size()
			],
		]
	)
	if term.is_empty() and w.siege.machines.size() == camp.tents.size() + camp.buildings.size():
		for i in w.siege.machines.size():
			var machine := w.siege.machines[i]
			var expected := &"tent" if i < camp.tents.size() else &"camp_works"
			var odd := (
				machine.id != i + 1
				or machine.profile.id != expected
				or not machine.active()
				or machine.hp != machine.max_hp
			)
			term = _first([["camp machine %d" % (i + 1), odd]])
			if not term.is_empty():
				break
	return term


static func _doctrine(effects: Dictionary[String, int]) -> String:
	for key: String in effects:
		if key not in Defense.DOCTRINE or effects[key] < 0 or effects[key] > 100:
			return key
	return ""


static func _pieces(w: SimWorld) -> String:
	var enemy := false
	for squad in w.squads:
		enemy = enemy or squad.team != 0
	var timed := false
	for tower: SiegeTower in w.siege.towers.values():
		timed = (
			timed
			or (tower.ready_at or tower.struck_until or tower.heat_until or tower.sabotaged_until)
		)
	var trapped := false
	for trap: SiegeTrap in w.siege.traps.values():
		trapped = trapped or trap.ready_at or trap.spent or trap.heat_until
	return _first(
		[
			["an enemy squad at t0", enemy],
			["tower timers (ready/struck/heat/sabotaged)", timed],
			["trap timers (ready/spent/heat)", trapped],
		]
	)


## The first refusing term of Town.campaign: the yard must be exactly the bought sites.
static func town_campaign(state: CampaignState, w: SimWorld) -> String:
	var store := 0 if Town.no_store(w) else 1
	var placed := {}
	var foreign := ""
	for b in w.siege.works.buildings:
		if b.kind not in Town.SITES and foreign.is_empty():
			foreign = b.kind
		placed[b.kind] = DataConvert.to_int(placed.get(b.kind, 0)) + 1
	var count := ""
	for kind: String in state.buildings.keys():
		var built := Town.expected_sites(state, kind)
		if (
			kind in CampaignBuildings.DEFAULT_PLOTS
			and built != DataConvert.to_int(placed.get(kind, 0))
		):
			count = "%s: %d expected sites, %d in the yard" % [kind, built, placed.get(kind, 0)]
			break
	var stray := ""
	for kind: String in placed.keys():
		if not state.buildings.has(kind):
			stray = kind
			break
	return _first(
		[
			["state.challenge", not Town.challenge_fits(state, w)],
			["warehouse count", Town.expected_sites(state, "warehouse") != store],
			["yard site not in Town.SITES: " + foreign, not foreign.is_empty()],
			["count " + count, not count.is_empty()],
			["yard site not bought: " + stray, not stray.is_empty()],
		]
	)


## The first refusing term of Town.courtyard (and Town.fits for a first-day yard).
static func courtyard(w: SimWorld) -> String:
	var s := w.siege
	var p := w.supplies
	var rows := s.works.buildings
	var term := _first([["sabotaged yard", not s.incidents.sabotaged.is_empty()]])
	if not term.is_empty():
		return term
	if not Town.first(w):
		if rows.is_empty():
			return _first(
				[
					["smithy working without a yard", p.smithy_working],
					["incident buildings without a yard", not s.incidents.buildings.is_empty()],
				]
			)
		return _first([["legacy second-morning yard", not Town.courtyard(w)]])
	var store := Town.no_store(w)
	var kinds := PackedStringArray()
	for b in rows:
		kinds.append(b.kind)
	var stock := ""
	for kind in p.buildings:
		if kind not in Town.STOCK and stock.is_empty():
			stock = kind
	var named := [
		["yard sites > MAX_SITES", rows.size() > Town.MAX_SITES],
		["yard without ring turrets", s.ring_turrets == null],
		["powder store hp", s.powder_hp > 135 or (s.powder_hp == 0 and not store)],
		["not p.town_forge_rules", not p.town_forge_rules],
		["yard without a warehouse", "warehouse" not in p.buildings and not store],
		["p.armor not 0 or 2", p.armor not in [0, 2]],
		["armor without a working smithy", p.armor != 0 and not p.smithy_working],
		["working smithy without a smithy site", p.smithy_working and "smithy" not in kinds],
		["incident buildings > NAMED", s.incidents.buildings.size() > Town.NAMED],
		["supplies building not in Town.STOCK: " + stock, not stock.is_empty()],
	]
	var hit := false
	for check: Array in named:
		hit = hit or check[1]
	named.append(["yard sites: placement, hp or named incidents", not hit and not Town.fits(w)])
	return _first(named)


## Runs a sub-walk; in collecting mode its terms carry the prefix.
static func _part(prefix: String, walk: Callable) -> String:
	var outer := _prefix
	_prefix = outer + prefix
	var term: String = walk.call()
	_prefix = outer
	return prefix + term if not term.is_empty() else ""


static func _first(checks: Array) -> String:
	for term: Array in checks:
		if not term[1]:
			continue
		if not _all:
			return str(term[0])
		_hits.append(_prefix + str(term[0]))
	return ""
