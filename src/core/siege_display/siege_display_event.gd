class_name SiegeDisplayEvent
extends RefCounted
## One message of the owner's display log: a combat event (shot, swing, hit, death, impact,
## a soldier's line of speech...) or an explicit notice (breach, capture, tower fell...).
## Delivered once, in order of [member serial] within [member generation].

enum Kind { COMBAT, NOTICE }

## BattleNotice::Kind values the display knows by name (others still pass through).
const BREACH: int = 0
const CAPTURE: int = 1
const RETAKE: int = 2
const TOWER_FELL: int = 3
const TAR_IGNITED: int = 7
const TUNNEL: int = 18
const RAISED: int = 19  ## Object is the summoned squad id on campaign defense.
const GATE_OCCUPIED: int = 20
const DEFENDER_RALLIED: int = 21
## A rank-2 castle (CastleSiegeEvents): the object is the recovered gold for CASTLE_GOLD.
const CASTLE_VASSAL: int = 22
const CASTLE_GOLD: int = 23
const CASTLE_CAVALRY: int = 24
const CASTLE_GUARD: int = 25
const NO_WALL_ROOM: int = 26
const FIELD_WALL_FELL: int = 27
const FIELD_RAMS: int = 28  ## The object is how many rams this wave brings.
const SHIELD_BREAK: int = 29
const SIDE_ASSAULT: int = 30
const SIDE_TURN: int = 31
const QUARRY_FIRES: int = 32
const MERCENARIES_LEFT: int = 33
const FIELD_TOWER_FELL: int = 34
const TURRET_FELL: int = 35
## Saboteurs: the object is the damage done or the ticks a tower stays silent.
const TOWER_BLASTED: int = 36
const TOWER_SILENCED: int = 37
const CASTLE_BLASTED: int = 38
## A written battle (ScriptedBattle): the object is the seconds left, the squad, the general's
## squad and the seconds of grace.
const EVACUATE: int = 39
const SQUAD_AWAY: int = 40
const GENERAL_ARRIVES: int = 41
const KEEP_LOST: int = 42
## The queued raid hire could not land/pay; object is the owner refusal reason.
const RAID_HIRE_REFUSED: int = 43
const STORE_FIRE: int = 9
const STORE_SPARK: int = 10
const STORE_EXPLODED: int = 11

var kind: Kind = Kind.COMBAT
var generation: int = 0
var tick: int = 0
## The owner's serial: 1, 2, 3... per battle, one per message across ticks.
var serial: int = 0
## COMBAT: the event by value, as SimEvent carries it in the GDScript battle (TALK included).
var event: SimEvent
## NOTICE: BattleNotice::Kind.
var notice: int = -1
## NOTICE: the object it concerns (the wall section for a breach).
var section: int = -1
