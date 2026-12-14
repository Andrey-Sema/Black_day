class_name SiegeDisplayFrame
extends RefCounted
## The newest snapshot of one siege, as the display adapter accepted it. Never changed after
## SiegeDisplay publishes it: reading it again (or keeping it for the next frame) is safe.

var generation: int = 0
var tick: int = -1
## Order of acceptance within the battle (1, 2, ...): a new number means a newer snapshot.
var serial: int = 0
var winner: int = -1
var phase: int = 0
var snapshot := PackedInt64Array()
var snapshot_hash: int = 0
var layout: SiegeSnapshotLayout
