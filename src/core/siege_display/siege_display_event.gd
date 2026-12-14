class_name SiegeDisplayEvent
extends RefCounted
## One-shot effect for the display, as the owner's event queue reports it: a combat event
## (shot, swing, hit, death...) or an explicit notice (breach, capture, tower fell...).
## Delivered once, in order of [member serial] within [member generation].

enum Kind { COMBAT, NOTICE }

var kind: Kind = Kind.COMBAT
var generation: int = 0
var tick: int = 0
## The owner's serial: 1, 2, 3... per battle, one per event across ticks.
var serial: int = 0
## COMBAT: the event, decoded by value (the soldiers may be gone when it is drawn).
var event: SimEvent
## NOTICE: BattleNotice::Kind (SiegeEventStream.BREACH, CAPTURE, RETAKE, TOWER_FELL...).
var notice: int = -1
## NOTICE: the wall section (or tower's section) it concerns; -1 when none.
var section: int = -1
