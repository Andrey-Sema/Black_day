class_name SiegeDisplayEvent
extends RefCounted
## One-shot effect for the display: a combat event of the owner (shot, swing, hit, death...) or
## a wall breach. Delivered once, in order of [member serial] within [member generation].

enum Kind { COMBAT, BREACH }

var kind: Kind = Kind.COMBAT
var generation: int = 0
var tick: int = 0
## 1, 2, 3... per battle, with no gaps among the events that reached the adapter.
var serial: int = 0
## COMBAT: the event, decoded by value (the soldiers may be gone when it is drawn).
var event: SimEvent
## BREACH: index of the wall section that fell to zero health.
var section: int = -1
