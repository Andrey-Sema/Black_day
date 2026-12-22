extends RefCounted
## Tool-only choice of a paid firing position. The target is an observed machine position
## or a plausible standoff at an exposed gate, never a future wave or a named scene.

const KINDS: Array[StringName] = [&"cannon", &"ballista", &"catapult", &"mortar"]


class Option:
	var section: int
	var site: int
	var kind: StringName
	var existing: bool
	var upgrades: int
	var turns: int
	var price: int
	var score: float


static func prepare(db: GameDB, state: CampaignState, observed: Array[Vector2]) -> bool:
	if not state.can_manage() or state.story_assault:
		return false
	var preview := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if preview == null:
		return false
	# Only commit prerequisites together with a useful and admissible battery.
	# Existing batteries may be improved without making a speculative town purchase.
	var paid := _search(db, preview, observed)
	if paid != null:
		return _buy(db, state, paid)
	if not _unlock(db, preview):
		return false
	paid = _search(db, preview, observed)
	return paid != null and _unlock(db, state) and _buy(db, state, paid)


static func _unlock(db: GameDB, state: CampaignState) -> bool:
	var reserve := db.rules.act1_bot.reserve_gold
	for kind: String in ["market", "house", "smithy"]:
		if state.buildings.has(kind):
			continue
		if state.gold < reserve + state.building_price(kind):
			return false
		if not state.build(db, kind).is_empty():
			return false
	if not state.working("market") or not state.working("smithy"):
		return false
	if state.smithy_crew == 0 and not CampaignSmithy.crew(state, 1).is_empty():
		return false
	return CampaignSmithy.staffed(state)


static func _search(db: GameDB, state: CampaignState, observed: Array[Vector2]) -> Option:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := CampaignFort.saved_battle(db, saved)
	CampaignFort.restore(siege, saved)
	var goals: Array[Vector2] = observed.duplicate()
	if goals.is_empty():
		var profile: SiegeProfile = db.siege.machines[&"catapult"]
		for gate in siege.fortress.gates:
			if gate.captured or gate.hp <= 0:
				continue
			if not siege.fortress.west_field and gate.index >= siege.fortress.segments.size():
				continue
			var point := siege.fortress.face(gate, 1, profile.reach)
			if siege.fortress.open_approach(point):
				goals.append(point)
	var options: Array[Option] = []
	for point in goals:
		if not point.is_finite() or _covered(siege, point):
			continue
		_options(db, state, siege, point, options)
	options.sort_custom(
		func(a: Option, b: Option) -> bool:
			return a.score > b.score if a.score != b.score else a.site < b.site
	)
	for plan in options:
		if plan.price + db.rules.act1_bot.reserve_gold > state.gold:
			continue
		var trial := CampaignCodec.decode(CampaignCodec.encode(state), db)
		if (
			trial == null
			or not _buy(db, trial, plan)
			or trial.gold < db.rules.act1_bot.reserve_gold
		):
			continue
		if not _native_first_tick(db, trial):
			continue
		return plan
	return null


static func _covered(siege: SiegeBattle, point: Vector2) -> bool:
	for t: SiegeTower in siege.towers.values():
		if t.hp <= 0 or t.profile.id not in KINDS:
			continue
		var from := t.point(siege.fortress)
		if t.covers(from, point) and from.distance_to(point) <= TowerLines.reach(siege, t):
			return true
	return false


static func _options(
	db: GameDB, state: CampaignState, siege: SiegeBattle, point: Vector2, out: Array[Option]
) -> void:
	var wall := siege.fortress
	var sections: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.west_field:
		sections.append_array(wall.ring.rear_sections())
	for section in sections:
		if (
			section.hp <= 0
			or section.captured
			or wall.west_section(section.index) != (point.x < wall.x)
		):
			continue
		var site := WallTowerWorks.platform_site(wall, section.index)
		var current: SiegeTower = siege.towers.get(site)
		if current == null and not siege.tower_blocker(site).is_empty():
			continue
		for kind in KINDS:
			if current != null and (current.profile.id != kind or current.ring_turret):
				continue
			if CampaignSmithy.requires_forge(kind) and not CampaignSmithy.staffed(state):
				continue
			var temp := SiegeTower.new(section.index, db.siege.towers[kind], site)
			temp.orient(wall.outward(section))
			if current != null:
				temp.level = current.level
				temp.branch = current.branch
				temp.aim = current.aim
			var plan := _plan(db, state, siege, temp, point, current != null)
			if plan != null:
				out.append(plan)


static func _plan(
	db: GameDB,
	state: CampaignState,
	siege: SiegeBattle,
	t: SiegeTower,
	point: Vector2,
	existing: bool
) -> Option:
	var origin := t.point(siege.fortress)
	var gap := origin.distance_to(point)
	var p := Option.new()
	p.existing = existing
	p.section = t.section
	p.kind = t.profile.id
	p.site = t.site
	var step := roundi(db.siege.number("tower_aim_step"))
	var limit := roundi(db.siege.number("tower_aim_limit"))
	while not t.covers(origin, point):
		var direction := signi(roundi(rad_to_deg(t.facing().angle_to(point - origin))))
		if step <= 0 or not t.turn(direction * step, limit):
			return null
		p.turns += direction
		if absi(p.turns) > 2 * limit / step:
			return null
	while gap > TowerLines.reach(siege, t):
		var old := t.level
		t.upgrade(SiegeTower.Branch.RANGE, db.siege)
		if t.level == old:
			return null
		p.upgrades += 1
	p.price = (
		p.upgrades * Doctrine.discount(state, "fort_percent", db.rules.economy.range_upgrade_cost)
	)
	if not existing:
		p.price += Doctrine.discount(state, "fort_percent", t.profile.cost)
		if state.metal < state.town_rules.tower_metal:
			p.price += state.stock_price("metal")
	var firepower := (
		t.profile.damage
		* DataConvert.to_float(t.profile.bonus_vs.get(&"engine", 1.0))
		/ maxi(1, t.profile.period)
	)
	p.score = firepower / maxf(1.0, p.price) / (1.0 + gap / maxf(1.0, TowerLines.reach(siege, t)))
	return p


static func _buy(db: GameDB, state: CampaignState, p: Option) -> bool:
	if (
		not p.existing
		and not (
			StoryBot
			. buy_tower(db, state, p.section, p.kind, db.rules.act1_bot.reserve_gold)
			. is_empty()
		)
	):
		return false
	for i in p.upgrades:
		if not (
			CampaignFort
			. change(state, db, SiegeCommand.Action.UPGRADE_RANGE, p.section, &"", p.site)
			. is_empty()
		):
			return false
	var side := SiegeCommand.AIM_RIGHT if p.turns > 0 else SiegeCommand.AIM_LEFT
	for i in absi(p.turns):
		if not CampaignTowerAim.turn(state, db, side, p.site, Vector2.INF).is_empty():
			return false
	return true


static func _native_first_tick(db: GameDB, preview: CampaignState) -> bool:
	if not CampaignBattle.begin(preview, false):
		return false
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(preview, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(preview, 1):
		return false
	runner.start(1)
	runner.collect()
	return world.cpp_ticks == 1 and runner.live.stopped.is_empty() and world.validate().is_empty()
