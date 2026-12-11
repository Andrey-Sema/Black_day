class_name SimSchedule
extends RefCounted
## Cadences of the slow parts of a tick (docs/tasks/SUBTICK_SCHEDULER.md). Movement, blows,
## projectiles and pushes run on every tick; decisions run every few ticks, each squad or
## soldier on its own phase (its id), so no tick carries everybody's thinking at once.

## A squad that follows its own decisions (SquadAI._decide) rethinks every this many ticks,
## or at once when something changes (an order, a fresh contact, a lost enemy, arrival).
## Between, it keeps walking towards what it decided (SquadAI act).
const SQUAD_THINK: int = 4
## Soldiers of a settled squad (holding, nobody to fight, everyone idle in place) are updated
## on one soldier pass in this many. Their counters catch up with the passes they skipped.
const DOZE: int = 4

## The cadences in use. Tools and tests set them to 1 (full_rate) for the reference: every
## decision on every tick, the battle of 0.26.0.
static var squad_think: int = SQUAD_THINK
static var doze: int = DOZE


static func full_rate(on: bool) -> void:
	squad_think = 1 if on else SQUAD_THINK
	doze = 1 if on else DOZE


## True on the ticks of [param period] that fall on [param phase].
static func due(tick: int, phase: int, period: int) -> bool:
	return period <= 1 or (tick + phase) % period == 0


## True when a tick due on [param phase] of [param period] lies in (last, tick]: a check run
## only on some ticks still catches every scheduled moment it slept through.
static func passed(last: int, tick: int, phase: int, period: int) -> bool:
	if period <= 1 or tick - last >= period:
		return true
	var next := last + 1
	var offset := (period - (next + phase) % period) % period
	return next + offset <= tick
