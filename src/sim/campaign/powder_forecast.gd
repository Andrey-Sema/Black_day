class_name PowderForecast
extends RefCounted
## A conditional estimate from actual player expenditure; simulated ticks, never wall time.
## Measurement stays out of the gameplay checksum: the forecast never drives the simulation.

enum Status { UNKNOWN, SAFE, TIGHT, LOW, CRITICAL }


static func capacity(rules: RulesCatalog.Economy, rank: int) -> int:
	match rank:
		1:
			return rules.keep_powder_rank_one
		2:
			return rules.keep_powder_rank_two
	return rules.base_powder


static func measure(world: SimWorld) -> Vector2i:
	if world.supplies == null or world.supplies.powder_spent <= 0 or world.tick <= 0:
		return Vector2i.ZERO
	return Vector2i(world.supplies.powder_spent, world.tick)


static func read_sample(raw: Variant) -> Vector2i:
	if not raw is Array or (raw as Array).size() != 2:
		return Vector2i.ZERO
	var pair: Array = raw
	var spent := DataConvert.to_int(pair[0])
	var ticks := DataConvert.to_int(pair[1])
	if spent <= 0 or spent > 1000000 or ticks <= 0 or ticks > 1000000:
		return Vector2i.ZERO
	return Vector2i(spent, ticks)


## (Status, affordable ticks), for the current stock and time remaining in the siege.
## For tight supplies the fallback cut-off is a fraction of the remaining battle, not the
## elapsed time. Exact comparisons avoid a rounded estimate moving a colour too early.
static func estimate(
	powder: int, remaining: int, sample: Vector2i, rules: RulesCatalog.Economy
) -> Vector2i:
	if remaining <= 0 or sample.x <= 0 or sample.y <= 0:
		return Vector2i(Status.UNKNOWN, 0)
	var budget_ticks := maxi(0, powder) * sample.y
	var coverage := mini(2147483647, budget_ticks / sample.x)
	if budget_ticks >= (remaining + rules.powder_forecast_margin_ticks) * sample.x:
		return Vector2i(Status.SAFE, coverage)
	if budget_ticks * 100 >= remaining * sample.x * rules.powder_forecast_tight_percent:
		return Vector2i(Status.TIGHT, coverage)
	if budget_ticks * 100 >= remaining * sample.x * rules.powder_forecast_low_percent:
		return Vector2i(Status.LOW, coverage)
	return Vector2i(Status.CRITICAL, coverage)


## A morning uses the measured prior assault as its estimate; live fire supersedes it.
## A night raid uses only raid observations. Field camps have separate supply mechanics.
static func campaign(state: CampaignState, world: SimWorld) -> Vector2i:
	if state.story_assault or world.siege == null or world.supplies == null:
		return Vector2i(Status.UNKNOWN, 0)
	var raid := state.phase == CampaignState.Phase.RAID
	var sample := state.powder_raid_sample if raid else state.powder_assault_sample
	if state.phase == CampaignState.Phase.MORNING:
		return estimate(state.powder, world.siege.assault_end, sample, state.economy)
	var live := measure(world)
	if live != Vector2i.ZERO:
		sample = live
	return estimate(
		world.supplies.powder, world.siege.assault_end - world.tick, sample, state.economy
	)
