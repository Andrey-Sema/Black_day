class_name MisfortuneRules
extends RefCounted
## Random misfortunes of the defenders (0.15.0): the "misfortune" section of rules.json, read
## by RulesCatalog and rolled by Misfortune. A standing arcane tower wards the keep: every
## chance below is multiplied by [member arcane_ward] once, however many arcane towers stand.

var arcane_ward: float
## A gunpowder tower (cannon, bombard, arquebus bastion) jams instead of firing, any weather.
var jam_chance: float
## Once per assault, at its start: an ill omen shakes every defending squad by
## [member omen_shock]. Night and fog raise the chance to [member omen_dark_chance].
var omen_chance: float
var omen_dark_chance: float
var omen_shock: int
## Once a second while fire burns within [member spark_reach] of the powder store (but beyond
## the reach where fire always spreads), a stray spark may set it alight.
var spark_chance: float
var spark_reach: float
## A stone or ball from an enemy engine may crack the wall it hits for [member crack_share]
## more damage.
var crack_chance: float
var crack_share: float
