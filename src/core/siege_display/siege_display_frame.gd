class_name SiegeDisplayFrame
extends RefCounted
## The newest presentation state of one siege, as the display accepted it. Never changed after
## SiegeDisplay publishes it: reading it again (or keeping it for the next frame) is safe.

var generation: int = 0
var tick: int = -1
## Order of acceptance within the battle (1, 2, ...): a new number means a newer state.
var serial: int = 0
## Last message serial the owner had published when this state was taken.
var through: int = 0
var winner: int = -1
## SiegePublication.state(), read-only: version, generation, tick, through, winner, keep and
## stock values, and the row tables listed in SiegePublication.WIDTHS.
var presentation: Dictionary = {}
