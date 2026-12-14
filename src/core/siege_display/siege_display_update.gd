class_name SiegeDisplayUpdate
extends RefCounted
## What SiegeDisplay.take() hands the view in one piece: the newest snapshot and every one-shot
## event up to it that was not handed out before. [member events] never runs ahead of
## [member frame]: both come from the same publish under the adapter's lock.

## Null before the first accepted snapshot of the battle.
var frame: SiegeDisplayFrame
## True when [member frame] is newer than the one the previous take() returned.
var fresh: bool = false
var events: Array[SiegeDisplayEvent] = []
